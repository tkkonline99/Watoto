/**
 * Watoto backend — Payments (Gate 7). Completes the verifyPurchase hook and keeps
 * entitlement in sync with the stores. See PAYMENTS_README.md.
 *
 * Identity link: StoreKit 2 requires `appAccountToken` to be an RFC 4122 UUID, so
 * we support both raw Firebase UIDs (Google Play `obfuscatedExternalAccountId`) and
 * deterministic UUIDv5 tokens derived from the Firebase UID (`uidToAppAccountToken`),
 * plus atomic server-side receipt claiming (`purchaseClaims/{hash}`) to prevent
 * cross-account receipt replay.
 *
 * Secrets (set via `firebase functions:secrets` / config, never in code):
 *   APPLE_ISSUER_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY (.p8 contents), APPLE_BUNDLE_ID
 *   GOOGLE_PACKAGE_NAME  (+ a service account with Play access via GOOGLE_APPLICATION_CREDENTIALS)
 *   GOOGLE_PUBSUB_AUDIENCE (OIDC audience URL for Google RTDN Pub/Sub push verification)
 */
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import { getFirestore, FieldValue, Timestamp } from "firebase-admin/firestore";
import * as crypto from "node:crypto";
import { GoogleAuth, OAuth2Client } from "google-auth-library";

// Mirrors backend/products.json — keep in sync.
export const PRODUCTS: Record<string, { tier: string; periodDays: number }> = {
  "watoto.premium.monthly": { tier: "premium", periodDays: 30 },
  "watoto.premium.annual": { tier: "premium", periodDays: 365 },
};

export const CONSUMABLE_PRODUCTS: Record<string, { credits: number }> = {
  "watoto.credits.10": { credits: 10 },
  "watoto.credits.30": { credits: 30 },
  "watoto.credits.100": { credits: 100 },
};

// Fixed RFC 4122 UUID namespace for deterministic Firebase UID -> StoreKit 2 UUIDv5 mapping.
export const WATOTO_UUID_NAMESPACE = "7c8e9b10-5c4a-4e2f-9a81-3d2c1b0f9e8a";

/**
 * Derive a deterministic RFC 4122 UUIDv5 from a Firebase Auth UID so StoreKit 2
 * `appAccountToken` always receives a valid UUID and maps 1:1 to the caller.
 */
export function uidToAppAccountToken(uid: string): string {
  const nsHex = WATOTO_UUID_NAMESPACE.replace(/-/g, "");
  const nsBytes = Buffer.from(nsHex, "hex");
  const hash = crypto
    .createHash("sha1")
    .update(nsBytes)
    .update(Buffer.from(uid, "utf8"))
    .digest();
  hash[6] = (hash[6] & 0x0f) | 0x50; // version 5
  hash[8] = (hash[8] & 0x3f) | 0x80; // RFC 4122 variant
  const hex = hash.subarray(0, 16).toString("hex");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
}

export function b64urlJson(segment: string): any {
  return JSON.parse(Buffer.from(segment, "base64url").toString("utf8"));
}

/**
 * SHA-256 fingerprint of Apple Root CA - G3, the anchor for every App Store
 * signed payload (https://www.apple.com/certificateauthority/). Overridable via
 * APPLE_ROOT_CA_SHA256 so tests (or a future Apple root rotation) can supply
 * their own anchor without a code change.
 */
export const APPLE_ROOT_CA_G3_SHA256 =
  "63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:A8:C4:88:C3:65:3E:91:79";

/**
 * Walk an x5c chain leaf → intermediate → root: each certificate must be
 * issued and signed by the next, all must be inside their validity window,
 * and the last must be the pinned Apple root. Without this, a JWS carrying a
 * self-signed leaf would "verify" against its own key.
 */
export function verifyX5cChain(x5c: string[], now: Date = new Date()): crypto.X509Certificate {
  if (x5c.length < 2) throw new Error("JWS x5c chain too short");
  const certs = x5c.map((b64) => new crypto.X509Certificate(Buffer.from(b64, "base64")));
  for (const c of certs) {
    if (now < new Date(c.validFrom) || now > new Date(c.validTo)) {
      throw new Error(`JWS certificate outside validity window: ${c.subject}`);
    }
  }
  for (let i = 0; i < certs.length - 1; i++) {
    const child = certs[i], parent = certs[i + 1];
    if (!child.checkIssued(parent) || !child.verify(parent.publicKey)) {
      throw new Error("JWS certificate chain is broken");
    }
  }
  const root = certs[certs.length - 1];
  const pinned = (process.env.APPLE_ROOT_CA_SHA256 || APPLE_ROOT_CA_G3_SHA256).toUpperCase();
  if (root.fingerprint256.toUpperCase() !== pinned) {
    throw new Error("JWS chain does not end at the Apple root CA");
  }
  return certs[0];
}

/**
 * Decode + verify an Apple JWS (x5c chain).
 *
 * Verification is ON by default: the x5c chain must lead to the pinned Apple
 * Root CA G3 and the leaf key must verify the ES256 signature. Set
 * APPLE_JWS_REQUIRE_VERIFY=false only for local emulator work.
 */
export function decodeJWS(jws: string, opts?: { requireVerify?: boolean }): any {
  const parts = jws.split(".");
  if (parts.length !== 3) throw new Error("Invalid JWS compact serialization");
  const [headerB64, payloadB64, sigB64] = parts;
  const header = b64urlJson(headerB64);
  const requireVerify =
    opts?.requireVerify ?? process.env.APPLE_JWS_REQUIRE_VERIFY !== "false";

  if (requireVerify) {
    const x5c: string[] | undefined = header.x5c;
    if (!x5c?.length) {
      throw new Error("JWS missing x5c certificate chain");
    }
    if (header.alg !== "ES256") {
      throw new Error(`Unsupported JWS alg: ${header.alg}`);
    }
    const leafKey = verifyX5cChain(x5c).publicKey;
    const signingInput = `${headerB64}.${payloadB64}`;
    const sig = Buffer.from(sigB64, "base64url");
    // Apple uses IEEE-P1363 (r||s) for ES256 in many payloads.
    const verifyOnce = (dsaEncoding?: "ieee-p1363" | "der") => {
      const v = crypto.createVerify("SHA256");
      v.update(signingInput);
      v.end();
      return dsaEncoding
        ? v.verify({ key: leafKey, dsaEncoding }, sig)
        : v.verify(leafKey, sig);
    };
    const ok = verifyOnce("ieee-p1363") || verifyOnce("der") || verifyOnce();
    if (!ok) throw new Error("JWS signature verification failed");
  }

  return b64urlJson(payloadB64);
}

export interface VerifiedReceipt {
  productId: string;
  expiryMs: number;
  uid?: string;
  claimKey?: string;
  revoked?: boolean;
  environment?: string;
}

/**
 * Validate Apple transaction bundleId, productId, environment, and revocation state.
 */
export function validateAppleTransaction(
  tx: any,
  opts?: {
    expectedBundleId?: string;
    dataBundleId?: string;
    dataEnvironment?: string;
    requireBundleMatch?: boolean;
    rejectSandbox?: boolean;
    subscriptionStatus?: number;
  },
): { revoked: boolean } {
  const expectedBundle = opts?.expectedBundleId ?? process.env.APPLE_BUNDLE_ID;
  const actualBundle = tx?.bundleId ?? opts?.dataBundleId;
  if (expectedBundle && (actualBundle || opts?.requireBundleMatch)) {
    if (actualBundle !== expectedBundle) {
      throw new HttpsError("permission-denied", "Apple bundleId mismatch.");
    }
  }
  const env = tx?.environment ?? opts?.dataEnvironment;
  if (opts?.rejectSandbox && env === "Sandbox") {
    throw new HttpsError("permission-denied", "Sandbox transaction rejected on production endpoint.");
  }
  const statusRevoked = opts?.subscriptionStatus === 5 || opts?.subscriptionStatus === 2;
  const revoked = Boolean(tx?.revocationDate) || statusRevoked;
  return { revoked };
}

async function setEntitlement(
  uid: string,
  plan: "premium" | "free",
  expiryMs: number | null,
  extra?: Record<string, unknown>,
) {
  await getFirestore()
    .collection("accounts")
    .doc(uid)
    .set(
      {
        plan,
        entitlementExpiry: expiryMs ? Timestamp.fromMillis(expiryMs) : null,
        ...extra,
      },
      { merge: true },
    );
}

function claimDocId(platform: "apple" | "google", claimKey: string): string {
  return crypto.createHash("sha256").update(`${platform}:${claimKey}`).digest("hex");
}

async function claimReceiptForUser(
  platform: "apple" | "google",
  claimKey: string,
  callerUid: string,
  productId: string,
): Promise<{ alreadyProcessed: boolean }> {
  const db = getFirestore();
  const id = claimDocId(platform, claimKey);
  const claimRef = db.collection("purchaseClaims").doc(id);
  const tokenUuid = uidToAppAccountToken(callerUid).toLowerCase();
  const tokenRef = db.collection("appAccountTokens").doc(tokenUuid);

  return db.runTransaction(async (t) => {
    const snap = await t.get(claimRef);
    if (snap.exists) {
      const owner = snap.data()?.uid;
      if (owner && owner !== callerUid) {
        throw new HttpsError("permission-denied", "Receipt already claimed by another account.");
      }
      return { alreadyProcessed: true };
    }
    t.set(claimRef, {
      uid: callerUid,
      platform,
      productId,
      updatedAt: FieldValue.serverTimestamp(),
    });
    t.set(tokenRef, { uid: callerUid, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    return { alreadyProcessed: false };
  });
}

async function resolveAccountUid(
  rawToken: string | undefined,
  platform: "apple" | "google",
  claimKey?: string,
): Promise<string | undefined> {
  const db = getFirestore();
  if (rawToken) {
    const tokenSnap = await db.collection("appAccountTokens").doc(rawToken.toLowerCase()).get();
    if (tokenSnap.exists && typeof tokenSnap.data()?.uid === "string") {
      return tokenSnap.data()!.uid as string;
    }
    // Fallback if rawToken is already a direct Firebase UID (e.g. Google obfuscatedExternalAccountId)
    const accSnap = await db.collection("accounts").doc(rawToken).get();
    if (accSnap.exists) return rawToken;
  }
  if (claimKey) {
    const claimSnap = await db.collection("purchaseClaims").doc(claimDocId(platform, claimKey)).get();
    if (claimSnap.exists && typeof claimSnap.data()?.uid === "string") {
      return claimSnap.data()!.uid as string;
    }
  }
  return rawToken;
}

// ---- Apple: signed JWT for the App Store Server API ----
function appleBearer(): string {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "ES256", kid: process.env.APPLE_KEY_ID, typ: "JWT" };
  const payload = {
    iss: process.env.APPLE_ISSUER_ID, iat: now, exp: now + 1800,
    aud: "appstoreconnect-v1", bid: process.env.APPLE_BUNDLE_ID,
  };
  const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const signingInput = `${enc(header)}.${enc(payload)}`;
  const sig = crypto.sign("sha256", Buffer.from(signingInput),
    { key: process.env.APPLE_PRIVATE_KEY as string, dsaEncoding: "ieee-p1363" });
  return `${signingInput}.${sig.toString("base64url")}`;
}

const APPLE_PROD_HOST = "https://api.storekit.itunes.apple.com";
const APPLE_SANDBOX_HOST = "https://api.storekit-sandbox.itunes.apple.com";

export async function verifyApple(
  transactionIdOrJws: string,
  expectedProductId?: string,
): Promise<VerifiedReceipt> {
  // StoreKit 2 on iOS returns a 3-part JWS (`verification.jwsRepresentation`) chained
  // to Apple Root CA G3; support both signed JWS payloads and numeric transaction IDs.
  if (transactionIdOrJws.split(".").length === 3) {
    const tx = decodeJWS(transactionIdOrJws);
    const { revoked } = validateAppleTransaction(tx, {
      requireBundleMatch: Boolean(process.env.APPLE_BUNDLE_ID),
    });
    const isConsumable = Boolean(CONSUMABLE_PRODUCTS[tx.productId]);
    const expiryMs = revoked
      ? 0
      : isConsumable
        ? Date.now() + 86400_000
        : Number(tx.expiresDate ?? 0);
    return {
      productId: tx.productId,
      expiryMs,
      uid: tx.appAccountToken,
      claimKey: String(tx.originalTransactionId ?? tx.transactionId ?? transactionIdOrJws),
      revoked,
      environment: tx.environment,
    };
  }

  const transactionId = transactionIdOrJws;
  const token = appleBearer();
  const encodedId = encodeURIComponent(transactionId);

  async function fetchAppleWithSandboxFallback(pathSuffix: string): Promise<Response> {
    const prod = `${APPLE_PROD_HOST}${pathSuffix}`;
    const sandbox = `${APPLE_SANDBOX_HOST}${pathSuffix}`;
    let r = await fetch(
      process.env.APPLE_USE_SANDBOX === "true" ? sandbox : prod,
      { headers: { Authorization: `Bearer ${token}` } },
    );
    // App Store Review tests production builds against the sandbox StoreKit
    // environment (Guideline 2.1). Fall back to sandbox when production returns
    // 404 / 400 (transaction not found in production).
    if (!r.ok && process.env.APPLE_USE_SANDBOX !== "true" && (r.status === 404 || r.status === 400)) {
      r = await fetch(sandbox, { headers: { Authorization: `Bearer ${token}` } });
    }
    return r;
  }

  // Consumable packs are single transactions rather than auto-renewable subscriptions.
  if (expectedProductId && CONSUMABLE_PRODUCTS[expectedProductId]) {
    const txRes = await fetchAppleWithSandboxFallback(`/inApps/v1/transactions/${encodedId}`);
    if (!txRes.ok) {
      throw new HttpsError("permission-denied", `Apple verification failed (${txRes.status}).`);
    }
    const txBody: any = await txRes.json();
    if (!txBody?.signedTransactionInfo) {
      throw new HttpsError("not-found", "No Apple transaction found.");
    }
    const tx = decodeJWS(txBody.signedTransactionInfo);
    const { revoked } = validateAppleTransaction(tx);
    return {
      productId: tx.productId,
      expiryMs: revoked ? 0 : Date.now() + 86400_000,
      uid: tx.appAccountToken,
      claimKey: String(tx.transactionId ?? tx.originalTransactionId ?? transactionId),
      revoked,
      environment: tx.environment,
    };
  }

  const res = await fetchAppleWithSandboxFallback(`/inApps/v1/subscriptions/${encodedId}`);
  if (!res.ok) throw new HttpsError("permission-denied", `Apple verification failed (${res.status}).`);
  const body: any = await res.json();
  const item = body.data?.[0]?.lastTransactions?.[0];
  if (!item) throw new HttpsError("not-found", "No Apple subscription found.");
  const tx = decodeJWS(item.signedTransactionInfo);
  const { revoked } = validateAppleTransaction(tx, {
    subscriptionStatus: typeof item.status === "number" ? item.status : undefined,
  });
  return {
    productId: tx.productId,
    expiryMs: revoked ? 0 : Number(tx.expiresDate ?? 0),
    uid: tx.appAccountToken,
    claimKey: String(tx.originalTransactionId ?? transactionId),
    revoked,
    environment: tx.environment,
  };
}

// ---- Google: Play Developer API subscriptionsv2 ----
async function googleAccessToken(): Promise<string> {
  const auth = new GoogleAuth({ scopes: ["https://www.googleapis.com/auth/androidpublisher"] });
  const client = await auth.getClient();
  const t = await client.getAccessToken();
  return t.token as string;
}

const INACTIVE_GOOGLE_STATES = new Set([
  "SUBSCRIPTION_STATE_REVOKED",
  "SUBSCRIPTION_STATE_EXPIRED",
  "SUBSCRIPTION_STATE_ON_HOLD",
  "SUBSCRIPTION_STATE_PAUSED",
]);

export async function verifyGoogle(
  purchaseToken: string,
  expectedProductId?: string,
  tokenProvider: () => Promise<string> = googleAccessToken,
): Promise<VerifiedReceipt> {
  const pkg = process.env.GOOGLE_PACKAGE_NAME;
  const accessToken = await tokenProvider();

  // One-time consumable Play Credit packs use Google Play's `purchases.products` API
  // rather than `purchases.subscriptionsv2`.
  if (expectedProductId && CONSUMABLE_PRODUCTS[expectedProductId]) {
    const prodRes = await fetch(
      `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${pkg}/purchases/products/${encodeURIComponent(expectedProductId)}/tokens/${encodeURIComponent(purchaseToken)}`,
      { headers: { Authorization: `Bearer ${accessToken}` } },
    );
    if (!prodRes.ok) {
      throw new HttpsError("permission-denied", `Google product verification failed (${prodRes.status}).`);
    }
    const prodBody: any = await prodRes.json();
    if (
      prodBody.purchaseType === 0 &&
      process.env.GOOGLE_ALLOW_TEST_PURCHASES !== "true" &&
      process.env.NODE_ENV === "production"
    ) {
      throw new HttpsError("permission-denied", "Google test purchase rejected in production.");
    }
    // purchaseState: 0 = Purchased, 1 = Canceled, 2 = Pending
    if (prodBody.purchaseState === 2) {
      throw new HttpsError("failed-precondition", "Google purchase is still pending.");
    }
    const revoked = prodBody.purchaseState === 1;
    if (!revoked && prodBody.acknowledgementState === 0 && prodBody.consumptionState === 0) {
      try {
        await fetch(
          `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${pkg}/purchases/products/${encodeURIComponent(expectedProductId)}/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({}),
          },
        );
      } catch (ackErr) {
        console.error("google product acknowledge warning", ackErr);
      }
    }
    return {
      productId: expectedProductId,
      expiryMs: revoked ? 0 : Date.now() + 86400_000,
      uid: prodBody.obfuscatedExternalAccountId,
      claimKey: String(prodBody.orderId || purchaseToken),
      revoked,
    };
  }

  const res = await fetch(
    `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${pkg}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`,
    { headers: { Authorization: `Bearer ${accessToken}` } },
  );
  if (!res.ok) throw new HttpsError("permission-denied", `Google verification failed (${res.status}).`);
  const body: any = await res.json();
  if (
    body.testPurchase != null &&
    process.env.GOOGLE_ALLOW_TEST_PURCHASES !== "true" &&
    process.env.NODE_ENV === "production"
  ) {
    throw new HttpsError("permission-denied", "Google test purchase rejected in production.");
  }
  const line = body.lineItems?.[0];
  if (!line) throw new HttpsError("not-found", "No Google subscription found.");
  const revoked =
    typeof body.subscriptionState === "string" && INACTIVE_GOOGLE_STATES.has(body.subscriptionState);

  // Google Play auto-refunds unacknowledged subscriptions after 3 days.
  if (!revoked && body.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING" && line.productId) {
    try {
      await fetch(
        `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${pkg}/purchases/subscriptions/${encodeURIComponent(line.productId)}/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({}),
        },
      );
    } catch (ackErr) {
      console.error("google acknowledge warning", ackErr);
    }
  }

  return {
    productId: line.productId,
    expiryMs: revoked ? 0 : new Date(line.expiryTime).getTime(),
    uid: body.externalAccountIdentifiers?.obfuscatedExternalAccountId,
    claimKey: purchaseToken,
    revoked,
  };
}

/**
 * Validate a decoded store verification result against the calling user and
 * requested product before granting entitlement.
 */
export function assertReceiptMatchesCaller(
  result: { productId: string; expiryMs: number; uid?: string },
  callerUid: string,
  expectedProductId?: string,
): void {
  if (!PRODUCTS[result.productId] && !CONSUMABLE_PRODUCTS[result.productId]) {
    throw new HttpsError("failed-precondition", "Unknown product.");
  }
  if (expectedProductId && expectedProductId !== result.productId) {
    throw new HttpsError("failed-precondition", "Product ID mismatch.");
  }
  if (result.uid) {
    const expectedUuid = uidToAppAccountToken(callerUid).toLowerCase();
    if (result.uid !== callerUid && result.uid.toLowerCase() !== expectedUuid) {
      throw new HttpsError("permission-denied", "Receipt belongs to a different account.");
    }
  }
}

/**
 * verifyPurchase — called by the client right after a store purchase.
 * data: { platform: "apple" | "google"; receipt: string; productId: string }
 *   receipt = Apple transactionId or Google purchaseToken.
 */
export const verifyPurchase = onCall({ maxInstances: 20 }, async (req) => {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in as the account holder.");
  const platformRaw = String(req.data?.platform ?? "");
  const normalizedPlatform: "apple" | "google" =
    platformRaw === "apple" || platformRaw === "ios"
      ? "apple"
      : platformRaw === "google" || platformRaw === "android"
        ? "google"
        : (() => {
            throw new HttpsError("invalid-argument", "Unknown platform.");
          })();
  const receipt = String(req.data?.receipt ?? "");
  const expectedProductId = req.data?.productId ? String(req.data.productId) : undefined;
  if (!receipt) throw new HttpsError("invalid-argument", "receipt is required.");

  const result =
    normalizedPlatform === "apple"
      ? await verifyApple(receipt, expectedProductId)
      : await verifyGoogle(receipt, expectedProductId);

  assertReceiptMatchesCaller(result, uid, expectedProductId);
  const consumable = CONSUMABLE_PRODUCTS[result.productId];
  if (consumable && result.revoked) {
    throw new HttpsError("permission-denied", "Consumable purchase was cancelled or refunded.");
  }

  const { alreadyProcessed } = await claimReceiptForUser(
    normalizedPlatform,
    result.claimKey || receipt,
    uid,
    result.productId,
  );

  if (consumable) {
    if (!alreadyProcessed) {
      await getFirestore()
        .collection("accounts")
        .doc(uid)
        .set({ playCredits: FieldValue.increment(consumable.credits) }, { merge: true });
    }
    return { ok: true, creditsGranted: alreadyProcessed ? 0 : consumable.credits };
  }

  const active = !result.revoked && result.expiryMs > Date.now();
  await setEntitlement(uid, active ? "premium" : "free", active ? result.expiryMs : null);
  return { ok: true, plan: active ? "premium" : "free", entitlementExpiry: result.expiryMs };
});

/** Apple App Store Server Notifications V2 → keep entitlement current. */
export const appleNotifications = onRequest({ maxInstances: 20 }, async (request, response) => {
  try {
    const payload = decodeJWS(request.body?.signedPayload);
    const tx = decodeJWS(payload.data?.signedTransactionInfo);
    if (!PRODUCTS[tx.productId]) {
      response.status(400).send("unknown product");
      return;
    }
    const { revoked } = validateAppleTransaction(tx, {
      dataBundleId: payload.data?.bundleId,
      dataEnvironment: payload.data?.environment,
      requireBundleMatch: Boolean(process.env.APPLE_BUNDLE_ID),
      rejectSandbox: process.env.APPLE_ALLOW_SANDBOX_WEBHOOKS !== "true",
    });

    const resolvedUid = await resolveAccountUid(
      tx.appAccountToken,
      "apple",
      tx.originalTransactionId ? String(tx.originalTransactionId) : undefined,
    );

    if (resolvedUid) {
      const db = getFirestore();
      const signedDate = Number(payload.signedDate ?? Date.now());
      const notificationUUID = payload.notificationUUID ? String(payload.notificationUUID) : undefined;
      const accRef = db.collection("accounts").doc(resolvedUid);
      const dedupRef = notificationUUID
        ? db.collection("webhookEvents").doc(`apple_${notificationUUID}`)
        : null;

      const outcome = await db.runTransaction(async (t) => {
        if (dedupRef) {
          const existing = await t.get(dedupRef);
          if (existing.exists) return "duplicate" as const;
        }
        const accSnap = await t.get(accRef);
        if (dedupRef) {
          t.set(dedupRef, {
            uid: resolvedUid,
            signedDate,
            receivedAt: FieldValue.serverTimestamp(),
          });
        }
        const lastSigned = Number(accSnap.data()?.lastAppleNotificationAt ?? 0);
        if (signedDate >= lastSigned) {
          const active =
            !revoked &&
            Number(tx.expiresDate) > Date.now() &&
            !["EXPIRED", "REFUND", "REVOKE"].includes(payload.notificationType);
          t.set(
            accRef,
            {
              plan: active ? "premium" : "free",
              entitlementExpiry: active ? Timestamp.fromMillis(Number(tx.expiresDate)) : null,
              lastAppleNotificationAt: signedDate,
            },
            { merge: true },
          );
        }
        return "ok" as const;
      });

      if (outcome === "duplicate") {
        response.status(200).send("duplicate");
        return;
      }
    }
    response.status(200).send("ok");
  } catch (e) {
    console.error("apple notification error", e);
    response.status(400).send("bad notification");
  }
});

const pubsubOAuthClient = new OAuth2Client();

export async function verifyGooglePubSubJwt(authHeader: string | undefined): Promise<void> {
  const audience = process.env.GOOGLE_PUBSUB_AUDIENCE;
  const requireOidc =
    Boolean(audience) ||
    process.env.GOOGLE_REQUIRE_PUBSUB_OIDC === "true" ||
    (process.env.NODE_ENV === "production" && process.env.GOOGLE_REQUIRE_PUBSUB_OIDC !== "false");
  if (!requireOidc) return;
  if (!authHeader?.startsWith("Bearer ")) {
    throw new Error("Missing Pub/Sub OIDC Bearer token");
  }
  const idToken = authHeader.slice("Bearer ".length).trim();
  await pubsubOAuthClient.verifyIdToken({
    idToken,
    audience: audience || undefined,
  });
}

/** Google Real-time Developer Notifications (Pub/Sub push) → keep entitlement current. */
export const googleNotifications = onRequest({ maxInstances: 20 }, async (request, response) => {
  try {
    await verifyGooglePubSubJwt(request.headers.authorization);
    const pubsubMessage = request.body?.message;
    const msg = b64urlJson(pubsubMessage.data);
    if (
      process.env.GOOGLE_PACKAGE_NAME &&
      msg?.packageName &&
      msg.packageName !== process.env.GOOGLE_PACKAGE_NAME
    ) {
      response.status(400).send("package mismatch");
      return;
    }
    const messageId = pubsubMessage?.messageId ? String(pubsubMessage.messageId) : undefined;
    const token = msg.subscriptionNotification?.purchaseToken;
    if (token) {
      const v = await verifyGoogle(token);
      if (!PRODUCTS[v.productId]) {
        response.status(400).send("unknown product");
        return;
      }
      const resolvedUid = await resolveAccountUid(v.uid, "google", token);
      if (resolvedUid) {
        const db = getFirestore();
        const accRef = db.collection("accounts").doc(resolvedUid);
        const dedupRef = messageId
          ? db.collection("webhookEvents").doc(`google_${messageId}`)
          : null;
        const active = !v.revoked && v.expiryMs > Date.now();
        const duplicate = await db.runTransaction(async (t) => {
          if (dedupRef) {
            const seen = await t.get(dedupRef);
            if (seen.exists) return true;
            t.set(dedupRef, {
              uid: resolvedUid,
              receivedAt: FieldValue.serverTimestamp(),
            });
          }
          t.set(
            accRef,
            {
              plan: active ? "premium" : "free",
              entitlementExpiry: active ? Timestamp.fromMillis(v.expiryMs) : null,
            },
            { merge: true },
          );
          return false;
        });
        if (duplicate) {
          response.status(200).send("duplicate");
          return;
        }
      }
    }
    response.status(200).send("ok");
  } catch (e) {
    console.error("google notification error", e);
    response.status(400).send("bad notification");
  }
});

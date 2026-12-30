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
 *   GOOGLE_PUBSUB_SERVICE_ACCOUNT_EMAIL (Dedicated GCP service account pushing RTDN messages)
 */
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import { getFirestore, FieldValue, Timestamp } from "firebase-admin/firestore";
import * as crypto from "node:crypto";
import { GoogleAuth, OAuth2Client } from "google-auth-library";

// Mirrors backend/products.json — keep in sync.
export const PRODUCTS: Readonly<Record<string, { tier: string; periodDays: number }>> =
  Object.freeze({
    "watoto.premium.monthly": { tier: "premium", periodDays: 30 },
    "watoto.premium.annual": { tier: "premium", periodDays: 365 },
  });

export const CONSUMABLE_PRODUCTS: Readonly<Record<string, { credits: number }>> =
  Object.freeze({
    "watoto.credits.10": { credits: 10 },
    "watoto.credits.30": { credits: 30 },
    "watoto.credits.100": { credits: 100 },
  });

export function isSubscriptionSku(id: unknown): id is string {
  return typeof id === "string" && Object.prototype.hasOwnProperty.call(PRODUCTS, id);
}

export function isConsumableSku(id: unknown): id is string {
  return typeof id === "string" && Object.prototype.hasOwnProperty.call(CONSUMABLE_PRODUCTS, id);
}

/** Strict Firestore single-segment document ID guard (blocks `/` path traversal and `.` / `..`). */
export const SAFE_DOC_ID_RE = /^(?!\.\.?$)[A-Za-z0-9._-]{1,128}$/;

export function isSafeDocId(value: unknown, maxLen = 128): value is string {
  return (
    typeof value === "string" &&
    value.length >= 1 &&
    value.length <= maxLen &&
    SAFE_DOC_ID_RE.test(value)
  );
}

/** True when running on deployed Cloud Run / Cloud Functions Gen 2 (not local emulator). */
export function isDeployedCloudRun(): boolean {
  return Boolean(process.env.K_SERVICE) && process.env.FUNCTIONS_EMULATOR !== "true";
}

/** True when deployed on Cloud Run or explicitly running with NODE_ENV=production. */
export function isProductionRuntime(): boolean {
  return isDeployedCloudRun() || process.env.NODE_ENV === "production";
}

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
  if (typeof segment !== "string" || segment.length === 0 || segment.length > 131_072) {
    throw new Error("Invalid base64url segment");
  }
  return JSON.parse(Buffer.from(segment, "base64url").toString("utf8"));
}

/**
 * SHA-256 fingerprint of Apple Root CA - G3, the anchor for every App Store
 * signed payload (https://www.apple.com/certificateauthority/). Overridable via
 * APPLE_ROOT_CA_SHA256 in non-Cloud-Run test environments.
 */
export const APPLE_ROOT_CA_G3_SHA256 =
  "63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:A8:C4:88:C3:65:3E:91:79";

// DER-encoded ASN.1 OBJECT IDENTIFIERs distinguishing Apple App Store JWS signing
// certificates from general $99 Apple Developer leaf/WWDR certificates under Root CA G3:
// - Leaf OID 1.2.840.113635.100.6.11.1  -> 06 0a 2a 86 48 86 f7 63 64 06 0b 01
// - Intermediate OID 1.2.840.113635.100.6.2.1 -> 06 0a 2a 86 48 86 f7 63 64 06 02 01
const APPLE_APP_STORE_LEAF_OID_DER = Buffer.from("060a2a864886f76364060b01", "hex");
const APPLE_APP_STORE_INTERMEDIATE_OID_DER = Buffer.from("060a2a864886f76364060201", "hex");

/**
 * Walk an x5c chain leaf → intermediate → root:
 * - leaf must NOT be a CA (`!certs[0].ca`), all issuers must be CA (`certs[i].ca === true`),
 * - each certificate must be issued and signed by the next and inside its validity window,
 * - the last must match the pinned Apple root, and
 * - when anchored to production Apple Root CA - G3, the 3-cert chain must carry Apple's
 *   App Store JWS OIDs so general Apple Developer / PassKit / APNs certs cannot forge JWS.
 */
export function verifyX5cChain(x5c: string[], now: Date = new Date()): crypto.X509Certificate {
  if (!Array.isArray(x5c) || x5c.length < 2 || x5c.length > 5) {
    throw new Error("JWS x5c chain too short");
  }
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
  if (certs[0].ca) {
    throw new Error("JWS leaf certificate must not be a CA");
  }
  for (let i = 1; i < certs.length; i++) {
    if (!certs[i].ca) {
      throw new Error("JWS issuer certificate missing basicConstraints CA:TRUE");
    }
  }
  const root = certs[certs.length - 1];
  const allowCustomRoot = !isDeployedCloudRun() && Boolean(process.env.APPLE_ROOT_CA_SHA256);
  const pinned = (
    allowCustomRoot ? process.env.APPLE_ROOT_CA_SHA256! : APPLE_ROOT_CA_G3_SHA256
  ).toUpperCase();
  if (root.fingerprint256.toUpperCase() !== pinned) {
    throw new Error("JWS chain does not end at the Apple root CA");
  }

  // Enforce Apple App Store JWS OIDs whenever anchored to the real Apple Root CA G3
  // (preventing cross-purpose forgery with general Apple Developer certificates).
  if (
    pinned === APPLE_ROOT_CA_G3_SHA256.toUpperCase() &&
    process.env.APPLE_SKIP_OID_CHECK !== "true"
  ) {
    if (
      certs.length !== 3 ||
      !certs[0].raw.includes(APPLE_APP_STORE_LEAF_OID_DER) ||
      !certs[1].raw.includes(APPLE_APP_STORE_INTERMEDIATE_OID_DER)
    ) {
      throw new Error("JWS certificate chain missing Apple App Store signing OIDs");
    }
  }
  return certs[0];
}

/**
 * Decode + verify an Apple JWS (x5c chain).
 *
 * Verification is ON by default and cannot be disabled via environment variables
 * on deployed Cloud Run instances.
 */
export function decodeJWS(jws: string, opts?: { requireVerify?: boolean }): any {
  if (typeof jws !== "string" || jws.length > 262_144) {
    throw new Error("Invalid JWS compact serialization");
  }
  const parts = jws.split(".");
  if (parts.length !== 3) throw new Error("Invalid JWS compact serialization");
  const [headerB64, payloadB64, sigB64] = parts;
  const header = b64urlJson(headerB64);
  const envAllowsSkip = !isDeployedCloudRun() && process.env.APPLE_JWS_REQUIRE_VERIFY === "false";
  const requireVerify = opts?.requireVerify ?? !envAllowsSkip;

  if (requireVerify) {
    const x5c: string[] | undefined = header.x5c;
    if (!Array.isArray(x5c) || !x5c.length) {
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
  if (opts?.requireBundleMatch && !expectedBundle) {
    throw new HttpsError("failed-precondition", "APPLE_BUNDLE_ID is not configured.");
  }
  if (expectedBundle && (actualBundle || opts?.requireBundleMatch)) {
    if (actualBundle !== expectedBundle) {
      throw new HttpsError("permission-denied", "Apple bundleId mismatch.");
    }
  }
  const env = tx?.environment ?? opts?.dataEnvironment;
  if (opts?.rejectSandbox && (env === "Sandbox" || env === "Xcode")) {
    throw new HttpsError("permission-denied", "Sandbox transaction rejected on production endpoint.");
  }
  const statusRevoked = opts?.subscriptionStatus === 5 || opts?.subscriptionStatus === 2;
  const revoked = Boolean(tx?.revocationDate) || statusRevoked;
  return { revoked };
}

/**
 * Safely update entitlement inside a Firestore transaction without clobbering an
 * active subscription belonging to a different `subscriptionKey` (e.g. restoring an
 * older expired monthly receipt while an annual subscription is currently active).
 */
async function setEntitlement(
  uid: string,
  plan: "premium" | "free",
  expiryMs: number | null,
  subscriptionKey?: string,
  extra?: Record<string, unknown>,
) {
  if (!isSafeDocId(uid)) {
    throw new HttpsError("invalid-argument", "Invalid account identifier.");
  }
  const db = getFirestore();
  const accRef = db.collection("accounts").doc(uid);
  await db.runTransaction(async (t) => {
    const snap = await t.get(accRef);
    const data = snap.data() ?? {};
    const currentExpiryMs =
      data.entitlementExpiry instanceof Timestamp ? data.entitlementExpiry.toMillis() : 0;
    const currentSubKey =
      typeof data.activeSubscriptionKey === "string" ? data.activeSubscriptionKey : undefined;
    const nowMs = Date.now();

    if (
      plan === "free" &&
      data.plan === "premium" &&
      currentExpiryMs > nowMs &&
      currentSubKey &&
      subscriptionKey &&
      currentSubKey !== subscriptionKey
    ) {
      // Another active subscription still grants premium; do not downgrade it.
      if (extra && Object.keys(extra).length > 0) {
        t.set(accRef, { ...extra }, { merge: true });
      }
      return;
    }

    const effectiveExpiryMs =
      plan === "premium" && expiryMs != null
        ? Math.max(expiryMs, currentSubKey === subscriptionKey ? 0 : currentExpiryMs)
        : null;

    t.set(
      accRef,
      {
        plan,
        entitlementExpiry: effectiveExpiryMs ? Timestamp.fromMillis(effectiveExpiryMs) : null,
        ...(plan === "premium" && subscriptionKey
          ? { activeSubscriptionKey: subscriptionKey }
          : {}),
        ...extra,
      },
      { merge: true },
    );
  });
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

export async function resolveAccountUid(
  rawToken: string | undefined,
  platform: "apple" | "google",
  claimKey?: string,
): Promise<string | undefined> {
  const db = getFirestore();
  if (rawToken && isSafeDocId(rawToken)) {
    const normalizedToken = rawToken.toLowerCase();
    const tokenSnap = await db.collection("appAccountTokens").doc(normalizedToken).get();
    const mappedUid = tokenSnap.data()?.uid;
    if (tokenSnap.exists && isSafeDocId(mappedUid)) {
      return mappedUid;
    }
    // Fallback only if rawToken matches an already-existing top-level accounts/{uid} doc.
    const accSnap = await db.collection("accounts").doc(rawToken).get();
    if (accSnap.exists) return rawToken;
  }
  if (claimKey) {
    const claimSnap = await db.collection("purchaseClaims").doc(claimDocId(platform, claimKey)).get();
    const claimedUid = claimSnap.data()?.uid;
    if (claimSnap.exists && isSafeDocId(claimedUid)) {
      return claimedUid;
    }
  }
  // Never return an unverified or slash-containing rawToken (prevents path traversal
  // and phantom accounts/{uuid} creation).
  return undefined;
}

// ---- Apple: signed JWT for the App Store Server API ----
function hasAppleServerApiCreds(): boolean {
  return Boolean(
    process.env.APPLE_KEY_ID &&
      process.env.APPLE_ISSUER_ID &&
      process.env.APPLE_PRIVATE_KEY &&
      process.env.APPLE_BUNDLE_ID,
  );
}

function appleBearer(): string {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "ES256", kid: process.env.APPLE_KEY_ID, typ: "JWT" };
  const payload = {
    iss: process.env.APPLE_ISSUER_ID,
    iat: now,
    exp: now + 1800,
    aud: "appstoreconnect-v1",
    bid: process.env.APPLE_BUNDLE_ID,
  };
  const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const signingInput = `${enc(header)}.${enc(payload)}`;
  const sig = crypto.sign("sha256", Buffer.from(signingInput), {
    key: process.env.APPLE_PRIVATE_KEY as string,
    dsaEncoding: "ieee-p1363",
  });
  return `${signingInput}.${sig.toString("base64url")}`;
}

const APPLE_PROD_HOST = "https://api.storekit.itunes.apple.com";
const APPLE_SANDBOX_HOST = "https://api.storekit-sandbox.itunes.apple.com";
const STORE_HTTP_TIMEOUT_MS = 10_000;

export async function verifyApple(
  transactionIdOrJws: string,
  expectedProductId?: string,
): Promise<VerifiedReceipt> {
  const requireBundle = isDeployedCloudRun() || Boolean(process.env.APPLE_BUNDLE_ID);
  const rejectSandbox =
    isProductionRuntime() &&
    process.env.APPLE_USE_SANDBOX !== "true" &&
    process.env.APPLE_ALLOW_SANDBOX_PURCHASES !== "true";

  // StoreKit 2 on iOS returns a 3-part JWS (`verification.jwsRepresentation`) chained
  // to Apple Root CA G3; support both signed JWS payloads and numeric transaction IDs.
  if (transactionIdOrJws.split(".").length === 3) {
    const tx = decodeJWS(transactionIdOrJws);
    const { revoked } = validateAppleTransaction(tx, {
      requireBundleMatch: requireBundle,
      rejectSandbox,
    });
    const isConsumable = isConsumableSku(tx.productId);
    // When App Store Server API credentials are configured, re-verify live transaction
    // state against Apple so refunded/revoked cached JWS blobs cannot be replayed.
    const lookupTxId = isConsumable
      ? tx.transactionId
      : (tx.originalTransactionId ?? tx.transactionId);
    if (!revoked && hasAppleServerApiCreds() && lookupTxId) {
      return verifyApple(String(lookupTxId), tx.productId);
    }
    const expiryMs = revoked
      ? 0
      : isConsumable
        ? Date.now() + 86400_000
        : Number(tx.expiresDate ?? 0);
    return {
      productId: String(tx.productId ?? ""),
      expiryMs,
      uid: typeof tx.appAccountToken === "string" ? tx.appAccountToken : undefined,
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
      {
        headers: { Authorization: `Bearer ${token}` },
        signal: AbortSignal.timeout(STORE_HTTP_TIMEOUT_MS),
      },
    );
    // App Store Review tests production builds against the sandbox StoreKit
    // environment (Guideline 2.1). Fall back to sandbox when production returns
    // 404 / 400 (transaction not found in production), unless explicitly disabled.
    if (
      !r.ok &&
      process.env.APPLE_USE_SANDBOX !== "true" &&
      process.env.APPLE_DISABLE_SANDBOX_FALLBACK !== "true" &&
      (r.status === 404 || r.status === 400)
    ) {
      r = await fetch(sandbox, {
        headers: { Authorization: `Bearer ${token}` },
        signal: AbortSignal.timeout(STORE_HTTP_TIMEOUT_MS),
      });
    }
    return r;
  }

  // Consumable packs are single transactions rather than auto-renewable subscriptions.
  if (isConsumableSku(expectedProductId)) {
    const txRes = await fetchAppleWithSandboxFallback(`/inApps/v1/transactions/${encodedId}`);
    if (!txRes.ok) {
      throw new HttpsError("permission-denied", `Apple verification failed (${txRes.status}).`);
    }
    const txBody: any = await txRes.json();
    if (!txBody?.signedTransactionInfo) {
      throw new HttpsError("not-found", "No Apple transaction found.");
    }
    const tx = decodeJWS(txBody.signedTransactionInfo);
    const { revoked } = validateAppleTransaction(tx, {
      requireBundleMatch: requireBundle,
      rejectSandbox,
    });
    return {
      productId: String(tx.productId ?? ""),
      expiryMs: revoked ? 0 : Date.now() + 86400_000,
      uid: typeof tx.appAccountToken === "string" ? tx.appAccountToken : undefined,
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
    requireBundleMatch: requireBundle,
    subscriptionStatus: typeof item.status === "number" ? item.status : undefined,
  });
  return {
    productId: String(tx.productId ?? ""),
    expiryMs: revoked ? 0 : Number(tx.expiresDate ?? 0),
    uid: typeof tx.appAccountToken === "string" ? tx.appAccountToken : undefined,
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
  const pkg = process.env.GOOGLE_PACKAGE_NAME?.trim();
  if (!pkg) {
    throw new HttpsError("failed-precondition", "GOOGLE_PACKAGE_NAME is not configured.");
  }
  const encodedPkg = encodeURIComponent(pkg);
  const accessToken = await tokenProvider();
  const rejectTestPurchases =
    isProductionRuntime() && process.env.GOOGLE_ALLOW_TEST_PURCHASES !== "true";

  // One-time consumable Play Credit packs use Google Play's `purchases.products` API
  // rather than `purchases.subscriptionsv2`.
  if (isConsumableSku(expectedProductId)) {
    const prodRes = await fetch(
      `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodedPkg}/purchases/products/${encodeURIComponent(expectedProductId)}/tokens/${encodeURIComponent(purchaseToken)}`,
      {
        headers: { Authorization: `Bearer ${accessToken}` },
        signal: AbortSignal.timeout(STORE_HTTP_TIMEOUT_MS),
      },
    );
    if (!prodRes.ok) {
      throw new HttpsError("permission-denied", `Google product verification failed (${prodRes.status}).`);
    }
    const prodBody: any = await prodRes.json();
    if (prodBody.purchaseType === 0 && rejectTestPurchases) {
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
          `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodedPkg}/purchases/products/${encodeURIComponent(expectedProductId)}/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({}),
            signal: AbortSignal.timeout(STORE_HTTP_TIMEOUT_MS),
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
    `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodedPkg}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`,
    {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(STORE_HTTP_TIMEOUT_MS),
    },
  );
  if (!res.ok) throw new HttpsError("permission-denied", `Google verification failed (${res.status}).`);
  const body: any = await res.json();
  if (body.testPurchase != null && rejectTestPurchases) {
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
        `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${encodedPkg}/purchases/subscriptions/${encodeURIComponent(line.productId)}/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({}),
          signal: AbortSignal.timeout(STORE_HTTP_TIMEOUT_MS),
        },
      );
    } catch (ackErr) {
      console.error("google acknowledge warning", ackErr);
    }
  }

  return {
    productId: String(line.productId ?? ""),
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
  if (!isSubscriptionSku(result.productId) && !isConsumableSku(result.productId)) {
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

const CALL_OPTS = {
  maxInstances: 20,
  enforceAppCheck: process.env.ENFORCE_APP_CHECK === "true",
};

/**
 * verifyPurchase — called by the client right after a store purchase.
 * data: { platform: "apple" | "google"; receipt: string; productId: string }
 *   receipt = Apple transactionId / StoreKit2 JWS or Google purchaseToken.
 */
export const verifyPurchase = onCall(CALL_OPTS, async (req) => {
  const uid = req.auth?.uid;
  if (!uid || !isSafeDocId(uid)) {
    throw new HttpsError("unauthenticated", "Sign in as the account holder.");
  }
  const platformRaw = String(req.data?.platform ?? "");
  const normalizedPlatform: "apple" | "google" =
    platformRaw === "apple" || platformRaw === "ios"
      ? "apple"
      : platformRaw === "google" || platformRaw === "android"
        ? "google"
        : (() => {
            throw new HttpsError("invalid-argument", "Unknown platform.");
          })();
  const receipt = String(req.data?.receipt ?? "").trim();
  const expectedProductId = req.data?.productId ? String(req.data.productId).trim() : undefined;
  if (!receipt || receipt.length > 65_536) {
    throw new HttpsError("invalid-argument", "Valid receipt is required.");
  }
  if (
    expectedProductId &&
    !isSubscriptionSku(expectedProductId) &&
    !isConsumableSku(expectedProductId)
  ) {
    throw new HttpsError("invalid-argument", "Unknown productId.");
  }

  const result =
    normalizedPlatform === "apple"
      ? await verifyApple(receipt, expectedProductId)
      : await verifyGoogle(receipt, expectedProductId);

  assertReceiptMatchesCaller(result, uid, expectedProductId);
  const consumable = isConsumableSku(result.productId)
    ? CONSUMABLE_PRODUCTS[result.productId]
    : undefined;
  if (consumable && result.revoked) {
    throw new HttpsError("permission-denied", "Consumable purchase was cancelled or refunded.");
  }

  const claimKey = result.claimKey || receipt;
  const { alreadyProcessed } = await claimReceiptForUser(
    normalizedPlatform,
    claimKey,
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
  await setEntitlement(
    uid,
    active ? "premium" : "free",
    active ? result.expiryMs : null,
    `${normalizedPlatform}:${claimKey}`,
  );
  return { ok: true, plan: active ? "premium" : "free", entitlementExpiry: result.expiryMs };
});

const WEBHOOK_TTL_MS = 180 * 86400_000;

/** Apple App Store Server Notifications V2 → keep entitlement current. */
export const appleNotifications = onRequest({ maxInstances: 20 }, async (request, response) => {
  if (request.method !== "POST") {
    response.status(405).send("method not allowed");
    return;
  }
  try {
    const payload = decodeJWS(request.body?.signedPayload);
    const tx = decodeJWS(payload.data?.signedTransactionInfo);
    if (!isSubscriptionSku(tx.productId)) {
      response.status(400).send("unknown product");
      return;
    }
    const { revoked } = validateAppleTransaction(tx, {
      dataBundleId: payload.data?.bundleId,
      dataEnvironment: payload.data?.environment,
      requireBundleMatch: isDeployedCloudRun() || Boolean(process.env.APPLE_BUNDLE_ID),
      rejectSandbox: process.env.APPLE_ALLOW_SANDBOX_WEBHOOKS !== "true",
    });

    const origTxId = tx.originalTransactionId ? String(tx.originalTransactionId) : undefined;
    const resolvedUid = await resolveAccountUid(tx.appAccountToken, "apple", origTxId);

    if (resolvedUid && isSafeDocId(resolvedUid)) {
      const db = getFirestore();
      const signedDate = Number(payload.signedDate ?? Date.now());
      const notificationUUID = payload.notificationUUID ? String(payload.notificationUUID) : undefined;
      if (notificationUUID && !isSafeDocId(`apple_${notificationUUID}`)) {
        response.status(400).send("invalid notification uuid");
        return;
      }
      const accRef = db.collection("accounts").doc(resolvedUid);
      const dedupRef = notificationUUID
        ? db.collection("webhookEvents").doc(`apple_${notificationUUID}`)
        : null;
      const subKey = origTxId ? `apple:${origTxId}` : undefined;

      const outcome = await db.runTransaction(async (t) => {
        if (dedupRef) {
          const existing = await t.get(dedupRef);
          if (existing.exists) return "duplicate" as const;
        }
        const accSnap = await t.get(accRef);
        const accData = accSnap.data() ?? {};
        if (dedupRef) {
          t.set(dedupRef, {
            uid: resolvedUid,
            signedDate,
            receivedAt: FieldValue.serverTimestamp(),
            expireAt: Timestamp.fromMillis(Date.now() + WEBHOOK_TTL_MS),
          });
        }
        const lastSigned = Number(accData.lastAppleNotificationAt ?? 0);
        if (signedDate >= lastSigned) {
          const active =
            !revoked &&
            Number(tx.expiresDate) > Date.now() &&
            !["EXPIRED", "REFUND", "REVOKE"].includes(payload.notificationType);
          const currentExpiryMs =
            accData.entitlementExpiry instanceof Timestamp ? accData.entitlementExpiry.toMillis() : 0;
          const currentSubKey =
            typeof accData.activeSubscriptionKey === "string"
              ? accData.activeSubscriptionKey
              : undefined;
          const preserveOtherActiveSub =
            !active &&
            accData.plan === "premium" &&
            currentExpiryMs > Date.now() &&
            Boolean(currentSubKey && subKey && currentSubKey !== subKey);

          if (preserveOtherActiveSub) {
            t.set(accRef, { lastAppleNotificationAt: signedDate }, { merge: true });
          } else {
            t.set(
              accRef,
              {
                plan: active ? "premium" : "free",
                entitlementExpiry: active ? Timestamp.fromMillis(Number(tx.expiresDate)) : null,
                ...(active && subKey ? { activeSubscriptionKey: subKey } : {}),
                lastAppleNotificationAt: signedDate,
              },
              { merge: true },
            );
          }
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
  const audience = process.env.GOOGLE_PUBSUB_AUDIENCE?.trim();
  const expectedSaEmail = process.env.GOOGLE_PUBSUB_SERVICE_ACCOUNT_EMAIL?.trim();
  const requireOidc =
    Boolean(audience) ||
    Boolean(expectedSaEmail) ||
    process.env.GOOGLE_REQUIRE_PUBSUB_OIDC === "true" ||
    (isProductionRuntime() && process.env.GOOGLE_REQUIRE_PUBSUB_OIDC !== "false");
  if (!requireOidc) return;
  if (!authHeader?.startsWith("Bearer ")) {
    throw new Error("Missing Pub/Sub OIDC Bearer token");
  }
  if (!audience) {
    throw new Error("GOOGLE_PUBSUB_AUDIENCE must be configured when Pub/Sub OIDC verification is enabled");
  }
  if (isDeployedCloudRun() && !expectedSaEmail) {
    throw new Error("GOOGLE_PUBSUB_SERVICE_ACCOUNT_EMAIL must be configured in production");
  }
  const idToken = authHeader.slice("Bearer ".length).trim();
  const ticket = await pubsubOAuthClient.verifyIdToken({
    idToken,
    audience,
  });
  const payload = ticket.getPayload();
  if (
    !payload ||
    (payload.iss !== "accounts.google.com" && payload.iss !== "https://accounts.google.com") ||
    payload.email_verified !== true
  ) {
    throw new Error("Invalid Pub/Sub OIDC token claims");
  }
  if (expectedSaEmail && payload.email !== expectedSaEmail) {
    throw new Error("Untrusted Pub/Sub OIDC service account");
  }
}

/** Google Real-time Developer Notifications (Pub/Sub push) → keep entitlement current. */
export const googleNotifications = onRequest({ maxInstances: 20 }, async (request, response) => {
  if (request.method !== "POST") {
    response.status(405).send("method not allowed");
    return;
  }
  try {
    await verifyGooglePubSubJwt(request.headers.authorization);
    const pubsubMessage = request.body?.message;
    const msg = b64urlJson(pubsubMessage?.data);
    const expectedPkg = process.env.GOOGLE_PACKAGE_NAME?.trim();
    if (isDeployedCloudRun() && !expectedPkg) {
      response.status(500).send("server misconfigured");
      return;
    }
    if (expectedPkg && msg?.packageName !== expectedPkg) {
      response.status(400).send("package mismatch");
      return;
    }
    const messageId = pubsubMessage?.messageId ? String(pubsubMessage.messageId) : undefined;
    if (messageId && !isSafeDocId(`google_${messageId}`)) {
      response.status(400).send("invalid message id");
      return;
    }
    const token = msg?.subscriptionNotification?.purchaseToken;
    if (typeof token === "string" && token.length > 0 && token.length <= 4096) {
      const v = await verifyGoogle(token);
      if (!isSubscriptionSku(v.productId)) {
        response.status(400).send("unknown product");
        return;
      }
      const resolvedUid = await resolveAccountUid(v.uid, "google", token);
      if (resolvedUid && isSafeDocId(resolvedUid)) {
        const db = getFirestore();
        const accRef = db.collection("accounts").doc(resolvedUid);
        const dedupRef = messageId
          ? db.collection("webhookEvents").doc(`google_${messageId}`)
          : null;
        const subKey = `google:${token}`;
        const active = !v.revoked && v.expiryMs > Date.now();
        const duplicate = await db.runTransaction(async (t) => {
          if (dedupRef) {
            const seen = await t.get(dedupRef);
            if (seen.exists) return true;
          }
          const accSnap = await t.get(accRef);
          const accData = accSnap.data() ?? {};
          if (dedupRef) {
            t.set(dedupRef, {
              uid: resolvedUid,
              receivedAt: FieldValue.serverTimestamp(),
              expireAt: Timestamp.fromMillis(Date.now() + WEBHOOK_TTL_MS),
            });
          }
          const currentExpiryMs =
            accData.entitlementExpiry instanceof Timestamp ? accData.entitlementExpiry.toMillis() : 0;
          const currentSubKey =
            typeof accData.activeSubscriptionKey === "string"
              ? accData.activeSubscriptionKey
              : undefined;
          const preserveOtherActiveSub =
            !active &&
            accData.plan === "premium" &&
            currentExpiryMs > Date.now() &&
            Boolean(currentSubKey && currentSubKey !== subKey);

          if (!preserveOtherActiveSub) {
            t.set(
              accRef,
              {
                plan: active ? "premium" : "free",
                entitlementExpiry: active ? Timestamp.fromMillis(v.expiryMs) : null,
                ...(active ? { activeSubscriptionKey: subKey } : {}),
              },
              { merge: true },
            );
          }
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

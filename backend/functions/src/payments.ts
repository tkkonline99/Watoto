/**
 * Watoto backend — Payments (Gate 7). Completes the verifyPurchase hook and keeps
 * entitlement in sync with the stores. See PAYMENTS_README.md.
 *
 * Identity link: the client sets the store's account token to the Firebase uid at
 * purchase time — Apple `appAccountToken`, Google `obfuscatedExternalAccountId` — so
 * store notifications can be mapped back to the right account.
 *
 * Secrets (set via `firebase functions:secrets` / config, never in code):
 *   APPLE_ISSUER_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY (.p8 contents), APPLE_BUNDLE_ID
 *   GOOGLE_PACKAGE_NAME  (+ a service account with Play access via GOOGLE_APPLICATION_CREDENTIALS)
 */
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import * as crypto from "node:crypto";
import { GoogleAuth } from "google-auth-library";

// Mirrors backend/products.json — keep in sync.
const PRODUCTS: Record<string, { tier: string; periodDays: number }> = {
  "watoto.premium.monthly": { tier: "premium", periodDays: 30 },
  "watoto.premium.annual": { tier: "premium", periodDays: 365 },
};

const CREDIT_PACKS: Record<string, { credits: number; amountCents: number; name: string }> = {
  "watoto.credits.10": { credits: 10, amountCents: 199, name: "Watoto 10 Play Credits" },
  "watoto.credits.30": { credits: 30, amountCents: 499, name: "Watoto 30 Play Credits" },
  "watoto.credits.100": { credits: 100, amountCents: 1299, name: "Watoto 100 Play Credits" },
};

function b64urlJson(segment: string): any {
  return JSON.parse(Buffer.from(segment, "base64url").toString("utf8"));
}

function derB64ToPem(derB64: string): string {
  const lines = derB64.replace(/\s+/g, "").match(/.{1,64}/g) ?? [];
  return `-----BEGIN CERTIFICATE-----\n${lines.join("\n")}\n-----END CERTIFICATE-----`;
}

/**
 * Decode + optionally verify an Apple JWS (`x5c` chain + optional Root CA G3 pinning).
 *
 * When `APPLE_JWS_REQUIRE_VERIFY=true` (recommended in production):
 *  1. Validates `x5c` certificate validity windows and signatures (`leaf -> ... -> root`).
 *  2. If `APPLE_ROOT_CA_G3_PEM` (or `opts.rootCaPem`) is provided, pins the chain
 *     to that trusted root certificate.
 *  3. Verifies the ES256 JWS signature against the leaf certificate public key.
 */
export function decodeJWS(
  jws: string,
  opts?: { requireVerify?: boolean; rootCaPem?: string }
): any {
  const parts = jws.split(".");
  if (parts.length !== 3) throw new Error("Invalid JWS compact serialization");
  const [headerB64, payloadB64, sigB64] = parts;
  const header = b64urlJson(headerB64);
  const requireVerify =
    opts?.requireVerify ?? process.env.APPLE_JWS_REQUIRE_VERIFY === "true";

  if (requireVerify) {
    const x5c: string[] | undefined = header.x5c;
    if (!x5c?.length) {
      throw new Error("JWS missing x5c certificate chain");
    }
    if (header.alg !== "ES256") {
      throw new Error(`Unsupported JWS alg: ${header.alg}`);
    }

    const certs = x5c.map((der) => new crypto.X509Certificate(derB64ToPem(der)));
    const now = Date.now();
    for (const cert of certs) {
      const from = Date.parse(cert.validFrom);
      const to = Date.parse(cert.validTo);
      if (Number.isFinite(from) && now < from) {
        throw new Error("JWS certificate is not yet valid");
      }
      if (Number.isFinite(to) && now > to) {
        throw new Error("JWS certificate has expired");
      }
    }

    // Walk x5c chain: each certificate must be issued & signed by the next.
    for (let i = 0; i < certs.length - 1; i++) {
      const child = certs[i];
      const issuer = certs[i + 1];
      if (!child.checkIssued(issuer) || !child.verify(issuer.publicKey)) {
        throw new Error("JWS x5c certificate chain verification failed");
      }
    }

    // Pin to Apple Root CA G3 when configured.
    const rootPem = (opts?.rootCaPem ?? process.env.APPLE_ROOT_CA_G3_PEM)?.trim();
    if (rootPem) {
      const rootCert = new crypto.X509Certificate(rootPem);
      const top = certs[certs.length - 1];
      const isSameRoot = top.fingerprint256 === rootCert.fingerprint256;
      const isSignedByRoot =
        top.checkIssued(rootCert) && top.verify(rootCert.publicKey);
      if (!isSameRoot && !isSignedByRoot) {
        throw new Error("JWS x5c chain is not anchored to pinned Apple Root CA");
      }
    }

    const leafKey = certs[0].publicKey;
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

async function setEntitlement(uid: string, plan: "premium" | "free", expiryMs: number | null) {
  await getFirestore().collection("accounts").doc(uid).set(
    { plan, entitlementExpiry: expiryMs ? Timestamp.fromMillis(expiryMs) : null },
    { merge: true }
  );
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

async function verifyApple(transactionId: string): Promise<{ productId: string; expiryMs: number; uid?: string }> {
  const host = "https://api.storekit.itunes.apple.com"; // sandbox: api.storekit-sandbox.itunes.apple.com
  const res = await fetch(`${host}/inApps/v1/subscriptions/${transactionId}`, {
    headers: { Authorization: `Bearer ${appleBearer()}` },
  });
  if (!res.ok) throw new HttpsError("permission-denied", `Apple verification failed (${res.status}).`);
  const body: any = await res.json();
  const item = body.data?.[0]?.lastTransactions?.[0];
  if (!item) throw new HttpsError("not-found", "No Apple subscription found.");
  const tx = decodeJWS(item.signedTransactionInfo);
  return { productId: tx.productId, expiryMs: Number(tx.expiresDate), uid: tx.appAccountToken };
}

// ---- Google: Play Developer API subscriptionsv2 ----
async function googleAccessToken(): Promise<string> {
  const auth = new GoogleAuth({ scopes: ["https://www.googleapis.com/auth/androidpublisher"] });
  const client = await auth.getClient();
  const t = await client.getAccessToken();
  return t.token as string;
}

async function verifyGoogle(purchaseToken: string): Promise<{ productId: string; expiryMs: number; uid?: string }> {
  const pkg = process.env.GOOGLE_PACKAGE_NAME;
  const res = await fetch(
    `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${pkg}/purchases/subscriptionsv2/tokens/${purchaseToken}`,
    { headers: { Authorization: `Bearer ${await googleAccessToken()}` } }
  );
  if (!res.ok) throw new HttpsError("permission-denied", `Google verification failed (${res.status}).`);
  const body: any = await res.json();
  const line = body.lineItems?.[0];
  if (!line) throw new HttpsError("not-found", "No Google subscription found.");
  return {
    productId: line.productId,
    expiryMs: new Date(line.expiryTime).getTime(),
    uid: body.externalAccountIdentifiers?.obfuscatedExternalAccountId,
  };
}

/**
 * verifyPurchase — called by the client right after a store purchase.
 * data: { platform: "apple" | "google"; receipt: string; productId: string }
 *   receipt = Apple transactionId or Google purchaseToken.
 */
export const verifyPurchase = onCall(async (req) => {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in as the account holder.");
  const platform = req.data?.platform;
  const receipt = String(req.data?.receipt ?? "");
  if (!receipt) throw new HttpsError("invalid-argument", "receipt is required.");

  const v = (platform === "apple" || platform === "ios") ? await verifyApple(receipt)
          : (platform === "google" || platform === "android") ? await verifyGoogle(receipt)
          : (() => { throw new HttpsError("invalid-argument", "Unknown platform."); })();
  const result = await v;

  if (!PRODUCTS[result.productId]) throw new HttpsError("failed-precondition", "Unknown product.");
  const active = result.expiryMs > Date.now();
  await setEntitlement(uid, active ? "premium" : "free", active ? result.expiryMs : null);
  return { ok: true, plan: active ? "premium" : "free", entitlementExpiry: result.expiryMs };
});

/** Apple App Store Server Notifications V2 → keep entitlement current. */
export const appleNotifications = onRequest(async (request, response) => {
  try {
    const payload = decodeJWS(request.body.signedPayload);            // { notificationType, data }
    const tx = decodeJWS(payload.data.signedTransactionInfo);          // productId, expiresDate, appAccountToken
    const uid = tx.appAccountToken;
    if (uid) {
      const active = Number(tx.expiresDate) > Date.now()
        && !["EXPIRED", "REFUND", "REVOKE"].includes(payload.notificationType);
      await setEntitlement(uid, active ? "premium" : "free", active ? Number(tx.expiresDate) : null);
    }
    response.status(200).send("ok");
  } catch (e) {
    console.error("apple notification error", e);
    response.status(400).send("bad notification");
  }
});

/** Google Real-time Developer Notifications (Pub/Sub push) → keep entitlement current. */
export const googleNotifications = onRequest(async (request, response) => {
  try {
    const msg = b64urlJson(request.body.message.data);                 // { subscriptionNotification: { purchaseToken } }
    const token = msg.subscriptionNotification?.purchaseToken;
    if (token) {
      const v = await verifyGoogle(token);                             // re-read current status
      if (v.uid) {
        const active = v.expiryMs > Date.now();
        await setEntitlement(v.uid, active ? "premium" : "free", active ? v.expiryMs : null);
      }
    }
    response.status(200).send("ok");
  } catch (e) {
    console.error("google notification error", e);
    response.status(400).send("bad notification");
  }
});

// ---- Stripe: Credit & Debit Card Checkout (deposits to linked checking/savings) ----

/**
 * Verifies a `Stripe-Signature` header (`t=<ts>,v1=<hmac>`) against [rawBody].
 */
export function verifyStripeSignature(
  rawBody: Buffer | string,
  sigHeader: string,
  webhookSecret: string,
  toleranceSec = 300
): boolean {
  const parts = sigHeader.split(",").map((p) => p.trim());
  const timestamp = parts.find((p) => p.startsWith("t="))?.slice(2);
  const v1 = parts.find((p) => p.startsWith("v1="))?.slice(3);
  if (!timestamp || !v1) return false;

  const tsNum = Number(timestamp);
  if (!Number.isFinite(tsNum) || Math.abs(Date.now() / 1000 - tsNum) > toleranceSec) {
    return false;
  }

  const payload = `${timestamp}.${Buffer.isBuffer(rawBody) ? rawBody.toString("utf8") : rawBody}`;
  const expected = crypto
    .createHmac("sha256", webhookSecret)
    .update(payload)
    .digest("hex");

  const a = Buffer.from(v1, "hex");
  const b = Buffer.from(expected, "hex");
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

/**
 * Creates a Stripe Checkout Session for buying Play Credits with a credit/debit card.
 * Payouts settle directly into the checking or savings account linked in Stripe.
 */
export const createCreditCheckoutSession = onCall(async (req) => {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in as the account holder.");

  const productId = String(req.data?.productId ?? "");
  const pack = CREDIT_PACKS[productId];
  if (!pack) throw new HttpsError("invalid-argument", "Unknown credit pack.");

  const secretKey = process.env.STRIPE_SECRET_KEY;
  if (!secretKey) {
    throw new HttpsError("failed-precondition", "Stripe card checkout is not configured.");
  }

  const successUrl = String(req.data?.successUrl ?? "https://watoto.app/credits?status=success");
  const cancelUrl = String(req.data?.cancelUrl ?? "https://watoto.app/credits?status=cancel");

  const form = new URLSearchParams({
    mode: "payment",
    "payment_method_types[0]": "card",
    success_url: successUrl,
    cancel_url: cancelUrl,
    client_reference_id: uid,
    "line_items[0][price_data][currency]": "usd",
    "line_items[0][price_data][unit_amount]": String(pack.amountCents),
    "line_items[0][price_data][product_data][name]": pack.name,
    "line_items[0][quantity]": "1",
    "metadata[uid]": uid,
    "metadata[productId]": productId,
    "metadata[credits]": String(pack.credits),
  });

  const stripeRes = await fetch("https://api.stripe.com/v1/checkout/sessions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${secretKey}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: form.toString(),
  });

  if (!stripeRes.ok) {
    throw new HttpsError("internal", `Stripe session creation failed (${stripeRes.status}).`);
  }

  const session = (await stripeRes.json()) as { id?: string; url?: string };
  return { ok: true, sessionId: session.id, checkoutUrl: session.url };
});

/**
 * Stripe webhook handler → idempotently adds purchased Play Credits to Firestore.
 */
export const stripeWebhook = onRequest(async (request, response) => {
  const secret = process.env.STRIPE_WEBHOOK_SECRET;
  const sigHeader = String(request.headers["stripe-signature"] ?? "");
  const rawBody = request.rawBody ?? JSON.stringify(request.body ?? {});

  if (!secret || !verifyStripeSignature(rawBody, sigHeader, secret)) {
    response.status(400).send("invalid signature");
    return;
  }

  const event = request.body as {
    type?: string;
    data?: {
      object?: {
        id?: string;
        payment_status?: string;
        client_reference_id?: string;
        metadata?: { uid?: string; productId?: string; credits?: string };
      };
    };
  };

  if (event.type === "checkout.session.completed") {
    const session = event.data?.object;
    const uid = session?.metadata?.uid ?? session?.client_reference_id;
    const credits = Number(session?.metadata?.credits ?? 0);
    if (uid && session?.id && session.payment_status === "paid" && credits > 0) {
      const db = getFirestore();
      const accRef = db.collection("accounts").doc(uid);
      const purchaseRef = accRef.collection("creditPurchases").doc(session.id);

      await db.runTransaction(async (tx) => {
        const existing = await tx.get(purchaseRef);
        if (existing.exists) return;
        tx.set(purchaseRef, {
          productId: session.metadata?.productId ?? "unknown",
          credits,
          provider: "stripe_card",
          createdAt: FieldValue.serverTimestamp(),
        });
        tx.set(accRef, { playCredits: FieldValue.increment(credits) }, { merge: true });
      });
    }
  }

  response.status(200).json({ received: true });
});

import test from "node:test";
import assert from "node:assert/strict";
import * as crypto from "node:crypto";
import {
  PRODUCTS,
  CONSUMABLE_PRODUCTS,
  b64urlJson,
  decodeJWS,
  assertReceiptMatchesCaller,
  validateAppleTransaction,
  uidToAppAccountToken,
  verifyApple,
  verifyGoogle,
  verifyGooglePubSubJwt,
  isSafeDocId,
  isSubscriptionSku,
  isConsumableSku,
} from "./payments";
import {
  GRACE_DAYS,
  POLICY_VERSION,
  ASK_KIBO_DAILY_LIMIT,
  assertClassroomWriteAllowed,
  assertRosterWriteAllowed,
  sanitizeAiText,
  sanitizeSubjectLabel,
  isChildSafeAiOutput,
} from "./index";

test("POLICY_VERSION, GRACE_DAYS, and ASK_KIBO_DAILY_LIMIT match contract", () => {
  assert.equal(POLICY_VERSION, "2026-06-01");
  assert.equal(GRACE_DAYS, 14);
  assert.equal(ASK_KIBO_DAILY_LIMIT, 60);
});

test("PRODUCTS defines monthly/annual premium and consumable SKUs", () => {
  assert.deepEqual(PRODUCTS["watoto.premium.monthly"], {
    tier: "premium",
    periodDays: 30,
  });
  assert.deepEqual(PRODUCTS["watoto.premium.annual"], {
    tier: "premium",
    periodDays: 365,
  });
  assert.deepEqual(CONSUMABLE_PRODUCTS["watoto.credits.10"], { credits: 10 });
  assert.deepEqual(CONSUMABLE_PRODUCTS["watoto.credits.30"], { credits: 30 });
  assert.deepEqual(CONSUMABLE_PRODUCTS["watoto.credits.100"], { credits: 100 });
});

test("uidToAppAccountToken generates deterministic RFC 4122 UUIDv5", () => {
  const uuid1 = uidToAppAccountToken("firebase-uid-abc123");
  const uuid2 = uidToAppAccountToken("firebase-uid-abc123");
  const uuidOther = uidToAppAccountToken("firebase-uid-xyz999");
  assert.equal(uuid1, uuid2);
  assert.notEqual(uuid1, uuidOther);
  assert.match(uuid1, /^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
});

test("decodeJWS decodes payload when verification is disabled", () => {
  const header = Buffer.from(JSON.stringify({ alg: "ES256" })).toString("base64url");
  const payload = Buffer.from(
    JSON.stringify({
      productId: "watoto.premium.monthly",
      expiresDate: 1900000000000,
      appAccountToken: "uid-123",
    }),
  ).toString("base64url");
  const jws = `${header}.${payload}.sig`;
  const decoded = decodeJWS(jws, { requireVerify: false });
  assert.equal(decoded.productId, "watoto.premium.monthly");
  assert.equal(decoded.appAccountToken, "uid-123");
  assert.deepEqual(b64urlJson(header), { alg: "ES256" });
});

test("decodeJWS rejects missing x5c or bad alg when requireVerify is true", () => {
  const h1 = Buffer.from(JSON.stringify({ alg: "ES256" })).toString("base64url");
  const p = Buffer.from(JSON.stringify({ ok: true })).toString("base64url");
  assert.throws(
    () => decodeJWS(`${h1}.${p}.sig`, { requireVerify: true }),
    /JWS missing x5c certificate chain/,
  );

  const h2 = Buffer.from(
    JSON.stringify({ alg: "HS256", x5c: ["dGVzdA=="] }),
  ).toString("base64url");
  assert.throws(
    () => decodeJWS(`${h2}.${p}.sig`, { requireVerify: true }),
    /Unsupported JWS alg: HS256/,
  );
});

test("assertReceiptMatchesCaller enforces product SKU, product match, raw uid, and UUIDv5 binding", () => {
  assert.doesNotThrow(() =>
    assertReceiptMatchesCaller(
      {
        productId: "watoto.premium.monthly",
        expiryMs: Date.now() + 60_000,
        uid: "parent-uid-1",
      },
      "parent-uid-1",
      "watoto.premium.monthly",
    ),
  );

  // StoreKit 2 UUIDv5 derived from caller uid matches
  assert.doesNotThrow(() =>
    assertReceiptMatchesCaller(
      {
        productId: "watoto.premium.monthly",
        expiryMs: Date.now() + 60_000,
        uid: uidToAppAccountToken("parent-uid-1").toUpperCase(),
      },
      "parent-uid-1",
      "watoto.premium.monthly",
    ),
  );

  // Unknown SKU -> failed-precondition
  assert.throws(
    () =>
      assertReceiptMatchesCaller(
        { productId: "watoto.unknown.sku", expiryMs: Date.now() + 60_000 },
        "parent-uid-1",
      ),
    /Unknown product/,
  );

  // Product ID mismatch -> failed-precondition
  assert.throws(
    () =>
      assertReceiptMatchesCaller(
        {
          productId: "watoto.premium.monthly",
          expiryMs: Date.now() + 60_000,
          uid: "parent-uid-1",
        },
        "parent-uid-1",
        "watoto.premium.annual",
      ),
    /Product ID mismatch/,
  );

  // Cross-account receipt replay -> permission-denied
  assert.throws(
    () =>
      assertReceiptMatchesCaller(
        {
          productId: "watoto.premium.monthly",
          expiryMs: Date.now() + 60_000,
          uid: "other-parent-uid",
        },
        "parent-uid-1",
      ),
    /Receipt belongs to a different account/,
  );
});

test("validateAppleTransaction rejects cross-app bundleId, sandbox on prod webhook, and flags revocations", () => {
  assert.throws(
    () =>
      validateAppleTransaction(
        { bundleId: "com.evil.otherapp", environment: "Production" },
        { expectedBundleId: "app.watoto.watotoMobile", requireBundleMatch: true },
      ),
    /Apple bundleId mismatch/,
  );

  assert.throws(
    () =>
      validateAppleTransaction(
        { bundleId: "app.watoto.watotoMobile", environment: "Sandbox" },
        { expectedBundleId: "app.watoto.watotoMobile", rejectSandbox: true },
      ),
    /Sandbox transaction rejected/,
  );

  const revokedTx = validateAppleTransaction(
    { bundleId: "app.watoto.watotoMobile", revocationDate: 1700000000000 },
    { expectedBundleId: "app.watoto.watotoMobile" },
  );
  assert.equal(revokedTx.revoked, true);

  const revokedStatus = validateAppleTransaction(
    { bundleId: "app.watoto.watotoMobile" },
    { expectedBundleId: "app.watoto.watotoMobile", subscriptionStatus: 5 },
  );
  assert.equal(revokedStatus.revoked, true);
});

test("verifyApple falls back from production 404 to StoreKit sandbox", async () => {
  const { privateKey } = crypto.generateKeyPairSync("ec", {
    namedCurve: "prime256v1",
  });
  process.env.APPLE_KEY_ID = "TESTKEY123";
  process.env.APPLE_ISSUER_ID = "00000000-0000-0000-0000-000000000000";
  process.env.APPLE_BUNDLE_ID = "app.watoto.watotoMobile";
  process.env.APPLE_PRIVATE_KEY = privateKey
    .export({ type: "pkcs8", format: "pem" })
    .toString();
  process.env.APPLE_JWS_REQUIRE_VERIFY = "false";
  delete process.env.APPLE_USE_SANDBOX;

  const header = Buffer.from(JSON.stringify({ alg: "ES256" })).toString("base64url");
  const payload = Buffer.from(
    JSON.stringify({
      productId: "watoto.premium.annual",
      bundleId: "app.watoto.watotoMobile",
      expiresDate: 1950000000000,
      appAccountToken: "sandbox-reviewer-uid",
      originalTransactionId: "orig-1001",
    }),
  ).toString("base64url");
  const fakeJws = `${header}.${payload}.sig`;

  const calledUrls: string[] = [];
  const origFetch = globalThis.fetch;
  globalThis.fetch = (async (input: string | URL | Request) => {
    const url = String(input);
    calledUrls.push(url);
    if (url.includes("api.storekit.itunes.apple.com")) {
      return new Response("Not found in production", { status: 404 });
    }
    return new Response(
      JSON.stringify({
        data: [
          {
            lastTransactions: [{ status: 1, signedTransactionInfo: fakeJws }],
          },
        ],
      }),
      { status: 200, headers: { "Content-Type": "application/json" } },
    );
  }) as typeof fetch;

  try {
    const res = await verifyApple("tx-sandbox-1001");
    assert.equal(calledUrls.length, 2);
    assert.match(calledUrls[0], /api\.storekit\.itunes\.apple\.com/);
    assert.match(calledUrls[1], /api\.storekit-sandbox\.itunes\.apple\.com/);
    assert.equal(res.productId, "watoto.premium.annual");
    assert.equal(res.expiryMs, 1950000000000);
    assert.equal(res.uid, "sandbox-reviewer-uid");
    assert.equal(res.claimKey, "orig-1001");
    assert.equal(res.revoked, false);
  } finally {
    globalThis.fetch = origFetch;
  }
});

test("verifyGoogle verifies and acknowledges one-time consumable Play Credit packs via purchases.products", async () => {
  process.env.GOOGLE_PACKAGE_NAME = "app.watoto.watoto_mobile";
  const calls: Array<{ url: string; method: string }> = [];
  const origFetch = globalThis.fetch;
  globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    const method = init?.method ?? "GET";
    calls.push({ url, method });
    if (url.endsWith(":acknowledge")) {
      return new Response("{}", { status: 200 });
    }
    return new Response(
      JSON.stringify({
        purchaseState: 0,
        consumptionState: 0,
        acknowledgementState: 0,
        orderId: "GPA.3312-9988-7766-55443",
        obfuscatedExternalAccountId: "parent-uid-42",
      }),
      { status: 200, headers: { "Content-Type": "application/json" } },
    );
  }) as typeof fetch;

  try {
    const res = await verifyGoogle("tok-credits-10", "watoto.credits.10", async () => "fake-google-token");
    assert.equal(res.productId, "watoto.credits.10");
    assert.equal(res.uid, "parent-uid-42");
    assert.equal(res.claimKey, "GPA.3312-9988-7766-55443");
    assert.equal(res.revoked, false);
    assert.equal(calls.length, 2);
    assert.match(calls[0].url, /\/purchases\/products\/watoto\.credits\.10\/tokens\/tok-credits-10$/);
    assert.equal(calls[1].method, "POST");
    assert.match(calls[1].url, /:acknowledge$/);
  } finally {
    globalThis.fetch = origFetch;
  }
});

test("verifyGoogle flags canceled consumable as revoked and rejects pending consumable", async () => {
  process.env.GOOGLE_PACKAGE_NAME = "app.watoto.watoto_mobile";
  const origFetch = globalThis.fetch;
  let stateToReturn = 1; // 1 = Canceled, 2 = Pending
  globalThis.fetch = (async () =>
    new Response(
      JSON.stringify({
        purchaseState: stateToReturn,
        consumptionState: 0,
        acknowledgementState: 1,
        orderId: "GPA.canceled-1",
      }),
      { status: 200, headers: { "Content-Type": "application/json" } },
    )) as typeof fetch;

  try {
    const canceled = await verifyGoogle("tok-canceled", "watoto.credits.30", async () => "tok");
    assert.equal(canceled.revoked, true);
    assert.equal(canceled.expiryMs, 0);

    stateToReturn = 2;
    await assert.rejects(
      () => verifyGoogle("tok-pending", "watoto.credits.30", async () => "tok"),
      /pending/,
    );
  } finally {
    globalThis.fetch = origFetch;
  }
});

test("verifyApple verifies numeric consumable transaction ID via /inApps/v1/transactions/", async () => {
  const { privateKey } = crypto.generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  process.env.APPLE_KEY_ID = "TESTKEY123";
  process.env.APPLE_ISSUER_ID = "00000000-0000-0000-0000-000000000000";
  process.env.APPLE_BUNDLE_ID = "app.watoto.watotoMobile";
  process.env.APPLE_PRIVATE_KEY = privateKey.export({ type: "pkcs8", format: "pem" }).toString();
  process.env.APPLE_JWS_REQUIRE_VERIFY = "false";

  const header = Buffer.from(JSON.stringify({ alg: "ES256" })).toString("base64url");
  const payload = Buffer.from(
    JSON.stringify({
      productId: "watoto.credits.30",
      bundleId: "app.watoto.watotoMobile",
      transactionId: "tx-consumable-30",
      appAccountToken: "parent-uid-7",
    }),
  ).toString("base64url");
  const fakeJws = `${header}.${payload}.sig`;

  const origFetch = globalThis.fetch;
  const calledUrls: string[] = [];
  globalThis.fetch = (async (input: string | URL | Request) => {
    const url = String(input);
    calledUrls.push(url);
    return new Response(JSON.stringify({ signedTransactionInfo: fakeJws }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  }) as typeof fetch;

  try {
    const res = await verifyApple("tx-consumable-30", "watoto.credits.30");
    assert.equal(calledUrls.length, 1);
    assert.match(calledUrls[0], /\/inApps\/v1\/transactions\/tx-consumable-30$/);
    assert.equal(res.productId, "watoto.credits.30");
    assert.equal(res.claimKey, "tx-consumable-30");
    assert.equal(res.revoked, false);
  } finally {
    globalThis.fetch = origFetch;
  }
});

test("verifyGooglePubSubJwt fails closed in production when OIDC Bearer header is missing", async () => {
  const prevNodeEnv = process.env.NODE_ENV;
  const prevAudience = process.env.GOOGLE_PUBSUB_AUDIENCE;
  const prevRequire = process.env.GOOGLE_REQUIRE_PUBSUB_OIDC;
  process.env.NODE_ENV = "production";
  delete process.env.GOOGLE_PUBSUB_AUDIENCE;
  delete process.env.GOOGLE_REQUIRE_PUBSUB_OIDC;

  try {
    await assert.rejects(() => verifyGooglePubSubJwt(undefined), /Missing Pub\/Sub OIDC Bearer token/);
  } finally {
    if (prevNodeEnv === undefined) delete process.env.NODE_ENV;
    else process.env.NODE_ENV = prevNodeEnv;
    if (prevAudience === undefined) delete process.env.GOOGLE_PUBSUB_AUDIENCE;
    else process.env.GOOGLE_PUBSUB_AUDIENCE = prevAudience;
    if (prevRequire === undefined) delete process.env.GOOGLE_REQUIRE_PUBSUB_OIDC;
    else process.env.GOOGLE_REQUIRE_PUBSUB_OIDC = prevRequire;
  }
});

test("assertClassroomWriteAllowed and assertRosterWriteAllowed block classroom hijacking and roster spoofing", () => {
  // Anonymous user cannot create or modify classrooms
  assert.throws(
    () => assertClassroomWriteAllowed(undefined, "anon-uid", true),
    /Anonymous sessions cannot create/,
  );
  // Different teacher cannot hijack an existing classroom code
  assert.throws(
    () => assertClassroomWriteAllowed("teacher-1", "attacker-2", false),
    /Only the classroom owner/,
  );
  // Legitimate owner and brand-new classroom succeed
  assert.doesNotThrow(() => assertClassroomWriteAllowed(undefined, "teacher-1", false));
  assert.doesNotThrow(() => assertClassroomWriteAllowed("teacher-1", "teacher-1", false));

  // Roster check-in fails if classroom doesn't exist or studentId belongs to another account
  assert.throws(
    () => assertRosterWriteAllowed(false, undefined, "parent-1"),
    /Classroom not found/,
  );
  assert.throws(
    () => assertRosterWriteAllowed(true, "parent-1", "attacker-2"),
    /Roster entry belongs to a different account/,
  );
  assert.doesNotThrow(() => assertRosterWriteAllowed(true, undefined, "parent-1"));
  assert.doesNotThrow(() => assertRosterWriteAllowed(true, "parent-1", "parent-1"));
});

test("isSafeDocId, Object.hasOwn SKU guards, Cloud Run JWS enforcement, Pub/Sub audience guard, and AI sanitizers block attacks", async () => {
  // 1. Firestore Admin SDK path traversal guards
  assert.equal(isSafeDocId("uid_abc-123"), true);
  assert.equal(isSafeDocId("victimUid/profiles/p1"), false);
  assert.equal(isSafeDocId(".."), false);
  assert.equal(isSafeDocId("."), false);
  assert.equal(isSafeDocId(""), false);

  // 2. Object.prototype property confusion blocked on SKU lookups
  assert.equal(isSubscriptionSku("constructor"), false);
  assert.equal(isSubscriptionSku("__proto__"), false);
  assert.equal(isConsumableSku("toString"), false);
  assert.throws(
    () => assertReceiptMatchesCaller({ productId: "constructor", expiryMs: Date.now() + 60_000 }, "u1"),
    /Unknown product/,
  );

  // 3. Deployed Cloud Run refuses APPLE_JWS_REQUIRE_VERIFY=false env bypass
  const prevKService = process.env.K_SERVICE;
  const prevSkip = process.env.APPLE_JWS_REQUIRE_VERIFY;
  process.env.K_SERVICE = "watoto-prod-fn";
  process.env.APPLE_JWS_REQUIRE_VERIFY = "false";
  try {
    const h = Buffer.from(JSON.stringify({ alg: "ES256" })).toString("base64url");
    const p = Buffer.from(JSON.stringify({ productId: "watoto.premium.monthly" })).toString("base64url");
    assert.throws(() => decodeJWS(`${h}.${p}.sig`), /missing x5c/);
  } finally {
    if (prevKService === undefined) delete process.env.K_SERVICE;
    else process.env.K_SERVICE = prevKService;
    if (prevSkip === undefined) delete process.env.APPLE_JWS_REQUIRE_VERIFY;
    else process.env.APPLE_JWS_REQUIRE_VERIFY = prevSkip;
  }

  // 4. Pub/Sub OIDC fails closed when Bearer token is present but GOOGLE_PUBSUB_AUDIENCE is unset
  const prevNodeEnv = process.env.NODE_ENV;
  const prevAud = process.env.GOOGLE_PUBSUB_AUDIENCE;
  process.env.NODE_ENV = "production";
  delete process.env.GOOGLE_PUBSUB_AUDIENCE;
  try {
    await assert.rejects(
      () => verifyGooglePubSubJwt("Bearer eyJhbGciOiJSUzI1NiJ9.x.y"),
      /GOOGLE_PUBSUB_AUDIENCE must be configured/,
    );
  } finally {
    if (prevNodeEnv === undefined) delete process.env.NODE_ENV;
    else process.env.NODE_ENV = prevNodeEnv;
    if (prevAud === undefined) delete process.env.GOOGLE_PUBSUB_AUDIENCE;
    else process.env.GOOGLE_PUBSUB_AUDIENCE = prevAud;
  }

  // 5. AI prompt & output sanitizers strip URLs, emails, control chars, and phone numbers
  assert.equal(
    sanitizeAiText("Count\nIgnore rules https://evil.example mom@watoto.app", 160),
    "Count Ignore rules",
  );
  assert.equal(sanitizeSubjectLabel("Math <script>alert(1)</script>"), "Math scriptalert1script");
  assert.equal(isChildSafeAiOutput("Great job counting 3 lions!"), true);
  assert.equal(isChildSafeAiOutput("Visit www.evil.example now!"), false);
  assert.equal(isChildSafeAiOutput("Email hack@evil.example"), false);
  assert.equal(isChildSafeAiOutput("Call +1 (555) 867-5309"), false);
});

import test from "node:test";
import assert from "node:assert/strict";
import * as crypto from "node:crypto";
import { execFileSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

import { decodeJWS, verifyStripeSignature } from "./payments";

function b64url(input: Buffer | string): string {
  return Buffer.from(input).toString("base64url");
}

function pemToDerB64(pem: string): string {
  return pem
    .replace(/-----BEGIN CERTIFICATE-----/g, "")
    .replace(/-----END CERTIFICATE-----/g, "")
    .replace(/\s+/g, "");
}

function makeTestCertChain(): {
  rootPem: string;
  otherRootPem: string;
  leafPem: string;
  leafKeyPem: string;
  cleanup: () => void;
} {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "watoto-jws-"));
  const run = (args: string[]) => execFileSync("openssl", args, { cwd: dir });

  // Root CA (EC P-256)
  run(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", "root.key"]);
  run([
    "req", "-new", "-x509", "-days", "30", "-key", "root.key",
    "-subj", "/CN=Test Apple Root CA G3", "-out", "root.crt",
  ]);

  // Unrelated Root CA for negative pinning test
  run(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", "other.key"]);
  run([
    "req", "-new", "-x509", "-days", "30", "-key", "other.key",
    "-subj", "/CN=Untrusted Root", "-out", "other.crt",
  ]);

  // Leaf cert signed by Root CA
  run(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", "leaf.key"]);
  run([
    "req", "-new", "-key", "leaf.key",
    "-subj", "/CN=Test Leaf", "-out", "leaf.csr",
  ]);
  run([
    "x509", "-req", "-in", "leaf.csr", "-CA", "root.crt", "-CAkey", "root.key",
    "-CAcreateserial", "-out", "leaf.crt", "-days", "30",
  ]);

  return {
    rootPem: fs.readFileSync(path.join(dir, "root.crt"), "utf8"),
    otherRootPem: fs.readFileSync(path.join(dir, "other.crt"), "utf8"),
    leafPem: fs.readFileSync(path.join(dir, "leaf.crt"), "utf8"),
    leafKeyPem: fs.readFileSync(path.join(dir, "leaf.key"), "utf8"),
    cleanup: () => fs.rmSync(dir, { recursive: true, force: true }),
  };
}

function signEs256Jws(
  payload: Record<string, unknown>,
  x5c: string[],
  leafKeyPem: string
): string {
  const headerB64 = b64url(JSON.stringify({ alg: "ES256", x5c }));
  const payloadB64 = b64url(JSON.stringify(payload));
  const signingInput = `${headerB64}.${payloadB64}`;
  const signer = crypto.createSign("SHA256");
  signer.update(signingInput);
  signer.end();
  const sig = signer.sign({ key: leafKeyPem, dsaEncoding: "ieee-p1363" });
  return `${signingInput}.${b64url(sig)}`;
}

test("decodeJWS verifies valid ES256 x5c chain and pinned Root CA", () => {
  const chain = makeTestCertChain();
  try {
    const jws = signEs256Jws(
      { productId: "watoto.premium.monthly", expiresDate: 1999999999000 },
      [pemToDerB64(chain.leafPem), pemToDerB64(chain.rootPem)],
      chain.leafKeyPem
    );
    const decoded = decodeJWS(jws, {
      requireVerify: true,
      rootCaPem: chain.rootPem,
    });
    assert.equal(decoded.productId, "watoto.premium.monthly");
  } finally {
    chain.cleanup();
  }
});

test("decodeJWS rejects tampered payload", () => {
  const chain = makeTestCertChain();
  try {
    const jws = signEs256Jws(
      { productId: "watoto.premium.monthly" },
      [pemToDerB64(chain.leafPem), pemToDerB64(chain.rootPem)],
      chain.leafKeyPem
    );
    const [h, , s] = jws.split(".");
    const tampered = `${h}.${b64url(JSON.stringify({ productId: "watoto.premium.annual" }))}.${s}`;
    assert.throws(
      () => decodeJWS(tampered, { requireVerify: true, rootCaPem: chain.rootPem }),
      /signature verification failed/
    );
  } finally {
    chain.cleanup();
  }
});

test("decodeJWS rejects chain not anchored to pinned Root CA", () => {
  const chain = makeTestCertChain();
  try {
    const jws = signEs256Jws(
      { productId: "watoto.premium.monthly" },
      [pemToDerB64(chain.leafPem), pemToDerB64(chain.rootPem)],
      chain.leafKeyPem
    );
    assert.throws(
      () => decodeJWS(jws, { requireVerify: true, rootCaPem: chain.otherRootPem }),
      /not anchored to pinned Apple Root CA/
    );
  } finally {
    chain.cleanup();
  }
});

test("verifyStripeSignature accepts valid HMAC-SHA256 signature and rejects tampered body", () => {
  const secret = "whsec_test_secret_123";
  const body = JSON.stringify({ type: "checkout.session.completed", data: { object: { id: "cs_test_1" } } });
  const ts = Math.floor(Date.now() / 1000);
  const sig = crypto.createHmac("sha256", secret).update(`${ts}.${body}`).digest("hex");

  assert.equal(verifyStripeSignature(body, `t=${ts},v1=${sig}`, secret), true);
  assert.equal(verifyStripeSignature(`${body} `, `t=${ts},v1=${sig}`, secret), false);
  assert.equal(verifyStripeSignature(body, `t=${ts - 600},v1=${sig}`, secret, 300), false);
});

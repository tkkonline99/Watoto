/**
 * Watoto — Firestore rules tests (run in CI on every push).
 * Proves the security properties that protect children's data. Uses the Firebase
 * emulator via @firebase/rules-unit-testing. Run:
 *   cd backend && firebase emulators:exec --only firestore "node --test tests/"
 */
import { readFileSync } from "node:fs";
import { test, before, after } from "node:test";
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  setDoc,
  Timestamp,
  updateDoc,
} from "firebase/firestore";

let env;
const PARENT = "parent_a";
const OTHER = "parent_b";
const asUser = (uid, token = {}) => env.authenticatedContext(uid, token).firestore();

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "watoto-rules-test",
    firestore: {
      rules: readFileSync(new URL("../firestore.rules", import.meta.url), "utf8"),
    },
  });
});
after(async () => { await env.cleanup(); });

test("parent can create and read their own account", async () => {
  const db = asUser(PARENT);
  await assertSucceeds(setDoc(doc(db, `accounts/${PARENT}`), { email: "p@example.com" }));
  await assertSucceeds(getDoc(doc(db, `accounts/${PARENT}`)));
});

test("a different signed-in user cannot read someone else's account", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), `accounts/${PARENT}`), { email: "p@example.com" });
  });
  await assertFails(getDoc(doc(asUser(OTHER), `accounts/${PARENT}`)));
});

test("client cannot set or tamper with server-only entitlement, purgeAfter, or playCredits fields", async () => {
  const db = asUser(PARENT);
  await assertFails(setDoc(doc(db, `accounts/${PARENT}`), { email: "p@example.com", plan: "premium" }));
  await assertFails(setDoc(doc(db, `accounts/${PARENT}`), { email: "p@example.com", playCredits: 999 }));
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), `accounts/${PARENT}`), {
      email: "p@example.com",
      purgeAfter: Timestamp.fromMillis(Date.now() + 86400_000),
    });
  });
  await assertFails(
    updateDoc(doc(db, `accounts/${PARENT}`), {
      purgeAfter: Timestamp.fromMillis(Date.now() + 999999999_000),
    }),
  );
  await assertFails(updateDoc(doc(db, `accounts/${PARENT}`), { playCredits: 500 }));
});

test("child profile rejects PII fields", async () => {
  const db = asUser(PARENT);
  await assertSucceeds(setDoc(doc(db, `accounts/${PARENT}/profiles/k1`), { displayName: "Kiddo", ageBand: "4-5" }));
  await assertFails(setDoc(doc(db, `accounts/${PARENT}/profiles/k2`), { displayName: "Kid", ageBand: "4-5", realName: "Real Name" }));
  await assertFails(setDoc(doc(db, `accounts/${PARENT}/profiles/k3`), { displayName: "Kid", ageBand: "4-5", birthDate: "2020-01-01" }));
});

test("consent ledger is immutable to clients", async () => {
  const db = asUser(PARENT);
  const c = doc(db, `accounts/${PARENT}/consents/c1`);
  await assertSucceeds(setDoc(c, { method: "id-check", scope: "all", policyVersion: "2026-06-01" }));
  await assertFails(setDoc(c, { method: "tampered", scope: "all", policyVersion: "2026-06-01" }));
});

test("progress writes are last-write-wins by updatedAt and block far-future timestamps", async () => {
  const db = asUser(PARENT);
  const pr = doc(db, `accounts/${PARENT}/profiles/k1/progress/s01.math.lesson.01`);
  await assertSucceeds(setDoc(pr, { status: "completed", updatedAt: Timestamp.fromMillis(2000) }));
  await assertFails(setDoc(pr, { status: "stale", updatedAt: Timestamp.fromMillis(1000) }));
  await assertFails(setDoc(pr, { status: "future_lockout", updatedAt: Timestamp.fromMillis(4102444800000) }));
});

test("classroom owner can update, students can get by code, but global list & anonymous creation are denied", async () => {
  const ownerDb = asUser(PARENT);
  const otherDb = asUser(OTHER);
  const anonDb = asUser("anon_1", { firebase: { sign_in_provider: "anonymous" } });
  const roomRef = doc(ownerDb, "classrooms/ROOM01");
  await assertSucceeds(setDoc(roomRef, { ownerUid: PARENT, classCode: "ROOM01", focusSubject: "math" }));
  await assertSucceeds(setDoc(roomRef, { ownerUid: PARENT, classCode: "ROOM01", focusSubject: "science" }));
  await assertSucceeds(getDoc(doc(otherDb, "classrooms/ROOM01")));
  await assertFails(getDocs(collection(otherDb, "classrooms")));
  await assertFails(
    setDoc(doc(anonDb, "classrooms/ANON01"), { ownerUid: "anon_1", classCode: "ANON01", focusSubject: "math" }),
  );
  await assertFails(
    setDoc(doc(otherDb, "classrooms/ROOM01"), { ownerUid: OTHER, classCode: "ROOM01", focusSubject: "hijacked" }),
  );
});

test("roster entry is readable/deletable only by student's parent or classroom teacher", async () => {
  const teacherDb = asUser(PARENT);
  const studentParentDb = asUser(OTHER);
  const strangerDb = asUser("stranger_c");
  await assertSucceeds(
    setDoc(doc(teacherDb, "classrooms/ROOM02"), { ownerUid: PARENT, classCode: "ROOM02", focusSubject: "reading" }),
  );
  const entryPath = "classrooms/ROOM02/roster/student1";
  await assertSucceeds(
    setDoc(doc(studentParentDb, entryPath), { accountUid: OTHER, nickname: "Amani", completedCount: 4 }),
  );
  await assertSucceeds(getDoc(doc(studentParentDb, entryPath)));
  await assertSucceeds(getDoc(doc(teacherDb, entryPath)));
  // Teacher reading a non-existent roster doc does not crash on null resource
  await assertSucceeds(getDoc(doc(teacherDb, "classrooms/ROOM02/roster/not_yet_checked_in")));
  await assertFails(getDoc(doc(strangerDb, entryPath)));
  await assertFails(getDocs(collection(strangerDb, "classrooms/ROOM02/roster")));
  await assertSucceeds(deleteDoc(doc(studentParentDb, entryPath)));
});

test("anonymous account upgraded to email may attach email once, then email stays immutable", async () => {
  const uid = "upgraded_parent";
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), `accounts/${uid}`), { plan: "premium" });
  });
  const db = asUser(uid, { email: "mama@watoto.app" });
  await assertSucceeds(updateDoc(doc(db, `accounts/${uid}`), { email: "mama@watoto.app", consentVersion: "2026-06-01" }));
  await assertFails(updateDoc(doc(db, `accounts/${uid}`), { email: "different@watoto.app" }));
});

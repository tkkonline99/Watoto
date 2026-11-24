/**
 * Watoto backend — Cloud Functions (Firebase, TypeScript, v2 API).
 *
 * These implement the server-only operations that Security Rules deliberately forbid
 * clients from doing directly: writing the consent ledger metadata, exporting and
 * deleting account data (PRIVACY_POLICY.md §9–§10 and Appendix A), and setting paid
 * entitlements after a verified store purchase (PAYMENTS spec — implemented in ./payments).
 *
 * Identity comes from Firebase Auth (see ../auth). The authenticated principal is the
 * parent/account holder; request.auth.uid === the account document id.
 */
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore, FieldValue, Timestamp, QueryDocumentSnapshot } from "firebase-admin/firestore";

initializeApp();
const db = getFirestore();

export const GRACE_DAYS = 14;               // soft-delete grace before hard purge (see runbook)
export const POLICY_VERSION = "2026-06-01"; // aligned with publish_config.dart consentPolicyVersionLabel

function requireAuth(req: { auth?: { uid?: string } }): string {
  const uid = req.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in as the account holder.");
  return uid;
}

/**
 * Record a parental-consent event in the append-only ledger.
 * data: { method: string; scope: string; profileId?: string }
 */
export const recordConsent = onCall(async (req) => {
  const uid = requireAuth(req);
  const method = String(req.data?.method ?? "");
  const scope = String(req.data?.scope ?? "");
  if (!method || !scope) throw new HttpsError("invalid-argument", "method and scope are required.");
  const ref = db.collection("accounts").doc(uid).collection("consents").doc();
  await ref.set({
    method,
    scope,
    profileId: req.data?.profileId ?? null,
    policyVersion: POLICY_VERSION,
    timestamp: FieldValue.serverTimestamp(),
  });
  return { ok: true, consentId: ref.id, policyVersion: POLICY_VERSION };
});

/**
 * Export everything we hold for this account: the account record, child profiles,
 * their progress, and the consent ledger. Backs the parental-review and GDPR
 * data-portability rights. Returns a single JSON object.
 */
export const exportAccountData = onCall(async (req) => {
  const uid = requireAuth(req);
  const accRef = db.collection("accounts").doc(uid);
  const acc = await accRef.get();
  if (!acc.exists) throw new HttpsError("not-found", "No account data.");

  const profilesSnap = await accRef.collection("profiles").get();
  const profiles = [];
  for (const p of profilesSnap.docs) {
    const progressSnap = await p.ref.collection("progress").get();
    profiles.push({
      id: p.id,
      profile: p.data(),
      progress: progressSnap.docs.map((d: QueryDocumentSnapshot) => ({ itemId: d.id, ...d.data() })),
    });
  }
  const consentsSnap = await accRef.collection("consents").get();

  return {
    exportedAt: new Date().toISOString(),
    account: acc.data(),
    profiles,
    consents: consentsSnap.docs.map((d: QueryDocumentSnapshot) => ({ id: d.id, ...d.data() })),
  };
});

/**
 * Parent-initiated account deletion. Soft-deletes immediately (sets deletedAt and a
 * purgeAfter date) so an accidental request can be reversed during the grace window;
 * the scheduled job below performs the irreversible purge.
 */
export const requestAccountDeletion = onCall(async (req) => {
  const uid = requireAuth(req);
  const purgeAfter = Timestamp.fromMillis(Date.now() + GRACE_DAYS * 86400_000);
  await db.collection("accounts").doc(uid).set(
    { deletedAt: FieldValue.serverTimestamp(), purgeAfter },
    { merge: true }
  );
  return { ok: true, purgeAfter: purgeAfter.toDate().toISOString(), graceDays: GRACE_DAYS };
});

/**
 * Scheduled purge: hard-delete accounts whose grace window has passed, including all
 * subcollections (profiles, progress, consents), and remove the Auth user. Implements
 * the retention runbook; logs each completion.
 */
export const hardDeleteExpiredAccounts = onSchedule("every 24 hours", async () => {
  const now = Timestamp.now();
  const due = await db.collection("accounts").where("purgeAfter", "<=", now).get();
  const auth = getAuth();
  for (const doc of due.docs) {
    await db.recursiveDelete(doc.ref); // removes the account doc and all subcollections
    try {
      await auth.deleteUser(doc.id);
    } catch (err: unknown) {
      const code = (err as { code?: string })?.code;
      if (code !== "auth/user-not-found") {
        console.error(JSON.stringify({ event: "auth_delete_error", uid: doc.id, code }));
      }
    }
    console.log(JSON.stringify({ event: "account_purged", uid: doc.id, at: now.toDate().toISOString() }));
  }
});

/**
 * Child-safe Socratic AI endpoint ("Ask Kibo") matching WatotoAiEngine's
 * WATOTO_AI_URL contract: POST { kind, subject, stage, locale, promptContext }
 * -> { headline, body }. Uses OPENAI_API_KEY when configured, with a safe
 * deterministic fallback.
 */
export const askKibo = onRequest({ cors: true }, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).json({ error: "Method not allowed" });
    return;
  }

  const kind = String(req.body?.kind ?? "simpler").slice(0, 32);
  const subject = String(req.body?.subject ?? "Learning").slice(0, 64);
  const stage = Math.min(10, Math.max(1, Number(req.body?.stage ?? 1) || 1));
  const localeRaw = String(req.body?.locale ?? "en").toLowerCase();
  const locale = localeRaw === "sw" || localeRaw === "fr" ? localeRaw : "en";
  const promptContext = String(req.body?.promptContext ?? "").slice(0, 160);

  const headlines: Record<string, Record<string, string>> = {
    simpler: {
      en: "💡 Kibo Explains It Simply",
      sw: "💡 Kibo Anaeleza kwa Urahisi",
      fr: "💡 Kibo Explique Simplement",
    },
    clue: {
      en: "🧩 Kibo’s Thinking Clue",
      sw: "🧩 Kidokezo cha Kibo",
      fr: "🧩 L’Indice de Kibo",
    },
    funFact: {
      en: "🌍 Savanna Discovery Fact",
      sw: "🌍 Siri ya Mbuga ya Savanna",
      fr: "🌍 Secret de la Savane",
    },
    trilingualBridge: {
      en: "🗣️ 3-Language Savanna Bridge",
      sw: "🗣️ Daraja la Lugha 3",
      fr: "🗣️ Pont des 3 Langues",
    },
  };

  const headline = headlines[kind]?.[locale] ?? headlines.simpler[locale];
  const apiKey = process.env.OPENAI_API_KEY;

  if (apiKey) {
    try {
      const langName = locale === "sw" ? "Swahili" : locale === "fr" ? "French" : "English";
      const aiRes = await fetch("https://api.openai.com/v1/chat/completions", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${apiKey}`,
        },
        body: JSON.stringify({
          model: process.env.WATOTO_AI_MODEL || "gpt-4o-mini",
          max_tokens: 140,
          temperature: 0.6,
          messages: [
            {
              role: "system",
              content:
                "You are Kibo, a gentle, child-safe Socratic tutor for ages 0-10. " +
                `Reply in ${langName} in 1-2 short, warm sentences. Never give direct test answers for 'clue' mode; ` +
                "never include unsafe topics, URLs, or personal data questions.",
            },
            {
              role: "user",
              content: `Mode: ${kind}. Subject: ${subject}. Stage: ${stage}/10. Context: ${promptContext}`,
            },
          ],
        }),
      });
      if (aiRes.ok) {
        const data = (await aiRes.json()) as {
          choices?: Array<{ message?: { content?: string } }>;
        };
        const text = data.choices?.[0]?.message?.content?.trim();
        if (text) {
          res.status(200).json({ headline, body: text });
          return;
        }
      }
    } catch {
      // Fall through to safe deterministic response.
    }
  }

  const fallback: Record<string, string> = {
    en: `Let's explore ${subject} together one small step at a time! Look closely at the clue and trust your curiosity.`,
    sw: `Hebu tuchunguze ${subject} pamoja hatua moja kwa moja! Angalia kwa makini na tumia udadisi wako.`,
    fr: `Explorons ${subject} ensemble étape par étape ! Observe bien l'indice et fais confiance à ta curiosité.`,
  };
  res.status(200).json({ headline, body: fallback[locale] });
});

/**
 * Teacher / Tutor Classroom sync: upsert a class code's focus subject so joined
 * student devices can pull the same playlist across devices.
 */
export const upsertClassroomFocus = onCall(async (req) => {
  const uid = requireAuth(req);
  const classCode = String(req.data?.classCode ?? "").trim().toUpperCase();
  const focusSubject = String(req.data?.focusSubject ?? "").trim();
  if (!/^[A-Z0-9]{4,12}$/.test(classCode)) {
    throw new HttpsError("invalid-argument", "Valid 4-12 char classCode is required.");
  }
  if (!focusSubject) {
    throw new HttpsError("invalid-argument", "focusSubject is required.");
  }
  await db.collection("classrooms").doc(classCode).set(
    {
      classCode,
      focusSubject,
      ownerUid: uid,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
  return { ok: true, classCode, focusSubject };
});

/**
 * Fetch the current focus subject for a classroom code.
 */
export const fetchClassroomFocus = onCall(async (req) => {
  requireAuth(req);
  const classCode = String(req.data?.classCode ?? "").trim().toUpperCase();
  if (!/^[A-Z0-9]{4,12}$/.test(classCode)) {
    throw new HttpsError("invalid-argument", "Valid 4-12 char classCode is required.");
  }
  const snap = await db.collection("classrooms").doc(classCode).get();
  if (!snap.exists) {
    return { ok: true, classCode, focusSubject: null };
  }
  const data = snap.data() ?? {};
  return {
    ok: true,
    classCode,
    focusSubject: typeof data.focusSubject === "string" ? data.focusSubject : null,
  };
});

/**
 * Sync a child's Savanna Habitat placements and Creative Sandbox gallery items
 * under their authenticated parent account profile.
 */
export const syncChildCreative = onCall(async (req) => {
  const uid = requireAuth(req);
  const profileId = String(req.data?.profileId ?? "").trim();
  if (!profileId) {
    throw new HttpsError("invalid-argument", "profileId is required.");
  }
  const payload: Record<string, unknown> = {
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (Array.isArray(req.data?.habitatItems)) {
    payload.habitatItems = req.data.habitatItems.slice(0, 60);
  }
  if (Array.isArray(req.data?.galleryItems)) {
    payload.galleryItems = req.data.galleryItems.slice(0, 40);
  }
  await db
    .collection("accounts")
    .doc(uid)
    .collection("profiles")
    .doc(profileId)
    .collection("creative")
    .doc("state")
    .set(payload, { merge: true });
  return { ok: true, profileId };
});

/**
 * Record a student check-in for a classroom code (nickname + mastery snapshot, no PII).
 */
export const submitClassroomRosterEntry = onCall(async (req) => {
  const uid = requireAuth(req);
  const classCode = String(req.data?.classCode ?? "").trim().toUpperCase();
  const studentId = String(req.data?.studentId ?? "").trim();
  const nickname = String(req.data?.nickname ?? "").trim().slice(0, 30);
  const completedCount = Number(req.data?.completedCount ?? 0);
  if (!/^[A-Z0-9]{4,12}$/.test(classCode) || !studentId || !nickname) {
    throw new HttpsError("invalid-argument", "classCode, studentId, and nickname are required.");
  }
  await db
    .collection("classrooms")
    .doc(classCode)
    .collection("roster")
    .doc(studentId)
    .set(
      {
        studentId,
        nickname,
        completedCount: Number.isFinite(completedCount) ? completedCount : 0,
        accountUid: uid,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  return { ok: true, classCode, studentId };
});

/**
 * Fetch up to 60 student roster entries for a classroom code.
 */
export const fetchClassroomRoster = onCall(async (req) => {
  requireAuth(req);
  const classCode = String(req.data?.classCode ?? "").trim().toUpperCase();
  if (!/^[A-Z0-9]{4,12}$/.test(classCode)) {
    throw new HttpsError("invalid-argument", "Valid 4-12 char classCode is required.");
  }
  const snap = await db
    .collection("classrooms")
    .doc(classCode)
    .collection("roster")
    .limit(60)
    .get();
  return {
    ok: true,
    classCode,
    roster: snap.docs.map((d) => d.data()),
  };
});

/**
 * Payments (Gate 7). verifyPurchase and the Apple/Google store-notification handlers are
 * implemented in ./payments and re-exported here so they deploy as Cloud Functions.
 * verifyPurchase validates a store receipt and writes the server-only entitlement fields
 * (plan, entitlementExpiry) that clients are forbidden to set (see ../firestore.rules).
 */
export {
  verifyPurchase,
  appleNotifications,
  googleNotifications,
  createCreditCheckoutSession,
  stripeWebhook,
} from "./payments";

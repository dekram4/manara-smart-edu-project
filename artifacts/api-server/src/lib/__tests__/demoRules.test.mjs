/**
 * قيودُ وضع الزائر: الافتراضيُّ نفسُ أرقام التطبيق القديمة، وأي مدخلٍ
 * فاسدٍ يرجع إليه، والأرقامُ محصورة، والقوائمُ من المسموح وحده.
 *
 * التشغيل:
 *   node ./build.mjs && node --test src/lib/__tests__/demoRules.test.mjs
 */

import test from "node:test";
import assert from "node:assert/strict";

let mod;
try {
  mod = await import("../../../dist/lib/demoRules.mjs");
} catch (error) {
  throw new Error(`شغّل node ./build.mjs أولاً. (${error?.message ?? error})`);
}
const { DEFAULT_DEMO_RULES, DEMO_LIMIT_MAX, DEMO_RULES_KEY, sanitizeDemoRules } = mod;

test("المفتاح ثابت والافتراضيّ يطابق أرقام التطبيق السابقة", () => {
  assert.equal(DEMO_RULES_KEY, "smartEdu_demoRules");
  assert.equal(DEFAULT_DEMO_RULES.tracingItems, 4);
  assert.equal(DEFAULT_DEMO_RULES.cinemaVideos, 1);
  assert.equal(DEFAULT_DEMO_RULES.duelQuestions, 3);
  assert.deepEqual(DEFAULT_DEMO_RULES.studyGames, ["slingshot"]);
  assert.deepEqual(DEFAULT_DEMO_RULES.teaserCards, ["meeting", "tutor"]);
  assert.equal(DEFAULT_DEMO_RULES.allSurahs, false);
  assert.deepEqual(DEFAULT_DEMO_RULES.hiddenCards, []);
});

test("إخفاء البطاقات يقبل بطاقات الصفحة وبطاقات الروضة وحدها", () => {
  const rules = sanitizeDemoRules({ hiddenCards: ["chat", "kgworld", "write", "admin", 3] });
  assert.deepEqual(rules.hiddenCards, ["chat", "write", "kgworld"]);
  assert.deepEqual(sanitizeDemoRules({ hiddenCards: "chat" }).hiddenCards, []);
});

test("مدخلٌ فارغٌ أو فاسدٌ يعطي الافتراضيّ", () => {
  for (const raw of [null, undefined, "x", 5, [], {}]) {
    assert.deepEqual(sanitizeDemoRules(raw), { ...DEFAULT_DEMO_RULES, updatedAt: "" });
  }
});

test("الأرقام تُحصر بين 0 والحدّ الأعلى، والنصّ الرقمي يُقبل", () => {
  const rules = sanitizeDemoRules({ cinemaVideos: 5, quizQuestions: -3, chatTexts: 1e9, avatars: "7", duelQuestions: "abc" });
  assert.equal(rules.cinemaVideos, 5);
  assert.equal(rules.quizQuestions, 0);
  assert.equal(rules.chatTexts, DEMO_LIMIT_MAX);
  assert.equal(rules.avatars, 7);
  assert.equal(rules.duelQuestions, DEFAULT_DEMO_RULES.duelQuestions);
});

test("القوائم تقبل المسموح وحده، والقائمة الفارغة تعني لا شيء", () => {
  const rules = sanitizeDemoRules({ studyGames: ["fishing", "hack", "train"], teaserCards: ["chat", "admin"], allSurahs: true });
  assert.deepEqual(rules.studyGames, ["fishing", "train"]);
  assert.deepEqual(rules.teaserCards, ["chat"]);
  assert.equal(rules.allSurahs, true);
  assert.deepEqual(sanitizeDemoRules({ teaserCards: [] }).teaserCards, []);
});

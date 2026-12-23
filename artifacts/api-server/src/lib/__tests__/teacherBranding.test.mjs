/**
 * هويةُ المعلم: ما لم يُرفع يبقى كما هو، والخاناتُ والروابطُ من المسموح وحده،
 * وسجلُّ كل معلمٍ يُعرف بأيٍّ من أسمائه.
 *
 * التشغيل:
 *   node ./build.mjs && node --test src/lib/__tests__/teacherBranding.test.mjs
 */

import test from "node:test";
import assert from "node:assert/strict";

let mod;
try {
  mod = await import("../../../dist/lib/teacherBranding.mjs");
} catch (error) {
  throw new Error(`شغّل node ./build.mjs أولاً. (${error?.message ?? error})`);
}
const {
  BRANDING_KEY, BRANDING_SLOTS, brandingFor, isBrandingSlot,
  sanitizeBrandingList, studentBranding, withSlot,
} = mod;

const URL1 = "https://x.supabase.co/storage/v1/object/public/teacher-branding/a/logo-1.png";
const URL2 = "https://x.supabase.co/storage/v1/object/public/teacher-branding/a/cinema-1.png";

test("المفتاح ثابت، والشعار أوّل الخانات، وبطاقات الرئيسية كلها حاضرة", () => {
  assert.equal(BRANDING_KEY, "smartEdu_teacherBranding");
  assert.equal(BRANDING_SLOTS[0].id, "logo");
  for (const id of ["lesson", "cinema", "games", "quiz", "kgworld", "write"]) {
    assert.ok(isBrandingSlot(id), id);
  }
  assert.equal(isBrandingSlot("admin"), false);
  assert.equal(isBrandingSlot(3), false);
});

test("بلا سجلٍّ: لا شعار ولا صور — التطبيق يبقى على صوره", () => {
  assert.deepEqual(studentBranding(null), { logo: null, cards: {}, names: {}, updatedAt: null });
  for (const raw of [null, undefined, "x", 5, {}, [null, 3, {}]]) {
    assert.deepEqual(sanitizeBrandingList(raw), []);
  }
});

test("الخانات المجهولة والروابط غير https تسقط", () => {
  const [one] = sanitizeBrandingList([{
    teacherId: "teacher_1",
    images: { logo: URL1, hack: URL2, cinema: "javascript:alert(1)", quiz: "http://a/b.png", games: URL2 },
  }]);
  assert.deepEqual(one.images, { logo: URL1, games: URL2 });
});

test("وضعُ صورة ثم إزالتها يعيد المعلم بلا سجل، ولا يمسّ غيره", () => {
  let list = withSlot([], "teacher_1", "logo", URL1, "t1");
  list = withSlot(list, "teacher_2", "cinema", URL2, "t2");
  list = withSlot(list, "teacher_1", "cinema", URL2, "t3");
  assert.equal(list.length, 2);
  const t1 = list.find((b) => b.teacherId === "teacher_1");
  assert.deepEqual(t1.images, { logo: URL1, cinema: URL2 });
  list = withSlot(list, "teacher_1", "logo", null);
  list = withSlot(list, "teacher_1", "cinema", null);
  assert.deepEqual(list.map((b) => b.teacherId), ["teacher_2"]);
});

test("سجلّ المعلم يُعرف بأيٍّ من أسمائه، وما يصل التطبيق يفصل الشعار عن البطاقات", () => {
  const list = withSlot(withSlot([], "Teacher_1", "logo", URL1), "Teacher_1", "cinema", URL2);
  assert.equal(brandingFor(list, new Set(["someone"])), null);
  const found = brandingFor(list, new Set(["teacher_1", "داود"]));
  assert.ok(found);
  const out = studentBranding(found);
  assert.equal(out.logo, URL1);
  assert.deepEqual(out.cards, { cinema: URL2 });
});

test("اسم البطاقة: يُوضع ويُرفع، ولا اسم للشعار، والسجلّ يبقى ما دام فيه صورة أو اسم", () => {
  const { withName, cleanCardName, BRANDING_NAME_MAX } = mod;
  let list = withName([], "teacher_1", "cinema", "  سينما\nالروضة  ", "t1");
  assert.deepEqual(list[0].names, { cinema: "سينما الروضة" });
  assert.deepEqual(list[0].images, {});
  assert.deepEqual(studentBranding(list[0]).names, { cinema: "سينما الروضة" });

  assert.deepEqual(withName([], "teacher_1", "logo", "شعار", "t1"), []);
  assert.equal(cleanCardName("   "), null);
  assert.equal(Array.from(cleanCardName("ب".repeat(99))).length, BRANDING_NAME_MAX);

  list = withSlot(list, "teacher_1", "cinema", URL2, "t2");
  list = withName(list, "teacher_1", "cinema", "", "t3");
  assert.equal(list.length, 1);
  assert.equal(list[0].names, undefined);
  assert.equal(list[0].images.cinema, URL2);
  assert.deepEqual(withSlot(list, "teacher_1", "cinema", null, "t4"), []);
});

test("الأسماء المحفوظة تُنقّى: لا خانات مجهولة ولا اسم للشعار", () => {
  const [one] = sanitizeBrandingList([
    { teacherId: "t", images: {}, names: { cinema: "سينما", logo: "x", nope: "y", quiz: 5 } },
  ]);
  assert.deepEqual(one.names, { cinema: "سينما" });
  assert.deepEqual(studentBranding(null).names, {});
});

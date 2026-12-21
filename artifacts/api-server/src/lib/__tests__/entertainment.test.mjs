/**
 * «الترفيه والألعاب»: قواعدُ اللعبة، ومن يراها، وحمايةُ مساراتها عبر HTTP.
 *
 * التشغيل: node ./build.mjs && node --test src/lib/__tests__/entertainment.test.mjs
 */

import test from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

const games = await import(process.env.ENTERTAINMENT_MODULE ?? "../../../dist/lib/entertainment.mjs");

const teachers = [
  { id: "t1", name: "أ. سارة" },
  { id: "t2", name: "أ. نورة" },
];
let counter = 0;
const options = (extra = {}) => ({ newId: () => `g${++counter}`, now: "2026-10-19T10:00:00.000Z", teachers, ...extra });
const valid = { title: "مغامرة الكسور", description: "لعبة قصيرة", embedUrl: "https://example.com/game/", teacherId: "t1" };

// ── الحفظ ────────────────────────────────────────────────────────────────

test("لعبةٌ صالحة: اسمُ المعلم من سجلّه لا من الطلب، ومفعّلةٌ افتراضياً", () => {
  const built = games.buildGame({ ...valid, teacherName: "اسمٌ مزوّر" }, options());
  assert.equal(built.ok, true);
  assert.equal(built.game.teacherId, "t1");
  assert.equal(built.game.teacherName, "أ. سارة");
  assert.equal(built.game.isActive, true);
  assert.equal(built.game.createdAt, "2026-10-19T10:00:00.000Z");
});

test("المعلمُ إلزاميّ، ويجب أن يكون مسجّلاً", () => {
  assert.equal(games.buildGame({ ...valid, teacherId: "" }, options()).ok, false);
  const ghost = games.buildGame({ ...valid, teacherId: "t9" }, options());
  assert.equal(ghost.ok, false);
  assert.equal(ghost.status, 400);
});

test("العنوانُ والرابطُ إلزاميّان، والرابطُ http(s) أو صفحةُ وكيل الألعاب فقط", () => {
  assert.equal(games.buildGame({ ...valid, title: " " }, options()).ok, false);
  assert.equal(games.buildGame({ ...valid, embedUrl: "" }, options()).ok, false);
  for (const bad of ["javascript:alert(1)", "data:text/html,x", "//evil.com/x", "/api/media/x", "ftp://x.com/g", "https://", "https://a.com/x y"]) {
    assert.equal(games.isSafeGameUrl(bad), false, bad);
  }
  for (const good of ["https://html5.gamedistribution.com/abc/", "http://games.example.com/play", "/api/game-embed/d4a3629101574bc39bd8f9d1888ca58e/index.html"]) {
    assert.equal(games.isSafeGameUrl(good), true, good);
  }
});

test("مسارُ وكيل الألعاب يُقبل بأيّ شكلٍ يُلصق، ويُحفظ بصيغةٍ واحدة", () => {
  // كان النموذجُ يطلب رابطاً خارجياً، والخادمُ يقبل شكلاً واحداً بعينه.
  const id = "a9afce108d824d6f838218dd87aa2ef4";
  for (const pasted of [
    `/api/game-embed/${id}/index.html`,
    `/api/game-embed/${id}/`,
    `/api/game-embed/${id}`,
    `api/game-embed/${id}/index.html`,
    `  /api/game-embed/${id.toUpperCase()}/index.html  `,
    `https://manara-aiedu.com/api/game-embed/${id}/index.html`,
  ]) {
    assert.equal(games.isSafeGameUrl(pasted), true, pasted);
    const built = games.buildGame({ ...valid, embedUrl: pasted }, options());
    assert.equal(built.ok, true, pasted);
    assert.equal(built.game.embedUrl, `/api/game-embed/${id}/index.html`, pasted);
  }
  // وما ليس معرّفاً صحيحاً، أو مسارٌ آخر تحته، يبقى مرفوضاً.
  for (const bad of [
    "/api/game-embed/xyz/index.html",
    `/api/game-embed/${id}/../../media/x`,
    `/api/game-embed/${id}/game.js`,
    `/api/game-embed/${id}0/index.html`,
    "api/other/x",
  ]) {
    assert.equal(games.isSafeGameUrl(bad), false, bad);
    assert.equal(games.buildGame({ ...valid, embedUrl: bad }, options()).ok, false, bad);
  }
});

test("التعديلُ يُبقي المعرّفَ وتاريخَ الإنشاء، ويقبل التعطيل", () => {
  const first = games.buildGame(valid, options()).game;
  const edited = games.buildGame(
    { ...valid, title: "جديد", teacherId: "t2", isActive: false },
    options({ existing: first, now: "2026-10-20T00:00:00.000Z" }),
  );
  assert.equal(edited.ok, true);
  assert.equal(edited.game.id, first.id);
  assert.equal(edited.game.createdAt, first.createdAt);
  assert.equal(edited.game.updatedAt, "2026-10-20T00:00:00.000Z");
  assert.equal(edited.game.teacherName, "أ. نورة");
  assert.equal(edited.game.isActive, false);
  // وتعديلٌ بلا isActive لا يُعيد تفعيل لعبةٍ معطّلة.
  const again = games.buildGame({ ...valid }, options({ existing: edited.game }));
  assert.equal(again.game.isActive, false);
});

// ── من يراها ────────────────────────────────────────────────────────────

test("لا يراها إلا طلابُ معلّمها، وما دامت مفعّلة", () => {
  const game = games.buildGame(valid, options()).game;
  assert.equal(games.isVisibleToStudent(game, new Set(["t1"])), true);
  assert.equal(games.isVisibleToStudent(game, new Set(["t2"])), false);
  assert.equal(games.isVisibleToStudent(game, new Set()), false);
  assert.equal(games.isVisibleToStudent({ ...game, isActive: false }, new Set(["t1"])), false);
  assert.equal(games.isVisibleToStudent({ ...game, teacherId: "" }, new Set([""])), false);
});

test("للطالب بصيغة فهرس الألعاب، بلا معلّمٍ ولا حالة", () => {
  const game = games.buildGame(valid, options()).game;
  const out = games.studentGame(game);
  assert.equal(out.url, valid.embedUrl);
  assert.equal(out.title, valid.title);
  assert.equal(out.subtitle, valid.description);
  assert.ok(String(out.id).startsWith("teacher-game-"));
  assert.equal("teacherId" in out, false);
  assert.equal("isActive" in out, false);
});

test("الجدولُ و app_kv: ذهابٌ وإياب، بلا تكرار، والأقدمُ أولاً", () => {
  const a = { ...games.buildGame(valid, options({ now: "2026-10-02T00:00:00.000Z" })).game };
  const b = { ...games.buildGame(valid, options({ now: "2026-10-01T00:00:00.000Z" })).game };
  assert.deepEqual(games.fromTableRow(games.toTableRow(a)), a);
  assert.deepEqual(games.fromKvRecord(games.toKvRecord(b)), b);
  const staleA = { ...a, title: "قديم" };
  const merged = games.mergeGames([a], [staleA, b]);
  assert.deepEqual(merged.map((g) => g.id), [b.id, a.id]);
  assert.equal(merged[1].title, a.title, "نسخةُ الجدول تغلب نسخةَ app_kv");
  assert.equal(games.fromTableRow({ id: "x", embed_url: "https://a.com", is_active: "false" }).isActive, false);
});

// ── ألعابُ الفهرس الأساسية ──────────────────────────────────────────────

const catalog = [
  { id: "a".repeat(32), title: "صراع الأذكياء", subtitle: "أ", orientation: "any", width: null, height: null },
  { id: "b".repeat(32), title: "عاصفة المعرفة", subtitle: "ب", orientation: "landscape", width: 1280, height: 720 },
];
const builtinA = `builtin-${"a".repeat(32)}`;

test("الأساسيةُ تظهر في الشاشة بأصلها: لكل الطلاب، مفعّلة، برابط وكيل الخادم", () => {
  const defaults = games.builtinDefaults(catalog);
  assert.deepEqual(defaults.map((g) => g.id), [builtinA, `builtin-${"b".repeat(32)}`]);
  assert.equal(defaults[0].teacherId, "");
  assert.equal(defaults[0].isActive, true);
  assert.equal(defaults[0].embedUrl, `/api/game-embed/${"a".repeat(32)}/index.html`);
  assert.equal(games.adminGame(defaults[0]).builtin, true);
  // وبلا تعديلات: الفهرسُ العامّ كما هو.
  assert.deepEqual(games.publicCatalog(catalog, []).map((g) => g.id), catalog.map((g) => g.id));
});

test("تعديلُ الأساسية: يبقى رابطُها، ويجوز أن تبقى لكل الطلاب", () => {
  const [base] = games.builtinDefaults(catalog);
  const edited = games.buildGame(
    { title: "اسمٌ جديد", description: "وصف", embedUrl: "https://evil.example/", teacherId: "" },
    options({ existing: base }),
  );
  assert.equal(edited.ok, true);
  assert.equal(edited.game.id, builtinA);
  assert.equal(edited.game.embedUrl, base.embedUrl, "الرابطُ لا يُستبدل");
  assert.equal(edited.game.teacherId, "");
  const catalogNow = games.publicCatalog(catalog, [edited.game]);
  assert.equal(catalogNow[0].title, "اسمٌ جديد");
  assert.equal(catalogNow[0].subtitle, "وصف");
  assert.equal(catalogNow[1].orientation, "landscape", "بقيّةُ صفاتها من الفهرس");
});

test("إخفاءُ الأساسية أو إسنادُها لمعلّم يُخرجها من الفهرس العامّ إلى طلاب معلّمها", () => {
  const [base] = games.builtinDefaults(catalog);
  const hidden = games.buildGame({ title: base.title, isActive: false }, options({ existing: base })).game;
  assert.deepEqual(games.publicCatalog(catalog, [hidden]).map((g) => g.id), ["b".repeat(32)]);

  const assigned = games.buildGame({ title: base.title, teacherId: "t2" }, options({ existing: base })).game;
  assert.equal(assigned.teacherName, "أ. نورة");
  assert.deepEqual(games.publicCatalog(catalog, [assigned]).map((g) => g.id), ["b".repeat(32)]);
  const [applied] = games.applyBuiltinOverrides(games.builtinDefaults(catalog), [assigned]);
  assert.equal(games.isVisibleToStudent(applied, new Set(["t2"])), true);
  assert.equal(games.isVisibleToStudent(applied, new Set(["t1"])), false);
});

test("والمضافةُ تبقى لمعلّمٍ إلزاماً — «لكل الطلاب» للأساسية وحدها", () => {
  assert.equal(games.buildGame({ ...valid, teacherId: "" }, options()).ok, false);
});

// ── عزل المعلم في مفاتيح app_kv ─────────────────────────────────────────

const scope = await import(process.env.TEACHER_SCOPE_MODULE ?? "../../../dist/lib/teacherScope.mjs");

test("الشجرة: إعداداتُ المعلم وقوالبُ المشرف — لا إعدادَ معلّمٍ آخر ولا بلا مالك", () => {
  const tree = [
    { grade: "الصف الرابع", createdBy: "t1", subjects: [{ subject: "الرياضيات", terms: [{ term: "الأول", units: ["الأعداد"] }] }] },
    { grade: "الصف الخامس", teacherId: "t2", subjects: [{ subject: "العلوم", terms: [{ term: "الثاني", units: ["المادة"] }] }] },
    { grade: "قالب", createdBy: "admin", subjects: [{ subject: "لغتي", terms: [] }] },
    { grade: "بلا مالك", subjects: [] },
  ];
  const mine = new Set(["t1"]);
  const scoped = scope.scopeKvForTeacher("smartEdu_hierarchicalConfigs", tree, mine, tree);
  assert.deepEqual(scoped.map((c) => c.grade), ["الصف الرابع", "قالب"]);
  // والقوائمُ المسطّحة من شجرته وحدها — لا من القالب ولا من غيره.
  assert.deepEqual(scope.scopeKvForTeacher("smartEdu_grades", ["الصف الخامس", "قالب"], mine, tree), ["الصف الرابع"]);
  assert.deepEqual(scope.scopeKvForTeacher("smartEdu_subjects", ["العلوم"], mine, tree), ["الرياضيات"]);
  assert.deepEqual(scope.scopeKvForTeacher("smartEdu_terms", [], mine, tree), ["الأول"]);
  assert.deepEqual(scope.scopeKvForTeacher("smartEdu_units", [], mine, tree), ["الأعداد"]);
});

test("السجلّاتُ بمالك: ما يملكه المعلم وحده، وبقيّةُ المفاتيح كما هي", () => {
  const notifications = [{ id: 1, teacherId: "t1" }, { id: 2, teacherId: "t2" }, { id: 3 }];
  assert.deepEqual(
    scope.scopeKvForTeacher("smartEdu_videoNotifications", notifications, new Set(["t1"]), []).map((n) => n.id),
    [1],
  );
  assert.deepEqual(scope.scopeKvForTeacher("smartEdu_deletedLessons", ["x"], new Set(["t1"]), []), ["x"]);
  // والتسويةُ العربية نفسُها التي في الجسر: «سارة» و«ساره» مالكٌ واحد.
  assert.equal(scope.normalizeOwner("  سارة "), scope.normalizeOwner("ساره"));
});

test("مدخلاتُ المعلم بأيّ اسمٍ له تصل مختومةً بمعرّفه، ومكرّرُ الصفّ يُدمج بلا فقد", () => {
  const kg = "روضة منارة المعرفة";
  const tree = [
    // ‏القرآنُ تحت مدخلٍ مالكُه اسمُ المعلم، والمادّةُ الجديدة تحت معرّفه.
    { grade: kg, createdBy: "داود سيد اكرام", subjects: [
      { subject: "القرآن الكريم", terms: [{ term: "حفظ", units: ["جزء عم"], lessons: { "جزء عم": ["الفاتحة"] } }] },
    ] },
    { grade: kg, teacherId: "t_dawood", subjects: [
      { subject: "القاعدة النورانية", terms: [] },
      { subject: "القرآن الكريم", terms: [{ term: "حفظ", units: ["جزء عم", "جزء تبارك"], lessons: { "جزء عم": ["الناس"] } }] },
    ] },
    // ‏‎`teacher_id` فارغ: الويب (`??`) لا ينسبه لأحد، والخادم (`||`) ينسبه للمعلم.
    { grade: "الصف الأول", teacher_id: "", createdBy: "dawood", subjects: [] },
    { grade: kg, createdBy: "t_other", subjects: [{ subject: "العلوم", terms: [] }] },
    { grade: "قالب", createdBy: "admin", subjects: [] },
  ];
  const me = new Set(["t_dawood", "dawood", scope.normalizeOwner("داود سيد اكرام")]);
  const out = scope.scopeKvForTeacher("smartEdu_hierarchicalConfigs", tree, me, tree, "t_dawood");

  assert.deepEqual(out.map((c) => c.grade), [kg, "الصف الأول", "قالب"], "مدخلٌ واحد للروضة، ولا شيء لمعلّمٍ آخر");
  const home = out[0];
  assert.equal(home.teacher_id, "t_dawood");
  assert.equal(home.createdBy, "t_dawood");
  assert.equal(home.teacherId, undefined, "لا يُضاف حقلٌ لم يكن");
  assert.deepEqual(home.subjects.map((s) => s.subject), ["القرآن الكريم", "القاعدة النورانية"]);
  assert.deepEqual(home.subjects[0].terms, [
    { term: "حفظ", units: ["جزء عم", "جزء تبارك"], lessons: { "جزء عم": ["الفاتحة", "الناس"] } },
  ]);
  assert.equal(out[1].teacher_id, "t_dawood");
  assert.equal(out[1].createdBy, "t_dawood");
  assert.equal(out[2].createdBy, "admin", "القالبُ كما هو");
  // ‏الأصلُ لا يُمسّ.
  assert.equal(tree[0].createdBy, "داود سيد اكرام");
  assert.equal(tree[1].subjects.length, 2);
  // ‏وبلا معرّفٍ يبقى السلوكُ القديم.
  assert.equal(scope.scopeKvForTeacher("smartEdu_hierarchicalConfigs", tree, me, tree).length, 4);
  // ‏ومرّةً ثانية: لا تغيير.
  assert.deepEqual(scope.canonicalTeacherConfigs(out, me, "t_dawood"), out);
});

// ── الحماية عبر HTTP ─────────────────────────────────────────────────────

const PORT = 43000 + Math.floor(Math.random() * 2000);
const BASE = `http://127.0.0.1:${PORT}`;
const entry = fileURLToPath(new URL("../../../dist/index.mjs", import.meta.url));
const server = spawn(process.execPath, [entry], {
  env: {
    PATH: process.env.PATH,
    SYSTEMROOT: process.env.SYSTEMROOT,
    PORT: String(PORT),
    NODE_ENV: "test",
    LOG_LEVEL: "silent",
    SESSION_SECRET: "test-session-secret-not-real",
    ADMIN_USERNAME: "admin-test",
    ADMIN_PASSWORD: "admin-pass-test",
  },
  stdio: "ignore",
});
test.after(() => server.kill());

async function ready() {
  for (let i = 0; i < 100; i += 1) {
    try {
      if ((await fetch(`${BASE}/api/healthz`)).ok) return;
    } catch {
      // ما زال يقلع
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error("server did not start");
}

test("مساراتُ الإدارة للمشرف وحده، ومسارُ الطالب بجلسته", async () => {
  await ready();
  const json = { "Content-Type": "application/json" };
  const calls = [
    ["GET", "/api/entertainment"],
    ["POST", "/api/entertainment"],
    ["PUT", "/api/entertainment/g1"],
    ["DELETE", "/api/entertainment/g1"],
    ["GET", "/api/student/entertainment"],
  ];
  for (const [method, path] of calls) {
    const r = await fetch(`${BASE}${path}`, { method, headers: json, body: method === "GET" || method === "DELETE" ? undefined : JSON.stringify(valid) });
    assert.equal(r.status, 401, `${method} ${path}`);
  }
});

test("الفهرسُ العامّ بلا قاعدة بيانات: الألعابُ الأساسية بأصلها", async () => {
  await ready();
  const r = await fetch(`${BASE}/api/game-catalog`);
  assert.equal(r.status, 200);
  const body = await r.json();
  assert.equal(body.games.length, 6);
  for (const game of body.games) assert.match(game.url, /^\/api\/game-embed\/[a-f0-9]{32}\/index\.html$/);
});

test("ألعابُ الزائر: مسارٌ للقراءة بلا جلسة، للمعلّم الثابت وحده، ولا كتابةَ منه", async () => {
  await ready();
  // ‏بلا قاعدة بيانات: لا يطلب جلسة (ليس 401)، ويُبلغ بغياب المخزن.
  const r = await fetch(`${BASE}/api/demo/entertainment?teacherId=t2`);
  assert.notEqual(r.status, 401);
  assert.notEqual(r.status, 403);
  for (const method of ["POST", "PUT", "DELETE"]) {
    const w = await fetch(`${BASE}/api/demo/entertainment`, { method });
    assert.ok([404, 405].includes(w.status), `${method} → ${w.status}`);
  }
});

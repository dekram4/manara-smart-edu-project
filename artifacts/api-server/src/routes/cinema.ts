import crypto from "node:crypto";
import { Router, type Request, type Response } from "express";
import rateLimit from "express-rate-limit";
import { getContentActor } from "../middleware/adminAuth";
import { requireStudentSession } from "../middleware/studentAuth";
import { forwardedClientKey } from "../middleware/rateLimiter";
import { logger } from "../lib/logger";
import type { StudentActor } from "../lib/studentAccess";
import {
  buildCinemaVideo,
  describeSupabaseFailure,
  fromLegacyRecord,
  fromTableRow,
  isManagedBy,
  scopeKey,
  isVisibleToStudent,
  mergeCinemaVideos,
  publicCinemaVideo,
  writeCinemaRow,
  type CinemaVideo,
} from "../lib/cinema";
import {
  asRecords,
  listTeachers,
  readKv,
  rest,
  storeConfig,
  SupabaseRestError,
  teacherIdentities,
  writeKv,
  type StoreConfig,
} from "../lib/supabaseStore";
import { isCardOpenForStudent } from "./cardPermissions";

/**
 * سينما منارة: إدارتها من لوحة المعلم والمشرف، وعرضها للطالب.
 *
 * ── الجدولُ وحده للحفظ ──
 * الإضافةُ والتعديلُ والحذفُ على `public.cinema_videos` مباشرةً. كان الحفظ
 * يرتدّ بصمتٍ إلى `app_kv/smartEdu_videos` حين يرفض Supabase الصفّ — وكان
 * يرفضه لأن الكود يرسل أعمدةً (`source_type`، `description`…) ليست في
 * جدولٍ أُنشئ بأعمدته الأساسية وحدها — فظهر «الجدول لم يُنشأ بعد» والجدولُ
 * موجود. الآن يُرسل الأعمدةَ الأساسية دائماً والإضافيةَ إن وُجدت، وأيُّ فشلٍ
 * آخر يصل اللوحةَ برسالة Supabase نفسها.
 *
 * والفيديوهات القديمة في `app_kv` تُقرأ (للعرض) حتى تُعدَّل فتنتقل إلى
 * الجدول، أو تُحذف. ولا يُكتب فيها فيديو جديد.
 */
const router = Router();

const TABLE = "cinema_videos";
const VIDEO_KEY = "smartEdu_videos";
const DELETED_VIDEO_KEY = "smartEdu_deletedVideos";

const RATE_LIMIT_SHARED = {
  windowMs: 60_000,
  standardHeaders: "draft-8" as const,
  legacyHeaders: false,
  keyGenerator: (req: Request) => forwardedClientKey(req),
  message: { error: "تجاوزت الحد المسموح به من الطلبات. يرجى الانتظار دقيقة." },
};
const cinemaReadLimit = rateLimit({ ...RATE_LIMIT_SHARED, limit: 120 });
const cinemaWriteLimit = rateLimit({ ...RATE_LIMIT_SHARED, limit: 30 });

/** سببُ الفشل كما قاله Supabase، مقروءاً — للمعلم والمشرف وحدهما. */
function failureDetail(error: unknown): string {
  if (error instanceof SupabaseRestError) return describeSupabaseFailure(error.body, error.status);
  return error instanceof Error ? error.message.slice(0, 300) : "";
}

/** أعمدةٌ إضافية عرفنا أن الجدول لا يحملها: لا تُرسل ثانيةً. */
const absentColumns = new Set<string>();

function text(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

async function readDeletedIds(config: StoreConfig): Promise<string[]> {
  const value = await readKv(config, DELETED_VIDEO_KEY);
  return Array.isArray(value) ? value.map(text).filter(Boolean) : [];
}

async function readLegacyVideos(config: StoreConfig): Promise<CinemaVideo[]> {
  return asRecords(await readKv(config, VIDEO_KEY))
    .map(fromLegacyRecord)
    .filter((video): video is CinemaVideo => Boolean(video));
}

/**
 * كلُّ فيديوهات السينما: صفوفُ `cinema_videos` (SELECT)، ومعها القديمةُ في
 * `app_kv` حتى تُنقل — بلا المحذوف. وفشلُ قراءة الجدول يُرمى لا يُبتلع.
 * والترتيبُ هنا لا في الطلب: جدولٌ بلا `created_at` يُقرأ أيضاً.
 */
async function loadCinemaVideos(
  config: StoreConfig,
): Promise<{ videos: CinemaVideo[]; storage: "table" }> {
  const [legacy, deleted, rows] = await Promise.all([
    readLegacyVideos(config).catch(() => [] as CinemaVideo[]),
    readDeletedIds(config).catch(() => [] as string[]),
    rest(config, `${TABLE}?select=*&limit=5000`),
  ]);
  const table = asRecords(rows)
    .map(fromTableRow)
    .filter((video): video is CinemaVideo => Boolean(video));
  return { videos: mergeCinemaVideos(table, legacy, deleted), storage: "table" };
}

async function removeFromLegacy(config: StoreConfig, id: string): Promise<void> {
  const records = asRecords(await readKv(config, VIDEO_KEY));
  const kept = records.filter((record) => text(record.id) !== id);
  if (kept.length !== records.length) await writeKv(config, VIDEO_KEY, kept);
}

/** يضيف شاهدَ حذفٍ لمعرّفٍ قديم: نسخةُ متصفّحٍ أو تطبيقٍ قديم لا تُعيده. */
async function tombstone(config: StoreConfig, id: string): Promise<void> {
  const deleted = await readDeletedIds(config);
  if (!deleted.includes(id)) await writeKv(config, DELETED_VIDEO_KEY, [...deleted, id]);
}

/**
 * يكتب الفيديو صفّاً في `cinema_videos` (INSERT، أو UPDATE لمعرّفٍ موجود)
 * ويعيده كما حُفظ.
 *
 * عمودٌ إضافيٌّ لا يحمله الجدول يُسقط من الصفّ ويُعاد الطلب؛ وفيديو قديمٌ
 * معرّفُه نصٌّ في جدولٍ معرّفُه uuid يأخذ معرّفاً جديداً. وما سوى ذلك —
 * صلاحياتُ RLS، أو عمودٌ أساسيٌّ ناقص — يُرمى برسالة Supabase.
 */
async function saveCinemaVideo(config: StoreConfig, video: CinemaVideo): Promise<CinemaVideo> {
  const saved = await writeCinemaRow(
    video,
    async (row, upsert) => {
      await rest(config, upsert ? `${TABLE}?on_conflict=id` : TABLE, {
        method: "POST",
        headers: { Prefer: upsert ? "resolution=merge-duplicates,return=minimal" : "return=minimal" },
        body: JSON.stringify(row),
      });
    },
    {
      absentColumns,
      newId: () => crypto.randomUUID(),
      isFailure: (error) => (error instanceof SupabaseRestError ? { status: error.status, body: error.body } : null),
    },
  );
  // فيديو قديم عُدّل: صار صفّاً في الجدول، فلا تبقى نسختُه القديمة تُقرأ.
  if (video.legacy) {
    await removeFromLegacy(config, video.id);
    if (saved.id !== video.id) await tombstone(config, video.id);
  }
  return saved;
}

/** يحذف الفيديو من `cinema_videos` (DELETE)، أو نسختَه القديمة من `app_kv`. */
async function deleteCinemaVideo(config: StoreConfig, video: CinemaVideo): Promise<void> {
  const id = video.id;
  if (!video.legacy) {
    await rest(config, `${TABLE}?id=eq.${encodeURIComponent(id)}`, {
      method: "DELETE",
      headers: { Prefer: "return=minimal" },
    });
  }
  await removeFromLegacy(config, id);
  // شاهدُ الحذف: نسخةُ متصفّحٍ قديمة أو تطبيقٌ قديم لا يُعيد الفيديو.
  await tombstone(config, id);
}

// ── لوحة المعلم والمشرف ─────────────────────────────────────────────────

router.use("/cinema", cinemaReadLimit);

router.get("/cinema/videos", async (req: Request, res: Response) => {
  const actor = getContentActor(req);
  if (!actor) {
    res.status(401).json({ error: "يجب تسجيل الدخول كمعلم أو مشرف" });
    return;
  }
  const config = storeConfig();
  if (!config) {
    res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
    return;
  }
  try {
    const identities = actor.role === "teacher"
      ? await teacherIdentities(config, actor.teacherId)
      : new Set<string>();
    const { videos, storage } = await loadCinemaVideos(config);
    const teachers = actor.role === "admin" ? await listTeachers(config) : [];
    res.json({
      storage,
      teachers,
      videos: videos
        .filter((video) => isManagedBy(video, actor, identities))
        .map(publicCinemaVideo),
    });
  } catch (error) {
    logger.error({ err: error }, "[cinema] list failed");
    res.status(502).json({ error: "تعذر قراءة جدول cinema_videos", detail: failureDetail(error) });
  }
});

router.post("/cinema/videos", cinemaWriteLimit, async (req: Request, res: Response) => {
  const actor = getContentActor(req);
  if (!actor) {
    res.status(401).json({ error: "يجب تسجيل الدخول كمعلم أو مشرف" });
    return;
  }
  const config = storeConfig();
  if (!config) {
    res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
    return;
  }
  const body = (req.body && typeof req.body === "object" ? req.body : {}) as Record<string, unknown>;
  try {
    const identities = actor.role === "teacher"
      ? await teacherIdentities(config, actor.teacherId)
      : new Set<string>();
    const requestedId = text(body.id);
    let existing: CinemaVideo | null = null;
    if (requestedId) {
      const { videos } = await loadCinemaVideos(config);
      existing = videos.find((video) => video.id === requestedId) ?? null;
      if (existing && !isManagedBy(existing, actor, identities)) {
        res.status(403).json({ error: "لا يمكن تعديل فيديو يخص معلمًا آخر" });
        return;
      }
    }
    const built = buildCinemaVideo(body, actor, {
      newId: () => crypto.randomUUID(),
      existing,
      actorIdentities: identities,
    });
    if (!built.ok) {
      res.status(built.status).json({ error: built.error });
      return;
    }
    const saved = await saveCinemaVideo(config, built.video);
    res.status(existing ? 200 : 201).json({ storage: "table", video: publicCinemaVideo(saved) });
  } catch (error) {
    logger.error({ err: error }, "[cinema] save failed");
    res.status(502).json({ error: "تعذر حفظ فيديو السينما في جدول cinema_videos", detail: failureDetail(error) });
  }
});

router.delete("/cinema/videos/:id", cinemaWriteLimit, async (req: Request, res: Response) => {
  const actor = getContentActor(req);
  if (!actor) {
    res.status(401).json({ error: "يجب تسجيل الدخول كمعلم أو مشرف" });
    return;
  }
  const config = storeConfig();
  if (!config) {
    res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
    return;
  }
  const id = text(req.params.id);
  if (!id || id.length > 200) {
    res.status(400).json({ error: "معرّف الفيديو غير صالح" });
    return;
  }
  try {
    const identities = actor.role === "teacher"
      ? await teacherIdentities(config, actor.teacherId)
      : new Set<string>();
    const { videos } = await loadCinemaVideos(config);
    const video = videos.find((item) => item.id === id);
    if (!video) {
      res.status(204).end();
      return;
    }
    if (!isManagedBy(video, actor, identities)) {
      res.status(403).json({ error: "لا يمكن حذف فيديو يخص معلمًا آخر" });
      return;
    }
    await deleteCinemaVideo(config, video);
    res.status(204).end();
  } catch (error) {
    logger.error({ err: error }, "[cinema] delete failed");
    res.status(502).json({ error: "تعذر حذف فيديو السينما من جدول cinema_videos", detail: failureDetail(error) });
  }
});

// ── تطبيق الطالب ─────────────────────────────────────────────────────────

/**
 * الأقدمُ أولاً: التطبيقُ يفتح الفيديوهات بالموضع (كل 5 جواهر تفتح التالي).
 *
 * كانت الأحدثُ أولاً، فإذا أضاف المعلم فيديو صار في الموضع الأول وأزاح ما
 * قبله: فيديو فتحه الطالبُ بجواهره يعود مقفلاً. والأقدمُ أولاً يجعل الجديدَ
 * آخرَ القائمة، فلا يتغيّر ما فُتح.
 */
function orderForUnlocking(videos: CinemaVideo[]): CinemaVideo[] {
  return [...videos].sort((a, b) =>
    (a.createdAt || "").localeCompare(b.createdAt || ""),
  );
}

/**
 * فيديوهات صفّ الطالب من معلّمه — أيّاً كانت المادة أو الدرس المفتوح.
 *
 * الصفّ والمعلم من سجلّ الطالب على الخادم لا من الطلب: لا يطلب طالبٌ
 * فيديوهات صفٍّ آخر بتغيير معامل.
 */
router.get(
  "/student/cinema",
  cinemaReadLimit,
  requireStudentSession,
  async (_req: Request, res: Response) => {
    const student = res.locals.student as StudentActor;
    const config = storeConfig();
    if (!config) {
      res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
      return;
    }
    try {
      const identities = await teacherIdentities(config, student.teacherId);
      if (!(await isCardOpenForStudent(config, student, identities, "cinema"))) {
        res.status(403).json({
          error: "عذراً، ليس لديك صلاحية لهذه البطاقة، يرجى مراجعة المشرف أو المعلم",
          code: "card_locked",
        });
        return;
      }
      const { videos } = await loadCinemaVideos(config);
      res.json({
        grade: student.grade,
        videos: orderForUnlocking(
          videos.filter((video) => isVisibleToStudent(video, {
            grade: student.grade,
            teacherIdentities: identities,
          })),
        ).map(publicCinemaVideo),
      });
    } catch (error) {
      logger.error({ err: error }, "[cinema] student list failed");
      res.status(502).json({ error: "تعذر تحميل فيديوهات السينما", detail: failureDetail(error) });
    }
  },
);

/**
 * ينسخ فيديوهات سينما معلّمٍ إلى معلّمٍ آخر — للمشرف وحده.
 *
 * يُستدعى من «نسخ الإعدادات الأكاديمية» حين يُطلب نسخُ المحتوى: الفيديو
 * يُسند إلى معلّمٍ واحد ويراه طلابُه، فكان المعلم المنسوخُ إليه بلا سينما.
 * كل نسخة فيديوٌ جديدٌ بمعرّفه، وما عند المستهدف بالرابط والصفّ نفسيهما لا يتكرّر.
 */
router.post("/cinema/videos/copy", cinemaWriteLimit, async (req: Request, res: Response) => {
  const actor = getContentActor(req);
  if (!actor || actor.role !== "admin") {
    res.status(401).json({ error: "نسخ السينما للمشرف وحده" });
    return;
  }
  const config = storeConfig();
  if (!config) {
    res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
    return;
  }
  const sourceId = text(req.body?.sourceTeacherId);
  const targetId = text(req.body?.targetTeacherId);
  if (!sourceId || !targetId || scopeKey(sourceId) === scopeKey(targetId)) {
    res.status(400).json({ error: "حدّد معلماً مصدراً ومعلماً مستهدفاً مختلفين" });
    return;
  }
  try {
    const teachers = await listTeachers(config);
    const target = teachers.find((teacher) => teacher.id === targetId);
    if (!target) {
      res.status(404).json({ error: "المعلم المستهدف غير موجود" });
      return;
    }
    const sourceIdentities = await teacherIdentities(config, sourceId);
    sourceIdentities.delete("admin");
    sourceIdentities.delete("supervisor");
    const { videos } = await loadCinemaVideos(config);
    const key = (video: CinemaVideo) => `${video.embedUrl}|${scopeKey(video.gradeId)}`;
    const taken = new Set(videos.filter((video) => scopeKey(video.teacherId) === scopeKey(target.id)).map(key));
    let copied = 0;
    for (const video of videos.filter((item) => sourceIdentities.has(scopeKey(item.teacherId)))) {
      if (taken.has(key(video))) continue;
      const built = buildCinemaVideo(
        {
          title: video.title,
          embedUrl: video.embedUrl,
          sourceType: video.sourceType,
          description: video.description,
          gradeId: video.gradeId,
          teacherId: target.id,
          teacherName: target.name,
        },
        { role: "admin" },
        { newId: () => crypto.randomUUID() },
      );
      if (!built.ok) continue;
      await saveCinemaVideo(config, built.video);
      taken.add(key(video));
      copied += 1;
    }
    res.json({ ok: true, copied });
  } catch (error) {
    logger.error({ err: error }, "[cinema] copy failed");
    res.status(502).json({ error: "تعذّر نسخ فيديوهات السينما", detail: failureDetail(error) });
  }
});

export default router;

import crypto from "node:crypto";
import express, { Router, type Request, type Response } from "express";
import rateLimit from "express-rate-limit";
import { requireAdmin } from "../middleware/adminAuth";
import { requireStudentSession } from "../middleware/studentAuth";
import { forwardedClientKey } from "../middleware/rateLimiter";
import { logger } from "../lib/logger";
import { sniffImage } from "../lib/chatImage";
import { DEMO_TEACHER_ID } from "../lib/demoRules";
import type { StudentActor } from "../lib/studentAccess";
import { readKv, storeConfig, teacherIdentities, writeKv } from "../lib/supabaseStore";
import {
  BRANDING_IMAGE_MAX_BYTES,
  BRANDING_KEY,
  BRANDING_NAME_MAX,
  BRANDING_SLOTS,
  brandingFor,
  isBrandingSlot,
  sanitizeBrandingList,
  studentBranding,
  withName,
  withSlot,
} from "../lib/teacherBranding";

/**
 * هويةُ المعلم (الشعار وصورُ البطاقات) — انظر `lib/teacherBranding.ts`.
 *
 * المشرفُ وحده يرفع ويحذف. والطالبُ يقرأ سجلَّ معلمه بجلسته، والزائرُ سجلَّ
 * معلم الزائر. وإن تعذّرت القراءةُ فلا شيء: يبقى التطبيقُ بصوره كما هو.
 */
const router = Router();

const SHARED = {
  windowMs: 60_000,
  standardHeaders: "draft-8" as const,
  legacyHeaders: false,
  keyGenerator: (req: Request) => forwardedClientKey(req),
  message: { error: "تجاوزت الحد المسموح به من الطلبات. يرجى الانتظار دقيقة." },
};
const readLimit = rateLimit({ ...SHARED, limit: 120 });
const writeLimit = rateLimit({ ...SHARED, limit: 40 });

const rawImage = express.raw({
  type: ["image/png", "image/jpeg", "image/webp", "application/octet-stream"],
  limit: BRANDING_IMAGE_MAX_BYTES,
});

const EXTENSION: Record<string, string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "image/webp": "webp",
};

type Storage = { url: string; key: string; bucket: string };

function storage(): Storage | null {
  const url = process.env.SUPABASE_URL?.trim().replace(/\/+$/, "");
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  const bucket = (process.env.SUPABASE_BRANDING_BUCKET || "teacher-branding").trim();
  return url && key && bucket ? { url, key, bucket } : null;
}

function headers(key: string, extra: Record<string, string> = {}): Record<string, string> {
  return { apikey: key, Authorization: `Bearer ${key}`, ...extra };
}

function objectPath(path: string): string {
  return path.split("/").map(encodeURIComponent).join("/");
}

/** حاويةٌ عامّةٌ للصور وحدها، تُنشأ عند أوّل رفع. */
async function ensureBucket(config: Storage): Promise<void> {
  const existing = await fetch(
    `${config.url}/storage/v1/bucket/${encodeURIComponent(config.bucket)}`,
    { headers: headers(config.key) },
  );
  if (existing.ok) return;
  const created = await fetch(`${config.url}/storage/v1/bucket`, {
    method: "POST",
    headers: headers(config.key, { "Content-Type": "application/json" }),
    body: JSON.stringify({
      id: config.bucket,
      name: config.bucket,
      public: true,
      allowed_mime_types: Object.keys(EXTENSION),
      file_size_limit: BRANDING_IMAGE_MAX_BYTES,
    }),
  });
  if (!created.ok && created.status !== 409) {
    const detail = await created.text().catch(() => "");
    throw new Error(`تعذّر إنشاء مساحة تخزين الصور ${detail.slice(0, 200)}`);
  }
}

async function upload(config: Storage, path: string, body: Buffer, mime: string): Promise<string> {
  const response = await fetch(
    `${config.url}/storage/v1/object/${encodeURIComponent(config.bucket)}/${objectPath(path)}`,
    {
      method: "POST",
      headers: headers(config.key, { "Content-Type": mime, "x-upsert": "false" }),
      body,
    },
  );
  if (!response.ok) {
    const detail = await response.text().catch(() => "");
    throw new Error(`تعذّر حفظ الصورة ${detail.slice(0, 200)}`);
  }
  return `${config.url}/storage/v1/object/public/${encodeURIComponent(config.bucket)}/${objectPath(path)}`;
}

function failureDetail(error: unknown): string | undefined {
  return error instanceof Error ? error.message.slice(0, 300) : undefined;
}

/** مجلّدُ المعلم في الحاوية: من معرّفه، بلا حروفٍ تكسر المسار. */
function folderFor(teacherId: string): string {
  return crypto.createHash("sha256").update(teacherId).digest("hex").slice(0, 24);
}

const schema = {
  slots: BRANDING_SLOTS,
  maxBytes: BRANDING_IMAGE_MAX_BYTES,
  nameMax: BRANDING_NAME_MAX,
};

// ── لوحة المشرف ─────────────────────────────────────────────────────────

router.get(
  "/admin/teacher-branding/:teacherId",
  readLimit,
  requireAdmin,
  async (req: Request, res: Response) => {
    const config = storeConfig();
    if (!config) {
      res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
      return;
    }
    try {
      const teacherId = String(req.params.teacherId ?? "").trim();
      const list = sanitizeBrandingList(await readKv(config, BRANDING_KEY));
      const identities = await teacherIdentities(config, teacherId);
      res.json({ branding: brandingFor(list, identities), schema });
    } catch (error) {
      logger.error({ err: error }, "[teacher-branding] admin read failed");
      res.status(502).json({ error: "تعذّر تحميل صور المعلم", detail: failureDetail(error) });
    }
  },
);

router.post(
  "/admin/teacher-branding/:teacherId/:slot",
  writeLimit,
  requireAdmin,
  rawImage,
  async (req: Request, res: Response) => {
    const teacherId = String(req.params.teacherId ?? "").trim();
    const slot = String(req.params.slot ?? "");
    if (!teacherId || !isBrandingSlot(slot)) {
      res.status(400).json({ error: "خانة الصورة غير معروفة" });
      return;
    }
    const body: unknown = req.body;
    if (!Buffer.isBuffer(body) || body.byteLength === 0) {
      res.status(400).json({ error: "لم يتم اختيار صورة" });
      return;
    }
    const mime = sniffImage(body);
    if (!mime) {
      res.status(400).json({ error: "الصورة يجب أن تكون PNG أو JPG أو WEBP" });
      return;
    }
    const config = storeConfig();
    const files = storage();
    if (!config || !files) {
      res.status(503).json({ error: "التخزين غير مُعدّ على الخادم" });
      return;
    }
    try {
      await ensureBucket(files);
      const path = `${folderFor(teacherId)}/${slot}-${crypto.randomUUID()}.${EXTENSION[mime]}`;
      const url = await upload(files, path, body, mime);
      const list = sanitizeBrandingList(await readKv(config, BRANDING_KEY));
      const identities = await teacherIdentities(config, teacherId);
      // ‏السجلُّ القائم للمعلم نفسه — وإن حُفظ باسمٍ آخر من أسمائه — لا سجلٌّ ثانٍ.
      const owner = brandingFor(list, identities)?.teacherId ?? teacherId;
      const next = withSlot(list, owner, slot, url);
      await writeKv(config, BRANDING_KEY, next);
      logger.info({ teacherId: owner, slot }, "[teacher-branding] image saved");
      res.status(201).json({ branding: brandingFor(next, identities), schema });
    } catch (error) {
      logger.error({ err: error }, "[teacher-branding] upload failed");
      res.status(502).json({ error: "تعذّر حفظ الصورة", detail: failureDetail(error) });
    }
  },
);

/** يعيد الخانةَ إلى صورة التطبيق الأصلية. */
router.delete(
  "/admin/teacher-branding/:teacherId/:slot",
  writeLimit,
  requireAdmin,
  async (req: Request, res: Response) => {
    const teacherId = String(req.params.teacherId ?? "").trim();
    const slot = String(req.params.slot ?? "");
    if (!teacherId || !isBrandingSlot(slot)) {
      res.status(400).json({ error: "خانة الصورة غير معروفة" });
      return;
    }
    const config = storeConfig();
    if (!config) {
      res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
      return;
    }
    try {
      const list = sanitizeBrandingList(await readKv(config, BRANDING_KEY));
      const identities = await teacherIdentities(config, teacherId);
      const owner = brandingFor(list, identities)?.teacherId;
      if (!owner) {
        res.json({ branding: null, schema });
        return;
      }
      const next = withSlot(list, owner, slot, null);
      await writeKv(config, BRANDING_KEY, next);
      res.json({ branding: brandingFor(next, identities), schema });
    } catch (error) {
      logger.error({ err: error }, "[teacher-branding] reset failed");
      res.status(502).json({ error: "تعذّر إرجاع الصورة الأصلية", detail: failureDetail(error) });
    }
  },
);

/**
 * اسمُ البطاقة: { name } يضعه، واسمٌ فارغٌ يعيدها إلى اسمها في التطبيق.
 * يظهر الاسمُ كما كُتب في العربية والإنجليزية معاً.
 */
router.put(
  "/admin/teacher-branding/:teacherId/:slot/name",
  writeLimit,
  requireAdmin,
  express.json({ limit: "4kb" }),
  async (req: Request, res: Response) => {
    const teacherId = String(req.params.teacherId ?? "").trim();
    const slot = String(req.params.slot ?? "");
    if (!teacherId || !isBrandingSlot(slot) || slot === "logo") {
      res.status(400).json({ error: "البطاقة غير معروفة" });
      return;
    }
    const raw = (req.body as { name?: unknown } | undefined)?.name;
    if (raw !== undefined && raw !== null && typeof raw !== "string") {
      res.status(400).json({ error: "الاسم غير صالح" });
      return;
    }
    const config = storeConfig();
    if (!config) {
      res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
      return;
    }
    try {
      const list = sanitizeBrandingList(await readKv(config, BRANDING_KEY));
      const identities = await teacherIdentities(config, teacherId);
      const owner = brandingFor(list, identities)?.teacherId ?? teacherId;
      const next = withName(list, owner, slot, typeof raw === "string" ? raw : null);
      await writeKv(config, BRANDING_KEY, next);
      logger.info({ teacherId: owner, slot }, "[teacher-branding] name saved");
      res.json({ branding: brandingFor(next, identities), schema });
    } catch (error) {
      logger.error({ err: error }, "[teacher-branding] name save failed");
      res.status(502).json({ error: "تعذّر حفظ اسم البطاقة", detail: failureDetail(error) });
    }
  },
);

// ── تطبيق الطالب والزائر ─────────────────────────────────────────────────

async function brandingForTeacher(teacherId: string) {
  const config = storeConfig();
  if (!config || !teacherId) return studentBranding(null);
  try {
    const list = sanitizeBrandingList(await readKv(config, BRANDING_KEY));
    if (list.length === 0) return studentBranding(null);
    return studentBranding(brandingFor(list, await teacherIdentities(config, teacherId)));
  } catch (error) {
    logger.warn({ err: error }, "[teacher-branding] read failed — app keeps its own images");
    return studentBranding(null);
  }
}

router.get(
  "/student/branding",
  readLimit,
  requireStudentSession,
  async (_req: Request, res: Response) => {
    const student = res.locals.student as StudentActor;
    res.setHeader("Cache-Control", "private, max-age=60");
    res.json(await brandingForTeacher(student.teacherId));
  },
);

router.get("/demo/branding", readLimit, async (_req: Request, res: Response) => {
  res.setHeader("Cache-Control", "public, max-age=300");
  res.json(await brandingForTeacher(DEMO_TEACHER_ID));
});

export default router;

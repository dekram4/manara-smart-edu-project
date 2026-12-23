/**
 * هويةُ المعلم في تطبيق الطالب: شعارٌ وصورُ بطاقات الرئيسية، يضبطها المشرف.
 *
 * ── لماذا ──
 * المنصّةُ تُباع لروضةٍ أو مدرسةٍ فتريد صورَها وشعارَها لطلابها. فيختار المشرفُ
 * المعلمَ (حسابَ الروضة) ويرفع ما يريد تبديلَه وحده، وما لم يُرفع يبقى كما هو
 * في التطبيق. فلا تتغيّر صورةٌ لطالبٍ لم يقصده المشرف.
 *
 * ── أين تُحفظ ──
 * سجلٌّ لكل معلم في `app_kv/smartEdu_teacherBranding`، والصورُ نفسها في
 * Supabase Storage (حاويةٌ عامّةٌ للصور وحدها). والسجلُّ يحمل روابطَها فقط.
 */
import { scopeKey } from "./cinema";

export const BRANDING_KEY = "smartEdu_teacherBranding";

/** خاناتُ الصور: الشعار، ثم بطاقاتُ الرئيسية بمعرّفاتها في التطبيق (`portal.<id>`). */
export const BRANDING_SLOTS = [
  { id: "logo", label: "الشعار" },
  { id: "lesson", label: "شرح الدرس" },
  { id: "cinema", label: "سينما منارة" },
  { id: "games", label: "عالم الترفيه" },
  { id: "personality", label: "شخصيتي" },
  { id: "tutor", label: "المعلم الافتراضي" },
  { id: "quiz", label: "مركز الاختبارات" },
  { id: "solver", label: "حلّ المسائل" },
  { id: "meeting", label: "اللقاء المباشر" },
  { id: "chat", label: "دردشة منارة" },
  { id: "challenge", label: "تحدَّ زملاءك" },
  { id: "study", label: "مغامرة الأذكياء ومهمة المذاكرة" },
  { id: "recite", label: "أبطال تسميع القرآن" },
  { id: "write", label: "قلمي السحري" },
  { id: "kgworld", label: "عالم الحكايات والمغامرات" },
] as const;

export type BrandingSlot = (typeof BRANDING_SLOTS)[number]["id"];

const SLOT_IDS = new Set<string>(BRANDING_SLOTS.map((slot) => slot.id));

export function isBrandingSlot(value: unknown): value is BrandingSlot {
  return typeof value === "string" && SLOT_IDS.has(value);
}

export type TeacherBranding = {
  teacherId: string;
  /** خانةٌ → رابطُ صورتها. خانةٌ غائبةٌ تبقى على صورة التطبيق. */
  images: Partial<Record<BrandingSlot, string>>;
  /**
   * بطاقةٌ → اسمُها الجديد، يظهر كما هو في العربية والإنجليزية. بطاقةٌ غائبةٌ
   * تبقى على اسمها في التطبيق. (للشعار صورةٌ بلا اسم.)
   */
  names?: Partial<Record<BrandingSlot, string>>;
  updatedAt?: string;
};

/** أطولُ اسمٍ للبطاقة: يتّسع له سطرا البطاقة في الرئيسية. */
export const BRANDING_NAME_MAX = 40;

/** اسمُ بطاقةٍ مقبول: نصٌّ قصيرٌ في سطرٍ واحد بلا محارف تحكّم، أو null. */
export function cleanCardName(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const name = value.replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim();
  if (!name) return null;
  return Array.from(name).slice(0, BRANDING_NAME_MAX).join("").trim();
}

/** أقصى حجمٍ للصورة الواحدة: صورُ البطاقات PNG قرابة ٣٠٠ كيلوبايت. */
export const BRANDING_IMAGE_MAX_BYTES = 3 * 1024 * 1024;

function text(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

/** رابطُ صورةٍ مقبول: https وحده، فلا يحمل السجلُّ مخطّطاً آخر يصل التطبيق. */
export function isImageUrl(value: unknown): value is string {
  const url = text(value);
  if (!url || url.length > 1000) return false;
  try {
    return new URL(url).protocol === "https:";
  } catch {
    return false;
  }
}

function sanitizeOne(value: unknown): TeacherBranding | null {
  if (!value || typeof value !== "object") return null;
  const record = value as Record<string, unknown>;
  const teacherId = text(record.teacherId);
  if (!teacherId) return null;
  const images: Partial<Record<BrandingSlot, string>> = {};
  const raw = record.images && typeof record.images === "object"
    ? (record.images as Record<string, unknown>)
    : {};
  for (const [slot, url] of Object.entries(raw)) {
    if (isBrandingSlot(slot) && isImageUrl(url)) images[slot] = text(url);
  }
  const names: Partial<Record<BrandingSlot, string>> = {};
  const rawNames = record.names && typeof record.names === "object"
    ? (record.names as Record<string, unknown>)
    : {};
  for (const [slot, value] of Object.entries(rawNames)) {
    const name = cleanCardName(value);
    if (isBrandingSlot(slot) && slot !== "logo" && name) names[slot] = name;
  }
  const updatedAt = text(record.updatedAt);
  return {
    teacherId,
    images,
    ...(Object.keys(names).length ? { names } : {}),
    ...(updatedAt ? { updatedAt } : {}),
  };
}

/** السجلّاتُ كما حُفظت، بلا خاناتٍ مجهولةٍ ولا روابطَ غير آمنة. */
export function sanitizeBrandingList(value: unknown): TeacherBranding[] {
  if (!Array.isArray(value)) return [];
  const byTeacher = new Map<string, TeacherBranding>();
  for (const item of value) {
    const branding = sanitizeOne(item);
    if (branding) byTeacher.set(scopeKey(branding.teacherId), branding);
  }
  return Array.from(byTeacher.values());
}

/** سجلُّ المعلم الذي يحمل أحدَ هذه الأسماء، أو null إن لم يُضبط له شيء. */
export function brandingFor(
  list: TeacherBranding[],
  identities: Set<string>,
): TeacherBranding | null {
  for (const branding of list) {
    if (identities.has(scopeKey(branding.teacherId))) return branding;
  }
  return null;
}

/** يضع صورةَ خانةٍ أو يرفعها (url = null) ويعيد القائمةَ الجديدة. */
export function withSlot(
  list: TeacherBranding[],
  teacherId: string,
  slot: BrandingSlot,
  url: string | null,
  now = new Date().toISOString(),
): TeacherBranding[] {
  return update(list, teacherId, now, (images) => {
    if (url) images[slot] = url;
    else delete images[slot];
  });
}

/** يضع اسمَ بطاقةٍ أو يرفعه (name = null أو فارغ) ويعيد القائمةَ الجديدة. */
export function withName(
  list: TeacherBranding[],
  teacherId: string,
  slot: BrandingSlot,
  name: string | null,
  now = new Date().toISOString(),
): TeacherBranding[] {
  const clean = slot === "logo" ? null : cleanCardName(name);
  return update(list, teacherId, now, (_images, names) => {
    if (clean) names[slot] = clean;
    else delete names[slot];
  });
}

/** يعدّل سجلَّ المعلم، ويحذفه إن لم يبقَ فيه صورةٌ ولا اسم. */
function update(
  list: TeacherBranding[],
  teacherId: string,
  now: string,
  change: (
    images: Partial<Record<BrandingSlot, string>>,
    names: Partial<Record<BrandingSlot, string>>,
  ) => void,
): TeacherBranding[] {
  const key = scopeKey(teacherId);
  const current = list.find((item) => scopeKey(item.teacherId) === key);
  const images = { ...(current?.images ?? {}) };
  const names = { ...(current?.names ?? {}) };
  change(images, names);
  const others = list.filter((item) => scopeKey(item.teacherId) !== key);
  if (Object.keys(images).length === 0 && Object.keys(names).length === 0) return others;
  return [
    ...others,
    {
      teacherId: current?.teacherId ?? teacherId,
      images,
      ...(Object.keys(names).length ? { names } : {}),
      updatedAt: now,
    },
  ];
}

/** ما يصل التطبيق: الشعار وصورُ البطاقات وأسماؤها منفصلةً، والفارغُ يعني «كما هو». */
export function studentBranding(branding: TeacherBranding | null): {
  logo: string | null;
  cards: Record<string, string>;
  names: Record<string, string>;
  updatedAt: string | null;
} {
  const images = branding?.images ?? {};
  const cards: Record<string, string> = {};
  for (const [slot, url] of Object.entries(images)) {
    if (slot !== "logo" && url) cards[slot] = url;
  }
  const names: Record<string, string> = {};
  for (const [slot, name] of Object.entries(branding?.names ?? {})) {
    if (slot !== "logo" && name) names[slot] = name;
  }
  return { logo: images.logo ?? null, cards, names, updatedAt: branding?.updatedAt ?? null };
}

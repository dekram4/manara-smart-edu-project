/**
 * قيودُ وضع الزائر: كم يُفتح للزائر داخل كل بطاقة.
 *
 * كانت أرقاماً ثابتةً في التطبيق (`demo_mode.dart`)، فلا يغيّرها إلا إصدارٌ
 * جديد. صارت تُحفظ في `app_kv` بمفتاح [DEMO_RULES_KEY]، يضبطها المشرف من
 * لوحته، ويقرؤها التطبيق عند دخول الزائر. وما لم يُحفظ أو فسد يرجع إلى
 * [DEFAULT_DEMO_RULES] — وهي نفسُ أرقام التطبيق القديمة.
 */

export const DEMO_RULES_KEY = "smartEdu_demoRules";

/**
 * معلّمُ الزائر: داود سيد اكرام. منهجُه وفيديوهاتُه وألعابُه هي ما يراه الزائر،
 * كما في التطبيق (`DemoCatalog.guestTeacherId`).
 */
export const DEMO_TEACHER_ID = "teacher_1792324373418";

/** ألعابُ «المذاكرة» كما يسمّيها التطبيق (`QuizGameStyle`). */
export const DEMO_STUDY_GAMES = ["balloons", "fishing", "train", "slingshot", "basket"] as const;

/** البطاقاتُ التي يمكن أن تُعرَّف للزائر برسالةٍ ولا تُفتح. */
export const DEMO_TEASER_CARDS = [
  "lesson", "cinema", "games", "personality", "tutor", "quiz",
  "solver", "meeting", "chat", "challenge", "study",
] as const;

/**
 * البطاقاتُ التي يمكن إخفاؤها عن الزائر تماماً: لا تظهر في صفحته أصلاً.
 * وهي بطاقاتُ [DEMO_TEASER_CARDS] وبطاقاتُ الروضة الثلاث.
 */
export const DEMO_HIDEABLE_CARDS = [...DEMO_TEASER_CARDS, "recite", "write", "kgworld"] as const;

/** الحدودُ العددية: اسمُ الحقل ووصفُه للوحة المشرف. */
export const DEMO_LIMIT_FIELDS = [
  { key: "tracingItems", label: "قلمي السحري: عدد الحروف/الأرقام المفتوحة من كل مجموعة" },
  { key: "lessonSegments", label: "شرح الدرس: عدد المقاطع المفتوحة" },
  { key: "cinemaVideos", label: "سينما منارة: عدد الفيديوهات المفتوحة" },
  { key: "entertainmentGames", label: "عالم الترفيه: عدد الألعاب المفتوحة" },
  { key: "avatars", label: "شخصيتي: عدد الشخصيات المفتوحة" },
  { key: "quizQuestions", label: "مركز الاختبارات: عدد الأسئلة لكل درس" },
  { key: "kgColorQuestions", label: "لعبة الألوان (الروضة): عدد الأسئلة لكل لغة" },
  { key: "chatTexts", label: "الدردشة: عدد الرسائل الكتابية" },
  { key: "chatVoices", label: "الدردشة: عدد الرسائل الصوتية" },
  { key: "solverQuestions", label: "حلّ المسائل: عدد الأسئلة" },
  { key: "duelQuestions", label: "تحدَّ زملاءك: عدد أسئلة المباراة" },
] as const;

export type DemoLimitKey = (typeof DEMO_LIMIT_FIELDS)[number]["key"];
export type DemoStudyGame = (typeof DEMO_STUDY_GAMES)[number];
export type DemoTeaserCard = (typeof DEMO_TEASER_CARDS)[number];
export type DemoHideableCard = (typeof DEMO_HIDEABLE_CARDS)[number];

export type DemoRules = Record<DemoLimitKey, number> & {
  studyGames: DemoStudyGame[];
  allSurahs: boolean;
  teaserCards: DemoTeaserCard[];
  hiddenCards: DemoHideableCard[];
  updatedAt: string;
};

/** أعلى رقمٍ يُقبل في أي حدّ: يكفي لـ«مفتوح كلّه» عملياً. */
export const DEMO_LIMIT_MAX = 999;

export const DEFAULT_DEMO_RULES: DemoRules = {
  tracingItems: 4,
  lessonSegments: 1,
  cinemaVideos: 1,
  entertainmentGames: 1,
  avatars: 2,
  quizQuestions: 2,
  kgColorQuestions: 2,
  chatTexts: 2,
  chatVoices: 2,
  solverQuestions: 2,
  duelQuestions: 3,
  studyGames: ["slingshot"],
  allSurahs: false,
  teaserCards: ["meeting", "tutor"],
  hiddenCards: [],
  updatedAt: "",
};

function limitOf(value: unknown, fallback: number): number {
  const n = typeof value === "number" ? value : typeof value === "string" ? Number(value.trim()) : NaN;
  if (!Number.isFinite(n)) return fallback;
  return Math.min(DEMO_LIMIT_MAX, Math.max(0, Math.floor(n)));
}

function subsetOf<T extends string>(value: unknown, allowed: readonly T[], fallback: T[]): T[] {
  if (!Array.isArray(value)) return [...fallback];
  const set = new Set(value.filter((item): item is string => typeof item === "string").map((item) => item.trim()));
  return allowed.filter((item) => set.has(item));
}

/**
 * القيودُ صالحةً من أي مدخل: كلُّ حقلٍ غائبٍ أو فاسدٍ يأخذ الافتراضيّ،
 * والأرقامُ بين 0 و[DEMO_LIMIT_MAX]، والقوائمُ من المسموح وحده.
 */
export function sanitizeDemoRules(raw: unknown): DemoRules {
  const input = (raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {}) as Record<string, unknown>;
  const limits = Object.fromEntries(
    DEMO_LIMIT_FIELDS.map(({ key }) => [key, limitOf(input[key], DEFAULT_DEMO_RULES[key])]),
  ) as Record<DemoLimitKey, number>;
  return {
    ...limits,
    studyGames: subsetOf(input.studyGames, DEMO_STUDY_GAMES, DEFAULT_DEMO_RULES.studyGames),
    allSurahs: typeof input.allSurahs === "boolean" ? input.allSurahs : DEFAULT_DEMO_RULES.allSurahs,
    teaserCards: subsetOf(input.teaserCards, DEMO_TEASER_CARDS, DEFAULT_DEMO_RULES.teaserCards),
    hiddenCards: subsetOf(input.hiddenCards, DEMO_HIDEABLE_CARDS, DEFAULT_DEMO_RULES.hiddenCards),
    updatedAt: typeof input.updatedAt === "string" ? input.updatedAt.slice(0, 40) : "",
  };
}

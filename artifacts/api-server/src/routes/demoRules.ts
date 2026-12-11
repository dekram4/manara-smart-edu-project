import { Router, type Request, type Response } from "express";
import rateLimit from "express-rate-limit";
import { requireAdmin } from "../middleware/adminAuth";
import { forwardedClientKey } from "../middleware/rateLimiter";
import { logger } from "../lib/logger";
import { readKv, storeConfig, writeKv } from "../lib/supabaseStore";
import {
  DEFAULT_DEMO_RULES,
  DEMO_HIDEABLE_CARDS,
  DEMO_LIMIT_FIELDS,
  DEMO_LIMIT_MAX,
  DEMO_RULES_KEY,
  DEMO_STUDY_GAMES,
  DEMO_TEASER_CARDS,
  sanitizeDemoRules,
} from "../lib/demoRules";

/**
 * قيودُ وضع الزائر.
 *
 * القراءةُ عامّة: الزائرُ يدخل بلا حسابٍ ولا جلسة، والتطبيقُ يسأل هنا عند
 * دخوله. والكتابةُ للمشرف وحده. وإن تعذّرت القراءةُ فالافتراضيّ — فلا يرى
 * الزائرُ خطأً، ولا يُفتح له أكثرُ مما كان.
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
const writeLimit = rateLimit({ ...SHARED, limit: 20 });

/** ما تحتاجه شاشةُ المشرف لرسم الحقول، مع القيم. */
const schema = {
  limits: DEMO_LIMIT_FIELDS,
  max: DEMO_LIMIT_MAX,
  studyGames: DEMO_STUDY_GAMES,
  teaserCards: DEMO_TEASER_CARDS,
  hiddenCards: DEMO_HIDEABLE_CARDS,
  defaults: DEFAULT_DEMO_RULES,
};

router.get("/demo-rules", readLimit, async (_req: Request, res: Response) => {
  res.setHeader("Cache-Control", "public, max-age=60");
  const config = storeConfig();
  if (!config) {
    res.json({ rules: DEFAULT_DEMO_RULES, isDefault: true, schema });
    return;
  }
  try {
    const saved = await readKv(config, DEMO_RULES_KEY);
    const isDefault = saved === null || saved === undefined;
    res.json({ rules: isDefault ? DEFAULT_DEMO_RULES : sanitizeDemoRules(saved), isDefault, schema });
  } catch (error) {
    logger.warn({ err: error }, "[demo-rules] read failed — serving defaults");
    res.json({ rules: DEFAULT_DEMO_RULES, isDefault: true, schema });
  }
});

router.put("/demo-rules", writeLimit, requireAdmin, async (req: Request, res: Response) => {
  const config = storeConfig();
  if (!config) {
    res.status(503).json({ error: "Supabase غير مُعدّ على الخادم" });
    return;
  }
  const rules = { ...sanitizeDemoRules(req.body), updatedAt: new Date().toISOString() };
  try {
    await writeKv(config, DEMO_RULES_KEY, rules);
    logger.info({ rules }, "[demo-rules] saved");
    res.json({ rules, isDefault: false, schema });
  } catch (error) {
    logger.error({ err: error }, "[demo-rules] save failed");
    res.status(502).json({
      error: "تعذّر حفظ قيود وضع الزائر",
      detail: error instanceof Error ? error.message.slice(0, 200) : undefined,
    });
  }
});

export default router;

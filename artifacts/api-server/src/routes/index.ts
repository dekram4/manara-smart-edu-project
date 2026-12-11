import { Router, type IRouter } from "express";
import healthRouter from "./health";
import openEditionRouter from "./openEdition";
import authRouter from "./auth";
import geminiRouter from "./gemini";
import mediaRouter from "./media";
import gameEmbedRouter from "./gameEmbed";
import supabaseBridgeRouter from "./supabaseBridge";
import studentChatRouter from "./studentChat";
import studentArtworksRouter from "./studentArtworks";
import studentProgressRouter from "./studentProgress";
import duelRouter from "./duel";
import duelQuestionsRouter from "./duelQuestions";
import didAgentRouter from "./didAgent";
import cinemaRouter from "./cinema";
import entertainmentRouter from "./entertainment";
import cardPermissionsRouter from "./cardPermissions";
import appSettingsRouter from "./appSettings";
import studentProfileRouter from "./studentProfile";
import youtubeStatusRouter from "./youtubeStatus";
import joinRequestsRouter from "./joinRequests";
import demoRulesRouter from "./demoRules";

const router: IRouter = Router();

// ‏أوّلاً: حارسُ النسخة المفتوحة يرى كلَّ طلب (ويمرّر كلَّ شيءٍ في النسخة العادية).
router.use(openEditionRouter);
router.use(healthRouter);
router.use(authRouter);
router.use(geminiRouter);
router.use(studentChatRouter);
router.use(studentArtworksRouter);
router.use(studentProgressRouter);
router.use(duelRouter);
router.use(duelQuestionsRouter);
router.use(didAgentRouter);
router.use(cinemaRouter);
router.use(entertainmentRouter);
router.use(cardPermissionsRouter);
router.use(appSettingsRouter);
router.use(studentProfileRouter);
router.use(youtubeStatusRouter);
router.use(joinRequestsRouter);
router.use(demoRulesRouter);
router.use(mediaRouter);
router.use(gameEmbedRouter);
router.use(supabaseBridgeRouter);

export default router;

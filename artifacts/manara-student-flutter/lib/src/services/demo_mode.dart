/// «وضع الزائر الاستكشافي»: ما يُفتح للزائر وما يُغلق، في موضعٍ واحد.
///
/// الزائرُ يدخل حسابَ عرضٍ على الجهاز وحده (روضة منارة المعرفة أو الصف
/// الرابع) — محتواه في [DemoContent]، وجواهرُه ومستواه أصفار. وهذه القواعدُ
/// تقيّد ما بداخل كل بطاقة. والقاعدةُ العامّة: **كلُّ شيءٍ يظهر**، والمفتوحُ
/// أوّلُه وحده، والباقي بقفلٍ ذهبيّ يقول «في الحساب الرسمي». وكلُّ شاشةٍ تسأل
/// هنا، فلا تفترق القاعدةُ بين موضعٍ وآخر.
library;

import '../models/student_profile.dart';
import 'demo_catalog.dart';

enum DemoTrack { kg, grade4 }

class DemoMode {
  DemoMode._();

  static DemoTrack? _track;

  /// المسارُ التجريبيّ الجاري، أو `null` لحسابٍ حقيقيّ.
  static DemoTrack? get track => _track;
  static bool get active => _track != null;

  /// يُضبط عند الدخول وعند الخروج.
  static void enterFor(StudentProfile? profile) {
    _track = profile == null || !profile.isDemo
        ? null
        : profile.demoTrack == 'grade4'
            ? DemoTrack.grade4
            : DemoTrack.kg;
  }

  static void exit() {
    _track = null;
    DemoCatalog.clear();
  }

  /// عنوانُ الخادم لشاشة الباقات: زرُّ «احصل على حساب رسمي» في رسالة القفل.
  static String plansBaseUrl = '';

  // ── المسار ──
  // ‏صفحةُ المسارات كالحساب العادي تماماً: كلُّ المواد والفصول والوحدات
  // ‏والدروس ظاهرةٌ مفتوحة. والقيودُ كلُّها بعد الدخول، داخل البطاقات.

  // ── ما بداخل البطاقات ──
  // ‏لا قفلَ على الزائر في أي بطاقة: كلُّ شيءٍ مفتوح. والمشرفُ يخفي من لوحته
  // ‏(«صلاحيات الزائر») بطاقاتٍ كاملةً لا تظهر للزائر أصلاً، ويضبط عددَ أسئلة
  // ‏مباراة «تحدَّ زملاءك» — ولا يُقبل من الخادم حدٌّ يُقفل شيئاً.

  /// حدٌّ يكفي ليكون «مفتوحاً كلّه».
  static const unlimited = 999;

  /// قلمي السحري: كلُّ الحروف والأرقام مفتوحة.
  static int tracingItems = unlimited;
  static const defaultTracingItems = unlimited;
  static bool allowsTracing(int index) => true;

  /// المذاكرة: كلُّ الألعاب مفتوحة؛ و«المقلاع» البديلُ إن لم تُعرف لعبةٌ.
  static const studyGame = 'slingshot';
  static Set<String> studyGames = {studyGame};
  static bool allowsStudyGame(String style) => true;
  static String get fallbackStudyGame => studyGame;

  /// شرح الدرس: كلُّ المقاطع تعمل.
  static int lessonSegments = unlimited;
  static bool allowsSegment(int index) => true;

  /// سينما منارة، عالم الترفيه، شخصيتي، الاختبارات، الألوان، الدردشة، حلّ
  /// المسائل: كلُّها بلا حدّ.
  static int cinemaVideos = unlimited;
  static int entertainmentGames = unlimited;
  static int avatars = unlimited;
  static int quizQuestions = unlimited;
  static int kgColorQuestions = unlimited;
  static int chatTexts = unlimited;
  static int chatVoices = unlimited;
  static int solverQuestions = unlimited;

  /// تعليم القرآن: كلُّ السور.
  static bool allSurahs = true;
  static bool allowsSurah(String name) => true;

  /// لا يُقصّ شيءٌ للزائر.
  static List<T> limit<T>(List<T> items, int limit) => items;

  /// لا بطاقةَ «تعريفٍ» مقفلة: كلُّ بطاقةٍ ظاهرةٍ تُفتح.
  static Set<String> teaserCards = {};

  /// بطاقاتٌ يخفيها المشرف عن الزائر: لا تظهر في صفحته ولا تُفتح من أي طريق.
  static Set<String> hiddenCards = {};
  static bool hidesCard(String cardId) => active && hiddenCards.contains(cardId);

  /// «تحدَّ زملاءك»: مباراةٌ مع شخصيةٍ افتراضية بهذا العدد من الأسئلة.
  static int duelQuestions = 3;

  /// من قواعد الخادم ([DemoRules]) يُؤخذ ما لا يُقفل وحده: البطاقاتُ المخفيّة،
  /// وطولُ المباراة. وما غاب أو فسد يأخذ الافتراضيّ.
  static void applyRules(Map<String, dynamic>? rules) {
    resetRules();
    if (rules == null) return;
    final duel = rules['duelQuestions'];
    final parsed = duel is num ? duel.toInt() : int.tryParse('${duel ?? ''}');
    // ‏مباراةٌ بلا أسئلةٍ لا تُلعب: سؤالٌ واحدٌ على الأقل.
    if (parsed != null) duelQuestions = parsed.clamp(1, unlimited);
    final hidden = rules['hiddenCards'];
    if (hidden is List) {
      hiddenCards = {for (final item in hidden) if (item is String && item.trim().isNotEmpty) item.trim()};
    }
  }

  /// يرجع كلُّ شيءٍ إلى الافتراضيّ: مفتوحٌ كلُّه، ولا بطاقةَ مخفيّة.
  static void resetRules() {
    hiddenCards = {};
    duelQuestions = 3;
  }
}

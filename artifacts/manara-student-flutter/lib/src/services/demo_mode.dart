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
  // ‏الأرقامُ أدناه افتراضيّة: يغيّرها المشرف من لوحته («صلاحيات الزائر»)،
  // ‏ويطبّقها [DemoRules] عند دخول الزائر. وما لم يصل من الخادم يبقى كما هنا.

  /// قلمي السحري: كلُّ الحروف والأرقام ظاهرة، وأوّلُ [tracingItems] مفتوحة
  /// من كلٍّ منها (الحروف العربية والإنجليزية، والأرقام العربية والإنجليزية).
  static int tracingItems = defaultTracingItems;
  static const defaultTracingItems = 4;
  static bool allowsTracing(int index) => !active || index < tracingItems;

  /// المذاكرة: الألعابُ المفتوحة — على الرفّ وفي شريط التبديل داخل اللعبة.
  /// «المقلاع» أوّلُها افتراضياً، وهو البديلُ حين تُقفل لعبةٌ مختارة.
  static const studyGame = 'slingshot';
  static Set<String> studyGames = {studyGame};
  static bool allowsStudyGame(String style) => !active || studyGames.contains(style);

  /// اللعبةُ التي تُفتح بدلاً من لعبةٍ مقفلة: أوّلُ المفتوح، وإلا «المقلاع».
  static String get fallbackStudyGame => studyGames.isEmpty ? studyGame : studyGames.first;

  /// شرح الدرس: كلُّ مقاطع الدرس ظاهرة، وأوّلُ [lessonSegments] تعمل.
  static int lessonSegments = 1;
  static bool allowsSegment(int index) => !active || index < lessonSegments;

  /// سينما منارة: كلُّ الفيديوهات ظاهرة وبعضُها يعمل. عالم الترفيه: كلُّ
  /// الألعاب ظاهرة وبعضُها يعمل. شخصيتي: بعضُ الشخصيات.
  static int cinemaVideos = 1;
  static int entertainmentGames = 1;
  static int avatars = 2;

  /// مركز الاختبارات: عددُ الأسئلة لكل درس.
  static int quizQuestions = 2;

  /// لعبةُ الألوان في عالم الحكايات: عددُ الأسئلة بكل لغة.
  static int kgColorQuestions = 2;

  /// الدردشة: محادثاتٌ كتابيةٌ وصوتيةٌ مع حسابٍ افتراضيّ، بلا صور.
  static int chatTexts = 2;
  static int chatVoices = 2;

  /// تعليم القرآن: سورةُ الفاتحة وحدها، إلا إن فتح المشرف السورَ كلَّها.
  static bool allSurahs = false;
  static bool allowsSurah(String name) =>
      !active || allSurahs || name.contains('الفاتحة') || name.toLowerCase().contains('fatiha');

  /// يقصّ [items] إلى [limit] للزائر، ويتركها كما هي لغيره.
  static List<T> limit<T>(List<T> items, int limit) =>
      active && items.length > limit ? items.sublist(0, limit) : items;

  /// بطاقاتٌ تُعرَّف للزائر برسالةٍ تشرحها، ولا تُفتح.
  static Set<String> teaserCards = {'meeting', 'tutor'};

  /// بطاقاتٌ يخفيها المشرف عن الزائر: لا تظهر في صفحته ولا تُفتح من أي طريق.
  static Set<String> hiddenCards = {};
  static bool hidesCard(String cardId) => active && hiddenCards.contains(cardId);

  /// «حلّ المسائل»: عددُ الأسئلة (مكتوبةً أو بالصوت أو بالصورة)، ثم القفل.
  static int solverQuestions = 2;

  /// «تحدَّ زملاءك»: مباراةٌ مع شخصيةٍ افتراضية بهذا العدد من الأسئلة.
  static int duelQuestions = 3;

  /// يطبّق قيوداً من الخادم ([DemoRules])؛ وما غاب منها أو فسد يأخذ الافتراضيّ.
  static void applyRules(Map<String, dynamic>? rules) {
    resetRules();
    if (rules == null) return;
    int n(String key, int fallback) {
      final value = rules[key];
      final parsed = value is num ? value.toInt() : int.tryParse('${value ?? ''}');
      if (parsed == null) return fallback;
      return parsed.clamp(0, 999);
    }

    Set<String>? names(String key) {
      final value = rules[key];
      if (value is! List) return null;
      return {for (final item in value) if (item is String && item.trim().isNotEmpty) item.trim()};
    }

    tracingItems = n('tracingItems', tracingItems);
    lessonSegments = n('lessonSegments', lessonSegments);
    cinemaVideos = n('cinemaVideos', cinemaVideos);
    entertainmentGames = n('entertainmentGames', entertainmentGames);
    avatars = n('avatars', avatars);
    quizQuestions = n('quizQuestions', quizQuestions);
    kgColorQuestions = n('kgColorQuestions', kgColorQuestions);
    chatTexts = n('chatTexts', chatTexts);
    chatVoices = n('chatVoices', chatVoices);
    solverQuestions = n('solverQuestions', solverQuestions);
    // ‏مباراةٌ بلا أسئلةٍ لا تُلعب: سؤالٌ واحدٌ على الأقل.
    duelQuestions = n('duelQuestions', duelQuestions).clamp(1, 999);
    // ‏لا تُقفل المذاكرةُ كلُّها: قائمةٌ فارغةٌ تُبقي «المقلاع».
    final games = names('studyGames');
    if (games != null) studyGames = games.isEmpty ? {studyGame} : games;
    final teasers = names('teaserCards');
    if (teasers != null) teaserCards = teasers;
    final hidden = names('hiddenCards');
    if (hidden != null) hiddenCards = hidden;
    final surahs = rules['allSurahs'];
    if (surahs is bool) allSurahs = surahs;
  }

  /// يرجع كلُّ قيدٍ إلى رقمه الافتراضيّ.
  static void resetRules() {
    tracingItems = defaultTracingItems;
    studyGames = {studyGame};
    lessonSegments = 1;
    cinemaVideos = 1;
    entertainmentGames = 1;
    avatars = 2;
    quizQuestions = 2;
    kgColorQuestions = 2;
    chatTexts = 2;
    chatVoices = 2;
    allSurahs = false;
    teaserCards = {'meeting', 'tutor'};
    hiddenCards = {};
    solverQuestions = 2;
    duelQuestions = 3;
  }
}

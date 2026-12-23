import 'dart:async';
import 'dart:math' as math;

import 'package:confetti/confetti.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../config/edition.dart';
import '../theme/motion.dart';
import 'package:flutter/physics.dart';

import '../models/academic_context.dart';
import '../models/cinema_unlock.dart';
import '../models/student_content.dart';
import '../models/student_profile.dart';
import '../models/student_gamification.dart';
import '../services/coloring_cloud.dart';
import '../services/student_auth_service.dart';
import '../services/student_path_memory.dart';
import '../services/student_challenge_service.dart';
import 'academic_selection_screen.dart';
import 'card_art_bounds.dart';
import 'home_layout.dart';
import 'kindergarten_card_screens.dart';
import 'kg_world_screen.dart';
import '../services/quran_recitation.dart';
import '../services/kindergarten_voice_quiz.dart';
import '../services/tracing_scope.dart';
import '../services/student_study_service.dart';
import '../services/student_duel_service.dart';
import '../services/student_chat_inbox.dart';
import '../widgets/chat_arrival_banner.dart';
import '../services/student_leaderboard_service.dart';
import '../services/student_content_service.dart';
import '../services/teacher_branding.dart';
import '../widgets/living_art.dart';
import '../widgets/living_tile_art.dart';
import '../widgets/manara_logo.dart';
import '../widgets/student_display_toggles.dart';
import '../widgets/student_experience.dart';
import '../widgets/dealt_card_entrance.dart';
import '../widgets/change_lesson_button.dart';
import '../widgets/peer_challenge_card.dart';
import '../widgets/student_no_back.dart';
import '../widgets/student_avatar_view.dart';
import '../services/student_avatar_store.dart';
import '../services/student_sound_service.dart';
import '../l10n/student_strings.dart';
import '../theme/student_theme.dart';
import '../utils/student_route_observer.dart';
import '../widgets/bouncy_text.dart';
import '../widgets/student_welcome_banner.dart';
import '../services/demo_mode.dart';
import '../services/subscription_plans.dart';
import 'demo_chat_screen.dart';
import 'plans_screen.dart';
import 'login_screen.dart';
import 'student_cinema_screen.dart';
import 'demo_duel_screen.dart';
import '../services/demo_content.dart';
import 'student_chat_screen.dart';
import 'student_content_screen.dart';
import 'student_duel_screen.dart';
import 'student_study_screen.dart';
import 'student_personality_screen.dart';
import 'student_problem_solver_screen.dart';
import 'student_progress_screen.dart';
import 'student_quiz_screen.dart';
import 'student_tutor_screen.dart';
import '../widgets/demo_ui.dart';
import '../widgets/guest_contact.dart';

class StudentHomeScreen extends StatefulWidget {
  const StudentHomeScreen({
    required this.profile,
    required this.authService,
    required this.apiBaseUrl,
    this.academicContext,
    super.key,
  });

  final StudentProfile profile;
  final StudentAuthService authService;
  final String apiBaseUrl;
  final AcademicContext? academicContext;

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class StudentDashboardScreen extends StudentHomeScreen {
  const StudentDashboardScreen({
    required super.profile,
    required super.authService,
    required super.apiBaseUrl,
    super.academicContext,
    super.key,
  });
}

class _StudentHomeScreenState extends State<StudentHomeScreen> with RouteAware {
  late StudentGamification _gamification;
  late final StudentContentService _contentService;
  late final StudentChallengeService _challengeService;
  late final StudentStudyService _studyService;
  late final StudentLeaderboardService _leaderboardService;
  late final StudentDuelService _duelService;
  late final ConfettiController _rewardController;

  // ── الحضورُ في التطبيق كلّه ──
  /// دعواتُ التحدي تصل أينما كان الطالبُ في التطبيق. والساحةُ إن كانت مفتوحة
  /// تتولّاها بنفسها.
  StreamSubscription<DuelInviteEvent>? _invitesAnywhere;
  bool _duelOpen = false;

  // ── تنبيهُ الرسائل ──
  StudentChatInbox? _chatInbox;
  StreamSubscription<ChatArrival>? _chatArrivals;
  OverlayEntry? _chatBanner;
  Timer? _chatBannerTimer;
  bool _chatOpen = false;

  String get _classKey {
    final teacher = (widget.profile.teacherId ?? '').trim();
    final grade = (widget.profile.grade ?? '').trim();
    return teacher.isEmpty || grade.isEmpty ? '' : '$teacher:$grade';
  }

  /// يعيش خارج البطاقات لأن القائمة تتخلّص منها عند السحب. بدونه تعيد كل
  /// بطاقة حركة دخولها كلّما عادت إلى الشاشة.
  final DealEntranceTracker _dealTracker = DealEntranceTracker();

  /// رأسُ الواجهة (ملخّصُ المسار): المنارةُ تُرسم تحته لا خلفه، فلا تختفي
  /// قمّتُها وراءه.
  final GlobalKey _headerKey = GlobalKey();
  final ValueNotifier<double> _artTop = ValueNotifier<double>(0);

  void _measureHeader() {
    final box = _headerKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    // ‏حشوةُ الصفحة العليا (٨) + الرأس + فسحةٌ صغيرة.
    final top = 8 + box.size.height + 10;
    if ((top - _artTop.value).abs() > 1) _artTop.value = top;
  }

  /// Starts the deal a beat after the hub opens.
  Timer? _dealCue;

  /// How long the hub shows before the first card sets off.
  ///
  /// The cards used to wait for the spoken welcome to finish. That clip
  /// runs ten seconds, so they sat behind the six-second fallback every
  /// time — and then dealt at 1.7s a card, the last one landing some
  /// twenty seconds after the path was chosen. They now start under the
  /// greeting, on the rail's own opening beat, and the ten of them are in
  /// place ten seconds after the hub opens.
  static const _dealAfter = DealtCardEntrance.defaultStartDelay;
  bool _openingTutor = false;

  /// The lesson every card opens against. It starts as whatever the path
  /// screen chose and can be changed from the bar without leaving the hub
  /// — the cards read it at the moment they are opened, so a change
  /// reaches all of them at once rather than each holding its own copy.
  AcademicContext? _academicContext;

  /// Cached so reopening the switcher is instant; the hierarchy does not
  /// change while a student is looking at it.
  AcademicSelectionData? _selectionData;
  bool _loadingSelection = false;

  /// صلاحيات البطاقات: معرّف البطاقة ← مفتوحة؟ آخرُ ما قاله المصدر في هذه
  /// الجلسة — في الذاكرة لا على الجهاز، ويُستبدل بكل قراءة.
  ///
  /// ── متى تُقرأ ──
  /// عند فتح الواجهة، وكل [_cardAccessPollEvery] ما دامت ظاهرة، وعند العودة
  /// إليها من بطاقةٍ أو من خلفية الجهاز، وقبل فتح أيّ بطاقة. فإن أغلق المعلم
  /// بطاقةً صارت رماديةً أمام الطالب خلال ثوانٍ، بلا لمسٍ ولا إعادة دخول.
  Map<String, bool> _cardAccess = const {};
  Future<void>? _cardAccessLoad;
  Timer? _cardAccessPoll;

  static const _cardAccessPollEvery = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    // ‏أسماءُ البطاقات من المشرف تُقرأ عند البناء ([_HomeSection.title])،
    // فتُعاد الرسمةُ متى وصل جديدُها.
    TeacherBranding.current.addListener(_onBrandingChanged);
    _academicContext = widget.academicContext;
    final given = widget.academicContext;
    if (given != null) {
      // `_contentService` يُنشأ أسفل هذا؛ والرفعُ بعد كتابة الجهاز، فيكون قد نشأ.
      unawaited(StudentPathMemory.save(
        widget.profile.id,
        given,
        upload: (path) => _contentService.savePath(path),
      ));
    } else {
      // ── دخولٌ بجلسةٍ محفوظة: الدرسُ الذي توقّف عنده ──
      // كانت الواجهةُ تُفتح هنا بلا درس، فتسأل كلُّ بطاقةٍ أن يُختار من جديد.
      unawaited(_restorePath());
    }
    _gamification = widget.profile.gamification;
    // The character the student chose, as their profile records it — the
    // pick used to live only on the phone that made it.
    unawaited(StudentAvatars.adoptFromProfile(widget.profile.appearance));
    _contentService = StudentContentService(widget.authService.client,
        baseUrl: widget.apiBaseUrl, authService: widget.authService);
    if (given != null) _prefetchCards();
    // خدمةٌ واحدة تعيش مع الشاشة لا واحدةٌ لكل فتحة: ذاكرةُ ما رآه
    // الطفل من أسئلة تسكن فيها، فلا تُعاد عليه بين جولةٍ وأخرى.
    _challengeService = StudentChallengeService(
      apiBaseUrl: widget.apiBaseUrl,
      authService: widget.authService,
      // البنك يُقرأ من `lesson_configs` مباشرةً، وهو الجدول الذي يقرؤه
      // التطبيق أصلاً لنصّ الدرس — فلا جلسةَ خادمٍ ولا انتظار.
      database: widget.authService.client,
    );
    _studyService = StudentStudyService(
      apiBaseUrl: widget.apiBaseUrl,
      authService: widget.authService,
    );
    _leaderboardService = StudentLeaderboardService(
      apiBaseUrl: widget.apiBaseUrl,
      authService: widget.authService,
    );
    // خدمةٌ واحدة تعيش مع الواجهة: قناةُ حضور الصفّ فيها، وفتحُ واحدةٍ لكل
    // زيارةٍ للحلبة يترك مقابسَ مفتوحةً تُظهر الطالبَ حاضراً وقد خرج.
    _duelService = StudentDuelService(
      apiBaseUrl: widget.apiBaseUrl,
      authService: widget.authService,
    );
    _rewardController = ConfettiController(duration: const Duration(seconds: 2));
    if (!DemoMode.active) {
      _invitesAnywhere = _duelService.inviteEvents.listen(_onInviteAnywhere);
      _joinClass();
      if (widget.profile.canAccessChat) {
        final inbox = StudentChatInbox(
          apiBaseUrl: widget.apiBaseUrl,
          authService: widget.authService,
          myId: widget.profile.id,
        );
        _chatInbox = inbox;
        _chatArrivals = inbox.arrivals.listen(_onChatArrival);
        inbox.start();
      }
    }
    _loadGamification();
    unawaited(_loadCardAccess());
    _startCardAccessPoll();
    _lifecycle = AppLifecycleListener(onResume: () {
      // عائدٌ من خلفية الجهاز: ما تغيّر وهو خارج التطبيق يُرى فوراً.
      // وشجرةُ الدروس المحفوظة تسقط: ما عدّله المعلم أو حذفه يُقرأ من جديد.
      _selectionData = null;
      unawaited(_loadCardAccess());
      _startCardAccessPoll();
      // ‏عاد إلى التطبيق: متصلٌ ثانيةً، والرسائلُ تُراقب.
      _joinClass();
      if (!_chatOpen) _chatInbox?.resume();
    }, onPause: () {
      _stopCardAccessPoll();
      // ‏خرج من التطبيق: لم يعد «متصلاً»، ولا يُسأل الخادمُ عن الرسائل.
      if (!DemoMode.active) unawaited(_duelService.leaveClass());
      _chatInbox?.pause();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _runOpeningSequence());
  }

  /// The hub's opening: music underneath from the first frame, the greeting
  /// over it, and the cards dealt in straight away — see [_dealAfter]. The
  /// card sounds step down under the greeting so the sentence stays clear
  /// (see `StudentSoundService.playCardDeal`).
  void _runOpeningSequence() {
    // ‏بلا موسيقى خلفية (kids_bgm.mp3) في شاشة البطاقات، في النسختين: يبقى
    // ‏ترحيبُ اللوحة وأصواتُ البطاقات واللمس كما هي. و`ensureAmbient` باقيةٌ في
    // ‏خدمة الصوت، و`pauseAmbient`/`resumeAmbient` أدناه لا تشغّل شيئاً ما دام
    // ‏لم يُطلب.

    // Owned here and cancelled in dispose, so nothing outlives this screen.
    _dealCue = Timer(_dealAfter, _beginDeal);
    // مقطع اللوحة، ويرتدّ إلى ترحيب المحور إن لم يُسقَط بعد. وحين ينتهي —
    // لا قبل — يُحتفل بما ينتظر الطالبَ من مكافأة ([_celebrateProgress]).
    _greetingCap = Timer(_greetingCapAfter, _greetingFinished);
    unawaited(StudentSoundService.instance.speakDashboard(onComplete: _greetingFinished));
  }

  /// ── الترحيبُ أوّلاً، ثم المكافأة ──
  /// كانت المكافأةُ التي تنتظر الطالب (سلسلةُ الأيام مثلاً) تُحتفل لحظةَ تصل
  /// من الخادم — والترحيبُ يُقال — فيتداخل الصوتان. فما يصل قبل انتهاء الترحيب
  /// ينتظر هنا، ويبدأ فورَ انتهائه.
  bool _greetingDone = false;
  Timer? _greetingCap;

  /// بطاقةٌ مفتوحة فوق الواجهة: الاحتفالُ ينتظر العودة.
  bool _inCard = false;

  /// أقصى انتظارٍ للترحيب: جهازٌ بلا صوتٍ لا يُبلّغ بانتهائه أبداً.
  static const _greetingCapAfter = Duration(seconds: 16);

  void _greetingFinished() {
    _greetingCap?.cancel();
    if (_greetingDone) return;
    _greetingDone = true;
    // مكافأةٌ انتظرت الترحيب: الآن، ما دام الطالبُ في الواجهة.
    final waiting = _pendingFrom;
    if (waiting != null && mounted) _celebrateProgress(waiting, _gamification);
  }

  bool _dealBegun = false;

  /// The rail deals itself in, one card at a time.
  void _beginDeal() {
    if (_dealBegun || !mounted) return;
    _dealBegun = true;
    _dealCue?.cancel();
    _dealTracker.arm();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) studentRouteObserver.subscribe(this, route);
  }

  /// A card was opened on top of the hub: the lesson gets the silence.
  @override
  void didPushNext() {
    // بطاقةٌ فُتحت: الترحيبُ والاحتفالُ يسكتان الآن، ولا احتفالَ داخلها.
    _inCard = true;
    StudentSoundService.instance.enterCard();
    StudentSoundService.instance.pauseAmbient();
    // الواجهةُ مغطّاة: لا داعي لسؤال الخادم كل ربع دقيقة عن بطاقاتٍ لا تُرى.
    _stopCardAccessPoll();
  }

  /// Back on the hub: the music comes back where it left off.
  @override
  void didPopNext() {
    // Whatever the portal was saying belongs to the portal; if the student
    // came straight back out, it stops with them.
    unawaited(StudentSoundService.instance.stopSpeaking());
    StudentSoundService.instance.resumeAmbient();
    // عاد إلى الواجهة: هنا تُسمع حصيلةُ ما جمعه — والترحيبُ الذي قطعه دخولُ
    // البطاقة انتهى — عبر [_loadGamification] أدناه.
    _inCard = false;
    StudentSoundService.instance.leaveCard();
    _greetingCap?.cancel();
    _greetingDone = true;
    // The course may have changed while the student was inside a card —
    // a teacher adds a unit or renames one mid-session. The cached copy is
    // dropped so the next lesson switch reads the tree again rather than
    // offering what the hub happened to fetch an hour ago.
    _selectionData = null;
    unawaited(_loadGamification());
    // معلّمٌ أغلق بطاقةً أو فتحها والطالبُ داخل بطاقةٍ أخرى: يراها عند عودته.
    unawaited(_loadCardAccess());
    _startCardAccessPoll();
  }

  AppLifecycleListener? _lifecycle;

  void _startCardAccessPoll() {
    _cardAccessPoll?.cancel();
    _cardAccessPoll = Timer.periodic(
      _cardAccessPollEvery,
      (_) => unawaited(_loadCardAccess()),
    );
  }

  void _stopCardAccessPoll() {
    _cardAccessPoll?.cancel();
    _cardAccessPoll = null;
  }

  void _onBrandingChanged() {
    if (mounted) setState(() {});
  }

  /// يقرأ أحدث الصلاحيات من المصدر، وقراءةٌ واحدة في كل مرة.
  Future<void> _loadCardAccess() {
    return _cardAccessLoad ??= () async {
      try {
        // ‏وشعارُ المعلم وصورُ بطاقاته معها: ما يغيّره المشرفُ يصل بالدورة نفسها.
        unawaited(_contentService
            .fetchTeacherBranding(widget.profile)
            .then((branding) {
          if (branding != null &&
              branding != TeacherBranding.current.value) {
            unawaited(TeacherBranding.apply(branding));
          }
        }));
        final access =
            await _contentService.fetchCardPermissions(widget.profile);
        if (access == null || !mounted) return;
        setState(() => _cardAccess = access);
      } finally {
        _cardAccessLoad = null;
      }
    }();
  }

  /// معرّف البطاقة كما يعرفه الخادم: ما بعد `portal.` في مفتاح عنوانها.
  static String _cardIdOf(_HomeSection section) =>
      section.titleKey.replaceFirst('portal.', '');

  /// بطاقتا الروضة لا تظهران إلا في نطاقهما، وسائرُ البطاقات دائماً — إلا
  /// ما تخفيه النسخةُ المفتوحة ([openEditionHiddenCards]).
  bool _isCardVisible(int index) {
    if (_isHiddenByEdition(index)) return false;
    final context = _academicContext;
    return switch (index) {
      recitationModule => quranRecitationAllowedFor(
          grade: context?.grade,
          subject: context?.subject,
          lesson: context?.lesson,
        ),
      writingModule => tracingAllowedFor(
          grade: context?.grade,
          subject: context?.subject,
        ),
      kgWorldModule => kgVoiceGamesAllowedFor(
          grade: context?.grade,
          subject: context?.subject,
        ),
      _ => true,
    };
  }

  /// بطاقةٌ لا تظهر في النسخة المفتوحة، أو أخفاها المشرفُ عن الزائر: لا
  /// تُعرض ولا تُفتح من أيّ طريق (تنبيهُ رسالة، دعوةُ تحدٍّ).
  bool _isHiddenByEdition(int index) =>
      index >= 0 &&
      index < _homeSections.length &&
      (cardHiddenByEdition(_cardIdOf(_homeSections[index])) ||
          DemoMode.hidesCard(_cardIdOf(_homeSections[index])));

  bool _isCardLocked(int index) =>
      index >= 0 &&
      index < _homeSections.length &&
      (_cardAccess[_cardIdOf(_homeSections[index])] == false || _isTeaser(index));

  /// بطاقةٌ يعرّفها وضعُ الزائر برسالةٍ ولا يفتحها.
  bool _isTeaser(int index) =>
      DemoMode.active &&
      index >= 0 &&
      index < _homeSections.length &&
      DemoMode.teaserCards.contains(_cardIdOf(_homeSections[index]));

  /// «احصل على حساب رسمي»: مقارنةُ الباقات وطلبُ الاشتراك.
  void _openPlans() {
    // ‏الزائرُ لا يرى الباقات أبداً: يُدلّ على المشرف وحده.
    if (DemoMode.active) return _contactAdmin();
    StudentSoundService.instance.playTap();
    Navigator.of(context).push(
      StudentPageRoute<void>(builder: (_) => PlansScreen(apiBaseUrl: widget.apiBaseUrl)),
    );
  }

  /// الزائر: «صلاحيات الحساب غير مفعّلة» وزرّا التواصل مع المشرف — بدل الباقات.
  void _contactAdmin() {
    StudentSoundService.instance.playTap();
    showGuestRegisteredOnly(context);
  }

  /// رسالةُ بطاقةٍ للحساب الرسمي يراها الزائر: ما الذي تفعله، ولمن هي.
  void _showTeaser(String card) {
    StudentSoundService.instance.play(StudentSoundCue.warning);
    const emojis = {'solver': '🧮', 'meeting': '🎥', 'challenge': '⚔️', 'tutor': '🤖'};
    showDemoDialog<void>(
      context: context,
      key: ValueKey('demo-teaser-$card'),
      emoji: emojis[card] ?? '🔒',
      title: tr('portal.$card'),
      body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('demo.teaser.$card'), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: DemoPalette.gold.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: DemoPalette.gold.withValues(alpha: 0.6)),
          ),
          child: Column(children: [
            Text(tr('guest.registeredOnly.title'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w900, color: DemoPalette.goldDeep)),
            const SizedBox(height: 4),
            Text(tr('guest.registeredOnly.body'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
          ]),
        ),
      ]),
      actions: [
        const GuestContactButtons(key: ValueKey('demo-teaser-contact')),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('demo.ok'))),
      ],
    );
  }

  void _showPlanLocked() {
    StudentSoundService.instance.play(StudentSoundCue.warning);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const ValueKey('plan-locked'),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF92400E),
        content: Text(tr('plans.cardNotIncluded'), style: const TextStyle(fontWeight: FontWeight.w800)),
        action: SnackBarAction(label: tr('plans.view'), textColor: const Color(0xFFFDE68A), onPressed: _openPlans),
      ));
  }

  void _showCardLocked() {
    StudentSoundService.instance.play(StudentSoundCue.warning);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF374151),
        content: Row(
          children: [
            const Icon(Icons.lock_rounded, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr('cards.locked'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// تُملأ بياناتُ البطاقات للدرس الجاري قبل أن تُلمس، فتُفتح كلُّ بطاقةٍ على
  /// محتواها فوراً ([StudentContentService.prefetchCards]).
  void _prefetchCards() => _contentService.prefetchCards(widget.profile, _academicContext);

  /// يفتح البطاقة فوراً على ما يعرفه من صلاحياتها.
  ///
  /// كانت تنتظر قراءةَ الصلاحيات من المصدر قبل كل فتح (حتى أربع ثوانٍ)، فيلمس
  /// الطفلُ البطاقة ولا يحدث شيءٌ ثانيتين أو ثلاثاً على شبكة التابلت. والصلاحياتُ
  /// تُقرأ دورياً في الخلفية أصلاً ([_loadCardAccess])، فما في الذاكرة حديث:
  /// المقفلةُ تُردّ برسالتها، والمفتوحةُ تُفتح في لحظتها — وتُقرأ الصلاحياتُ
  /// بعدها، فبطاقةٌ أغلقها المعلمُ للتوّ لا تُفتح من اللمسة التالية.
  Future<void> _openCard(int index) async {
    if (_isHiddenByEdition(index)) return;
    unawaited(_loadCardAccess());
    if (_isTeaser(index)) {
      _showTeaser(_cardIdOf(_homeSections[index]));
      return;
    }
    if (_isCardLocked(index)) {
      final card = _cardIdOf(_homeSections[index]);
      // ‏بطاقةٌ لا تشملها باقةُ الطالب: تُقال الباقةُ لا «أغلقها معلّمك».
      if (!planAllowsCard(widget.profile.subscriptionPlan, card)) {
        _showPlanLocked();
        return;
      }
      _showCardLocked();
      return;
    }
    _openModule(index);
  }

  /// يفتح ساحةَ «تحدَّ زملاءك» — من بطاقتها، أو لدعوةٍ وصلت والطالبُ في مكانٍ آخر.
  void _openDuel({DuelInviteEvent? invite}) {
    _duelOpen = true;
    Navigator.of(context)
        .push(
          StudentPageRoute<void>(
            immersive: true,
            builder: (_) => StudentDuelScreen(
              profile: widget.profile,
              duelService: _duelService,
              challengeService: _challengeService,
              leaderboardService: _leaderboardService,
              academicContext: _academicContext,
              initialInvite: invite,
            ),
          ),
        )
        .whenComplete(() {
      _duelOpen = false;
      // جوهرةُ الفوز تُصرف في الخادم، فرصيدُ الواجهة يُقرأ عند العودة.
      if (mounted) _loadGamification();
    });
  }

  /// ينضمّ إلى قناة صفّه: «متصل» لزملائه ما دام التطبيقُ أمامه.
  void _joinClass() {
    if (DemoMode.active) return;
    final key = _classKey;
    if (key.isEmpty) return;
    unawaited(_duelService.joinClass(classKey: key, myId: widget.profile.id));
  }

  /// دعوةُ تحدٍّ والطالبُ خارج الساحة: تُفتح له الساحةُ ونافذةُ الدعوة فيها،
  /// فيختار «موافق» أو «مشغول».
  void _onInviteAnywhere(DuelInviteEvent event) {
    if (!mounted || _duelOpen || event.kind != DuelInviteKind.invite) return;
    // ‏أغلق المعلّمُ بطاقةَ التحدي: لا يُسحب الطالبُ إليها، ويعرف الداعي فوراً.
    if (_isCardLocked(9) || _isHiddenByEdition(9)) {
      _duelService.replyInvite(to: event.fromId, matchId: event.matchId, accepted: false);
      unawaited(_duelService
          .respond(matchId: event.matchId, accept: false)
          .then((_) {}, onError: (_) {}));
      return;
    }
    _hideChatBanner();
    _openDuel(invite: event);
  }

  // ── تنبيهُ الرسائل ──

  void _onChatArrival(ChatArrival arrival) {
    if (!mounted || _chatOpen) return;
    final overlay = Navigator.maybeOf(context, rootNavigator: true)?.overlay;
    if (overlay == null) return;
    _hideChatBanner();
    StudentSoundService.instance.play(StudentSoundCue.success);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: ChatArrivalBanner(
          arrival: arrival,
          onOpen: () {
            _hideChatBanner();
            if (mounted && !_chatOpen) unawaited(_openCard(8));
          },
          onClose: _hideChatBanner,
        ),
      ),
    );
    overlay.insert(entry);
    _chatBanner = entry;
    _chatBannerTimer = Timer(const Duration(seconds: 7), _hideChatBanner);
  }

  void _hideChatBanner() {
    _chatBannerTimer?.cancel();
    _chatBannerTimer = null;
    final entry = _chatBanner;
    _chatBanner = null;
    if (entry != null && entry.mounted) entry.remove();
  }

  Future<void> _loadGamification() async {
    // ‏الزائرُ: جواهرُه ومستواه ومكافآتُه أصفارٌ دائماً.
    if (DemoMode.active) return;
    final previous = _gamification;
    StudentGamification? updated;
    try {
      final result = await _contentService.checkStreak(widget.profile);
      updated = result.snapshot;
    } catch (_) {
      try {
        updated = await _contentService.fetchGamification(widget.profile);
      } catch (_) {}
    }
    if (updated == null || !mounted) return;
    setState(() => _gamification = updated!);
    _celebrateProgress(previous, updated);
  }

  /// Completes the gamification loop: whenever a lesson, video, quiz or game
  /// closed and came back with more XP/gems than before, celebrate right
  /// here on the home screen with confetti, a reward chime and a random
  /// Arabic encouragement — instead of only the module screen's own toast.
  void _celebrateProgress(
    StudentGamification previous,
    StudentGamification updated,
  ) {
    if (!mounted) return;
    // ‏النسخةُ المفتوحة: لا احتفالَ ولا تصفيقَ ولا رسالةَ بكسب جواهر أو XP.
    if (openEditionActive) return;
    // ما انتظر من قبل يُحسب معه: احتفالٌ واحدٌ بالحصيلة كلّها.
    final from = _pendingFrom ?? previous;
    final gainedXp = updated.xp - from.xp;
    final gainedGems = updated.gems - from.gems;
    if (gainedXp <= 0 && gainedGems <= 0) return;

    if (!_greetingDone || _inCard) {
      // الترحيبُ يُقال، أو الطالبُ داخل بطاقة: المكافأةُ بعد الترحيب وفي
      // الواجهة، لا فوقه ولا داخل البطاقة.
      _pendingFrom = from;
      return;
    }
    _pendingFrom = null;

    if (!(MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
      _rewardController.play();
    }
    StudentSoundService.instance.playCelebration(gems: gainedGems > 0);
    final phrase = StudentSoundService.instance.playEncouragementArabic();

    // ‏النسخةُ المفتوحة لا تعرض الـXP ولا الجواهر: التشجيعُ وحده.
    final parts = <String>[];
    if (!openEditionActive) {
      if (gainedXp > 0) parts.add('+$gainedXp XP');
      if (gainedGems > 0) parts.add(trf('home.gems', {'count': gainedGems}));
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(parts.isEmpty ? phrase : '$phrase ${parts.join(tr('home.and'))}')),
    );
  }

  /// ما كان عليه الطالبُ قبل أوّل مكافأةٍ تنتظر انتهاءَ الترحيب.
  StudentGamification? _pendingFrom;

  @override
  void dispose() {
    TeacherBranding.current.removeListener(_onBrandingChanged);
    _artTop.dispose();
    _greetingCap?.cancel();
    studentRouteObserver.unsubscribe(this);
    _stopCardAccessPoll();
    _lifecycle?.dispose();
    _dealCue?.cancel();
    _dealTracker.dispose();
    _rewardController.dispose();
    unawaited(_invitesAnywhere?.cancel());
    unawaited(_chatArrivals?.cancel());
    _hideChatBanner();
    _chatInbox?.dispose();
    _duelService.dispose();
    super.dispose();
  }

  Future<void> _signOut() async {
    StudentSoundService.instance.playTap();
    try {
      // ‏الزائرُ لم يدخل الخادمَ أصلاً: لا جلسةَ تُغلق هناك.
      if (!DemoMode.active) await widget.authService.client.auth.signOut();
    } catch (_) {}
    widget.authService.clearApiSession();
    DemoMode.exit();
    if (!mounted) return;
    await Navigator.of(context).pushAndRemoveUntil(
      StudentPageRoute<void>(
        builder: (_) => LoginScreen(
          authService: widget.authService,
          initializationError: null,
          apiBaseUrl: widget.apiBaseUrl,
        ),
      ),
      (_) => false,
    );
  }

  void _openModule(int index) {
    StudentSoundService.instance.playTap();
    // The portal introduces itself.
    //
    // Spoken here rather than inside each destination screen: there are ten
    // of them, several sharing a screen with different arguments, and the one
    // thing they all have in common is being opened from this method. The
    // music is already stepping aside by the time the line starts — the route
    // push that follows triggers `didPushNext`.
    // ── إلا بطاقةً تملك صوتَها ──
    //
    // `speakPortal` ترتدّ إلى `generic_ar.mp3` لمفتاحٍ لا تسجيلَ له، وهي
    // تنتظر قراءةَ بيان الأصول قبل أن تشغّل. فكانت تنطلق من هنا، ثم تشغّل
    // شاشةُ المذاكرة مقطعَها في `initState`، ثم يعود انتظارُ البيان فيحلّ
    // المقطعُ العامُّ محلَّ مقطع الشاشة على المشغّل نفسه.
    //
    // فسُمع صوتٌ ليس صوتَ البطاقة، والملفُّ صحيحٌ في مكانه. والحلُّ أن
    // تُترك البطاقةُ التي لها مقطعٌ خاصّ تنطق بنفسها.
    if (index >= 0 &&
        index < _homeSections.length &&
        !_homeSections[index].ownsVoice) {
      unawaited(StudentSoundService.instance.speakPortal(
        _homeSections[index].titleKey,
      ));
    }
    final modules = [
      StudentContentModule.lesson,
      StudentContentModule.games,
    ];

    if (index == 1) {
      Navigator.of(context)
          .push(
        StudentPageRoute<CinemaEarnRoute>(
          immersive: true,
          builder: (_) => StudentCinemaScreen(
            profile: widget.profile,
            authService: widget.authService,
            apiBaseUrl: widget.apiBaseUrl,
            academicContext: _academicContext,
          ),
        ),
      )
          .then((earn) {
        _loadGamification();
        // من نافذة الفيديو المقفل: «شرح الدرس» أو «الاختبارات» — حيث تُكسب
        // الجواهر. تُفتح عبر `_openCard` فتمرّ بفحص صلاحيات البطاقة.
        if (!mounted || earn == null) return;
        unawaited(_openCard(earn == CinemaEarnRoute.lesson ? 0 : 5));
      });
      return;
    }

    if (index == 3) {
      _openPersonality();
      return;
    }

    if (index == 4) {
      _openTutor();
      return;
    }

    if (index == 5) {
      Navigator.of(context)
          .push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => StudentQuizScreen(
            profile: widget.profile,
            contentService: StudentContentService(
              widget.authService.client,
              baseUrl: widget.apiBaseUrl,
              authService: widget.authService,
            ),
            academicContext: _academicContext,
          ),
        ),
      )
          .then((_) => _loadGamification());
      return;
    }

    if (index == 6) {
      _openProblemSolver();
      return;
    }

    if (index == 7) {
      _openTutor(liveMeeting: true);
      return;
    }

    if (index == 8 && DemoMode.active) {
      Navigator.of(context).push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => DemoChatScreen(onGetAccount: _contactAdmin),
        ),
      );
      return;
    }

    if (index == 8) {
      // ‏الدردشةُ تعرض الجديدَ بنفسها: لا تنبيهَ فوقها، ويعود بعد إغلاقها.
      _chatOpen = true;
      _hideChatBanner();
      _chatInbox?.pause();
      Navigator.of(context)
          .push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => StudentChatScreen(
            profile: widget.profile,
            apiBaseUrl: widget.apiBaseUrl,
            authService: widget.authService,
          ),
        ),
      )
          .whenComplete(() {
        _chatOpen = false;
        if (mounted) _chatInbox?.resume(quietly: true);
      });
      return;
    }

    if (index == kgWorldModule) {
      Navigator.of(context)
          .push(
            StudentPageRoute<void>(
              immersive: true,
              builder: (_) => KgWorldScreen(
                // ‏لوحاتُ الطفل باسمه وحده على التابلت، وفي سحابته.
                account: ColoringAccount(
                  studentId: widget.profile.id,
                  cloud: DemoMode.active ? null : ColoringCloud(baseUrl: widget.apiBaseUrl, authService: widget.authService),
                ),
              ),
            ),
          )
          .then((_) => _loadGamification());
      return;
    }

    if (kindergartenModules.contains(index)) {
      final academic = _academicContext;
      if (academic == null) return;
      final service = StudentContentService(
        widget.authService.client,
        baseUrl: widget.apiBaseUrl,
        authService: widget.authService,
      );
      Navigator.of(context)
          .push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => index == recitationModule
              ? QuranRecitationCardScreen(
                  profile: widget.profile,
                  contentService: service,
                  academicContext: academic,
                )
              : WritingCardScreen(
                  profile: widget.profile,
                  contentService: service,
                  academicContext: academic,
                ),
        ),
      )
          .then((_) => _loadGamification());
      return;
    }

    if (index == 10) {
      Navigator.of(context).push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => StudentStudyScreen(
            profile: widget.profile,
            studyService: _studyService,
            // لصرف جواهر المغامرة في ختامها.
            contentService: _contentService,
            academicContext: _academicContext,
          ),
        ),
      );
      return;
    }

    // Index 9 — «تحدَّ زملاءك»: حلبةُ المبارزة بين زملاء الصفّ.
    //
    // ── وبطاقةٌ واحدة لا اثنتان ──
    // كانت هذه البطاقةُ تفتح لعباً منفرداً على أسئلة الدرس، وأُضيفت للحلبة
    // بطاقةٌ ثانية. فصار في الرفّ موضعان يقولان «تحدّ» ولا يفرّق بينهما
    // طفلٌ بالاسم. فحلّت الحلبةُ محلَّ اللعب المنفرد في هذه البطاقة.
    //
    // ومفتاحُ العنوان `portal.challenge` كما كان — لا `portal.duel` — فيبقى
    // لها مقطعُها الصوتيُّ `challenge_ar.mp3` وخلفيّتُها وصورتُها. والنصُّ
    // وحده تغيّر.
    // ‏الزائر: مباراةٌ مع «روبوت منارة» على الجهاز، بثلاثة أسئلةٍ من درسه.
    if (index == 9 && DemoMode.active) {
      final academic = _academicContext;
      Navigator.of(context).push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => DemoDuelScreen(
            questions: DemoContent.lessonQuestions(
              lessonId: academic?.lessonId ?? '',
              subject: academic?.subject,
              lessonName: academic?.lesson,
              grade: academic?.grade ?? widget.profile.grade,
            ),
            lessonName: academic?.lesson,
            onGetAccount: _contactAdmin,
          ),
        ),
      );
      return;
    }

    if (index == 9) {
      _openDuel();
      return;
    }

    Navigator.of(context)
        .push(
      StudentPageRoute<void>(
        immersive: true,
        builder: (_) => StudentContentScreen(
          profile: widget.profile,
          authService: widget.authService,
          apiBaseUrl: widget.apiBaseUrl,
          academicContext: _academicContext,
          // The first card is "شرح الدرس"; the cinema card is handled above.
          // Subtracting one here made the first card access modules[-1].
          initialModule: modules[index == 0 ? 0 : index - 1],
        ),
      ),
    )
        .then((_) => _loadGamification());
  }

  /// Opens the adventure map to pick another lesson and, if the student
  /// starts it, swaps the lesson every card works against.
  ///
  /// The hierarchy is read fresh from Supabase every time the switcher
  /// opens, so a branch the teacher deleted is gone on the student's very
  /// next look; the last good copy is used only when the read fails.
  Future<void> _changeLesson() async {
    StudentSoundService.instance.playTap();
    final messenger = ScaffoldMessenger.of(context);
    // ── طازجةٌ عند كل فتح ──
    // كانت الشجرةُ تُحفظ حتى يغادر الطالبُ الواجهة، فما حذفه المعلمُ من
    // «الإعدادات الأكاديمية» يبقى في القائمة ما دام الطالب فيها. فتُقرأ من
    // Supabase عند كل فتحٍ للقائمة، والمحفوظةُ لا تُستعمل إلا إن تعذّرت القراءة.
    if (_loadingSelection) return;
    setState(() => _loadingSelection = true);
    try {
      _selectionData =
          await _contentService.fetchAcademicSelectionData(widget.profile);
    } catch (_) {
      // شبكةٌ متقطّعة: آخرُ نسخةٍ ناجحة خيرٌ من قائمةٍ فارغة.
    } finally {
      if (mounted) setState(() => _loadingSelection = false);
    }
    if (!mounted) return;
    final data = _selectionData;
    if (data == null || data.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('home.pathLoadFailed'))),
      );
      return;
    }

    // ‏خريطةُ المغامرة نفسُها التي اختار بها مسارَه أوّلَ مرّة، على درسه الحاليّ،
    // ‏و«ابدأ المغامرة» تعود بالمسار الجديد إلى هنا.
    final chosen = await Navigator.of(context).push<AcademicContext>(
      StudentPageRoute<AcademicContext>(
        builder: (_) => AcademicSelectionScreen(
          profile: widget.profile,
          authService: widget.authService,
          apiBaseUrl: widget.apiBaseUrl,
          initialData: data,
          pickOnly: true,
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _academicContext = chosen);
    _prefetchCards();
    unawaited(StudentPathMemory.save(
      widget.profile.id,
      chosen,
      upload: _contentService.savePath,
    ));
    StudentSoundService.instance.play(StudentSoundCue.success);
    messenger.showSnackBar(
      SnackBar(content: Text(trf('home.lessonChosen', {'lesson': chosen.lesson}))),
    );
  }

  /// [from]: مستطيلُ ما لُمس. إن وُجد نمت الصفحةُ منه بتحوّل الحاوية
  /// (مواصفة الحركة §5.2) — من صورة الشخصية في الشريط إلى قائمة الشخصيات.
  void _openPersonality({Rect? from}) {
    Navigator.of(context).push(
      StudentPageRoute<void>(
        immersive: true,
        sourceRect: from,
        builder: (_) => StudentPersonalityScreen(
          profile: widget.profile,
          contentService: StudentContentService(widget.authService.client,
              baseUrl: widget.apiBaseUrl, authService: widget.authService),
          creatorUrl: const String.fromEnvironment('READY_PLAYER_ME_CREATOR_URL'),
        ),
      ),
    );
  }

  /// يستعيد آخرَ مسارٍ اختاره الطالب، إن كان ما زال في شجرة الدروس.
  Future<void> _restorePath() async {
    final remembered = await StudentPathMemory.load(
      widget.profile.id,
      remote: widget.profile.lastPath,
    );
    if (remembered == null || !mounted) return;
    AcademicSelectionData? data = _selectionData;
    if (data == null) {
      try {
        data = await _contentService.fetchAcademicSelectionData(widget.profile);
      } catch (_) {
        return;
      }
      if (!mounted) return;
      _selectionData = data;
    }
    final restored = StudentPathMemory.restore(
      data,
      remembered,
      allowsSubject: widget.profile.allowsSubject,
    );
    // ولا يُبدَّل درسٌ اختاره الطالبُ بينما كان هذا يُقرأ.
    if (restored != null && _academicContext == null) {
      setState(() => _academicContext = restored);
      _prefetchCards();
    }
  }

  Future<void> _openTutor({bool liveMeeting = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    if (liveMeeting && !widget.profile.canAccessLiveMeeting) {
      messenger.showSnackBar(
        SnackBar(content: Text(tr('home.meetingOff'))),
      );
      return;
    }
    // Looking up the teacher takes a round trip, during which the card
    // still accepts taps. Without this guard an impatient second tap
    // stacked a second lookup and a second screen on top of the first.
    if (_openingTutor) return;
    _openingTutor = true;
    try {
      final selection = await StudentContentService(
        widget.authService.client,
        baseUrl: widget.apiBaseUrl,
        authService: widget.authService,
      ).fetchTutorExperience(
        widget.profile,
        academicContext: _academicContext,
        type: liveMeeting
            ? TutorExperienceType.liveMeeting
            : TutorExperienceType.virtualTeacher,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => StudentTutorScreen(
            selection: selection,
          apiBaseUrl: widget.apiBaseUrl,
          ),
        ),
      );
      if (mounted) _loadGamification();
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            liveMeeting
                ? tr('home.meetingLoadFailed')
                : tr('home.tutorLoadFailed'),
          ),
        ),
      );
    } finally {
      // Released on every path, including the failing one — otherwise one
      // failed lookup would leave the card permanently unresponsive.
      _openingTutor = false;
    }
  }

  Future<void> _openProblemSolver() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final lessons = await StudentContentService(
        widget.authService.client,
        baseUrl: widget.apiBaseUrl,
        authService: widget.authService,
      ).fetchLessons(widget.profile, academicContext: _academicContext);
      if (!mounted) return;
      await Navigator.of(context).push(
        StudentPageRoute<void>(
          immersive: true,
          builder: (_) => StudentProblemSolverScreen(
            lessons: lessons,
            apiBaseUrl: widget.apiBaseUrl,
            profile: widget.profile,
            contentService: StudentContentService(
              widget.authService.client,
              baseUrl: widget.apiBaseUrl,
              authService: widget.authService,
            ),
            authService: widget.authService,
            academicContext: _academicContext,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(tr('home.solverLoadFailed'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Below this the bar cannot hold a labelled button and the four
    // controls beside it. Measured against the overflow, not guessed.
    final narrowBar = size.width < 560;

    return StudentNoBack(
      child: Scaffold(
      backgroundColor: StudentSurface.ground(context),
      appBar: AppBar(
        // No back arrow. The hub is where a signed-in student lives, and
        // everything behind it in the stack is a screen they have already
        // finished with. Without this the bar would draw one automatically
        // and it would be the one way back that PopScope does not close.
        automaticallyImplyLeading: false,
        // The enlarged mark is 54px and its pill adds 14px of padding, so
        // 70 left only 2px of slack — raised so the bigger logo cannot
        // press against the bar.
        toolbarHeight: 82,
        titleSpacing: narrowBar ? 6 : 16,
        title: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(9, 7, 14, 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white),
            boxShadow: const [
              BoxShadow(
                color: Color(0x224F46E5),
                blurRadius: 18,
                offset: Offset(0, 7),
              ),
            ],
          ),
          // The mark is bigger and the old tiny "SMART EDU" line is
          // replaced by the app's full Arabic name. FittedBox keeps that
          // longer name from ever widening the bar past its room.
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ManaraLogo(size: narrowBar ? 42 : 54),
              // On a phone the mark alone names the app, and the words beside
              // it were part of what pushed the bar past its width.
              if (!narrowBar) const SizedBox(width: 10),
              if (!narrowBar) Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    tr('app.name'),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: Colors.black,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          // Changing the lesson without going back to the path screen.
          // Every card reads the hub's lesson when it opens, so one
          // change here reaches the explanation, the cinema, the teacher
          // and the reading challenge together.
          // A labelled button rather than a bare glyph. This is the one
          // control that changes what every other card shows, so it says
          // what it does instead of leaving a student to guess at an
          // icon. It collapses to just the icon on a narrow bar.
          // ‏وفي النسخة المفتوحة زرٌّ كبيرٌ تحت الشريط ([_OpenLessonBar]) بدلَه.
          if (!openEditionActive)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: narrowBar ? 0 : 4, vertical: 8),
            child: _loadingSelection
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    ),
                  )
                : Tooltip(
                    message: tr('hub.changeLessonTooltip'),
                    // The comment above has always said this collapses to
                    // the icon on a narrow bar. It never did, and the
                    // label plus the four controls after it overflowed a
                    // portrait phone's bar by 81px — an error the student
                    // saw as a yellow-and-black bar across the top.
                    // ‏كبسولةٌ متحرّكة تدعو إليها (انظر [ChangeLessonButton])، وفي الشريط
                    // ‏الضيّق أيقونتُها وحدها كما كانت.
                    child: ChangeLessonButton(
                      narrow: narrowBar,
                      label: tr('hub.changeLesson'),
                      onPressed: _changeLesson,
                    ),
                  ),
          ),
          // Theme and language, side by side, on the one bar a student
          // sees on every visit.
          const StudentDisplayToggles(color: Color(0xFF0E5F6B)),
          // The profile icon is the chosen character too, so the bar and
          // the card always agree.
          Padding(
            padding: EdgeInsets.symmetric(horizontal: narrowBar ? 0 : 4),
            child: Builder(
              builder: (avatarContext) => StudentAvatarView(
                size: narrowBar ? 34 : 38,
                onTap: () => _openPersonality(from: motionRectOf(avatarContext)),
              ),
            ),
          ),
          const StudentSoundToggle(),
          IconButton(
            onPressed: _signOut,
            tooltip: tr('home.signOut'),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
        // Level, XP and gems live here and nowhere else — they used to be
        // printed three times over (avatar room, progress card, and the
        // card's own level pill).
        // ‏النسخةُ المفتوحة: لا مستوى ولا XP ولا جواهر — زرُّ «تغيير الدرس» كبيراً
        // ‏في مكانها، أبرزَ ما في الرأس.
        bottom: openEditionActive
            ? PreferredSize(
                preferredSize: const Size.fromHeight(_OpenLessonBar.height),
                child: _OpenLessonBar(
                  loading: _loadingSelection,
                  onPressed: _changeLesson,
                ),
              )
            // ‏الزائر: لا مستوى ولا XP ولا جواهر — هي أصفارٌ دائماً عنده.
            : DemoMode.active
                ? null
                : PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: _TopStatsBar(
            stats: _gamification,
            // The "تقدمك ومكافآتك" panel was the only way into the
            // achievements screen, so the badges inherit that route
            // rather than the screen becoming unreachable with it.
            onPressed: () {
              StudentSoundService.instance.playTap();
              Navigator.of(context).push(
                StudentPageRoute<void>(
                  immersive: true,
                  builder: (_) => StudentProgressScreen(
                    profile: widget.profile,
                    stats: _gamification,
                    leaderboardService: _leaderboardService,
                  ),
                ),
              );
            },
          ),
        ),
      ),
      body: Stack(
        children: [
          _LighthouseBackdrop(artTop: _artTop),
          StudentCelebration(controller: _rewardController),
          SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: SingleChildScrollView(
                  // The dashboard is the one place a scroll is legitimate —
                  // it genuinely has more content than any phone screen
                  // holds. Clamping rather than bouncing so it does not
                  // read as a stray drag on a screen that nearly fits.
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    size.width >= 700 ? 18 : 0,
                    8,
                    size.width >= 700 ? 18 : 0,
                    32,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Builder(builder: (context) {
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) => _measureHeader());
                    return Column(
                      key: _headerKey,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ‏شريطُ الترحيب: اسمُ الطالب وصفُّه، ثم المسارُ ثم البطاقات.
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                          child: StudentWelcomeBanner(
                            name: widget.profile.name,
                            grade: (_academicContext?.grade.trim().isNotEmpty ?? false)
                                ? _academicContext!.grade
                                : widget.profile.grade,
                          ),
                        ),
                        if (_academicContext != null) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: _AcademicContextSummary(
                              academicContext: _academicContext!,
                            ),
                          ),
                        ],
                      ],
                    );
                  }),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: BouncyText(
                      tr('home.pickPortal'),
                      fontSize: 32,
                    ),
                  ),
                  const SizedBox(height: 7),
                  // الإرشاد أصغر وألطف من العنوان فوقه: يُقرأ جملةً لا
                  // عنواناً ثانياً يزاحم الأول.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: BouncyText(
                      tr('home.pickPortalHint'),
                      fontSize: 19,
                      maxScale: 1.12,
                      minScale: 0.92,
                    ),
                  ),
                  const SizedBox(height: 13),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _HomeSectionGrid(
                      onSectionPressed: (index) => unawaited(_openCard(index)),
                      isLocked: _isCardLocked,
                      isVisible: _isCardVisible,
                      dealTracker: _dealTracker,
                      chatUnread: _chatInbox?.unread,
                    ),
                  ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _HomeSection {
  const _HomeSection({
    required this.titleKey,
    required this.subtitleKey,
    required this.descriptionKey,
    required this.image,
    required this.colors,
    required this.accent,
    this.ownsVoice = false,
    this.duelFace = false,
  });

  /// Translation keys rather than finished text, because the table below
  /// is `const` and a `const` list cannot hold a value that changes with
  /// the language. Resolving at build time is what lets the rail switch
  /// from Arabic to English without rebuilding the data itself.
  final String titleKey;
  final String subtitleKey;

  /// اسمُ البطاقة: ما كتبه المشرف لمعلم الطالب إن وُجد — نفسُه في
  /// العربية والإنجليزية — وإلا ترجمتُها المعتادة.
  String get title => brandedCardTitle(titleKey.replaceFirst('portal.', ''));
  String get subtitle => tr(subtitleKey);

  /// Read out by the screen reader, so it follows the language like
  /// every other label on the card.
  final String descriptionKey;

  /// ألها مقطعٌ صوتيٌّ خاصٌّ تشغّله شاشتُها؟
  ///
  /// فلا تنطق الواجهةُ سطرَ البوابة لها — والاثنان على مشغّلٍ واحد،
  /// فيحلّ المتأخّرُ محلّ الأوّل.
  final bool ownsVoice;

  /// تُرسم بوجه بطاقة اللعب المجسّمة [PeerChallengeCard] بدل اللوح الزجاجيّ
  /// والصورة. والحركةُ — التنفّس والميلان ونابضُ الضغط — هي حركةُ أخواتها.
  final bool duelFace;

  String get description => tr(descriptionKey);

  /// The portal's own 3D artwork. Each card is now a distinct illustration
  /// rather than a stock glyph on a coloured square, so adding a portal
  /// means adding an entry here with its asset — no per-card widget.
  final String image;
  final List<Color> colors;
  final Color accent;
}

class _AcademicContextSummary extends StatelessWidget {
  const _AcademicContextSummary({required this.academicContext});

  final AcademicContext academicContext;

  @override
  Widget build(BuildContext context) {
    return Student3DCard(
      maxTilt: 0.035,
      child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x8099F6E4), width: 1.4),
      ),
      child: Row(
        children: [
          const Icon(Icons.auto_stories_rounded, color: Color(0xFF0B8693)),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              academicContext.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF115E59),
                fontSize: 12,
                fontWeight: FontWeight.w800,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}


const _homeSections = <_HomeSection>[
  _HomeSection(
    titleKey: 'portal.lesson',
    subtitleKey: 'portal.lesson.sub',
    descriptionKey: 'portal.lesson.desc',
    image: 'assets/images/icon_teacher.png',
    colors: [Color(0xFF9A5B09), Color(0xFFF59E0B)],
    accent: Color(0xFFFFE08A),
  ),
  _HomeSection(
    titleKey: 'portal.cinema',
    subtitleKey: 'portal.cinema.sub',
    descriptionKey: 'portal.cinema.desc',
    image: 'assets/images/icon_cinema.png',
    colors: [Color(0xFF0B5D66), Color(0xFF0B8693)],
    accent: Color(0xFF9EEBEA),
  ),
  _HomeSection(
    titleKey: 'portal.games',
    subtitleKey: 'portal.games.sub',
    descriptionKey: 'portal.games.desc',
    image: 'assets/images/icon_game.png',
    colors: [Color(0xFF4B267F), Color(0xFF8B5CF6)],
    accent: Color(0xFFE9D5FF),
  ),
  _HomeSection(
    titleKey: 'portal.personality',
    subtitleKey: 'portal.personality.sub',
    descriptionKey: 'portal.personality.desc',
    image: 'assets/images/icon_prof.png',
    colors: [Color(0xFF9B3E68), Color(0xFFE05A86)],
    accent: Color(0xFFFFD0DF),
  ),
  _HomeSection(
    titleKey: 'portal.tutor',
    subtitleKey: 'portal.tutor.sub',
    descriptionKey: 'portal.tutor.desc',
    image: 'assets/images/icon_avatar.png',
    colors: [Color(0xFF274E76), Color(0xFF1394D2)],
    accent: Color(0xFFBAE6FD),
  ),
  _HomeSection(
    titleKey: 'portal.quiz',
    subtitleKey: 'portal.quiz.sub',
    descriptionKey: 'portal.quiz.desc',
    image: 'assets/images/icon_quez.png',
    colors: [Color(0xFF165B4A), Color(0xFF16A085)],
    accent: Color(0xFFB7F7DD),
  ),
  _HomeSection(
    titleKey: 'portal.solver',
    subtitleKey: 'portal.solver.sub',
    descriptionKey: 'portal.solver.desc',
    image: 'assets/images/icon_ai.png',
    colors: [Color(0xFF7C3AED), Color(0xFFA855F7)],
    accent: Color(0xFFE9D5FF),
  ),
  _HomeSection(
    titleKey: 'portal.meeting',
    subtitleKey: 'portal.meeting.sub',
    descriptionKey: 'portal.meeting.desc',
    image: 'assets/images/icon_meet.png',
    colors: [Color(0xFFB45309), Color(0xFFF59E0B)],
    accent: Color(0xFFFFE4A3),
  ),
  _HomeSection(
    titleKey: 'portal.chat',
    subtitleKey: 'portal.chat.sub',
    descriptionKey: 'portal.chat.desc',
    image: 'assets/images/icon_chat.png',
    colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
    accent: Color(0xFFBFDBFE),
  ),
  // Index 9. Added at the end so every portal before it keeps the index
  // it already had — _openModule dispatches on position, and inserting
  // anywhere else would silently send a student to the wrong card.
  _HomeSection(
    titleKey: 'portal.challenge',
    subtitleKey: 'portal.challenge.sub',
    descriptionKey: 'portal.challenge.desc',
    image: 'assets/images/endless_challenge.png',
    colors: [Color(0xFF3B2A6B), Color(0xFF6D28D9)],
    accent: Color(0xFFDDD6FE),
    duelFace: true,
  ),
  // Index 10 — المذاكرة الذكية. في آخر القائمة للسبب نفسه: `_openModule`
  // يوزّع بالموضع، وإدراجُ بطاقةٍ في الوسط يرسل الطفل إلى بطاقةٍ أخرى.
  _HomeSection(
    titleKey: 'portal.study',
    subtitleKey: 'portal.study.sub',
    descriptionKey: 'portal.study.desc',
    image: 'assets/images/book.png',
    colors: [Color(0xFF5B21B6), Color(0xFFA21CAF)],
    accent: Color(0xFFF5D0FE),
    // شاشتُها تشغّل `booksound.mp3` بنفسها.
    ownsVoice: true,
  ),
  // Index 11 — «أبطال تسميع القرآن»: لدرس حفظ السور القصيرة في الروضة وحده.
  _HomeSection(
    titleKey: 'portal.recite',
    subtitleKey: 'portal.recite.sub',
    descriptionKey: 'portal.recite.desc',
    image: 'assets/images/icon_quran.png',
    colors: [Color(0xFF047857), Color(0xFF10B981)],
    accent: Color(0xFFA7F3D0),
    // شاشتُها تشغّل ترحيبَها بنفسها.
    ownsVoice: true,
  ),
  // Index 12 — «قلمي السحري»: لدروس الحروف والأرقام في الروضة وحدها.
  _HomeSection(
    titleKey: 'portal.write',
    subtitleKey: 'portal.write.sub',
    descriptionKey: 'portal.write.desc',
    image: 'assets/images/icon_writing.png',
    colors: [Color(0xFF1D4ED8), Color(0xFF38BDF8)],
    accent: Color(0xFFBAE6FD),
    ownsVoice: true,
  ),
  // Index 13 — «عالم الحكايات والمغامرات»: ألعابُ الروضة في «الثقافة العامة»
  // كلُّها في بطاقةٍ واحدة — الألوان والأشكال والحساب وأسئلةُ الروضة، و«لوحة
  // الألوان السحرية». شاشتُها تشغّل أصواتَ ألعابها بنفسها.
  _HomeSection(
    titleKey: 'portal.kgworld',
    subtitleKey: 'portal.kgworld.sub',
    descriptionKey: 'portal.kgworld.desc',
    image: 'assets/images/kg_general.png',
    colors: [Color(0xFF7C3AED), Color(0xFFEC4899)],
    accent: Color(0xFFFBCFE8),
    ownsVoice: true,
  ),
];

/// A shelf of wide 3D game-portal tiles — the module grid the student picks
/// a destination from. `SliverGridDelegateWithMaxCrossAxisExtent` sizes each
/// tile toward the target ~230x170 game-card proportions and fits as many
/// columns as the available (landscape-favoring) width allows, rather than
/// a fixed 2/3-column breakpoint.
/// The eight portals as a single horizontal rail instead of a vertical
/// grid.
///
/// The grid stacked into four rows and covered the whole lighthouse; one
/// row that scrolls sideways leaves the backdrop visible and reads as a
/// shelf of toys to swipe through. Indices are passed through untouched,
/// so every portal still opens exactly what it did before, and a future
/// bespoke design per portal only has to change [_SectionTile] — the rail
/// itself makes no assumption about what a card looks like beyond its
/// height.
class _HomeSectionGrid extends StatelessWidget {
  const _HomeSectionGrid({
    required this.onSectionPressed,
    required this.isLocked,
    required this.dealTracker,
    this.isVisible = _always,
    this.chatUnread,
  });

  /// رسائلُ تنتظر الطالب: عدّادٌ على بطاقة الدردشة.
  final ValueListenable<int>? chatUnread;

  /// بطاقةُ الدردشة (الموضع 8) بعدّاد رسائلها غير المقروءة في زاويتها.
  Widget _withUnread(int module, Widget card) {
    final unread = chatUnread;
    if (module != 8 || unread == null) return card;
    // ‏expand: البطاقةُ تأخذ إطارَها كاملاً كأخواتها، لا قيوداً مرخاةً من الـStack.
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        card,
        PositionedDirectional(
          top: -6,
          end: -4,
          child: IgnorePointer(
            child: ValueListenableBuilder<int>(
              valueListenable: unread,
              builder: (context, count, _) => count <= 0
                  ? const SizedBox.shrink()
                  : Semantics(
                      label: trf('chat.unreadBadge', {'n': '$count'}),
                      child: Container(
                        key: const ValueKey('chat-unread-badge'),
                        constraints: const BoxConstraints(minWidth: 30),
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: const [
                            BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 3)),
                          ],
                        ),
                        child: Text(
                          count > 99 ? '99+' : '$count',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  static bool _always(int index) => true;

  /// بطاقتا الروضة تُعرضان في نطاقهما وحده.
  final bool Function(int index) isVisible;

  final ValueChanged<int> onSectionPressed;

  /// هل أغلق المعلمُ أو المشرف البطاقةَ ذات هذا الموضع المنطقي؟
  final bool Function(int index) isLocked;
  final DealEntranceTracker dealTracker;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // The rail is sized from the screen's shorter edge so a phone in
    // landscape gets a shorter rail rather than one that eats the view.
    final shortest = math.min(size.width, size.height);
    final cardHeight = (shortest * 0.34).clamp(132.0, 178.0).toDouble();
    final cardWidth = (cardHeight * 1.32).clamp(150.0, 235.0).toDouble();

    // Room above and below the cards, and no clipping.
    //
    // The rail used to be exactly one card tall, which meant the viewport
    // cut every part of a card that was not at rest: the 16px it rises
    // under a finger, the breath, the 7% it grows by, and — most visibly —
    // the neon glow, whose outermost bloom reaches about 90px past the
    // card's own edge. A card cannot look like it is floating inside a box
    // trimmed to its exact size.
    //
    // The box is grown by twice `breathingRoom` and the same amount is
    // given back as cross-axis padding, so each card still lays out at
    // exactly `cardHeight` and only the space around it changed. The body
    // is a scroll view, so the extra height costs nothing on a short
    // screen.
    const breathingRoom = 46.0;

    // ‏الترتيبُ البصريّ بلا ما لا يظهر في هذا الدرس.
    final order = [
      for (final module in homeVisualOrder)
        if (isVisible(module)) module,
    ];

    return SizedBox(
      height: cardHeight + breathingRoom * 2,
      // Every card is built at once, not as it scrolls into view.
      //
      // This was a `ListView.separated`, which builds lazily: the cards past
      // the right edge did not exist yet, so their entrance never started.
      // A student saw two or three cards deal themselves in and the rest of
      // the rail apparently empty — and then, as they dragged sideways
      // looking for the others, each one sprang into its entrance the moment
      // it was built. That is what made the sequence look erratic and
      // out of order: it was not a timing problem, it was nine animations
      // waiting to be constructed.
      //
      // Nine cards is a small enough list to build eagerly, and that is what
      // makes the deal a single sequence the student can simply watch.
      child: SingleChildScrollView(
        // Named, because the page body is a scroll view too: finding the rail
        // by type picks whichever comes first in the tree, which is not this
        // one.
        key: const ValueKey('portal-rail'),
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        // Clip.none so the glow and the lift are not shaved off at the
        // rail's edges the moment a card reacts.
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(
          horizontal: 6,
          vertical: breathingRoom,
        ),
        child: Row(
          children: [
            for (var index = 0; index < order.length; index++) ...[
              if (index > 0) const SizedBox(width: 12),
              // ‏إطارٌ ثابتٌ واحدٌ لكلّ بطاقة: العرضُ والارتفاعُ نفسُهما تماماً،
              // ‏فلا تأخذ بطاقةٌ (الدردشة، اللقاء المباشر، التحدّي) مقاساً من محتواها.
              SizedBox(
                key: ValueKey('portal-frame-${_homeSections[order[index]].titleKey}'),
                width: cardWidth,
                height: cardHeight,
                // The deal sits outside the tile's key on purpose: the hub's
                // motion tests read the first `Transform` under that key and
                // assert on the card's own breath and tilt. Wrapping the key
                // would put this transform there instead.
                child: _withUnread(
                  order[index],
                  DealtCardEntrance(
                  index: index,
                  tracker: dealTracker,
                  child: _SectionTile(
                    // Named by its portal rather than its position, so the
                    // key survives the rail being reordered.
                    key: ValueKey(
                      'portal-tile-${_homeSections[order[index]].titleKey}',
                    ),
                    section: _homeSections[order[index]],
                    // Staggers each card's float so the rail breathes rather
                    // than pulsing as one block.
                    index: index,
                    locked: isLocked(order[index]),
                    // الموضعُ المنطقيّ لا البصريّ: المستقبِل يوزّع به.
                    onPressed: () => onSectionPressed(order[index]),
                  ),
                ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One portal in the rail: its own 3D illustration above the portal's name.
///
/// This replaced a gradient square with a white circular medallion and a
/// stock Material glyph inside it. Nine identical coloured boxes told a
/// child nothing about what each one opened; the illustrations do. The
/// card behind them is deliberately quiet — a soft translucent panel with
/// a rim tinted in the portal's own colour — so the artwork is what reads
/// and the lighthouse still shows through the rail.
class _SectionTile extends StatefulWidget {
  const _SectionTile({
    required this.section,
    required this.index,
    required this.onPressed,
    this.locked = false,
    super.key,
  });

  final _HomeSection section;
  final int index;
  final VoidCallback? onPressed;

  /// أغلقها المعلم أو المشرف: رماديةٌ بقفل. واللمسُ يبقى يصل إلى
  /// [onPressed] — هو من يقول للطالب لماذا لا تُفتح.
  final bool locked;

  @override
  State<_SectionTile> createState() => _SectionTileState();
}

class _SectionTileState extends State<_SectionTile>
    with TickerProviderStateMixin {
  /// The idle life of the card: a slow breath and a glow that swells with
  /// it, running whenever nothing is touching it.
  ///
  /// This is the second attempt at idle motion. The first was a vertical
  /// drift, which was removed for reading as restless — nine cards sliding
  /// on their own timers. The difference here is what moves: a breath is a
  /// scale and a depth change about its own centre, so the card stays put
  /// and appears to be alive rather than adrift, and the glow pulsing with
  /// it does the attracting that the travel was trying to do.
  ///
  /// Each card is given its own period and starts part-way into the cycle,
  /// so nine of them never breathe in unison — that lockstep is what makes
  /// a row of animated cards look mechanical.
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 3400 + (widget.index % 5) * 260),
  );

  /// The breath, eased at both ends so it never snaps at the turn.
  late final Animation<double> _idleCurve = CurvedAnimation(
    parent: _idle,
    curve: Curves.easeInOutSine,
  );

  /// The reaction to a finger or a pointer resting on the card: it rises,
  /// grows and lights its rim. Fast in, quick out — no lingering.
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 130),
    reverseDuration: const Duration(milliseconds: 190),
  );

  late final Animation<double> _liftCurve = CurvedAnimation(
    parent: _lift,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeOutCubic,
  );

  /// The push itself, separate from the lift.
  ///
  /// The lift says "this card is under your finger"; this says "you just
  /// pushed it". They have to be separate, because on a desktop the card
  /// is already lifted by the hover before the click ever lands — driving
  /// both from one controller means a click on a hovered card animates
  /// nothing at all, which is exactly how the old version felt.
  ///
  /// Unbounded and driven by a real spring rather than a curve: a curve
  /// plays a fixed shape over a fixed time, so releasing mid-press
  /// restarts it from wherever it happens to be and reads as a stutter. A
  /// spring carries the current velocity into the release, so a quick tap
  /// and a slow press settle differently — which is what physical means.
  late final AnimationController _push =
      AnimationController.unbounded(vsync: this);

  /// Going down: very stiff, so the card answers the finger the instant it
  /// lands. Nothing about a press should feel like it is catching up.
  static const _pressSpring = SpringDescription(
    mass: 1,
    stiffness: 900,
    damping: 26,
  );

  /// Coming back: still fast, and just under critical damping so it
  /// overshoots once and is done inside a couple of hundred milliseconds.
  /// A slow, soft return reads as the card sagging rather than springing.
  static const _releaseSpring = SpringDescription(
    mass: 1,
    stiffness: 620,
    damping: 17,
  );

  /// Where the finger is on the card right now, as -1..1 from its centre.
  ///
  /// Updated on every pointer move while a finger is down, not just once
  /// on touch: the tilt follows the drag continuously, so sliding a thumb
  /// across the card swings it like a panel on a gimbal. Set straight into
  /// a ValueNotifier rather than through setState so a move never costs a
  /// widget rebuild — the AnimatedBuilder listening to it repaints the
  /// transform alone.
  final ValueNotifier<Offset> _pointerAlign = ValueNotifier(Offset.zero);

  bool _hovered = false;
  bool _pressed = false;

  @override
  void dispose() {
    _idle.dispose();
    _lift.dispose();
    _push.dispose();
    _pointerAlign.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Offset into the cycle so the rail is never in unison, then run
    // forever, reversing at each end.
    _idle.value = (widget.index % 7) / 7;
    _idle.repeat(reverse: true);
  }

  /// Hover and press are tracked apart and combined here: on a desktop the
  /// pointer is still over the card after the click, so clearing the state
  /// on tap-up alone would drop the card while the mouse still rests on it.
  void _sync() {
    final engaged = _hovered || _pressed;
    if (engaged) {
      _lift.forward();
    } else {
      _lift.reverse();
    }
  }

  void _springPushTo(double target) {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _push.value = target;
      return;
    }
    _push.animateWith(
      SpringSimulation(
        target > 0 ? _pressSpring : _releaseSpring,
        _push.value,
        target,
        _push.velocity,
      ),
    );
  }

  /// Tracks the finger, normalised against the card's own box.
  ///
  /// Called on down *and* on every move, which is what makes the tilt
  /// follow a drag instead of freezing at wherever the touch began.
  void _trackPointer(Offset localPosition) {
    final box = context.findRenderObject() as RenderBox?;
    final size = box?.size;
    if (size == null || size.isEmpty) {
      _pointerAlign.value = Offset.zero;
      return;
    }
    // Allowed a little past the card's own edge, so a drag that runs off
    // the side keeps swinging instead of hitting a wall at the border.
    _pointerAlign.value = Offset(
      ((localPosition.dx / size.width) * 2 - 1).clamp(-1.4, 1.4),
      ((localPosition.dy / size.height) * 2 - 1).clamp(-1.4, 1.4),
    );
  }

  /// Lets go: the tilt returns to flat with the same spring as the push,
  /// so the card swings back level rather than snapping.
  void _releasePointer() {
    _pointerAlign.value = Offset.zero;
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.section.colors.first;
    const radius = 24.0;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    final contents = Column(
      children: [
        // The illustration takes whatever height the rail gives the
        // card after the label, and `contain` keeps every one of the
        // nine at its own aspect — none is stretched to fit.
        Expanded(
          // الرسمةُ حيّة (مواصفة الحركة §4): لكل بوابةٍ حركتُها المستمرّة
          // ونجومٌ تلمع، وقفزةٌ بدورةٍ عند اللمس. الرسمةُ نفسُها كما هي،
          // والبطاقةُ حولها تتنفّس وتميل كما كانت.
          child: LivingTileArt(
            motion: tileArtMotionFor(widget.section.titleKey),
            accent: widget.section.colors.last,
            index: widget.index,
            // ‏مقصوصةً إلى رسمتها الرئيسية ([cardArtImage]): رسماتُ البطاقات كلُّها
            // ‏بمقاسٍ واحد، فلا تبدو بطاقةٌ (الدردشة، اللقاء المباشر) أصغرَ من أختها.
            // ‏وصورةُ المشرف لهذه البطاقة إن غيّرها لمعلم الطالب
            // ‏([TeacherBranding])، والأصليةُ مكانها حتى تصل أو إن لم تصل.
            child: ValueListenableBuilder<TeacherBranding>(
              valueListenable: TeacherBranding.current,
              builder: (context, branding, original) => BrandedImage(
                url: branding.cards[
                    widget.section.titleKey.replaceFirst('portal.', '')],
                fallback: original!,
              ),
              child: cardArtImage(
                widget.section.image,
                // البطاقةُ وعنوانُها أولاً، والفنُّ يدخل في 90ms (مواصفة الحركة
                // §5.1). وتوزيعُ البطاقات وتنفّسُها كما هما.
                frameBuilder: motionArtFrameBuilder,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.image_not_supported_rounded,
                  color: tint.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        // Scales down rather than wrapping or clipping, so a long
        // portal name cannot change the card's height.
        // عنوان البطاقة بالحروف المتمايلة نفسها، بلا رقصة مستمرة: البطاقة
        // تتمايل تحت الإصبع أصلاً، وعنوانٌ يقفز فوق بطاقة تقفز ضجيج.
        // والتمايل هنا أهدأ لأن المساحة ضيّقة.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: BouncyText(
            widget.section.title,
            fontSize: 21,
            animate: false,
            maxScale: 1.12,
            minScale: 0.92,
            alignment: WrapAlignment.center,
          ),
        ),
      ],
    );

    final interactive = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        _hovered = true;
        _sync();
      },
      onExit: (_) {
        _hovered = false;
        _sync();
      },
      // A raw Listener under the GestureDetector, not more gesture
      // callbacks.
      //
      // The rail is a horizontal ListView, so a drag on a card belongs to
      // the list's scroll — a pan recognizer here would fight it for the
      // arena and either steal the scroll or never fire. A Listener sees
      // every pointer event without entering the arena at all, so the tilt
      // can follow the finger while the list still scrolls normally and
      // the tap still fires.
      child: Listener(
        behavior: HitTestBehavior.deferToChild,
        onPointerDown: (event) {
          // النقرة تُسمع عند ملامسة الإصبع لا عند رفعه.
          //
          // التعليق على `onTap` يعني انتظار حلبة الإيماءات حتى تحسم أن هذه
          // نقرة لا سحب — وهو تأخّر يُدرَك، فيبدو الصوت منفصلاً عن اللمسة.
          //
          // و`onPointerDown` يقع مرة واحدة لكل إصبع: سحب الشريط أفقياً
          // يبدأ بملامسة واحدة ثم حركة، فلا ينتج رشقة نقرات على كل بطاقة
          // يمرّ فوقها — تكّة واحدة عند البداية، وهي تغذية راجعة مناسبة.
          StudentSoundService.instance.playTap();
          _pressed = true;
          _trackPointer(event.localPosition);
          _sync();
          _springPushTo(1);
        },
        onPointerMove: (event) {
          if (_pressed) _trackPointer(event.localPosition);
        },
        onPointerUp: (_) {
          _pressed = false;
          _releasePointer();
          _sync();
          _springPushTo(0);
        },
        onPointerCancel: (_) {
          _pressed = false;
          _releasePointer();
          _sync();
          _springPushTo(0);
        },
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: AnimatedBuilder(
          animation:
              Listenable.merge([_idleCurve, _liftCurve, _push, _pointerAlign]),
          builder: (context, child) {
            final lift = reduceMotion ? 0.0 : _liftCurve.value.clamp(0.0, 1.4);
            final aim = reduceMotion ? Offset.zero : _pointerAlign.value;
            // The spring overshoots past 1 on the way down and past 0 on
            // the way back; both are wanted, so this is clamped only
            // loosely — just enough that a violent fling cannot invert
            // the card.
            final push = reduceMotion ? 0.0 : _push.value.clamp(-0.35, 1.25);

            // The breath, -1..1 about the resting size, faded out by the
            // lift so it hands over to the touch rather than fighting it.
            // Multiplying by (1 - lift) is what makes the two blend: as a
            // finger arrives the idle motion recedes to nothing over the
            // same 130ms the card takes to rise, so there is no cut.
            final breath = reduceMotion
                ? 0.0
                : (_idleCurve.value * 2 - 1) * (1 - lift.clamp(0.0, 1.0));

            // Real depth rather than a flat scale: a perspective entry in
            // the matrix, a tilt away from the rail as the card rises, and
            // a tilt that tracks the finger across the card while it is
            // down. Drag a thumb left and the card swings like a panel on
            // a gimbal; that continuous following is what separates a card
            // being handled from one playing a canned animation.
            //
            // The tilt is driven by `aim`, which the Listener updates on
            // every pointer move, and scaled by `push` so it is only ever
            // present while something is actually on the card.
            //
            // The squash is deliberately not uniform: pressing takes more
            // off the height than the width, the way a real soft object
            // gives under a thumb. A uniform shrink reads as the card
            // moving away instead of compressing.
            // ‏التنفّسُ لا يغيّر المقاس: بطاقاتٌ تتنفّس بأطوارٍ مختلفة كانت تبدو في
            // ‏أيّ لحظةٍ بأحجامٍ مختلفة. يبقى توهّجُ الحافّة ينبض، والمقاسُ لا يتغيّر
            // ‏إلا تحت الإصبع.
            final squashX = 1 + lift * 0.07 - push * 0.045;
            final squashY = 1 + lift * 0.07 - push * 0.080;

            final matrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0020)
              // Rises only under a finger; at rest every card sits level.
              ..translateByDouble(0.0, -lift * 16 + push * 5, 0.0, 1.0)
              ..rotateX(-lift * 0.10 - aim.dy * push * 0.26)
              ..rotateY(aim.dx * push * 0.26)
              ..scaleByDouble(squashX, squashY, squashX, 1.0);

            // The rim is the neon: a quiet tinted hairline at rest that
            // burns into the portal's own colour as the card comes up, so
            // each card glows as itself rather than every card glowing
            // the same white. Past halfway it blends toward white, which
            // is what gives a neon tube its hot core.
            //
            // It also breathes. The ambient pulse is a floor under the
            // touch glow rather than a separate effect, so the rim is
            // never fully dark and arriving with a finger only takes it
            // brighter — no seam between the two.
            final ambient = ((breath + 1) / 2) * 0.30;
            final glow = math.max(ambient, lift.clamp(0.0, 1.0));
            final rim = Color.lerp(tint, Colors.white, glow * 0.35)!;

            // ── بطاقةُ التحدي بوجهها المجسّم ──
            // المصفوفةُ نفسُها — التنفّسُ والميلانُ والانضغاط — والوجهُ يأخذ
            // الضغطَ عمقاً: يغوص في حافّته. فتبقى أختاً لبطاقات الرفّ تحت
            // الإصبع، وتختلف عنها في ما تُريه.
            if (widget.section.duelFace) {
              return Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: PeerChallengeCard(
                  title: widget.section.title,
                  press: push,
                  lift: glow,
                ),
              );
            }

            return Transform(
              alignment: Alignment.center,
              transform: matrix,
              child: Container(
                  key: const ValueKey('portal-card-surface'),
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    // في الفاتح أبيضُ ناصعٌ ثابت: الزجاجُ الشفّاف كان يُظهر
                    // المنارةَ من خلف الأيقونة فتبهت.
                    color: StudentSurface.isDark(context)
                        ? null
                        : Colors.white,
                    // وفي الداكن أسودُ مصمَتٌ لا زجاج: الزجاجُ كان يخلط
                    // البطاقاتِ بشعاع المنارة فيبهت الشعاع. والأسودُ الغامق
                    // يجعل النورَ فوق البرج هو الساطعَ وحده في الشاشة، ويبقى
                    // انعكاسُه دفئاً خفيفاً على حافّة البطاقة العليا.
                    gradient: StudentSurface.isDark(context)
                        ? LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color.alphaBlend(
                                const Color(0xFFFFC46B)
                                    .withValues(alpha: 0.10 + lift * 0.06),
                                const Color(0xFF050505),
                              ),
                              const Color(0xFF000000),
                            ],
                            stops: const [0.0, 0.5],
                          )
                        : null,
                    border: Border.all(
                      color: rim.withValues(alpha: 0.45 + glow * 0.52),
                      width: 1.6 + lift * 1.4,
                    ),
                    boxShadow: [
                      // Four layers, each with one job. A tight contact
                      // shadow that stays put so the card keeps its
                      // footing; a coloured bloom that grows as it rises;
                      // a wide soft halo that only appears on engagement —
                      // that one is what reads as a glow rather than a
                      // drop shadow; and a tight, nearly opaque ring hard
                      // against the border, which is the lit tube itself.
                      BoxShadow(
                        color: const Color(0x33000000),
                        blurRadius: 6 + lift * 6,
                        offset: Offset(0, 3 + lift * 3),
                      ),
                      BoxShadow(
                        color: tint.withValues(alpha: 0.20 + glow * 0.42),
                        blurRadius: 18 + lift * 34,
                        spreadRadius: lift * 5,
                        offset: Offset(0, 9 + lift * 12),
                      ),
                      if (glow > 0.01) ...[
                        BoxShadow(
                          color: tint.withValues(alpha: glow * 0.34),
                          blurRadius: 30 + glow * 52,
                          spreadRadius: 2 + glow * 12,
                        ),
                        BoxShadow(
                          color: rim.withValues(alpha: glow * 0.55),
                          blurRadius: 5 + glow * 9,
                          spreadRadius: glow * 1.4,
                        ),
                      ],
                    ],
                  ),
                  child: child,
                ),
            );
          },
          child: contents,
        ),
        ),
      ),
    );

    if (!widget.locked) {
      return Semantics(button: true, label: widget.section.title, child: interactive);
    }

    // ── البطاقةُ المقفلة ──
    // رماديةٌ باهتة، وقفلٌ واضح في وسطها. الحركةُ تبقى تحت الإصبع — اللمسةُ
    // تُرى وتُسمع، والرسالةُ تشرح — فلا تبدو البطاقةُ معطوبة.
    return Semantics(
      button: true,
      label: '${widget.section.title} — ${tr('cards.lockedBadge')}',
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: 0.55,
            child: ColorFiltered(
              colorFilter: _lockedGreyscale,
              child: interactive,
            ),
          ),
          IgnorePointer(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: const Color(0xE6374151),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2.5),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x55000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xE6374151),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    tr('cards.lockedBadge'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// تدرّجٌ رماديّ كامل (أوزان الإضاءة القياسية) للبطاقة المقفلة.
const _lockedGreyscale = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
]);

/// The dashboard's one and only background: the Manara lighthouse over a
/// warm light wash.
///
/// This replaced a separate animated layer of coloured blobs that used to
/// sit underneath — two competing backgrounds read as clutter, and the
/// blobs were what showed at the screen edges. The lighthouse is drawn at
/// 55% so its own colours and detail actually read, which is only legible
/// because the cards on top of it are glass. `BoxFit.contain` keeps the
/// tower whole in either orientation (covering would crop the lantern off
/// a landscape screen), and [IgnorePointer] keeps it from eating taps.
class _LighthouseBackdrop extends StatelessWidget {
  const _LighthouseBackdrop({required this.artTop});

  /// أين تبدأ المنارة: تحت رأس الواجهة، فتظهر قمّتُها كاملة فوق الشريط.
  final ValueListenable<double> artTop;

  /// مربّعُ الرسم داخل المساحة تحت الرأس.
  ///
  /// رأسيّاً: الرسمُ كلُّه بعرض الشاشة (`contain`). أمّا الأفقيّ فالمساحةُ
  /// تحت الرأس قصيرةٌ عريضة، و`contain` فيها صغّر المنارةَ إلى ثلث العرض؛
  /// فيُكبَّر الرسمُ هناك ويُرفع قليلاً حتى تلامس قمّتُه حافّةَ المساحة،
  /// ويُقصّ أسفلُه (الألعابُ عند القاعدة) — المنارةُ هي ما يُرى.
  ///
  /// و[full] ارتفاعُ الصفحة كلِّها: في الأفقيّ يأخذ الشريطُ والملخّصُ أكثرَ ما
  /// تحت الرأس، فكانت المنارةُ تُقاس بالباقي فتصغر. فتُقاس بالصفحة كلِّها،
  /// وقمّتُها تحت الرأس كما كانت، وما زاد يُقصّ من أسفلها.
  ///
  /// والجوّالُ أفقيّاً (صفحةٌ قصيرةٌ دون [shortPage]) لا يتّسع تحت رأسه لمنارةٍ
  /// تُرى: فتبدأ من أعلى الصفحة ([top] هو ارتفاعُ الرأس فوق المساحة) على
  /// جانب نهاية القراءة — بجوار شريط الترحيب لا خلفه — بارتفاع الصفحة ونصف.
  /// صفحةٌ أقصرُ من هذا (جوّالٌ أفقيّاً) تُرسم فيها المنارةُ على جانبها.
  static const double shortPage = 520;

  static Rect towerSquare(Size area, {double full = 0, double top = 0, bool rtl = true}) {
    final w = area.width, h = area.height;
    if (w <= h) {
      final side = math.min(w, h);
      return Rect.fromLTWH((w - side) / 2, 0, side, side);
    }
    if (full > 0 && full < shortPage) {
      final side = math.min(w * 0.55, full * 1.5);
      final centerX = rtl ? w * 0.15 : w * 0.85;
      return Rect.fromLTWH(centerX - side / 2, -top + 4 - side * 0.015, side, side);
    }
    final side = math.min(
      w * 0.7,
      math.max(math.max(h, full * 0.95), math.min(w * 0.62, h * 1.45)),
    );
    // ‏قمّةُ البرج على نحو ٢٪ من أعلى الرسم: تُرفع إلى حافّة المساحة.
    return Rect.fromLTWH((w - side) / 2, -side * 0.015, side, side);
  }

  @override
  Widget build(BuildContext context) {
    // This gradient *is* the hub's background — it covers the whole
    // screen behind the rail, so leaving it cream was what kept the hub
    // looking like a light app with dark cards sitting on it. It follows
    // the theme now, and the lighthouse is dimmed at night so it reads as
    // artwork in the dark rather than a bright panel.
    final night = StudentSurface.isDark(context);
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, page) => Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // ‏النسخةُ المفتوحة على أرضيّتها الزمرّدية (OpenEditionPalette).
                colors: openEditionActive
                    ? (night ? OpenEditionPalette.groundNight : OpenEditionPalette.groundDay)
                    : night
                    ? const [
                        Color(0xFF0B0F19),
                        Color(0xFF0E1117),
                        Color(0xFF11151F),
                      ]
                    : const [
                        Color(0xFFFFF6E7),
                        Color(0xFFFDF3EA),
                        Color(0xFFEFF5FB),
                      ],
              ),
            ),
          ),
          ValueListenableBuilder<double>(
            valueListenable: artTop,
            builder: (context, top, child) => Padding(
              padding: EdgeInsets.only(top: top),
              child: child,
            ),
            // الرسمُ والإضاءةُ في مربّعٍ واحد، أعلى المساحة تحت الرأس.
            child: LayoutBuilder(builder: (context, box) {
              final square = towerSquare(
                box.biggest,
                full: page.maxHeight,
                top: artTop.value,
                rtl: Directionality.of(context) == TextDirection.rtl,
              );
              return Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  Positioned.fromRect(
                    rect: square,
                    child: Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        if (night)
                          const _TowerGlow(
                            key: ValueKey('tower-glow'),
                            layer: _GlowLayer.behind,
                          ),
                        Opacity(
                          // ‏في الداكن أسطعُ من قبل: البطاقاتُ سوداءُ مصمتة
                          // ‏تحتها، فيبرز البرجُ وشعاعُه فوقها.
                          opacity: night ? 0.5 : 0.55,
                          // ‏المنارةُ حيّة: مصباحُها ينبض وشعاعُه يدور،
                          // ‏والطائرُ والسمكة يطيران، والألعاب تتمايل وتقفز.
                          child: const LivingArt(
                            asset: 'assets/images/lighthouse_main_bg.png',
                            fit: BoxFit.contain,
                            resolution: 0.8,
                          ),
                        ),
                        if (night) const _TowerGlow(layer: _GlowLayer.front),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ),
        ],
      )),
    );
  }
}

/// إضاءةٌ ناعمة على أعلى المنارة في الوضع الداكن: هالةٌ ذهبية حول المصباح
/// تتنفّس ببطء، وضوءٌ خافت ينسكب على رأس البرج.
///
/// تُرسم فوق الرسم الباهت لا تحته، فلا تخفت بخفوته (٠٫٢٢). وموضعُها مصباحُ
/// الرسم نفسه ([LivingArtSpecs]) محسوباً على مربّع `BoxFit.contain` — فتلحق
/// البرجَ في أيّ اتجاهٍ للشاشة.
/// طبقتا الإضاءة: [behind] هالةٌ واسعة وضوءٌ يغمر الصفحة خلف الرسم،
/// و[front] قلبُ المصباح وأشعّتُه فوق الرسم الباهت.
enum _GlowLayer { behind, front }

class _TowerGlow extends StatefulWidget {
  const _TowerGlow({required this.layer, super.key});

  final _GlowLayer layer;

  @override
  State<_TowerGlow> createState() => _TowerGlowState();
}

class _TowerGlowState extends State<_TowerGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // «تقليل الحركة»: إضاءةٌ ثابتة في منتصف نَفَسها.
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _breath
        ..stop()
        ..value = 0.5;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final beacon = LivingArtSpecs.of('assets/images/lighthouse_main_bg.png')
            .beacon ??
        const Offset(0.5, 0.17);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _TowerGlowPainter(
          layer: widget.layer,
          beacon: beacon,
          breath: CurvedAnimation(parent: _breath, curve: Curves.easeInOutSine),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _TowerGlowPainter extends CustomPainter {
  _TowerGlowPainter({
    required this.layer,
    required this.beacon,
    required this.breath,
  }) : super(repaint: breath);

  final _GlowLayer layer;

  /// موضعُ المصباح نسبةً إلى الرسم المربّع.
  final Offset beacon;
  final Animation<double> breath;

  static const _gold = Color(0xFFFFC46B);
  static const _amber = Color(0xFFFF9F43);
  static const _cream = Color(0xFFFFF6D8);

  @override
  void paint(Canvas canvas, Size size) {
    // الرسمُ مربّعٌ و`contain` في أعلى المساحة.
    final side = math.min(size.width, size.height);
    final origin = Offset((size.width - side) / 2, 0);
    final lamp = origin + Offset(beacon.dx * side, beacon.dy * side);
    final b = breath.value;
    final k = 0.8 + 0.2 * b;

    void glow(Rect rect, List<Color> colors, List<double> stops) {
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(colors: colors, stops: stops)
              .createShader(rect),
      );
    }

    if (layer == _GlowLayer.behind) {
      // ضوءٌ يغمر الصفحةَ كلَّها من المصباح — ينعكس على البطاقات تحته.
      final reach = size.longestSide * 1.35;
      glow(
        Rect.fromCircle(center: lamp, radius: reach),
        [
          _gold.withValues(alpha: 0.16 * k),
          _amber.withValues(alpha: 0.06 * k),
          const Color(0x00FF9F43),
        ],
        const [0.0, 0.5, 1.0],
      );
      // هالةٌ دافئة واضحة حول رأس البرج.
      glow(
        Rect.fromCircle(center: lamp, radius: side * (0.46 + 0.04 * b)),
        [
          _gold.withValues(alpha: 0.42 * k),
          _amber.withValues(alpha: 0.16 * k),
          const Color(0x00FF9F43),
        ],
        const [0.0, 0.45, 1.0],
      );
      return;
    }

    // أشعّةٌ ناعمة تخرج من المصباح يميناً ويساراً.
    for (final dir in const [-1.0, 1.0]) {
      final length = side * (0.75 + 0.05 * b);
      final spread = side * 0.10;
      final end = lamp + Offset(dir * length, -side * 0.04);
      final path = Path()
        ..moveTo(lamp.dx, lamp.dy - side * 0.012)
        ..lineTo(end.dx, end.dy - spread)
        ..lineTo(end.dx, end.dy + spread)
        ..lineTo(lamp.dx, lamp.dy + side * 0.012)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, side * 0.02)
          ..shader = LinearGradient(
            colors: [
              _cream.withValues(alpha: 0.34 * k),
              _gold.withValues(alpha: 0.10 * k),
              const Color(0x00FFC46B),
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(Rect.fromPoints(lamp, end)),
      );
    }
    // ضوءٌ ينسكب على أعلى البرج: بيضويٌّ طويلٌ تحت المصباح.
    glow(
      Rect.fromCenter(
        center: lamp + Offset(0, side * 0.13),
        width: side * 0.26,
        height: side * 0.38,
      ),
      [
        const Color(0xFFFFE2A8).withValues(alpha: 0.30 * k),
        const Color(0x00FFE2A8),
      ],
      const [0.0, 1.0],
    );
    // قلبُ المصباح: نقطةٌ ساطعة ناعمة الحوافّ.
    glow(
      Rect.fromCircle(center: lamp, radius: side * 0.10),
      [
        _cream.withValues(alpha: 0.92 * k),
        const Color(0xFFFFD27A).withValues(alpha: 0.45 * k),
        const Color(0x00FFD27A),
      ],
      const [0.0, 0.4, 1.0],
    );
  }

  @override
  bool shouldRepaint(_TowerGlowPainter old) =>
      old.beacon != beacon || old.layer != layer;
}

/// صورةُ بطاقةٍ مقصوصةً إلى رسمتها الرئيسية ([cardArtBounds]) وممدودةً لتملأ
/// مساحةَ الرسمة بنسبتها (contain).
///
/// ── لماذا ──
/// البطاقاتُ كلُّها بمقاسٍ واحد، لكنّ صورَها بهوامشَ شفّافةٍ مختلفة: رسمةُ
/// «اللقاء المباشر» تملأ ثلاثةَ أرباع عرض صورتها، ورسمةُ «الشرح» أقلَّ من
/// ثلثي ارتفاعها. فكانت الرسماتُ — وهي ما تراه العينُ من البطاقة — بمقاساتٍ
/// متفاوتة. وصورةٌ لا حدودَ لها في الجدول تُرسم كما كانت.
@visibleForTesting
Widget cardArtImage(
  String asset, {
  ImageFrameBuilder? frameBuilder,
  ImageErrorWidgetBuilder? errorBuilder,
}) {
  final bounds = cardArtBounds[asset];
  if (bounds == null) {
    return Image.asset(
      asset,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      frameBuilder: frameBuilder,
      errorBuilder: errorBuilder,
    );
  }
  final (width, height, left, top, right, bottom) = bounds;
  final wide = right - left, tall = bottom - top;
  // ‏Align يُظهر من ابنه نافذةً بنسبة widthFactor×heightFactor، وموضعُها من
  // ‏alignment: ‏-1 أوّلُه و1 آخرُه.
  double at(double start, double span) => span >= 1 ? 0 : 2 * start / (1 - span) - 1;
  return FittedBox(
    fit: BoxFit.contain,
    child: ClipRect(
      child: Align(
        alignment: Alignment(at(left, wide), at(top, tall)),
        widthFactor: wide,
        heightFactor: tall,
        child: Image.asset(
          asset,
          width: width,
          height: height,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.medium,
          frameBuilder: frameBuilder,
          errorBuilder: errorBuilder,
        ),
      ),
    ),
  );
}

/// «تغيير الدرس» كبيراً بارزاً تحت رأس الواجهة — في النسخة المفتوحة، مكانَ
/// شارات المستوى والـXP والجواهر.
class _OpenLessonBar extends StatelessWidget {
  const _OpenLessonBar({required this.loading, required this.onPressed});

  static const double height = 92;

  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
      child: Center(
        child: loading
            ? const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3))
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Tooltip(
                  message: tr('hub.changeLessonTooltip'),
                  child: ChangeLessonButton(
                    key: const ValueKey('open-change-lesson'),
                    large: true,
                    label: tr('hub.changeLesson'),
                    onPressed: onPressed,
                  ),
                ),
              ),
      ),
    );
  }
}

/// Level, XP and gems as three raised glass badges, centred in the top
/// bar — the panel that used to carry them is gone.
///
/// Each badge is a rounded capsule with a tinted 3D ledge under it, a
/// coloured icon disc, the count and its label. The row sits in a
/// [FittedBox] so a narrow phone scales the trio down rather than
/// overflowing or wrapping them.
class _TopStatsBar extends StatelessWidget {
  const _TopStatsBar({required this.stats, this.onPressed});

  final StudentGamification stats;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StatBadge(
                icon: Icons.workspace_premium_rounded,
                tint: const Color(0xFF6D5AE6),
                value: '${stats.level}',
                label: tr('home.level'),
                onPressed: onPressed,
              ),
              const SizedBox(width: 10),
              _StatBadge(
                icon: Icons.star_rounded,
                tint: const Color(0xFFF59E0B),
                value: '${stats.xp}',
                label: 'XP',
                onPressed: onPressed,
              ),
              const SizedBox(width: 10),
              StudentRewardPulse(
                child: _StatBadge(
                  icon: Icons.diamond_rounded,
                  tint: const Color(0xFF0EA5A5),
                  value: '${stats.gems}',
                  label: tr('home.gem'),
                  onPressed: onPressed,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({
    required this.icon,
    required this.tint,
    required this.value,
    required this.label,
    this.onPressed,
  });

  final IconData icon;
  final Color tint;
  final String value;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final deep = Color.lerp(tint, Colors.black, 0.38)!;
    return StudentPressScale(
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Container(
          // The darker copy of the tint peeking out below the face is the
          // whole 3D effect — the same trick the book dropdowns use.
          padding: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            color: deep.withValues(alpha: 0.55),
            boxShadow: [
              BoxShadow(
                color: deep.withValues(alpha: 0.34),
                blurRadius: 14,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(7, 6, 13, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.94),
                  Colors.white.withValues(alpha: 0.74),
                ],
              ),
              border: Border.all(color: Colors.white, width: 1.4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [tint, deep],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: tint.withValues(alpha: 0.5),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Icon(icon, color: Colors.white, size: 17),
                ),
                const SizedBox(width: 7),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: TextStyle(
                        color: deep,
                        fontSize: 15,
                        height: 1,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Color(0xFF5A7286),
                        fontSize: 9.5,
                        height: 1.3,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


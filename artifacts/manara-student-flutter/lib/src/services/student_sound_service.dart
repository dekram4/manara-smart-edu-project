import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../config/edition.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/student_strings.dart';

import 'audio_service.dart';
import 'student_settings.dart';

enum StudentSoundCue {
  navigation,
  answerSelected,
  success,
  warning,
  loginSuccess,
  welcome,
  gameReward,
  levelUp,
}

/// A testable gate that avoids noisy repeated taps and competing feedback.
class StudentSoundGate {
  StudentSoundGate({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Map<StudentSoundCue, DateTime> _lastPlayed = {};

  bool allow(StudentSoundCue cue, {Duration cooldown = const Duration(milliseconds: 220)}) {
    final current = _now();
    final previous = _lastPlayed[cue];
    if (previous != null && current.difference(previous) < cooldown) return false;
    _lastPlayed[cue] = current;
    return true;
  }
}

/// What a lifecycle change should do to whatever is sounding.
enum StudentQuietAction {
  /// Silence now: the app is actually leaving.
  now,

  /// Silence only if the app does not come straight back — see
  /// [StudentSoundService.didChangeAppLifecycleState].
  afterGrace,

  /// Abandon a pending silence: the app is here.
  cancel,
}

/// Which of those a given lifecycle state calls for.
///
/// Pulled out of the service so the rule can be read and tested without an
/// audio engine, a binding or a device — the same reason [StudentSoundGate]
/// is separate. The bug it guards is invisible in a unit test otherwise:
/// silencing on `inactive` looks correct until you learn that a rotation
/// reports it too.
StudentQuietAction quietActionFor(AppLifecycleState state) {
  switch (state) {
    case AppLifecycleState.resumed:
      return StudentQuietAction.cancel;
    // The only state a rotation passes through. It is also the first state a
    // lock passes through, which is why this waits rather than ignores.
    case AppLifecycleState.inactive:
      return StudentQuietAction.afterGrace;
    // Nothing but a real departure reports these.
    case AppLifecycleState.hidden:
    case AppLifecycleState.paused:
    case AppLifecycleState.detached:
      return StudentQuietAction.now;
  }
}

/// Owns student-facing sounds. Voices and UI feedback have separate players so
/// a short confirmation never cuts off the welcome message, while each group
/// is still stopped before replaying to avoid overlap.
///
/// It also watches the app's lifecycle, so nothing keeps sounding once the
/// screen is locked or the app leaves the foreground — see
/// [didChangeAppLifecycleState].
class StudentSoundService with WidgetsBindingObserver {
  StudentSoundService._();

  static final StudentSoundService instance = StudentSoundService._();
  static const _mutedKey = 'manara_student_sound_muted';

  final ValueNotifier<bool> muted = ValueNotifier(false);
  final StudentSoundGate _gate = StudentSoundGate();
  final AudioPlayer _effectsPlayer = AudioPlayer();
  final AudioPlayer _voicePlayer = AudioPlayer();

  /// The deal has its own player so a card landing cannot cut short a cue
  /// already sounding on the effects player — and so the rail's own cards
  /// cut each other, which is what makes a run of them read as a riffle.
  final AudioPlayer _dealPlayer = AudioPlayer();

  /// The background music. Its own player because it is the only sound that
  /// is supposed to still be playing while everything else comes and goes.
  final AudioPlayer _ambientPlayer = AudioPlayer();

  /// خلفيةُ شاشة الدخول.
  ///
  /// ── ولماذا مشغّلٌ خاصٌّ بها ──
  /// كانت على مشغّل الأصوات، وهو المشغّل الذي يحمل ترحيبَ الإقلاع. والمشغّل
  /// الواحد يقطع ما فيه عند تشغيل ملفٍ ثانٍ — فكانت الخلفيةُ تقطع الترحيبَ
  /// في منتصف جملته لحظةَ ظهور الشاشة. وهي موسيقى تُسمع تحت الكلام لا بدلاً
  /// منه.
  final AudioPlayer _bedPlayer = AudioPlayer();

  /// التصفيقُ خلف عبارة التشجيع: مشغّلٌ خاصٌّ به ليُسمعا معاً — مشغّلٌ واحد
  /// يقطع الأوّلَ إذا بدأ الثاني.
  final AudioPlayer _clapPlayer = AudioPlayer();

  /// مؤثّراتُ ألعاب الأسئلة (فقعُ البالون، صوتُ القطار) ومقدّماتُها: مشغّلٌ
  /// خاصٌّ بها، فلا تقطع عبارةَ التشجيع التي تُسمع معها ولا تقطعها.
  final AudioPlayer _gamePlayer = AudioPlayer();

  /// المقطعُ الثاني من صوت القطار على مشغّلٍ ثانٍ: يبدأ قبل أن ينتهي الأوّل
  /// فيتداخلان، فيُسمع محرّكُ السكّة متّصلاً لا مقطعين.
  final AudioPlayer _trainPlayer = AudioPlayer();

  /// «فقع البالون.wav» منسوخاً إلى المشروع.
  static const balloonPop = 'audio/games/balloon_pop.wav';

  /// «صوت القطار.mp3» ثم «صوت القطار2.mp3».
  static const trainMove = ['audio/games/train_move_1.mp3', 'audio/games/train_move_2.mp3'];

  /// يُسمع مؤثّرَ لعبةٍ ([balloonPop]، [trainMove]).
  void playGameEffect(String asset) {
    if (muted.value || _backgrounded) return;
    final player = asset == trainMove.last ? _trainPlayer : _gamePlayer;
    unawaited(() async {
      try {
        await player.stop();
        await player.play(AssetSource(asset), volume: asset == balloonPop ? 0.8 : 1.0);
      } catch (_) {
        // ‏بلا صوت على هذا الجهاز: اللعبةُ تُرى كما هي.
      }
    }());
  }

  /// مقدّمةُ لعبةٍ بعبارتها المسجّلة ([asset] من `audio/games/intro_*.mp3`).
  ///
  /// [onComplete] مرّةً حين تنتهي العبارة — أو فوراً إن كان الصوتُ مكتوماً.
  /// ولا مهلةَ هنا: الشاشةُ التي طلبتها تملك مهلتَها وتُلغيها إن أُغلقت.
  void playGameIntro(String asset, {VoidCallback? onComplete}) {
    if (muted.value || _backgrounded) {
      onComplete?.call();
      return;
    }
    var fired = false;
    void finish() {
      if (fired) return;
      fired = true;
      onComplete?.call();
    }

    unawaited(() async {
      try {
        await Future.wait([_gamePlayer.stop(), _trainPlayer.stop()]);
        unawaited(_gamePlayer.onPlayerComplete.first.then((_) => finish(), onError: (_) => finish()));
        await _gamePlayer.play(AssetSource(asset), volume: 1.0);
      } catch (_) {
        finish();
      }
    }());
  }

  /// يُسكت مقدّمةَ اللعبة وصوتَ القطار — غادر الطالبُ اللعبة.
  void stopGameSounds() {
    unawaited(_gamePlayer.stop().catchError((_) {}));
    unawaited(_trainPlayer.stop().catchError((_) {}));
  }

  /// Whether the music has been asked for at all.
  ///
  /// Set once, by the hub, and never cleared: the music is meant to carry on
  /// across every screen after that. Deliberately not a per-screen claim —
  /// a claim released on dispose cuts the loop on every route change, which
  /// is the gap this replaced.
  bool _ambientWanted = false;

  /// للاختبار: هل طُلبت موسيقى الخلفية ([ensureAmbient])؟
  @visibleForTesting
  bool get ambientWanted => _ambientWanted;

  /// للاختبار: كم مرّةً طُلبت خلفيةُ شاشة الدخول ([speakLogin]).
  @visibleForTesting
  int loginBedRequests = 0;

  /// Set while a lesson is open, so the music steps aside for the teaching.
  bool _ambientSuspended = false;
  bool _ambientPlaying = false;

  /// Set while the screen is locked or the app is in the background.
  bool _backgrounded = false;

  /// The music was paused, not stopped, by going to the background, so it
  /// picks up where it left off instead of restarting the loop.
  bool _ambientHeld = false;
  late final AudioService _feedbackAudio = AudioService(muted: muted);
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    try {
      // Why the music stopped the instant a card was touched.
      //
      // `audioplayers` defaults every player to `AudioContextConfigFocus.gain`,
      // which asks Android for *exclusive* audio focus each time it starts a
      // sound. The tap was therefore telling the system it was now the only
      // thing playing — and the background loop, a separate player inside this
      // same app, was duly stopped. Nothing in this class had asked for that;
      // it was the default doing exactly what it says.
      //
      // `mixWithOthers` asks for no focus at all, so a tap, a card landing and
      // the music simply sum. It also means the app no longer interrupts
      // whatever the student had playing before they opened it.
      final mixing = AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: false,
          stayAwake: false,
          contentType: AndroidContentType.music,
          usageType: AndroidUsageType.media,
          audioFocus: AndroidAudioFocus.none,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.ambient,
          options: const {AVAudioSessionOptions.mixWithOthers},
        ),
      );
      await AudioPlayer.global.setAudioContext(mixing);
      // And on every player individually.
      //
      // Setting the global context alone was not enough, and this is why the
      // music kept cutting out after that was supposedly fixed: the global
      // context is the default handed to players *created after* it is set,
      // and all four of these are final fields, constructed the moment this
      // singleton is first touched — which happens before `initialize` runs.
      // They had already taken a copy of the old default, with its exclusive
      // focus request, and kept it.
      for (final player in [
        _effectsPlayer,
        _voicePlayer,
        _dealPlayer,
        _ambientPlayer,
        _bedPlayer,
        _clapPlayer,
        _gamePlayer,
        _trainPlayer,
      ]) {
        await player.setAudioContext(mixing);
      }
    } catch (_) {
      // An older plugin or a platform without audio: the app still runs, the
      // tap may just duck the music on that device.
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      muted.value = preferences.getBool(_mutedKey) ?? false;
      await _effectsPlayer.setReleaseMode(ReleaseMode.stop);
      await _voicePlayer.setReleaseMode(ReleaseMode.stop);
      await _dealPlayer.setReleaseMode(ReleaseMode.stop);
      await _clapPlayer.setReleaseMode(ReleaseMode.stop);
      await _gamePlayer.setReleaseMode(ReleaseMode.stop);
      await _trainPlayer.setReleaseMode(ReleaseMode.stop);
      await _feedbackAudio.initialize();
    } catch (_) {
      // The student experience remains usable if local preferences are absent.
    }
  }

  Future<void> toggleMuted() async {
    final next = !muted.value;
    muted.value = next;
    if (next) {
      await _effectsPlayer.stop();
      await _voicePlayer.stop();
      await _dealPlayer.stop();
      await _clapPlayer.stop();
      await _gamePlayer.stop();
      await _trainPlayer.stop();
      await stopLoginVoice();
      await stopSpeaking();
      await _feedbackAudio.stop();
    }
    // The music follows the switch in both directions: muting has to silence
    // a loop that is already running, and unmuting has to bring it back for
    // whatever screen still wants it.
    await _syncAmbient();
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_mutedKey, next);
    } catch (_) {}
  }

  /// How long an `inactive` is given to turn out to have been a rotation.
  ///
  /// Rotating the phone can report `inactive` and then `resumed` within a
  /// frame or two, and silencing on the first of those cut the voice on
  /// every rotation — a student who turned the phone to read wider steps
  /// lost the line being read to them, having touched nothing.
  ///
  /// A real departure is not deferred by this. Locking the screen passes
  /// through `inactive` to `paused`/`hidden` immediately, and those silence
  /// at once (below), so the grace only ever delays a device that reports
  /// `inactive` alone. It is kept short for exactly that case: such a
  /// device may be frozen soon after, and a timer in a frozen process does
  /// not fire.
  static const _rotationGrace = Duration(milliseconds: 250);

  Timer? _quietTimer;

  /// A rotation reports new metrics; a lock does not.
  ///
  /// So a pending silence whose `inactive` arrived alongside a resize is
  /// abandoned: the app is not leaving, it is changing shape. This covers
  /// the order where the resize is reported first as well, since the
  /// `resumed` that follows a rotation cancels the timer too.
  @override
  void didChangeMetrics() {
    _quietTimer?.cancel();
    _quietTimer = null;
  }

  /// Silences everything the moment the screen locks or the app leaves the
  /// foreground, and brings only the music back on return.
  ///
  /// Without this the players simply carried on: `audioplayers` has no idea
  /// the screen went dark, and with `stayAwake: false` and no audio focus
  /// nothing else stops them either — so a tablet in a bag kept playing the
  /// loop and whatever line was mid-sentence.
  ///
  /// A spoken line or a chime that is cut is not resumed — half a sentence
  /// minutes later means nothing. The music is, from where it paused, and
  /// only if the screen that was showing still wants it.
  ///
  /// `inactive` used to silence immediately, on the grounds that it is the
  /// first state a lock passes through and on some devices the only one.
  /// That is still true, and it is also the state a rotation passes
  /// through — so it now waits out [_rotationGrace] first. Everything that
  /// only a real departure reports still takes effect at once.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (quietActionFor(state)) {
      case StudentQuietAction.cancel:
        _quietTimer?.cancel();
        _quietTimer = null;
        if (!_backgrounded) return;
        _backgrounded = false;
        unawaited(_syncAmbient());
        return;
      case StudentQuietAction.afterGrace:
        if (_backgrounded) return;
        _quietTimer?.cancel();
        _quietTimer = Timer(_rotationGrace, _goQuiet);
        return;
      case StudentQuietAction.now:
        _quietTimer?.cancel();
        _quietTimer = null;
        _goQuiet();
        return;
    }
  }

  /// Silences everything and leaves only the music to come back.
  void _goQuiet() {
    _quietTimer = null;
    if (_backgrounded) return;
    _backgrounded = true;
    _applauseCancelled = true;
    // The line is being cut, so nothing is left for the music to duck under.
    _voiceClip = null;
    _duckAmbient(false);
    unawaited(() async {
      for (final stop in [
        _voicePlayer.stop,
        _effectsPlayer.stop,
        _dealPlayer.stop,
        _clapPlayer.stop,
        _gamePlayer.stop,
        _trainPlayer.stop,
        // وخلفيةُ الدخول معها: مشغّلٌ خاصٌّ بها لا يسكت إن لم يُذكر هنا،
        // فكانت موسيقى تعمل وحدها في جيبٍ مغلق.
        _bedPlayer.stop,
        _feedbackAudio.stop,
      ]) {
        try {
          await stop();
        } catch (_) {}
      }
    }());
    unawaited(_syncAmbient());
  }

  void play(StudentSoundCue cue) {
    unawaited(_play(cue));
  }

  /// Speaks the welcome and reports when it has actually finished.
  ///
  /// The hub holds its cards back until this fires. Waiting on the player
  /// rather than on a guessed delay is the point — a fixed wait is too short
  /// on a slow device and pointless on a muted one.
  ///
  /// [onComplete] fires once, when the voice has finished — or immediately if
  /// there is nothing to wait for because sound is muted.
  ///
  /// It deliberately owns no timeout of its own. A cap belongs to the caller,
  /// which can cancel it when its screen goes away; a timer started in here
  /// would outlive that screen, and a pending timer after teardown is both a
  /// leak and a test failure. On a device with no audio plugin the completion
  /// event never arrives, and the caller's cap is what moves things along.
  void speakWelcome({VoidCallback? onComplete}) {
    if (muted.value) {
      onComplete?.call();
      return;
    }
    var fired = false;
    void finish() {
      if (fired) return;
      fired = true;
      onComplete?.call();
    }

    // `first` unsubscribes itself as soon as the event arrives.
    unawaited(_voicePlayer.onPlayerComplete.first.then(
      (_) => finish(),
      onError: (_) => finish(),
    ));
    play(StudentSoundCue.welcome);
  }

  /// Speaks the line for the portal [portalKey] — `portal.lesson`,
  /// `portal.games` and so on — in the app's language, cutting off whatever
  /// was being said.
  ///
  /// **Recorded, not synthesised on the device.** This used to hand the text
  /// to `flutter_tts`, and so to whatever engine the phone shipped with. On
  /// most phones that engine has no Arabic voice worth the name: asking it for
  /// `ar-SA` either failed or found a voice that read the line like a machine,
  /// straight after a welcome recorded in a natural one. No amount of locale
  /// probing fixes a device that does not have a good voice.
  ///
  /// The Arabic clips are recordings supplied for the app, produced the same
  /// way as the hub's welcome (`manara-arabic-student-welcome.mp3`), so the
  /// greeting and the cards are one voice. What the student hears does not
  /// depend on the phone at all. Each clip is played at the welcome's
  /// loudness — see [voiceVolume].
  ///
  /// Every failure here is swallowed. A missing clip or a platform with no
  /// audio is not a reason a lesson should not open.
  /// يشغّل مقطعاً صوتياً بعينه على مشغّل الأصوات.
  ///
  /// ── لماذا على مشغّل الأصوات لا على مشغّلٍ ثالث ──
  /// كلُّ ما يُقال للطفل يمرّ من هنا، فيجري عليه ما يجري على غيره: يسكت
  /// عند كتم الصوت، ويسكت عند إطفاء الشاشة، ويُوقفه الفيديو إذا بدأ،
  /// وتخفض الموسيقى صوتها له. ومشغّلٌ خاصٌّ ببطاقةٍ واحدة يفلت من ذلك
  /// كلِّه — وهو ما كان يجعل صوتين يعملان معاً.
  ///
  /// و[speakPortal] تبقى لما له تسجيلٌ لكل لغة؛ وهذه لمقطعٍ واحدٍ باسمه.
  /// ويُسجَّل سببُ الصمت لا يُكتم.
  ///
  /// ── لماذا سجلٌّ هنا ──
  /// الصمتُ له أسبابٌ لا يفرّقها الطفل ولا من ينظر إلى الشاشة: كتمٌ مفعَّل،
  /// أو تطبيقٌ في الخلفية، أو ملفٌّ ليس في الحزمة، أو محرّكُ صوتٍ رفض
  /// التشغيل. وكلُّها تُفتح الشاشةَ صامتة.
  ///
  /// و`debugPrint` لا `print`: تُحذف في بناء الإصدار فلا تُبطئ شيئاً على
  /// جهاز طفل، وتظهر في `flutter logs` عند الفحص.
  ///
  /// [volume]: علوٌّ صريح لمقطعٍ لم يُقَس في [voiceRms] — وإلا [voiceVolume].
  Future<bool> playClip(String asset, {double? volume}) async {
    if (muted.value) {
      debugPrint('[sound] $asset لم يُشغّل: الصوت مكتوم');
      return false;
    }
    if (_backgrounded) {
      debugPrint('[sound] $asset لم يُشغّل: التطبيق في الخلفية');
      return false;
    }
    try {
      // والوجودُ يُفحص من بيان الحزمة لا بمحاولةِ تشغيلٍ تفشل: المحاولةُ
      // الفاشلة على بعض المنصّات تترك المشغّل في حالٍ لا يقبل بعدها ملفاً
      // ثانياً — فيصمت ما بعده أيضاً.
      final bundled = await _bundledAssets();
      final key = asset.startsWith('assets/') ? asset : 'assets/$asset';
      if (!bundled.contains(key)) {
        debugPrint('[sound] $asset ليس في حزمة الأصول — راجع pubspec.yaml');
        return false;
      }
      // و`AssetSource` تتوقّع المسارَ بلا بادئة `assets/`: الحزمةُ تضيفها.
      // فمسارٌ كاملٌ يصل هنا يُقصّ، وإلا طُلب `assets/assets/...`.
      final source = asset.startsWith('assets/')
          ? asset.substring('assets/'.length)
          : asset;
      await _voicePlayer.stop();
      _voiceClip = source;
      await _voicePlayer.play(AssetSource(source), volume: volume ?? voiceVolume(source));
      debugPrint('[sound] $source يُشغّل');
      return true;
    } catch (error) {
      debugPrint('[sound] $asset تعذّر تشغيله: $error');
      return false;
    }
  }

  /// [playClip] وينتظر انتهاءه — أو [limit]، أو صمتَه إن لم يُشغَّل أصلاً.
  ///
  /// لتلاوةٍ يسمعها الطفلُ والمايكُ مغلق: يُفتح بعدها لا أثناءها، وإلا كتب
  /// محرّكُ التعرّف التلاوةَ نفسها وحسبها قراءةَ الطفل.
  Future<void> playClipToEnd(String asset, {double? volume, Duration limit = const Duration(seconds: 30)}) async {
    if (muted.value || _backgrounded) return;
    final done = _voicePlayer.onPlayerComplete.first;
    // ‏بدءُ التشغيل نفسُه له مهلة: محرّكُ صوتٍ لا يعود من `play` على بعض
    // ‏الأجهزة كان يحبس من ينتظر المقطع — ومنه مايكُ ألعاب الروضة الذي لا
    // ‏يُفتح قبل انتهاء السؤال، فيبقى معطّلاً لا يستجيب.
    final started = await playClip(asset, volume: volume)
        .timeout(const Duration(seconds: 4), onTimeout: () => false);
    if (!started) return;
    try {
      await done.timeout(limit);
    } catch (_) {
      // انقطع أو طال: المايكُ يُفتح على كل حال.
    }
  }

  Future<void> speakPortal(String portalKey) async {
    if (muted.value || _backgrounded) return;
    final language = StudentSettings.isArabic ? 'ar' : 'en';
    try {
      final asset = portalVoiceAsset(portalKey, language, await _bundledAssets());
      await _voicePlayer.stop();
      _voiceClip = asset;
      await _voicePlayer.play(AssetSource(asset), volume: voiceVolume(asset));
    } catch (_) {
      // No audio on this device: the screen opens in silence.
    }
  }

  /// How loud the hub's welcome actually sounds: its speech RMS (0.122)
  /// at the 0.78 it is played at. Every spoken line is brought to this.
  static const _welcomeLoudness = 0.122 * 0.78;

  /// Speech RMS of each clip in `assets/audio/voice/` — measured over its
  /// voiced frames, not its silences.
  ///
  /// The Arabic clips are recordings supplied for the app and arrive at
  /// their own levels, 5.5 dB apart from quietest to loudest (0.092 to
  /// 0.174). One volume for all of them made some cards shout and others
  /// mumble; dividing by the measured level gives each the same loudness
  /// as the welcome, without re-encoding the recordings themselves.
  ///
  /// Replace a clip, re-measure it here. `portal_voice_test.dart` fails
  /// for a clip that has no entry.
  @visibleForTesting
  static const Map<String, double> voiceRms = {
    'challenge_ar': 0.174,
    'challenge_en': 0.147,
    'chat_ar': 0.133,
    'chat_en': 0.136,
    'cinema_ar': 0.119,
    'cinema_en': 0.142,
    'games_ar': 0.137,
    'games_en': 0.144,
    'generic_ar': 0.086,
    'generic_en': 0.151,
    'lesson_ar': 0.137,
    'lesson_en': 0.142,
    'meeting_ar': 0.148,
    'meeting_en': 0.146,
    'path_ar': 0.092,
    'path_en': 0.148,
    'personality_ar': 0.129,
    'personality_en': 0.155,
    'quiz_ar': 0.131,
    'quiz_en': 0.132,
    'solver_ar': 0.154,
    'solver_en': 0.160,
    'tutor_ar': 0.138,
    'tutor_en': 0.145,
  };

  /// The player volume that makes [asset] as loud as the hub's welcome.
  ///
  /// Capped at full volume: a clip quieter than the welcome plays as loud
  /// as it can rather than being pushed into distortion.
  @visibleForTesting
  static double voiceVolume(String asset) {
    final file = asset.split('/').last;
    final name = file.endsWith('.mp3')
        ? file.substring(0, file.length - '.mp3'.length)
        : file;
    final rms = voiceRms[name];
    if (rms == null) return 0.6;
    return (_welcomeLoudness / rms).clamp(0.0, 1.0);
  }

  /// The clip the voice player was last asked to play.
  String? _voiceClip;

  static String _pathClip(String language) => 'audio/voice/path_$language.mp3';

  /// Greets the student on the path-choosing screen: «مَرْحَبًا يَا بَطَل!
  /// اِخْتَرْ مَسَارَكَ التَّعْلِيمِيَّ…» — `path_ar.mp3`, a supplied recording in
  /// the same voice as the hub's welcome and the portal lines.
  ///
  /// The music, if it is playing, is lowered underneath the line and brought
  /// back when the line ends or is stopped — the sentence is the point here.
  Future<void> speakPath() async {
    if (muted.value || _backgrounded) return;
    final fallback = _pathClip(StudentSettings.isArabic ? 'ar' : 'en');
    final asset = _supplied(_pathOverride, fallback, await _bundledAssets());
    try {
      await _voicePlayer.stop();
      _voiceClip = asset;
      _duckAmbient(true);
      unawaited(_voicePlayer.onPlayerComplete.first.then(
        (_) => _duckAmbient(false),
        onError: (_) => _duckAmbient(false),
      ));
      await _voicePlayer.play(AssetSource(asset), volume: voiceVolume(asset));
    } catch (_) {
      _duckAmbient(false);
      // No audio on this device: the path is still there to choose.
    }
  }

  /// Stops the path greeting if it is still what is being said.
  ///
  /// Only that line: the path screen is torn down after the hub has already
  /// started its own welcome on the same player, and a blanket stop there
  /// would cut the hub's greeting off instead.
  Future<void> stopPathVoice() async {
    final clip = _voiceClip;
    // الاسمان معاً: المقطع المورَّد والقديم. ولولا ذلك لبقي `masar.mp3`
    // يتكلّم فوق ترحيب المحور بعد مغادرة الشاشة. ومعهما توجيهُ الخطوات.
    if (clip == null ||
        !(clip.startsWith('audio/voice/path_') ||
            clip == _pathOverride ||
            clip.startsWith(_pathPromptDir))) {
      return;
    }
    await stopSpeaking();
  }

  static const _pathPromptDir = 'audio/prompts/';

  /// التوجيهُ الصوتيّ لخطوةٍ في خريطة المغامرة («اختر صفّك»...) — من
  /// `assets/audio/prompts/`.
  ///
  /// [afterGreeting]: إن كان ترحيبُ الشاشة ما يزال يُقال انتظر نهايته — فلا
  /// يقطع التوجيهُ الأوّلُ الترحيبَ في منتصفه. وتوجيهٌ يلي توجيهاً يقطعه: الطفلُ
  /// انتقل إلى خطوةٍ أخرى، والمسموعُ يتبع ما يراه.
  Future<void> speakPathPrompt(String asset, {bool afterGreeting = false}) async {
    if (muted.value || _backgrounded) return;
    final clip = _voiceClip ?? '';
    final greeting = clip.startsWith('audio/voice/path_') || clip == _pathOverride;
    if (afterGreeting && greeting && _voicePlayer.state == PlayerState.playing) {
      try {
        await _voicePlayer.onPlayerComplete.first.timeout(const Duration(seconds: 15));
      } catch (_) {
        // انتهت المهلة أو أُوقف المشغّل: يُقال التوجيهُ الآن.
      }
      // تقدّم الطفلُ إلى خطوةٍ أخرى في أثناء الترحيب: توجيهُها هو ما يُقال.
      if (_voiceClip != clip) return;
    }
    if (muted.value || _backgrounded) return;
    try {
      await _voicePlayer.stop();
      _voiceClip = asset;
      await _voicePlayer.play(AssetSource(asset), volume: 1.0);
    } catch (_) {
      // بلا صوت: الصورُ الكبيرة تكفي الطفلَ ليختار.
    }
  }

  /// الملفات الصوتية المورَّدة بأسمائها، لكل شاشةٍ وبطاقة.
  ///
  /// ── لماذا جدولٌ لا إعادةُ تسمية ──
  /// المقاطع المسجّلة تصل بأسمائها التي سُجّلت بها، وإعادةُ تسميتها إلى
  /// اصطلاح `voice/<اسم>_ar.mp3` عملٌ يدويّ يُنسى عند أوّل مقطعٍ جديد.
  /// والجدول يجعل الاسم المورَّد هو المرجع، فيكفي إسقاط الملف في
  /// `assets/audio/` ليُسمع.
  ///
  /// ── ولماذا العربية وحدها ──
  /// هذه تسجيلاتٌ عربية. والتطبيق يعمل بالإنجليزية أيضاً، وله مقاطعه
  /// الإنجليزية في `voice/<اسم>_en.mp3`. فلو حلّ المقطع العربي محلّهما
  /// معاً لسمع طفلٌ يقرأ بالإنجليزية عربيةً لا يفهمها.
  ///
  /// ── والملف الغائب لا يُسكت البطاقة ──
  /// يُفحص وجودُه في حزمة البناء قبل تشغيله، فإن لم يُسقَط بعدُ عاد
  /// الأمر إلى المقطع القديم. فمن يضع سبعةً من أربعةَ عشرَ يسمع السبعة
  /// الجديدة والسبعة القديمة، لا سبعةً وصمتاً.
  @visibleForTesting
  static const Map<String, String> arabicVoiceOverrides = {
    'portal.lesson': 'audio/sharh.mp3',
    'portal.cinema': 'audio/cinemahejaz.mp3',
    'portal.tutor': 'audio/avatarhejaz.mp3',
    'portal.solver': 'audio/halhejaz.mp3',
    'portal.games': 'audio/alaab.mp3',
    'portal.quiz': 'audio/quezhejaz.mp3',
    'portal.chat': 'audio/chathejaz.mp3',
    'portal.meeting': 'audio/meethejaz.mp3',
    'portal.challenge': 'audio/tahadde.mp3',
    'portal.personality': 'audio/profhejaz.mp3',
  };

  /// مقاطع الشاشات — ما ليس بطاقةً في اللوحة.
  static const _loginClip = 'audio/signin.mp3';

  /// علوّ خلفية شاشة الدخول حين لا كلامَ فوقها.
  ///
  /// مضبوطٌ صراحةً لا مقيساً بجدول `voiceRms`: ذاك يوحّد علوّ الجمل
  /// المنطوقة على علوّ ترحيب المحور، وهذه موسيقى لا جملة — والمقياس
  /// الذي يصلح للكلام يخفض الموسيقى تحت ما يُسمع.
  static const _loginVolume = 0.85;

  /// وعلوُّها تحت الترحيب.
  ///
  /// الترحيبُ يمضي من شاشة الإقلاع إلى شاشة الدخول، فتبدأ الخلفيةُ تحته لا
  /// فوقه. و٠٫٨٥ تحت كلامٍ تجعل الجملةَ تُسمع ولا تُفهَم.
  static const _loginBedVolume = 0.20;

  /// ترحيبُ المحور — مقطعُ لوحة البطاقات، لا مقطعُ فتح التطبيق.
  static const _welcomeClip = 'audio/manara-arabic-student-welcome.mp3';
  static const _pathOverride = 'audio/masar.mp3';
  static const _dashboardClip = 'audio/start.mp3';

  /// ترحيبُ فتح التطبيق، وهذا موضعُه الوحيد.
  ///
  /// ── ملفٌّ واحدٌ باسمه، لا سلسلةَ ارتداد ──
  /// السلسلةُ تعني أنّ غيابَ هذا الملف يُسمِع ملفاً آخر — وهو ما يجعل
  /// «استُبدل الصوت» و«لم يُستبدل» يبدوان سواءً: لا خطأَ يظهر، ويسمع الطفل
  /// ترحيباً غيرَ الذي وُضع. فيُنادى باسمه، ويحرسه اختبارٌ يقول إنه في
  /// الحزمة. وإن غاب فصمتٌ — وصمتٌ يُلاحَظ ويُصلَح.
  ///
  /// وهو لهذا الموضع وحده: لوحةُ البطاقات لها مقطعُها، وكلُّ بوابةٍ لها
  /// سطرُها المسجَّل.
  static const launchWelcomeClip = 'audio/tarheeeeeeeb.mp3';

  /// طولُ ما يُشغَّل على مشغّل الأصوات، حين يفكّه المشغّل.
  ///
  /// شاشةُ الإقلاع تمدّ بقاءَها بطول الترحيب، وهو لا يُعرف قبل الفكّ.
  Stream<Duration> get voiceDuration => _voicePlayer.onDurationChanged;

  /// ترحيبُ فتح التطبيق، على المشغّل المشترك.
  ///
  /// ── ولماذا المشترك لا مشغّلٌ خاصٌّ بشاشة الإقلاع ──
  /// كان على مشغّلٍ تملكه تلك الشاشة، فكان يموت معها: تُغادَر بعد سبع ثوانٍ
  /// و`dispose` يتخلّص من المشغّل، فيُقطع الترحيبُ في منتصفه. ثم تبدأ شاشةُ
  /// الدخول خلفيّتَها فلا يبقى منه شيء — فكان الطفل يسمع نصفَ جملةٍ في كل
  /// فتحة، ثم موسيقى.
  ///
  /// وعلى المشترك يمضي عبر تبديل الشاشة إلى شاشة الدخول ويُكمل جملتَه،
  /// وخلفيّةُ الدخول تُشغَّل تحته على مشغّلٍ آخر.
  ///
  /// ويجري عليه ما يجري على كل منطوق: يسكت عند كتم الصوت، وعند إطفاء
  /// الشاشة. وكان المشغّلُ الخاصُّ يفلت من الكتم — فجهازٌ مكتومٌ يُرحّب.
  Future<void> speakLaunchWelcome({VoidCallback? onComplete}) async {
    if (muted.value || _backgrounded) {
      onComplete?.call();
      return;
    }
    var fired = false;
    void finish() {
      if (fired) return;
      fired = true;
      onComplete?.call();
    }

    try {
      // والوجودُ يُفحص من بيان الحزمة لا بمحاولةِ تشغيلٍ تفشل: المحاولةُ
      // الفاشلة على بعض المنصّات تترك المشغّل في حالٍ لا يقبل بعدها ملفاً
      // ثانياً — فيصمت ما بعده أيضاً.
      final bundled = await _bundledAssets();
      if (!bundled.contains('assets/$launchWelcomeClip')) {
        finish();
        return;
      }
      unawaited(
        _voicePlayer.onPlayerComplete.first.then(
          (_) => finish(),
          onError: (_) => finish(),
        ),
      );
      await _voicePlayer.stop();
      _voiceClip = launchWelcomeClip;
      await _voicePlayer.play(
        AssetSource(launchWelcomeClip),
        volume: _launchWelcomeVolume,
      );
    } catch (_) {
      // لا صوت على هذا الجهاز: الشاشة تُفتح صامتة ولا تنتظر شيئاً.
      finish();
    }
  }

  /// علوُّ ترحيب الإقلاع.
  ///
  /// مضبوطٌ صراحةً لا مقيساً بجدول `voiceRms`: لا مدخلَ فيه للمقاطع المورَّدة،
  /// فيرتدّ القياسُ إلى ٠٫٦ — وهو أخفضُ مما كان يُسمع. وهذا أوّلُ صوتٍ يسمعه
  /// الطفل من التطبيق ولا كلامَ فوقه، فيحتمل علوّاً ظاهراً.
  static const _launchWelcomeVolume = 0.85;

  /// هل ترحيبُ الإقلاع يُسمع الآن؟
  ///
  /// شاشةُ الدخول تسأل لتعرف أتبدأ خلفيّتَها تحته أم بعلوّها المعتاد.
  bool get launchWelcomePlaying => _voiceClip == launchWelcomeClip;

  /// المقطع المورَّد إن كان في حزمة البناء، وإلا القديم.
  String _supplied(String? override, String fallback, Set<String> bundled) {
    if (override == null || !StudentSettings.isArabic) return fallback;
    return bundled.contains('assets/$override') ? override : fallback;
  }

  /// خلفية شاشة تسجيل الدخول، تبدأ مع ظهور الشاشة.
  ///
  /// مقطعٌ طويل يُسمع تحت الشاشة ما دام الطفل عليها، ويُقطع عند مغادرتها.
  /// وهو على مشغّلٍ خاصٍّ به — انظر [_bedPlayer] — فلا يقطع الترحيب.
  ///
  /// ── ويبدأ خفيضاً ثم يرتفع ──
  /// ترحيبُ الإقلاع يمضي إلى هذه الشاشة ويُكمل جملتَه، فتبدأ الخلفيةُ تحته
  /// بعلوٍّ يُسمع منه الكلام. وحين ينتهي الترحيبُ ترتفع إلى علوّها المعتاد،
  /// فلا تبقى همساً بقيّةَ الوقت.
  Future<void> speakLogin() async {
    loginBedRequests++;
    if (muted.value || _backgrounded) return;
    try {
      final bundled = await _bundledAssets();
      if (!bundled.contains('assets/$_loginClip')) return;
      final underVoice = launchWelcomePlaying;
      _loginBedStopped = false;
      await _bedPlayer.stop();
      await _bedPlayer.play(
        AssetSource(_loginClip),
        volume: underVoice ? _loginBedVolume : _loginVolume,
      );
      if (!underVoice) return;
      unawaited(
        _voicePlayer.onPlayerComplete.first.then(
          (_) => _raiseLoginBed(),
          onError: (_) => _raiseLoginBed(),
        ),
      );
    } catch (_) {
      // لا صوت على هذا الجهاز: الشاشة تُفتح صامتة.
    }
  }

  void _raiseLoginBed() {
    // ولا تُرفع إن كانت قد أُوقفت: الشاشةُ قد تُغادَر قبل أن ينتهي الترحيب،
    // ورفعُ علوِّ مشغّلٍ متوقّفٍ لا يُسمع — لكنه يُسمع إن كان قد أُعيد
    // تشغيله لشيءٍ آخر.
    if (_loginBedStopped) return;
    unawaited(_bedPlayer.setVolume(_loginVolume).catchError((_) {}));
  }

  bool _loginBedStopped = false;

  /// يوقف خلفية الدخول.
  ///
  /// هذا المقطع وحده، لا كلُّ صوت: الشاشة تُغادَر بعد نجاح الدخول وجرسُ
  /// النجاح يكون قد بدأ، فإيقافٌ شاملٌ هنا يقطعه بدل أن يقطع الخلفية. ومشغّلٌ
  /// خاصٌّ بها يجعل ذلك مسألةَ إيقافِ مشغّلٍ لا فحصِ ما يُسمع الآن.
  Future<void> stopLoginVoice() async {
    _loginBedStopped = true;
    try {
      await _bedPlayer.stop();
    } catch (_) {}
  }

  /// يُسمع مقطع لوحة البطاقات عند فتحها.
  ///
  /// اللوحة لم يكن لها صوتٌ خاص: تُفتح على ترحيب المحور. وبقي الترحيب
  /// في مكانه، وهذا يُضاف إليه لا يحلّ محلّه — فإن لم يُسقَط `start.mp3`
  /// لم يتغيّر شيء.
  Future<void> speakDashboard({VoidCallback? onComplete}) async {
    if (muted.value || _backgrounded) {
      onComplete?.call();
      return;
    }
    try {
      final bundled = await _bundledAssets();
      final has = StudentSettings.isArabic &&
          bundled.contains('assets/$_dashboardClip');
      // غيابُ المقطع يعيد اللوحةَ إلى ترحيبها القديم لا إلى الصمت: من
      // لم يُسقط `start.mp3` بعد يسمع ما كان يسمعه.
      if (!has) {
        speakWelcome(onComplete: onComplete);
        return;
      }
      var fired = false;
      void finish() {
        if (fired) return;
        fired = true;
        onComplete?.call();
      }

      await _voicePlayer.stop();
      _voiceClip = _dashboardClip;
      unawaited(_voicePlayer.onPlayerComplete.first.then(
        (_) => finish(),
        onError: (_) => finish(),
      ));
      await _voicePlayer.play(
        AssetSource(_dashboardClip),
        volume: voiceVolume(_dashboardClip),
      );
    } catch (_) {
      // لا صوت على هذا الجهاز: اللوحة تُفتح صامتة.
      onComplete?.call();
    }
  }

  /// The clip to play for [portalKey] in [language], given the asset paths
  /// the app was built with.
  ///
  /// Falls back to the generic line when a portal has no clip of its own —
  /// a portal added to the rail before anyone re-ran the recording script
  /// should still greet the student, not fail to play a file that is not
  /// there.
  ///
  /// The path is relative to `assets/`, the way [AssetSource] takes it; the
  /// manifest lists it with the prefix.
  @visibleForTesting
  static String portalVoiceAsset(
    String portalKey,
    String language,
    Set<String> bundled,
  ) {
    // المقطع المورَّد يسبق، وللعربية وحدها.
    final override = language == 'ar' ? arabicVoiceOverrides[portalKey] : null;
    if (override != null && bundled.contains('assets/$override')) return override;

    final name = portalKey.startsWith('portal.')
        ? portalKey.substring('portal.'.length)
        : portalKey;
    final own = 'audio/voice/${name}_$language.mp3';
    if (bundled.contains('assets/$own')) return own;
    return 'audio/voice/generic_$language.mp3';
  }

  /// Every asset path in the build, read once.
  Future<Set<String>>? _assets;

  Future<Set<String>> _bundledAssets() => _assets ??= () async {
        final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
        return manifest.listAssets().toSet();
      }();

  /// يشغّل رسالةً صوتيةً وصلت من خصمٍ في المبارزة.
  ///
  /// ── ولماذا على مشغّل الأصوات لا على مشغّلٍ خاصٍّ بالدردشة ──
  /// يجري عليها ما يجري على كل منطوق: تسكت عند كتم الصوت وعند إطفاء الشاشة،
  /// وتخفض الموسيقى صوتها تحتها. ومشغّلٌ ثالثٌ يفلت من ذلك كلِّه — وهو ما كان
  /// يجعل صوتين يعملان معاً.
  ///
  /// و[onDone] يُنادى على كل حال — انتهى المقطعُ أو لم يُشغَّل أصلاً — لأنّ
  /// الشاشةَ تُبقي أيقونةَ السماعة نابضةً حتى يُنادى. ونداءٌ ساقطٌ يتركها
  /// تنبض إلى أن تُغادر المباراة.
  Future<void> playVoiceNote(Uint8List bytes, {VoidCallback? onDone}) async {
    var fired = false;
    void finish() {
      if (fired) return;
      fired = true;
      onDone?.call();
    }

    if (muted.value || _backgrounded || bytes.isEmpty) {
      finish();
      return;
    }
    try {
      unawaited(
        _voicePlayer.onPlayerComplete.first.then(
          (_) => finish(),
          onError: (_) => finish(),
        ),
      );
      await _voicePlayer.stop();
      // ولا يُحسب مقطعُ دردشةٍ ترحيباً: `_voiceClip` يُقرأ لمعرفة ما يُسمع،
      // وخلفيةُ شاشة الدخول تبدأ خفيضةً إن كان الترحيبُ هو ما يُشغَّل.
      _voiceClip = null;
      _duckAmbient(true);
      unawaited(
        _voicePlayer.onPlayerComplete.first.then(
          (_) => _duckAmbient(false),
          onError: (_) => _duckAmbient(false),
        ),
      );
      await _voicePlayer.play(BytesSource(bytes), volume: 1);
    } catch (error) {
      debugPrint('[duel] voice note not played: $error');
      _duckAmbient(false);
      finish();
    }
  }

  /// Silences any portal line still being spoken.
  /// يُسكت كلَّ ما يُشغَّل قبل أن يُفتح المايكُ لجوابٍ بالصوت.
  ///
  /// ── لماذا على التابلت خاصّةً ──
  /// مقطعُ السؤال ومؤثّرُ ظهوره ورسالةُ زميلٍ صوتية تُشغَّل على المكبّر، والمايكُ
  /// يُفتح بعدها في اللحظة نفسها. وأجهزةٌ كثيرة — التابلت أوّلُها، بمكبّرها
  /// الكبير ومايكها القريب منه — لا تبدأ التعرّفَ ومخرجُ الصوت مفتوح، أو تكتم
  /// المايكَ بمُلغي الصدى فلا يصل صوتُ الطفل. ودخولُ الصوت يعمل لأنه يوقف
  /// صوتَه وينتظر انتهاءه قبل المايك؛ وهذا الشيءُ نفسُه لأيّ شاشة.
  Future<void> quietForMic() async {
    _voiceClip = null;
    _duckAmbient(false);
    for (final player in [_voicePlayer, _effectsPlayer, _dealPlayer, _gamePlayer, _clapPlayer, _trainPlayer]) {
      try {
        await player.stop().timeout(const Duration(milliseconds: 600));
      } catch (_) {}
    }
  }

  Future<void> stopSpeaking() async {
    _voiceClip = null;
    _duckAmbient(false);
    try {
      await _voicePlayer.stop();
    } catch (_) {}
  }

  /// Whether the music is lowered under a spoken line.
  bool _ambientDucked = false;

  /// Quiet enough to sit under a spoken lesson without competing with it.
  /// Music a child cannot talk over is music they will switch off.
  static const _ambientVolume = 0.05;

  /// Under a greeting: still there, but only just.
  static const _ambientDuckedVolume = 0.015;

  void _duckAmbient(bool duck) {
    if (_ambientDucked == duck) return;
    _ambientDucked = duck;
    if (!_ambientPlaying) return;
    unawaited(_ambientPlayer
        .setVolume(duck ? _ambientDuckedVolume : _ambientVolume)
        .catchError((_) {}));
  }

  Future<void> _play(StudentSoundCue cue) async {
    if (muted.value || _backgrounded || !_gate.allow(cue)) return;
    try {
      if (cue == StudentSoundCue.success) {
        await _feedbackAudio.playSuccess();
        return;
      }
      if (cue == StudentSoundCue.warning) {
        await _feedbackAudio.playFeedback();
        return;
      }
      if (cue == StudentSoundCue.gameReward) {
        await _effectsPlayer.stop();
        await _effectsPlayer.play(
          AssetSource('audio/success-reward.wav'),
          volume: 0.62,
        );
        return;
      }
      if (cue == StudentSoundCue.levelUp) {
        // A short back-to-back double chime reads as a bigger celebration
        // than a single reward ping, without needing a dedicated asset.
        await _effectsPlayer.stop();
        await _effectsPlayer.play(
          AssetSource('audio/success-reward.wav'),
          volume: 0.95,
        );
        return;
      }

      final isVoice = cue == StudentSoundCue.welcome || cue == StudentSoundCue.loginSuccess;
      final player = isVoice ? _voicePlayer : _effectsPlayer;
      final asset = switch (cue) {
        StudentSoundCue.navigation => 'audio/ui-tap.wav',
        StudentSoundCue.answerSelected => 'audio/answer-selected.wav',
        StudentSoundCue.success => 'audio/success-reward.wav',
        StudentSoundCue.warning => 'audio/gentle-warning.wav',
        // جرسُ النجاح يبقى جرساً.
        //
        // كان `signin.mp3` موضوعاً هنا، وهو مقطعُ خلفيةٍ لشاشة الدخول
        // طوله دقيقتان. فكان يبدأ لحظةَ نجاح الدخول ثم تُغادر الشاشة
        // بعد ثلث ثانية فيُقطع — فلا يُسمع منه شيء، ويبدو أنه «لم يعمل
        // نهائياً». موضعُه الصحيح فتحُ الشاشة لا الخروج منها.
        StudentSoundCue.loginSuccess => 'audio/manara-login-chime.mp3',
        // ترحيبُ لوحة البطاقات، وهو غيرُ ترحيب فتح التطبيق: ذاك
        // `launchWelcomeClip` ولا يُنادى إلا من `speakLaunchWelcome`.
        StudentSoundCue.welcome => _welcomeClip,
        StudentSoundCue.gameReward => 'audio/success-reward.wav',
        // Handled above and never reached here; kept only so this switch
        // stays exhaustive over every StudentSoundCue value.
        StudentSoundCue.levelUp => 'audio/success-reward.wav',
      };
      await player.stop();
      if (isVoice) _voiceClip = asset;
      await player.play(
        AssetSource(asset),
        // المقطع المورَّد يمرّ بمقياس الصوت نفسه الذي يوحّد علوّ البقيّة،
        // فلا يصرخ واحدٌ ويهمس آخر. والنغمتان الأصليّتان تبقيان على 0.78.
        volume: isVoice
            ? (asset == _welcomeClip ? voiceVolume(asset) : 0.78)
            : 0.56,
      );
    } catch (_) {
      // Audio is an enhancement and must never block a lesson or assessment.
    }
  }

  /// Translation keys for the short phrases used as random encouragement.
  /// Kept public so a caller can show the same phrase as an on-screen toast
  /// alongside (or instead of, if audio is muted/unavailable) the sound.
  /// Keys rather than sentences, because this list is `const` and the
  /// phrase has to follow the language the student picked.
  static const List<String> encouragementPhraseKeys = [
    'cheer.1',
    'cheer.2',
    'cheer.3',
    'cheer.4',
    'cheer.5',
  ];

  static final math.Random _random = math.Random();

  /// Starts the background music if it is not already running.
  ///
  /// Safe to call on every build of every screen: it is idempotent, and the
  /// loop keeps playing until the app closes or the student mutes it.
  void ensureAmbient() {
    if (_ambientWanted) return;
    _ambientWanted = true;
    unawaited(_syncAmbient());
  }

  /// Silences the music for good. Only the app teardown needs this.
  Future<void> stopAmbient() async {
    _ambientWanted = false;
    await _syncAmbient();
  }

  /// Ducks the music out while a lesson, a video or a game is open.
  ///
  /// Separate from [stopAmbient] because it is not a decision, it is a pause:
  /// the intent to have music is untouched, so coming back out resumes it
  /// without the hub having to ask again.
  void pauseAmbient() {
    if (_ambientSuspended) return;
    _ambientSuspended = true;
    unawaited(_syncAmbient());
  }

  /// Brings the music back when the student returns to the hub.
  void resumeAmbient() {
    if (!_ambientSuspended) return;
    _ambientSuspended = false;
    unawaited(_syncAmbient());
  }

  /// Brings the player in line with whether anything wants music and whether
  /// the student has muted sound. Safe to call repeatedly.
  Future<void> _syncAmbient() async {
    final shouldPlay =
        _ambientWanted && !_ambientSuspended && !muted.value && !_backgrounded;
    if (shouldPlay == _ambientPlaying) return;
    _ambientPlaying = shouldPlay;
    try {
      if (shouldPlay && _ambientHeld) {
        _ambientHeld = false;
        await _ambientPlayer.resume();
      } else if (shouldPlay) {
        await _ambientPlayer.setReleaseMode(ReleaseMode.loop);
        await _ambientPlayer.setVolume(
          _ambientDucked ? _ambientDuckedVolume : _ambientVolume,
        );
        await _ambientPlayer.play(AssetSource('audio/kids_bgm.mp3'));
      } else if (_backgrounded) {
        _ambientHeld = true;
        await _ambientPlayer.pause();
      } else {
        _ambientHeld = false;
        await _ambientPlayer.stop();
      }
    } catch (_) {
      // Missing asset or no audio backend: the app is fine without music.
      _ambientPlaying = false;
      _ambientHeld = false;
    }
  }

  /// The feedback for a finger landing on a card or a button.
  ///
  /// `card_tap.mp3` is a real pop-click recording. It shares the deal's
  /// player, so a tap during the opening deal replaces the card sound rather
  /// than layering on top of it — a finger is the student's own action and
  /// should win over the scenery.
  ///
  /// The haptic stays: on a phone that is half of what makes a tap feel
  /// answered, and it costs nothing when the device has no motor.
  void playTap() {
    HapticFeedback.lightImpact();
    if (muted.value || _backgrounded) return;
    unawaited(() async {
      try {
        await _dealPlayer.stop();
        await _dealPlayer.play(
          AssetSource('audio/card_tap.mp3'),
          // نقرة خفيفة جداً: تُسمع تحت الموسيقى لا فوقها.
          volume: 0.22,
        );
      } catch (_) {
        // Audio is an enhancement and must never block an interaction.
      }
    }());
  }

  /// The sound of one card arriving.
  ///
  /// `card.mp3` is a real recording supplied for the app, and it replaced a
  /// run of synthesised stand-ins — an air whoosh, a chime, a paper rustle —
  /// each of which was an approximation of something nobody had yet heard.
  ///
  /// Deliberately not routed through [play]: the shared gate silences a cue
  /// repeated inside 220ms, and the rail deals every 180ms. It plays on its
  /// own player so a card arriving never cuts off applause or a spoken phrase
  /// on the effects player.
  ///
  /// The deal now runs under the hub's spoken welcome rather than after it,
  /// so while a line is being spoken the cards tick softly underneath it
  /// instead of over it.
  void playCardDeal() {
    if (muted.value || _backgrounded) return;
    final speaking = _voicePlayer.state == PlayerState.playing;
    unawaited(() async {
      try {
        await _dealPlayer.stop();
        await _dealPlayer.play(
          AssetSource('audio/card.mp3'),
          volume: speaking ? 0.18 : 0.55,
        );
      } catch (_) {
        // Audio is an enhancement and must never block the hub from opening.
      }
    }());
  }

  /// When applause last started. Everything below checks it.
  DateTime? _lastApplause;

  /// How long after applause the quieter reward cues stay silent.
  ///
  /// Finishing a lesson celebrates inside the card, and closing it sends
  /// the student back to the hub, which refetches their progress, sees the
  /// XP go up and celebrates all over again — a chime and a spoken phrase
  /// on top of applause the child is still hearing. One celebration per
  /// achievement; this window is what enforces it.
  static const _applauseQuiet = Duration(seconds: 6);

  bool get _justApplauded {
    final at = _lastApplause;
    return at != null && DateTime.now().difference(at) < _applauseQuiet;
  }

  /// ── النجاحُ صوتُه عبارةٌ وتصفيقٌ فقط ──
  ///
  /// لا لحنَ ولا جرسَ موسيقيّاً في مواضع النجاح: كلُّها [playCheer] أو
  /// [playApplause] — عبارةُ تشجيعٍ مسجّلة ثم تصفيقٌ نقيّ. وما كان هنا من
  /// نغمة `success-reward.wav` للجوهرة والمستوى أُزيل.

  /// كسبُ جواهر جديدة: صوتُ الجواهر وخلفه التصفيق ([playGems]).
  /// نغمةُ الجواهر. والنسخةُ المفتوحة لا جواهرَ فيها، فلا نغمة.
  void playReward() {
    if (openEditionActive) return;
    playGems();
  }

  /// صوتُ الجواهر: «جواهر.mp3» منسوخاً إلى المشروع باسمٍ لاتيني.
  static const gemsClip = 'audio/encouragement/jawaher.mp3';

  /// جواهرُ جديدة: صوتُ الجواهر وخلفه التصفيقُ هادئاً، كعبارات التشجيع.
  ///
  /// والجواهرُ تُكسب غالباً لحظةَ احتفالٍ يُسمع ([playApplause]): فإن كانت
  /// عبارةُ التشجيع تُقال الآن لم يقطعها — يُقال صوتُ الجواهر بعدها، والتصفيقُ
  /// مستمرٌّ تحتهما.
  void playGems() {
    HapticFeedback.mediumImpact();
    if (_insideCard) return;
    if (_cheering) {
      _gemsQueued = true;
      return;
    }
    _gemsQueued = false;
    _applauseCancelled = false;
    unawaited(_cheerOverClapping(gemsClip));
  }

  /// عبارةُ تشجيعٍ أو صوتُ جواهر يُقال الآن فوق التصفيق.
  bool _cheering = false;

  /// ── الاحتفالُ في الواجهة وحدها ──
  /// الطالبُ داخل بطاقةٍ أو لعبة: التشجيعُ الفوريّ وخلفه التصفيقُ الهادئ
  /// ([playCheer]) لحظةَ الإجابة، ولا صوتَ جواهر ولا احتفالَ بالحصيلة هنا.
  /// وحصيلةُ ما جمعه تُسمع حين يعود إلى واجهة البطاقات، مرّةً واحدة
  /// ([StudentHomeScreen] يقارن ما كان بما صار).
  bool _insideCard = false;

  @visibleForTesting
  bool get insideCard => _insideCard;

  /// فتح الطالبُ بطاقة: ما يُقال من ترحيبٍ أو احتفالٍ يسكت الآن، ولا يُسمع
  /// احتفالٌ حتى يعود ([leaveCard]).
  void enterCard() {
    _insideCard = true;
    _gemsQueued = false;
    stopEffects();
    unawaited(stopHubGreeting());
  }

  /// عاد إلى واجهة البطاقات.
  void leaveCard() => _insideCard = false;

  /// يُسكت ترحيبَ الواجهة إن كان هو ما يُقال — لا سطرَ البطاقة التي فُتحت.
  Future<void> stopHubGreeting() async {
    final clip = _voiceClip;
    if (clip == _dashboardClip || clip == _welcomeClip) await stopSpeaking();
  }

  /// صوتُ جواهر ينتظر انتهاءَ العبارة الجارية.
  bool _gemsQueued = false;

  /// ارتقاءُ مستوى: الاحتفالُ نفسُه، ما لم يكن التصفيقُ يُسمع الآن.
  void playLevelUp() => playCelebration();

  /// احتفالٌ بنجاحٍ رآه الطالب على الشاشة (نقاطٌ زادت): عبارةٌ وتصفيق،
  /// مرّةً واحدة — لا إن كان التصفيقُ لهذا النجاح يُسمع بعد.
  ///
  /// [gems]: كسب جواهر جديدة — فصوتُها بعد العبارة، والتصفيقُ تحتهما. ويعيد
  /// `false` إن لم يُسمع شيء (التصفيقُ لهذا النجاح يُسمع بعد).
  bool playCelebration({bool gems = false}) {
    if (_justApplauded || _insideCard) return false;
    playApplause();
    if (gems) playGems();
    return true;
  }

  /// Stops applause already in flight.
  ///
  /// Called when a card closes, so the clapping does not follow the
  /// student out to the hub. The chain listens for the first clip's
  /// completion, so stopping mid-clip would otherwise trigger the second
  /// one — the guard below is what prevents the stop from starting a clap.
  void stopEffects() {
    _applauseCancelled = true;
    _sequence++;
    unawaited(_effectsPlayer.stop().catchError((_) {}));
    unawaited(_clapPlayer.stop().catchError((_) {}));
    unawaited(_gamePlayer.stop().catchError((_) {}));
    unawaited(_trainPlayer.stop().catchError((_) {}));
  }

  bool _applauseCancelled = false;

  /// رقمُ آخر تسلسلٍ بدأ في [_playSequence].
  int _sequence = 0;

  /// طلقةُ البدء: لحظةَ «انطلق!» في ألعاب «تحدَّ زملاءك».
  ///
  /// `start_gun.wav` مولَّدٌ في المشروع (طقطقةٌ حادّة ثم دويٌّ منخفض)، لا
  /// تسجيلٌ من مصدرٍ خارجي. ويمرّ بالكتم كبقية المؤثّرات.
  void playStartGun() {
    HapticFeedback.heavyImpact();
    unawaited(_playSequence(const [('audio/start_gun.wav', 0.85)]));
  }

  /// ── التشجيع: عبارةٌ مسجّلة، والتصفيقُ خلفها ──
  ///
  /// عباراتُ تشجيعٍ بصوتٍ مسجّل (لا TTS)، منسوخةٌ إلى المشروع بأسماءٍ
  /// لاتينية: «أحسنت يا بطل»، «رائع»، «صحيح، استمرّ يا بطل»، «مبدع جدّاً».
  /// والتصفيقُ يبدأ معها في اللحظة نفسها على مشغّلٍ آخر، أخفضَ منها، فتُسمع
  /// العبارةُ فوقه — ثم يخفت ويسكت بعد انتهائها ([_cheerOverClapping]).
  static const encouragementClips = [
    'audio/encouragement/encouragement_ahsant_ya_batal.mp3',
    'audio/encouragement/encouragement_rai.mp3',
    'audio/encouragement/encouragement_sahih_istamir.mp3',
    'audio/encouragement/encouragement_mubdi_jiddan.mp3',
  ];

  /// العباراتُ مسجّلةٌ أخفتَ من التصفيق، فتُشغَّل بكامل العلوّ.
  static const _encouragementVolume = 1.0;

  String? _lastEncouragement;

  /// عبارةٌ عشوائية غيرُ [last]: لا تتكرّر العبارةُ مرّتين متتاليتين.
  @visibleForTesting
  static String pickEncouragementClip(String? last, math.Random random) {
    final options = encouragementClips.where((c) => c != last).toList();
    return options[random.nextInt(options.length)];
  }

  String nextEncouragementClip() =>
      _lastEncouragement = pickEncouragementClip(_lastEncouragement, _random);

  /// تشجيعٌ لإجابةٍ صحيحة أو حرفٍ كُتب: عبارةٌ وخلفها التصفيق.
  ///
  /// لا يفتح نافذةَ [_justApplauded]: يتكرّر في الجولة الواحدة، ونغمةُ
  /// المكافأة أو الاحتفالُ الكبير بعده يجب أن يُسمعا.
  ///
  /// وهو هو داخل البطاقات: العبارةُ وخلفها التصفيقُ الهادئ لحظةَ الإجابة.
  /// أمّا صوتُ الجواهر والحصيلةُ فللواجهة وحدها ([enterCard]).
  void playCheer() {
    HapticFeedback.mediumImpact();
    _applauseCancelled = false;
    unawaited(_cheerOverClapping(nextEncouragementClip()));
  }

  /// «أحسنت يا بطل» بعينها — لاحتفال «قلمي السحري» وألعاب الروضة الصوتية:
  /// العبارةُ التي يُبنى عليها التسلسل («حرفُ الألف… أحسنت، حرفُ الألف»).
  static const ahsantClip = 'audio/encouragement/encouragement_ahsant_ya_batal.mp3';

  /// [playCheer] لعبارةٍ بعينها، وينتظر حتى تنتهي العبارة (والتصفيقُ تحتها
  /// يخفت وحده بعدها) — ليُبنى عليه تسلسل: اسمُ الحرف بعد التشجيع لا فوقه.
  Future<void> playCheerToEnd(String phrase) async {
    if (muted.value || _backgrounded) return;
    HapticFeedback.mediumImpact();
    _applauseCancelled = false;
    final done = _effectsPlayer.onPlayerComplete.first;
    unawaited(_cheerOverClapping(phrase));
    try {
      await done.timeout(const Duration(seconds: 6));
    } catch (_) {
      // انقطع أو طال: التسلسلُ يمضي على كل حال.
    }
  }

  /// نجاحٌ فوريّ قصير بلا كلام — آيةٌ صحّت في التسميع. نغمةٌ لا عبارة: المايكُ
  /// مفتوح، وعبارةٌ مسموعةٌ يكتبها محرّكُ التعرّف كأنها قراءةُ الطفل.
  void playInstantSuccess() {
    HapticFeedback.lightImpact();
    play(StudentSoundCue.success);
  }

  /// «حاول مرة ثانية يا بطل» — صوتُ الخطأ الموحّد في كلّ سؤالٍ ولعبةٍ داخل
  /// البطاقات التعليمية: ألعابُ الأسئلة، والتتبّعُ، والمنازلة، وألعابُ الروضة
  /// الصوتية. المقطعُ نفسُه الذي كان لألعاب الروضة وحدها.
  static const tryAgainClip = 'audio/kg_games/wrong_answer.mp3';

  /// بين «حاول مرة ثانية» والتي بعدها: أخطاءٌ متتابعة (إصبعٌ يخرج عن الخطّ
  /// مراراً) لا تتراكب جملةً فوق جملة — تُسمع مرّةً وتكتمل.
  static const tryAgainCooldown = Duration(milliseconds: 1800);
  DateTime? _lastTryAgain;

  /// يُشغّل [tryAgainClip] بلا انتظار، مع اهتزازٍ خفيف. يحترم الكتمَ والخلفية.
  void playTryAgain() {
    HapticFeedback.lightImpact();
    if (muted.value || _backgrounded) return;
    final now = DateTime.now();
    final last = _lastTryAgain;
    if (last != null && now.difference(last) < tryAgainCooldown) return;
    _lastTryAgain = now;
    unawaited(playClip(tryAgainClip).catchError((Object _) => false));
  }

  /// التصفيقُ النقيّ: «تصفيق.mp3» منسوخاً إلى المشروع باسمٍ لاتيني — الأسماءُ
  /// العربية في مسارات الأصول تُرمَّز في بيان الحزمة فلا يجدها فحصُ الوجود.
  static const clapping = 'audio/encouragement/clapping.mp3';

  /// علوُّ التصفيق خلف العبارة: خلفيةٌ هادئة لا تغطّي الكلام.
  static const clappingBedVolume = 0.3;

  /// الطبقتان معاً في كل مواضع النجاح: العبارةُ بكامل علوّها و[clapping]
  /// خلفها أخفض — ولا شيءَ غيرهما.
  @visibleForTesting
  static List<(String, double)> cheerLayers(String phrase) => [
        (phrase, _encouragementVolume),
        (clapping, clappingBedVolume),
      ];

  /// يشغّل العبارةَ والتصفيقَ معاً، ثم يُخفت التصفيقَ بعد انتهاء العبارة.
  ///
  /// تشجيعٌ جديد قبل انتهاء السابق يأخذ المشغّلين ([_sequence]): ما بقي من
  /// خفوت السابق لا يمسّ تصفيقَ الجديد.
  Future<void> _cheerOverClapping(String phrase) async {
    if (muted.value || _backgrounded) return;
    final generation = ++_sequence;
    final layers = cheerLayers(phrase);
    _cheering = true;
    try {
      await Future.wait([_effectsPlayer.stop(), _clapPlayer.stop()]);
      if (generation != _sequence) return;
      final done = _effectsPlayer.onPlayerComplete.first;
      await Future.wait([
        _clapPlayer.play(AssetSource(layers[1].$1), volume: layers[1].$2),
        _effectsPlayer.play(AssetSource(layers[0].$1), volume: layers[0].$2),
      ]);
      await done.timeout(const Duration(seconds: 8));
      // جواهرُ كُسبت والعبارةُ تُقال: صوتُها الآن، والتصفيقُ مستمرّ تحته.
      while (_gemsQueued && generation == _sequence && !muted.value && !_backgrounded) {
        _gemsQueued = false;
        final gems = _effectsPlayer.onPlayerComplete.first;
        await _clapPlayer.setVolume(clappingBedVolume);
        await _effectsPlayer.play(AssetSource(gemsClip), volume: _encouragementVolume);
        await gems.timeout(const Duration(seconds: 8));
      }
      _cheering = false;
      await Future<void>.delayed(const Duration(milliseconds: 450));
      for (final volume in const [0.22, 0.14, 0.07]) {
        if (generation != _sequence) return;
        await _clapPlayer.setVolume(volume);
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      if (generation == _sequence) await _clapPlayer.stop();
    } catch (_) {
      // صوتُ الاحتفال زينة — لا يجوز أن يكسر المسار الذي أطلقه.
      if (generation == _sequence) unawaited(_clapPlayer.stop().catchError((_) {}));
    } finally {
      if (generation == _sequence) _cheering = false;
    }
  }

  /// الاحتفالُ بإنهاء اختبارٍ أو لعبةٍ أو مرحلة: عبارةُ تشجيعٍ وخلفها التصفيق.
  void playApplause() {
    HapticFeedback.heavyImpact();
    if (_insideCard) {
      // داخل البطاقة: تشجيعٌ فوريّ وخلفه التصفيقُ الهادئ — ولا يُحسب احتفالاً
      // بالحصيلة، فتُسمع حين يعود إلى الواجهة.
      playCheer();
      return;
    }
    _lastApplause = DateTime.now();
    _applauseCancelled = false;
    unawaited(_cheerOverClapping(nextEncouragementClip()));
  }

  /// إنهاء الدرس: عبارةُ تشجيعٍ وخلفها التصفيق — بلا نغمةٍ معهما.
  ///
  /// ولا يحتاج حارساً ضد التكرار عند إعادة فتح الشاشة: نداؤه الوحيد خلف
  /// `reward.alreadyRewarded`، وسجلّ الأنشطة في الخادم يمنع مكافأة النشاط
  /// نفسه مرتين — فالدرس المنتهي سلفاً يأخذ النغمة الهادئة لا الاحتفال.
  void playLessonComplete() {
    HapticFeedback.heavyImpact();
    if (_insideCard) {
      // داخل البطاقة: تشجيعٌ فوريّ وخلفه التصفيقُ الهادئ — ولا يُحسب احتفالاً
      // بالحصيلة، فتُسمع حين يعود إلى الواجهة.
      playCheer();
      return;
    }
    _lastApplause = DateTime.now();
    _applauseCancelled = false;
    unawaited(_cheerOverClapping(nextEncouragementClip()));
  }

  /// يشغّل مقاطع متتابعة، كلٌّ عند انتهاء سابقه.
  ///
  /// التسلسل معلّق على حدث الانتهاء لا على مؤقّت: التوقيت الثابت إمّا
  /// يُراكب المقطعين أو يترك فجوة بينهما أول مرة يُعاد فيها قصّ أي ملف.
  ///
  /// والاشتراك يُلغى عند كل خطوة، فلا يتراكم مستمعان على المشغّل نفسه لو
  /// بدأ تسلسل جديد قبل انتهاء السابق.
  ///
  /// وتسلسلٌ جديدٌ يُبطل السابق ([_sequence]): التشجيعُ يتكرّر مع كل إجابة،
  /// ومستمعُ التسلسل القديم لو بقي لأطلق مقطعه التالي فوق الجديد.
  Future<void> _playSequence(List<(String, double)> clips) async {
    if (muted.value || _backgrounded || clips.isEmpty) return;
    final generation = ++_sequence;
    var index = 0;
    try {
      late StreamSubscription<void> sub;
      sub = _effectsPlayer.onPlayerComplete.listen((_) async {
        index++;
        if (generation != _sequence ||
            index >= clips.length ||
            muted.value ||
            _backgrounded ||
            _applauseCancelled) {
          await sub.cancel();
          return;
        }
        try {
          final (asset, volume) = clips[index];
          await _effectsPlayer.play(AssetSource(asset), volume: volume);
        } catch (_) {
          await sub.cancel();
          // ما سبق من المقاطع عُزف بالفعل؛ سقوط الأخير لا يستحق أن يُعرَض
          // على طفل.
        }
      });
      await _effectsPlayer.stop();
      final (asset, volume) = clips.first;
      await _effectsPlayer.play(AssetSource(asset), volume: volume);
    } catch (_) {
      // صوت الاحتفال زينة — لا يجوز أن يكسر المسار الذي أطلقه.
    }
  }

  /// Plays a random Arabic encouragement cue and returns the phrase that
  /// goes with it, so the caller can also show it as text (e.g. a snack
  /// bar) — this keeps the encouragement visible even when sound is muted
  /// or a voice-specific asset isn't bundled yet.
  String playEncouragementArabic() {
    // The phrase is still returned so the caller can show it; only the
    // sound is held back while applause is still running.
    // ولا جرسَ معها: صوتُ النجاح هو [playApplause] عند المتّصل.
    if (!_justApplauded) HapticFeedback.selectionClick();
    return tr(
      encouragementPhraseKeys[_random.nextInt(encouragementPhraseKeys.length)],
    );
  }
}
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:manara_student/src/config/edition.dart';
import 'package:manara_student/src/l10n/student_strings.dart';
import 'package:manara_student/src/models/student_profile.dart';
import 'package:manara_student/src/screens/academic_selection_screen.dart';
import 'package:manara_student/src/screens/login_screen.dart';
import 'package:manara_student/src/screens/student_home_screen.dart';
import 'package:manara_student/src/services/open_edition_service.dart';
import 'package:manara_student/src/services/open_entry_flow.dart';
import 'package:manara_student/src/services/saved_accounts.dart';
import 'package:manara_student/src/services/student_auth_service.dart';
import 'package:manara_student/src/services/student_settings.dart';
import 'package:manara_student/src/theme/student_theme.dart';

/// دخولٌ ينجح دائماً ويسجّل ما أُدخل به — بلا شبكة.
class _FakeAuth extends StudentAuthService {
  _FakeAuth() : super(SupabaseClient('http://127.0.0.1:1', 'test-key'), apiBaseUrl: '');

  final List<(String, String)> attempts = [];

  /// أسماءُ مستخدمين يرفضها الخادم (حسابٌ حُذف).
  final Set<String> reject = {};

  @override
  Future<StudentProfile> signIn({required String username, required String password}) async {
    attempts.add((username, password));
    if (reject.contains(username)) throw const StudentAuthException('حسابٌ غيرُ موجود');
    return StudentProfile(id: 's-$username', name: 'بطل الروضة', username: username, role: 'student');
  }
}

/// خادمُ النسخة المفتوحة المزيّف: يسجّل ما طُلب منه.
class _Server {
  final List<Map<String, dynamic>> joins = [];
  int status = 201;
  Map<String, Object?> edition = {'edition': 'open', 'ready': true, 'teacherName': 'معلم الروضة داود سيد', 'grades': ['روضة منارة المعرفة']};

  MockClient get client => MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '/api/edition') {
          return http.Response(jsonEncode(edition), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (request.method == 'POST' && request.url.path == '/api/open/student') {
          joins.add(jsonDecode(request.body) as Map<String, dynamic>);
          if (status != 201) {
            return http.Response(jsonEncode({'error': 'النسخة المفتوحة غير مُعدّة بعد'}), status, headers: {'content-type': 'application/json; charset=utf-8'});
          }
          return http.Response(jsonEncode({'studentId': '1', 'username': 'open_abc123', 'password': 'pw-xyz', 'grade': 'روضة منارة المعرفة'}), 201,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response('not found', 404);
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    StudentSettings.resetForTest();
  });

  test('التطبيقُ الحالي ليس النسخةَ المفتوحة: بلا MANARA_EDITION لا يتغيّر شيء', () {
    expect(manaraEdition, isEmpty);
    expect(isOpenEdition, isFalse);
    expect(openEditionActive, isFalse);
  });

  group('خدمةُ النسخة المفتوحة', () {
    test('تقرأ ردَّ /api/edition، وما ليس open فليس جاهزاً', () {
      final info = OpenEditionInfo.fromJson({'edition': 'open', 'ready': true, 'teacherName': ' معلم ', 'grades': ['روضة', '', 3]});
      expect(info.ready, isTrue);
      expect(info.teacherName, 'معلم');
      expect(info.grades, ['روضة']);
      expect(OpenEditionInfo.fromJson({'edition': 'standard'}).ready, isFalse);
      expect(OpenEditionInfo.fromJson(null).ready, isFalse);
    });

    test('التسجيلُ يرسل الاسمَ والصفَّ والجنس، ويعيد الحساب', () async {
      final server = _Server();
      final service = OpenEditionService(apiBaseUrl: 'https://open.example/', client: server.client);
      final info = await service.info();
      expect(info.teacherName, 'معلم الروضة داود سيد');
      final credentials = await service.join(name: ' سارة ', grade: 'روضة منارة المعرفة', gender: 'female', fallbackError: 'x');
      expect(credentials.username, 'open_abc123');
      expect(credentials.password, 'pw-xyz');
      expect(server.joins.single, {'name': 'سارة', 'grade': 'روضة منارة المعرفة', 'gender': 'female'});
    });

    test('رسالةُ الخادم تصل كما هي، وانقطاعُه برسالةٍ عامّة', () async {
      final server = _Server()..status = 503;
      final service = OpenEditionService(apiBaseUrl: 'https://open.example', client: server.client);
      await expectLater(
        service.join(name: 'علي', fallbackError: 'عامّة'),
        throwsA(isA<OpenEditionException>().having((e) => e.message, 'message', 'النسخة المفتوحة غير مُعدّة بعد')),
      );
      final offline = OpenEditionService(apiBaseUrl: 'https://open.example', client: MockClient((_) async => throw Exception('offline')));
      await expectLater(
        offline.join(name: 'علي', fallbackError: 'عامّة'),
        throwsA(isA<OpenEditionException>().having((e) => e.message, 'message', 'عامّة')),
      );
      expect((await offline.info()).ready, isFalse);
    });
  });

  group('هويّةُ النسخة المفتوحة', () {
    test('ألوانُ الواجهة: زمرّديّةٌ في المفتوحة، والنيليُّ في العادية كما كان', () {
      expect(StudentTheme.light().colorScheme.primary, isNot(OpenEditionPalette.emerald));
      debugOverrideOpenEdition(true);
      addTearDown(() => debugOverrideOpenEdition(null));
      expect(StudentTheme.light().colorScheme.primary, OpenEditionPalette.emerald);
      expect(StudentTheme.dark().colorScheme.primary, OpenEditionPalette.emeraldLight);
    });

    test('أيقونةٌ مستقلّة بكل كثافة، والأيقونةُ الأصلية كما هي', () {
      for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
        final open = File('android/app/src/main/res/mipmap-$density/ic_launcher_open.png');
        final original = File('android/app/src/main/res/mipmap-$density/ic_launcher.png');
        expect(open.existsSync(), isTrue, reason: density);
        expect(open.readAsBytesSync(), isNot(original.readAsBytesSync()), reason: density);
      }
    });

    test('Gradle: معرّفٌ واسمٌ وأيقونةٌ مستقلّة في المفتوحة وحدها', () {
      final gradle = File('android/app/build.gradle').readAsStringSync();
      expect(gradle, contains('project.hasProperty("dart-defines")'), reason: 'يقرأ --dart-define=MANARA_EDITION');
      expect(gradle, contains('project.findProperty("manaraEdition")'));
      expect(gradle, contains('System.getenv("MANARA_EDITION")'));
      expect(gradle, contains('(isOpenEdition ? "com.manara.open" : "com.manara.student")'));
      expect(gradle, contains('isOpenEdition ? "@mipmap/ic_launcher_open" : "@mipmap/ic_launcher"'));
      // ‏الاسمُ الظاهر «منارة المعرفة» في النسختين، ولا «منارة مفتوح» في أيّ مكان.
      expect(gradle, contains('appLabel: System.getenv("MANARA_APP_LABEL")?.trim() ?: "منارة المعرفة"'));
      expect(gradle, isNot(contains('منارة مفتوح')));
      final workflow = File('../../.github/workflows/build-open-apk.yml').readAsStringSync();
      expect(workflow, contains(r'if [ "$LABEL" != "منارة المعرفة" ]; then'));
      expect(workflow, isNot(contains('منارة مفتوح')));
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains(r'android:icon="${appIcon}"'));
      expect(manifest, contains(r'android:label="${appLabel}"'));
      expect(manifest, isNot(contains('com.manara.student')), reason: 'لا معرّفَ ثابت في البيان');
    });
  });

  test('نصوصُ الجواهر: بلا جواهر في المفتوحة، وكما هي في العادية', () {
    expect(trf('reward.earned', {'xp': 10, 'gems': 2}), contains('جوهرة'));
    expect(tr('portal.write.desc'), contains('جوهرة'));
    debugOverrideOpenEdition(true);
    addTearDown(() => debugOverrideOpenEdition(null));
    for (final key in StudentStrings.openOverrides.keys) {
      final text = trf(key, {'xp': 10, 'gems': 2, 'points': 3, 'n': 1});
      expect(text, isNot(contains('جوهر')), reason: key);
      expect(text, isNot(contains('جواهر')), reason: key);
      expect(text, isNot(contains('💎')), reason: key);
      expect(StudentStrings.keys, contains(key), reason: '$key مفتاحٌ موجودٌ في التطبيق');
    }
  });

  group('بطاقاتُ النسخة المفتوحة', () {
    const hidden = ['solver', 'chat', 'tutor', 'meeting', 'challenge', 'games'];

    test('ستُّ بطاقاتٍ (ومنها «عالم الترفيه») تُخفى في المفتوحة وحدها', () {
      for (final card in hidden) {
        expect(cardHiddenByEdition(card, openEdition: true), isTrue, reason: card);
        expect(cardHiddenByEdition(card, openEdition: false), isFalse, reason: card);
      }
      for (final card in ['lesson', 'cinema', 'personality', 'quiz', 'study', 'recite', 'write']) {
        expect(cardHiddenByEdition(card, openEdition: true), isFalse, reason: card);
      }
      // ‏والتطبيقُ الحالي (بلا MANARA_EDITION): لا شيء مخفيّ.
      expect(cardHiddenByEdition('solver'), isFalse);
    });

    // ‏خارج الاختبار: عميلُ Supabase يبدأ مؤقّتَ تجديدٍ دوريّاً حين يُنشأ.
    late StudentAuthService homeAuth;
    setUp(() => homeAuth = StudentAuthService(SupabaseClient('http://127.0.0.1:1', 'test-key'), apiBaseUrl: ''));

    /// البطاقاتُ الظاهرة، وما في رأس الواجهة: شاراتُ المستوى والجواهر، وزرُّ «تغيير الدرس» الكبير.
    Future<({List<String> cards, List<double> gaps, bool stats, bool bigChangeLesson})> home(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: StudentHomeScreen(
          profile: const StudentProfile(id: 's1', name: 'طالب', username: 'student', role: 'student'),
          authService: homeAuth,
          apiBaseUrl: '',
        ),
      ));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      final keys = [
        for (final e in find
            .byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('portal-tile-'))
            .evaluate())
          (e.widget.key! as ValueKey<String>).value.replaceFirst('portal-tile-portal.', ''),
      ];
      // ‏المسافاتُ بين إطارات البطاقات المتجاورة، مرتّبةً على الشريط.
      final frames = [
        for (final e in find
            .byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('portal-frame-'))
            .evaluate())
          tester.getRect(find.byWidget(e.widget)),
      ]..sort((a, b) => a.left.compareTo(b.left));
      final gaps = [for (var i = 1; i < frames.length; i++) frames[i].left - frames[i - 1].right];
      final stats = find.text(tr('home.level')).evaluate().isNotEmpty || find.text(tr('home.gem')).evaluate().isNotEmpty;
      final big = find.byKey(const ValueKey('open-change-lesson')).evaluate().isNotEmpty;
      await tester.pumpWidget(const SizedBox());
      return (cards: keys, gaps: gaps, stats: stats, bigChangeLesson: big);
    }

    testWidgets('النسخةُ العادية: البطاقاتُ الستّ (ومنها «عالم الترفيه») والمستوى والجواهر كما كانت', (tester) async {
      final view = await home(tester);
      expect(view.cards, containsAll(hidden));
      expect(view.stats, isTrue);
      expect(view.bigChangeLesson, isFalse);
    });

    testWidgets('النسخةُ المفتوحة: تختفي الستّ وتبقى البقيّة متتاليةً بلا فراغ', (tester) async {
      debugOverrideOpenEdition(true);
      addTearDown(() => debugOverrideOpenEdition(null));
      final view = await home(tester);
      for (final card in hidden) {
        expect(view.cards, isNot(contains(card)), reason: card);
      }
      expect(view.cards, containsAll(['lesson', 'cinema', 'personality', 'quiz', 'study']));
      expect(view.gaps, everyElement(closeTo(12, 0.5)), reason: 'البطاقاتُ متتاليةٌ بالمسافة نفسها، بلا مكانٍ فارغ');
      expect(view.stats, isFalse, reason: 'لا مستوى ولا XP ولا جواهر');
      expect(view.bigChangeLesson, isTrue, reason: 'زرُّ «تغيير الدرس» كبيراً مكانَها');
    });
  });

  group('شاشةُ الدخول في النسخة المفتوحة', () {
    // ‏خارج الاختبار: عميلُ Supabase يبدأ مؤقّتَ تجديدٍ دوريّاً حين يُنشأ.
    late _FakeAuth auth;
    setUp(() {
      auth = _FakeAuth();
      debugOverrideOpenEdition(true);
    });
    tearDown(() => debugOverrideOpenEdition(null));

    Future<_Server> pump(WidgetTester tester, SavedAccounts saved, {bool autoContinue = false, _Server? server, Size size = const Size(1280, 800)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = server ?? _Server();
      await tester.pumpWidget(MaterialApp(
        home: LoginScreen(
          authService: auth,
          initializationError: null,
          apiBaseUrl: 'https://open.example',
          autoContinue: autoContinue,
          savedAccounts: saved,
          openService: OpenEditionService(apiBaseUrl: 'https://open.example', client: fake.client),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 350));
      return fake;
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    }

    testWidgets('تصميمُ شاشة الدخول نفسه، وبدل الحقلين زرٌّ واحد', (tester) async {
      await pump(tester, SavedAccounts(), size: const Size(800, 1280));
      expect(find.text('منارة المعرفة التعليمية'), findsWidgets, reason: 'الشعارُ واسمُ المنصّة كما في التطبيق القديم');
      expect(find.text(tr('login.greeting')), findsOneWidget, reason: 'السبورةُ وتحيّتُها كما هي');
      expect(find.byKey(const ValueKey('login-username')), findsNothing);
      expect(find.byKey(const ValueKey('login-password')), findsNothing);
      expect(find.byKey(const ValueKey('login-guest')), findsNothing);
      expect(find.byKey(const ValueKey('voice-login')), findsNothing);
      expect(find.text(tr('open.enter')), findsOneWidget);
      expect(find.textContaining('منارة مفتوح'), findsNothing);
      expect(find.textContaining('معلم الروضة داود سيد'), findsNothing);
      await settle(tester);
    });

    testWidgets('النسخةُ العادية: الحقلان كما كانا ولا زرَّ للنسخة المفتوحة', (tester) async {
      debugOverrideOpenEdition(null);
      await pump(tester, SavedAccounts());
      expect(find.byKey(const ValueKey('login-username')), findsOneWidget);
      expect(find.byKey(const ValueKey('login-password')), findsOneWidget);
      expect(find.byKey(const ValueKey('open-start')), findsNothing);
      await settle(tester);
    });

    testWidgets('الزرّ: حسابٌ تلقائيّ «بطل الروضة» يُحفظ، ثم اختيارُ المسار والصف', (tester) async {
      final saved = SavedAccounts();
      final server = await pump(tester, saved);
      await tester.tap(find.byKey(const ValueKey('open-start')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(OpenEntryFlow.autoName, 'بطل الروضة');
      expect(server.joins.single, {'name': 'بطل الروضة', 'grade': 'روضة منارة المعرفة'});
      expect(auth.attempts, [('open_abc123', 'pw-xyz')]);
      expect((await saved.load()).single.username, 'open_abc123');
      expect(await saved.passwordFor('open_abc123'), 'pw-xyz');
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(AcademicSelectionScreen), findsOneWidget);
      await settle(tester);
    });

    testWidgets('حسابٌ محفوظ: الزرُّ يعود إليه ولا يُنشئ غيره، ولا دخولَ تلقائيَّ بعد خروج', (tester) async {
      final saved = SavedAccounts();
      await saved.save(const SavedAccount(username: 'open_abc123', displayName: 'بطل الروضة'), 'pw-xyz');
      await saved.save(const SavedAccount(username: 'sara', displayName: 'سارة'), 'old');
      final server = await pump(tester, saved);
      await tester.pump(const Duration(milliseconds: 300));
      expect(auth.attempts, isEmpty);
      await tester.tap(find.byKey(const ValueKey('open-start')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(auth.attempts, [('open_abc123', 'pw-xyz')]);
      expect(server.joins, isEmpty);
      await settle(tester);
    });

    testWidgets('عند فتح التطبيق: الحسابُ المحفوظ يدخل وحده', (tester) async {
      final saved = SavedAccounts();
      await saved.save(const SavedAccount(username: 'open_abc123', displayName: 'بطل الروضة'), 'pw-xyz');
      final server = await pump(tester, saved, autoContinue: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(auth.attempts, [('open_abc123', 'pw-xyz')]);
      expect(server.joins, isEmpty);
      await settle(tester);
    });

    testWidgets('حسابٌ محفوظ حُذف من الخادم: يُنسى ويُنشأ غيرُه', (tester) async {
      final saved = SavedAccounts();
      await saved.save(const SavedAccount(username: 'open_gone', displayName: 'بطل الروضة'), 'old-pw');
      auth.reject.add('open_gone');
      final server = await pump(tester, saved);
      await tester.tap(find.byKey(const ValueKey('open-start')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(server.joins, hasLength(1));
      expect(auth.attempts.last, ('open_abc123', 'pw-xyz'));
      expect((await saved.load()).map((a) => a.username), ['open_abc123']);
      await settle(tester);
    });

    testWidgets('الخادمُ غيرُ متاح: رسالةٌ ويبقى الزرّ', (tester) async {
      await pump(tester, SavedAccounts(), server: _Server()..status = 503);
      await tester.tap(find.byKey(const ValueKey('open-start')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('النسخة المفتوحة غير مُعدّة بعد'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-start')), findsOneWidget);
      await settle(tester);
    });

    testWidgets('الجوّال الصغير: «الدخول إلى التطبيق» كاملةً داخل الزرّ', (tester) async {
      for (final size in const [Size(320, 640), Size(360, 740), Size(640, 320)]) {
        await pump(tester, SavedAccounts(), size: size);
        final label = find.text(tr('open.enter'));
        expect(label, findsOneWidget, reason: '$size');
        final button = tester.getRect(find.byKey(const ValueKey('open-start')));
        final text = tester.getRect(label);
        expect(text.left, greaterThanOrEqualTo(button.left), reason: '$size');
        expect(text.right, lessThanOrEqualTo(button.right), reason: '$size');
        // ‏مرسومٌ كلُّه في سطرٍ واحد: لا قصَّ ولا التفاف.
        final paragraph = tester.renderObject<RenderParagraph>(label);
        expect(paragraph.didExceedMaxLines, isFalse, reason: '$size');
        await settle(tester);
      }
    });

    testWidgets('التابلت: الزرُّ ثابتٌ لا يهتزّ ولا يطفو', (tester) async {
      await pump(tester, SavedAccounts(), size: const Size(1280, 800));
      final button = find.byKey(const ValueKey('open-start'));
      final first = tester.getRect(button);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.getRect(button), first, reason: 'بعد ${(i + 1) * 400}ms');
      }
      await settle(tester);
    });

    testWidgets('على الهاتف والتابلت: بلا فيضان', (tester) async {
      for (final size in const [Size(360, 740), Size(740, 360), Size(800, 1280), Size(1280, 800)]) {
        await pump(tester, SavedAccounts(), size: size);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(find.byKey(const ValueKey('open-start')), findsOneWidget, reason: '$size');
        await settle(tester);
      }
    });
  });
}

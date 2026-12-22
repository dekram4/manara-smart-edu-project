import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/config/supabase_config.dart';
import 'src/l10n/student_strings.dart';
import 'src/screens/student_startup_screen.dart';
import 'src/services/student_auth_service.dart';
import 'src/services/student_sound_service.dart';
import 'src/services/webview_user_agent.dart';
import 'src/theme/student_theme.dart';
import 'src/services/student_avatar_store.dart';
import 'src/services/student_settings.dart';
import 'src/services/teacher_branding.dart';
import 'src/utils/student_orientation.dart';
import 'src/utils/student_route_observer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The app's orientation policy lives in exactly one place — see
  // StudentOrientation. Screens that narrow it temporarily (the fullscreen
  // video player) hand it back through the same call, so no screen can
  // leave the app pinned to an orientation the app did not choose.
  await StudentOrientation.apply();
  await WebViewUserAgent.prime();

  // The picked character is app-wide state, so it is restored before the
  // first frame — otherwise every screen would flash the default first.
  await StudentAvatars.restore();
  // Theme and language before the first frame, so the app opens in what
  // the student last chose rather than flashing the default first.
  await StudentSettings.restore();

  // 1. التقاط أخطاء الـ UI والـ Flutter Framework
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
  };

  // 2. التقاط الأخطاء غير المتوقعة وعرضها على الشاشة
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: SingleChildScrollView(
            child: SelectionArea(
              child: Text(
                '${tr('boot.errorDetails')}\n\n'
                '${details.exception}\n\n${details.stack}',
                style: const TextStyle(color: Colors.red, fontSize: 13, height: 1.4),
                textDirection: TextDirection.ltr,
              ),
            ),
          ),
        ),
      ),
    );
  };

  SupabaseClient? client;
  String? initializationError;
  String apiBaseUrl = '';

  // 3. محاولة تهيئة الخدمات مع التقاط الأخطاء لمنع انحيار التطبيق عند التشغيل
  // media_kit (libmpv) is only used on Windows now — student_video_player.dart
  // plays every MP4/HLS source on Android/iOS/iPadOS through video_player
  // instead (see its `_usesMediaKit`), and this project ships no
  // media_kit_libs_android_video/_ios_video binaries any more. Calling
  // MediaKit.ensureInitialized() there would eagerly try to load a libmpv
  // shared library that was never bundled and always fail, surfacing a
  // confusing "خطأ في MediaKit" banner on every single launch.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    try {
      MediaKit.ensureInitialized();
    } catch (e) {
      initializationError = trf('boot.mediaKitError', {'error': e});
    }
  }

  try {
    await StudentSoundService.instance.initialize();
  } catch (e) {
    initializationError = '${initializationError ?? ''}\n'
        '${trf('boot.audioError', {'error': e})}';
  }

  try {
    const config = SupabaseConfig.fromEnvironment();
    apiBaseUrl = config.apiBaseUrl;

    if (config.isConfigured) {
      await Supabase.initialize(
        url: config.url,
        anonKey: config.anonKey,
        authOptions: const FlutterAuthClientOptions(),
      );
      client = Supabase.instance.client;
    } else {
      initializationError = '${initializationError ?? ''}\n${config.configurationMessage}';
    }
  } catch (error) {
    initializationError = '${initializationError ?? ''}\n'
        '${trf('boot.supabaseError', {'error': error})}';
  }

  // ‏شعارُ المعلم وصورُه كما وصلت آخرَ مرّة على هذا الجهاز (بلا انتظارٍ للشبكة).
  await TeacherBranding.load();

  runApp(
    ManaraStudentApp(
      client: client,
      initializationError: initializationError,
      apiBaseUrl: apiBaseUrl,
    ),
  );
}

class ManaraStudentApp extends StatelessWidget {
  const ManaraStudentApp({
    required this.client,
    required this.initializationError,
    required this.apiBaseUrl,
    super.key,
  });

  final SupabaseClient? client;
  final String? initializationError;
  final String apiBaseUrl;

  @override
  Widget build(BuildContext context) {
    // Rebuilt whenever either setting changes, so switching theme or
    // language takes effect on the frame it is tapped — no restart, and
    // no provider threaded through every screen to achieve it.
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: StudentSettings.themeMode,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<Locale>(
          valueListenable: StudentSettings.locale,
          builder: (context, locale, __) {
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              // يخبر الشاشة الرئيسية متى غُطّيت ومتى كُشفت، فتُخفت الموسيقى
              // وتعيدها بلا أن يتذكّر كل موضع تنقّل ذلك بنفسه.
              navigatorObservers: [studentRouteObserver],
              title: tr('app.shortName'),
              theme: StudentTheme.light(),
              darkTheme: StudentTheme.dark(),
              themeMode: themeMode,
              locale: locale,
              supportedLocales: StudentSettings.supported,
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              // The direction follows the chosen language instead of
              // being pinned to RTL. It stays an explicit Directionality
              // rather than relying on the locale alone, because the app
              // was written against a guaranteed direction and several
              // layouts still read it directly.
              builder: (context, child) => Directionality(
                textDirection: StudentSettings.direction,
                child: child ?? const SizedBox.shrink(),
              ),
              home: StudentStartupScreen(
                authService: client == null
                    ? null
                    : StudentAuthService(client!, apiBaseUrl: apiBaseUrl),
                initializationError: initializationError,
                apiBaseUrl: apiBaseUrl,
              ),
            );
          },
        );
      },
    );
  }
}
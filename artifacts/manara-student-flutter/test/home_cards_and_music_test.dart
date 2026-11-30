import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:manara_student/src/config/edition.dart';
import 'package:manara_student/src/models/student_profile.dart';
import 'package:manara_student/src/screens/card_art_bounds.dart';
import 'package:manara_student/src/screens/login_screen.dart';
import 'package:manara_student/src/screens/student_home_screen.dart';
import 'package:manara_student/src/services/student_auth_service.dart';
import 'package:manara_student/src/services/student_settings.dart';
import 'package:manara_student/src/services/student_sound_service.dart';

/// شاشةُ الدخول وشاشةُ البطاقات بلا موسيقى خلفية، ورسماتُ البطاقات بمقاسٍ واحد —
/// في النسختين.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StudentAuthService auth;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StudentSettings.resetForTest();
    auth = StudentAuthService(SupabaseClient('http://127.0.0.1:1', 'test-key'), apiBaseUrl: '');
  });

  for (final open in [false, true]) {
    final edition = open ? 'المفتوحة' : 'العادية';

    testWidgets('النسخة $edition: شاشةُ الدخول بلا موسيقى خلفية', (tester) async {
      debugOverrideOpenEdition(open);
      addTearDown(() => debugOverrideOpenEdition(null));
      final before = StudentSoundService.instance.loginBedRequests;
      await tester.pumpWidget(const MaterialApp(
        home: LoginScreen(authService: null, initializationError: null, apiBaseUrl: ''),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      expect(StudentSoundService.instance.loginBedRequests, before);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('النسخة $edition: شاشةُ البطاقات بلا موسيقى خلفية', (tester) async {
      debugOverrideOpenEdition(open);
      addTearDown(() => debugOverrideOpenEdition(null));
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: StudentHomeScreen(
          profile: const StudentProfile(id: 's1', name: 'طالب', username: 'student', role: 'student'),
          authService: auth,
          apiBaseUrl: '',
        ),
      ));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      expect(StudentSoundService.instance.ambientWanted, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  group('رسماتُ البطاقات', () {
    test('لكلّ صورة بطاقةٍ في الواجهة حدودٌ صحيحة', () {
      final source = File('lib/src/screens/student_home_screen.dart').readAsStringSync();
      final images = RegExp(r"image: '(assets/[^']+)'").allMatches(source).map((m) => m[1]!).toSet();
      expect(images, isNotEmpty);
      for (final image in images) {
        expect(cardArtBounds, contains(image), reason: image);
      }
      for (final entry in cardArtBounds.entries) {
        final (width, height, left, top, right, bottom) = entry.value;
        expect(File(entry.key).existsSync(), isTrue, reason: entry.key);
        expect(width, greaterThan(0), reason: entry.key);
        expect(height, greaterThan(0), reason: entry.key);
        expect(left, inInclusiveRange(0, 1), reason: entry.key);
        expect(top, inInclusiveRange(0, 1), reason: entry.key);
        expect(right, greaterThan(left), reason: entry.key);
        expect(bottom, greaterThan(top), reason: entry.key);
        expect(right, lessThanOrEqualTo(1), reason: entry.key);
        expect(bottom, lessThanOrEqualTo(1), reason: entry.key);
      }
    });

    testWidgets('الرسمةُ مقصوصةٌ إلى رسمتها الرئيسية وتملأ المساحة نفسها', (tester) async {
      Future<Size> drawn(String asset) async {
        await tester.pumpWidget(Center(
          child: SizedBox(width: 200, height: 120, child: cardArtImage(asset)),
        ));
        // ‏المقاسُ المرسوم (بعد تكبير FittedBox)، لا مقاسُ التخطيط.
        return tester.getRect(find.byType(ClipRect).first).size;
      }

      // ‏اللقاءُ المباشر والدردشةُ والشرحُ: كلٌّ يبلغ حدَّ المساحة في بُعدٍ واحدٍ على الأقل.
      for (final asset in ['assets/images/icon_meet.png', 'assets/images/icon_chat.png', 'assets/images/icon_teacher.png']) {
        final size = await drawn(asset);
        final fills = (size.width - 200).abs() < 1 || (size.height - 120).abs() < 1;
        expect(fills, isTrue, reason: '$asset: $size');
      }
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:manara_student/src/config/edition.dart';
import 'package:manara_student/src/services/teacher_branding.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TeacherBranding.current.value = TeacherBranding.none;
  });
  tearDown(() => debugOverrideOpenEdition(null));

  test('ردٌّ فارغ أو فاسد: لا شيء يتغيّر', () {
    for (final raw in [null, 'x', 3, <String, Object?>{}, {'logo': null, 'cards': null}]) {
      expect(TeacherBranding.fromJson(raw).isEmpty, isTrue, reason: '$raw');
    }
  });

  test('روابط https وحدها تُقبل', () {
    final b = TeacherBranding.fromJson({
      'logo': 'https://x.supabase.co/a/logo.png',
      'cards': {
        'cinema': 'https://x.supabase.co/a/c.png',
        'quiz': 'http://x/q.png',
        'games': 'javascript:alert(1)',
        'chat': 7,
      },
    });
    expect(b.logo, 'https://x.supabase.co/a/logo.png');
    expect(b.cards, {'cinema': 'https://x.supabase.co/a/c.png'});
  });

  test('يُحفظ ويُستعاد عند التشغيل التالي، ويُمسح إن عاد كل شيء أصلياً', () async {
    const b = TeacherBranding(logo: 'https://x.co/l.png', cards: {'lesson': 'https://x.co/1.png'});
    await TeacherBranding.apply(b);
    TeacherBranding.current.value = TeacherBranding.none;
    await TeacherBranding.load();
    expect(TeacherBranding.current.value, b);

    await TeacherBranding.apply(TeacherBranding.none);
    TeacherBranding.current.value = b;
    TeacherBranding.current.value = TeacherBranding.none;
    await TeacherBranding.load();
    expect(TeacherBranding.current.value.isEmpty, isTrue);
  });

  test('النسخة المفتوحة لا تقرأ ولا تحفظ شيئاً', () async {
    debugOverrideOpenEdition(true);
    await TeacherBranding.apply(const TeacherBranding(logo: 'https://x.co/l.png'));
    expect(TeacherBranding.current.value.isEmpty, isTrue);
    SharedPreferences.setMockInitialValues({'branding.teacher.v1': '{"logo":"https://x.co/l.png","cards":{}}'});
    await TeacherBranding.load();
    expect(TeacherBranding.current.value.isEmpty, isTrue);
  });

  testWidgets('بلا رابط: الصورة الأصلية كما هي', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.rtl,
      child: BrandedLogo(fallback: Text('original')),
    ));
    expect(find.text('original'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('رابطٌ لا يُحمَّل: تبقى الأصلية مكانه', (tester) async {
    TeacherBranding.current.value =
        const TeacherBranding(logo: 'https://invalid.example/logo.png');
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.rtl,
      child: BrandedLogo(fallback: Text('original')),
    ));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('original'), findsOneWidget);
  });

  test('أسماء البطاقات: نفسها في اللغتين، والفارغ والشعار يسقطان', () {
    final b = TeacherBranding.fromJson({
      'cards': {},
      'names': {'cinema': '  سينما\nالروضة ', 'quiz': '   ', 'logo': 'x', 'games': 5},
    });
    expect(b.names, {'cinema': 'سينما الروضة'});
    expect(b.isEmpty, isFalse);
    expect(TeacherBranding.fromJson(b.toJson()), b);
    final long = TeacherBranding.fromJson({'names': {'lesson': 'ب' * 90}});
    expect(long.names['lesson']!.runes.length, TeacherBranding.nameMax);
  });

  test('عنوان البطاقة: اسم المشرف إن وُجد وإلا الترجمة', () {
    TeacherBranding.current.value = const TeacherBranding();
    final original = brandedCardTitle('cinema');
    expect(original, isNotEmpty);
    TeacherBranding.current.value =
        const TeacherBranding(names: {'cinema': 'سينما الروضة'});
    expect(brandedCardTitle('cinema'), 'سينما الروضة');
    expect(brandedCardTitle('quiz'), isNot('سينما الروضة'));
    TeacherBranding.current.value = const TeacherBranding();
    expect(brandedCardTitle('cinema'), original);
  });
}

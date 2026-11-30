import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:manara_student/src/models/study_games.dart';
import 'package:manara_student/src/services/tracing_glyphs.dart';
import 'package:manara_student/src/services/tracing_path.dart';
import 'package:manara_student/src/services/tracing_routes.dart';

/// طرقُ الكتابة كما تُعلَّم: ترتيبُ الجرّات واتجاهُها في الحروف التي كان
/// الاستنتاجُ من الشكل يخطئها.
void main() {
  TracePlan plan(String text, {String kind = 'letter', String lang = 'ar'}) =>
      precomputedTracingShape(TracingItem(text: text, kind: kind, lang: lang))!.plan;
  List<TraceStroke> lines(TracePlan p) => [for (final s in p.strokes) if (!s.isDot) s];

  test('لكلّ حرفٍ ورقمٍ مفردٍ طريقٌ مرسوم، وكلُّ عددٍ في الجدول', () {
    for (final item in kindergartenTracingItems) {
      if (item.kind == 'letter' || item.text.length == 1) {
        expect(tracingRoutes.containsKey(tracingGlyphKey(item)), isTrue, reason: item.text);
      }
      expect(precomputedTracingShape(item), isNotNull, reason: item.text);
    }
  });

  group('العربية', () {
    test('السينُ والشينُ: الأسنانُ جرّةٌ واحدة من اليمين إلى الحوض', () {
      for (final letter in ['س', 'ش']) {
        final body = lines(plan(letter));
        expect(body, hasLength(1), reason: letter);
        expect(body.single.points.first.x, greaterThan(0.85), reason: '$letter من سنّها الأيمن');
        expect(body.single.points.last.x, lessThan(0.2), reason: '$letter تنتهي بالحوض');
      }
    });

    test('الصادُ والضادُ والعينُ والغينُ والفاءُ والقافُ والميم: جسمٌ واحدٌ بلا تقطيع', () {
      for (final letter in ['ص', 'ض', 'ع', 'غ', 'ف', 'ق', 'م', 'ك']) {
        expect(lines(plan(letter)), hasLength(letter == 'ك' ? 2 : 1), reason: letter);
      }
    });

    test('الفاءُ من رأسها لا من ذيلها', () {
      final first = plan('ف').strokes.first.points.first;
      expect(first.x, greaterThan(0.55));
    });

    test('الطاءُ والظاءُ: العصا بعد الجسم، ومن أعلى إلى أسفل', () {
      for (final letter in ['ط', 'ظ']) {
        final stem = lines(plan(letter))[1];
        expect(stem.points.first.y, lessThan(0.2), reason: letter);
        expect(stem.points.last.y, greaterThan(0.75), reason: letter);
      }
    });

    test('النقاطُ بعد الجسم دائماً', () {
      for (final letter in ['ب', 'ت', 'ث', 'ج', 'خ', 'ذ', 'ز', 'ش', 'ض', 'ظ', 'غ', 'ف', 'ق', 'ن', 'ي']) {
        final strokes = plan(letter).strokes;
        expect(strokes.first.isDot, isFalse, reason: letter);
      }
    });
  });

  group('الإنجليزية', () {
    test('الساقُ أوّلاً ومن أعلى: B D E F H K M N P R', () {
      for (final pair in ['Bb', 'Dd', 'Ee', 'Ff', 'Hh', 'Kk', 'Mm', 'Nn', 'Pp', 'Rr']) {
        final stem = plan(pair, lang: 'en').strokes.first.points;
        expect(stem.first.y, lessThan(stem.last.y), reason: pair);
        expect((stem.first.x - stem.last.x).abs(), lessThan(0.1), reason: pair);
      }
    });

    test('الدوائرُ عكسَ عقارب الساعة من الأعلى: O و C', () {
      for (final pair in ['Oo', 'Cc']) {
        final p = plan(pair, lang: 'en').strokes.first.points;
        // من الأعلى، وأوّلُ الحركة إلى اليسار.
        expect(p.first.y, lessThan(0.2), reason: pair);
        expect(p[2].x, lessThan(p.first.x), reason: pair);
      }
    });

    test('d و q: الدائرةُ ثم الساق', () {
      for (final pair in ['Dd', 'Qq']) {
        final strokes = plan(pair, lang: 'en').strokes;
        final stem = strokes.last.points;
        expect(stem.first.y, lessThan(stem.last.y), reason: pair);
      }
    });
  });

  group('الأرقام', () {
    test('8 جرّةٌ واحدة، و5 ساقُها ثم بطنُها ثم سقفُها', () {
      expect(plan('8', kind: 'number', lang: 'en').strokes, hasLength(1));
      final five = plan('5', kind: 'number', lang: 'en').strokes;
      expect(five, hasLength(2));
      expect(five.last.points.first.y, lessThan(0.2));
    });

    test('٣ و٤ و٩: جرّةٌ واحدة بلا ذيلٍ زائد', () {
      for (final digit in ['٣', '٤', '٩']) {
        expect(plan(digit, kind: 'number').strokes, hasLength(1), reason: digit);
      }
    });

    test('الأعدادُ تُكتب أرقاماً من اليسار: ٢٥ و25', () {
      for (final (text, lang) in [('٢٥', 'ar'), ('25', 'en')]) {
        final strokes = plan(text, kind: 'number', lang: lang).strokes;
        expect(strokes.first.points.first.x, lessThan(0.5), reason: text);
        expect(strokes.last.points.first.x, greaterThan(0.5), reason: text);
      }
    });
  });

  group('الأرقام', () {
    double gap(TracePoint a, TracePoint b) => a.distanceTo(b);

    for (final (digit, lang) in [('9', 'en'), ('٩', 'ar')]) {
      test('$digit: من أعلى يمين الحلقة، دائرةٌ تُغلق على بدايتها ثم الساقُ إلى أسفل', () {
        final stroke = lines(plan(digit, kind: 'number', lang: lang)).single.points;
        final start = stroke.first;
        // ‏تبدأ في أعلى يمين الحلقة (فوق ملتقاها بالساق) وتمضي يساراً من فوق…
        expect(start.x, greaterThan(0.7));
        expect(start.y, lessThan(0.35));
        expect(stroke[1].x, lessThan(start.x));
        expect(stroke[1].y, lessThan(start.y));
        // ‏…وبعد الدوران تعود إلى بدايتها (الحلقةُ مغلقة)…
        final back = stroke.skip(4).map((p) => gap(p, start)).reduce((a, b) => a < b ? a : b);
        expect(back, lessThan(0.05));
        // ‏…ثم تنزل الساقَ إلى أسفل.
        expect(stroke.last.y, greaterThan(0.8));
      });
    }

    test('٤: من طرف القوس العلويّ الأيمن إلى طرف الذيل', () {
      final stroke = lines(plan('٤', kind: 'number')).single.points;
      expect(stroke.first.x, greaterThan(0.55));
      expect(stroke.first.y, lessThan(0.25));
      expect(stroke.last.x, greaterThan(0.85));
      expect(stroke.last.y, greaterThan(0.85));
      // ‏ويبلغ طرفَ الذراع الأوسط يميناً قبل القوس السفليّ.
      expect(stroke.any((p) => p.x > 0.55 && p.y > 0.4 && p.y < 0.6), isTrue);
    });

    test('مسلكُ الأرقام بلا تعرّج: لا انعطافَ حادّاً إلا في زاويةٍ مقصودة', () {
      // ‏الزوايا المقصودة وحدها: رأسُ 1 و7، وزاويةُ 2 و4، ونقطةُ التقاء قوسَي 3، وملتقى
      // ‏الحلقة بالساق في 9 و٩ ورجوعُ الساق من حيث بدأت الحلقة، وأسنانُ ٣ ورؤوسُها، وطرفُ
      // ‏ذراع ٤ الأوسط، وقاعُ ٧، ورأسُ ٨.
      const corners = {'1': 1, '2': 1, '3': 1, '4': 1, '7': 1, '9': 2, '٣': 5, '٤': 1, '٧': 1, '٨': 1, '٩': 2};
      for (final d in [...'0123456789'.split(''), ...'١٢٣٤٥٦٧٨٩'.split('')]) {
        final lang = '0123456789'.contains(d) ? 'en' : 'ar';
        var sharp = 0;
        for (final s in lines(plan(d, kind: 'number', lang: lang))) {
          final p = s.points;
          for (var i = 1; i < p.length - 1; i++) {
            final ux = p[i].x - p[i - 1].x, uy = p[i].y - p[i - 1].y;
            final vx = p[i + 1].x - p[i].x, vy = p[i + 1].y - p[i].y;
            final lu = math.sqrt(ux * ux + uy * uy), lv = math.sqrt(vx * vx + vy * vy);
            if (lu == 0 || lv == 0) continue;
            final c = (ux * vx + uy * vy) / (lu * lv);
            if (c < 0.5) sharp++;
          }
        }
        expect(sharp, equals(corners[d] ?? 0), reason: '$d: $sharp');
      }
    });
  });
}

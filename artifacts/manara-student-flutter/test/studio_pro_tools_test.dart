import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manara_student/src/screens/drawing_studio_screen.dart';
import 'package:manara_student/src/services/coloring_canvas.dart';
import 'package:manara_student/src/services/drawing_studio.dart';
import 'package:manara_student/src/services/student_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «استوديو الرسم» الاحترافي: الملصقات وتحويلُها (تحريك، تكبير، تدوير، إمالة،
/// منظور، تشويه)، والدلو الذكي، وقفلُ الشفافية وقناعُ القصّ، والتحديدُ ورفعُه،
/// والنصّ والصور، وترتيبُ الطبقات بالسحب — ودمجُ كلّ ذلك في الحفظ.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StudentSettings.resetForTest();
  });

  void stroke(StudioController c, StudioPen pen, List<Offset> points) {
    c.begin(points.first, pen);
    for (final p in points.skip(1)) {
      c.move(p);
    }
    c.end();
  }

  void shape(StudioController c, StudioShape s, Offset a, Offset b, {Color color = const Color(0xFF111827), bool filled = false, double size = 8}) {
    c.begin(a, StudioPen(shape: s, color: color, filled: filled, size: size));
    c.move(b);
    c.end();
  }

  group('الشبكة والتحويل', () {
    test('منحنياتُ الشبكة تمرّ بنقاط التحكّم، والمنظورُ يطابق أركانه', () {
      final grid = studioRectGrid(const Offset(500, 500), 300, 200);
      expect(meshPoint(grid, 0, 0), offsetMoreOrLessEquals(const Offset(350, 400)));
      expect(meshPoint(grid, 1, 1), offsetMoreOrLessEquals(const Offset(650, 600)));
      expect(meshPoint(grid, 0.5, 0.5), offsetMoreOrLessEquals(const Offset(500, 500)));

      const quad = [Offset(100, 100), Offset(700, 160), Offset(640, 700), Offset(160, 640)];
      final p = studioPerspectiveGrid(quad);
      expect(p[0], offsetMoreOrLessEquals(quad[0]));
      expect(p[3], offsetMoreOrLessEquals(quad[1]));
      expect(p[15], offsetMoreOrLessEquals(quad[2]));
      expect(p[12], offsetMoreOrLessEquals(quad[3]));

      final turned = studioTransformGrid(grid, pivot: const Offset(500, 500), scale: 2, angle: 0);
      expect(turned[0], offsetMoreOrLessEquals(const Offset(200, 300)));
      final flipped = studioFlipGrid(grid, horizontal: true);
      expect(flipped[0], offsetMoreOrLessEquals(grid[3]));
    });

    test('ملصقٌ عائمٌ يُثبَّت في طبقةٍ جديدة، ويُعاد تلوينُه، ويُحفظ ويُستعاد', () async {
      final c = StudioController();
      c.startFloating(
        StudioElement(kind: StudioElementKind.sticker, sticker: 'star5', grid: studioRectGrid(const Offset(500, 500), 400, 400)),
        newLayer: true,
      );
      expect(c.floating, isNotNull);
      final f = c.floating!;
      c.updateFloating(f.element.copyWith(tint: StudioTint.solid, tintColor: const Color(0xFF2563EB)));
      expect(c.commitFloating(), isTrue);
      expect(c.floating, isNull);
      expect(c.layers.length, 2);
      expect(c.active, 1);
      final op = c.layers[1].ops.single;
      expect(op.kind, StudioOpKind.element);
      expect(op.element!.tint, StudioTint.solid);

      // ‏مركزُ النجمة مصبوغٌ بالأزرق، والزاويةُ ورقٌ أبيض.
      expect(await c.sampleAt(const Offset(500, 520)), const Color(0xFF2563EB));
      expect(await c.sampleAt(const Offset(40, 40)), const Color(0xFFFFFFFF));

      final back = StudioController.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      final e = back.layers[1].ops.single.element!;
      expect(e.sticker, 'star5');
      expect(e.tintColor, const Color(0xFF2563EB));
      expect(e.grid.length, 16);

      // ‏الصورةُ النهائية تدمج الطبقاتِ والعناصر.
      final png = await c.toPng(size: 300);
      expect(png, isNotNull);
      final decoded = await ui.instantiateImageCodec(png!);
      expect((await decoded.getNextFrame()).image.width, 300);

      c.undo();
      expect(c.layers.length, 1, reason: 'التثبيتُ خطوةُ تراجعٍ واحدة');
    });

    test('المنظورُ والتشويه يغيّران الشكلَ ولا يكسران الرسم', () async {
      final c = StudioController();
      c.startFloating(StudioElement(kind: StudioElementKind.sticker, sticker: 'square', grid: studioRectGrid(const Offset(500, 500), 400, 400)));
      final perspective = studioPerspectiveGrid(const [Offset(380, 300), Offset(620, 300), Offset(800, 760), Offset(200, 760)]);
      final warped = List.of(perspective)..[5] = perspective[5] + const Offset(-60, -40);
      c.updateFloating(c.floating!.element.copyWith(grid: warped));
      c.commitFloating();
      expect(await c.sampleAt(const Offset(500, 700)), isNot(const Color(0xFFFFFFFF)));
      // ‏أعلى المربّع ضاق بالمنظور: ما كان داخله صار خارجه.
      expect(await c.sampleAt(const Offset(330, 320)), const Color(0xFFFFFFFF));
    });
  });

  group('الدلو والطبقات', () {
    test('الدلو الذكي يملأ داخل الخطوط وحده، والطبقةُ المقفلة لا تُملأ', () async {
      final c = StudioController();
      shape(c, StudioShape.rectangle, const Offset(200, 200), const Offset(600, 600), size: 10);
      expect(c.addLayer(), isTrue);
      expect(await c.smartFill(const Offset(400, 400), const Color(0xFFEF4444)), isTrue);
      final op = c.layers[1].ops.single;
      expect(op.kind, StudioOpKind.spans);
      expect(await c.sampleAt(const Offset(400, 400)), const Color(0xFFEF4444));
      expect(await c.sampleAt(const Offset(800, 800)), const Color(0xFFFFFFFF));

      final back = StudioController.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      expect(back.layers[1].ops.single.spans, op.spans);
      expect(await back.sampleAt(const Offset(300, 500)), const Color(0xFFEF4444));

      c.toggleLocked(1);
      expect(await c.smartFill(const Offset(800, 800), const Color(0xFF22C55E)), isFalse);
    });

    test('قفلُ الشفافية يلوّن داخل الشكل، وقناعُ القصّ يُظهر الطبقةَ داخل التي تحتها', () async {
      final c = StudioController();
      shape(c, StudioShape.ellipse, const Offset(300, 300), const Offset(700, 700), color: const Color(0xFFFACC15), filled: true);
      c.toggleAlphaLock(0);
      stroke(c, const StudioPen(color: Color(0xFF2563EB), size: 60, brush: StudioBrush.marker), const [Offset(100, 500), Offset(900, 500)]);
      expect(c.layers[0].ops.last.atop, isTrue);
      final inside = await c.sampleAt(const Offset(500, 500));
      expect(inside, isNot(const Color(0xFFFACC15)));
      expect(await c.sampleAt(const Offset(150, 500)), const Color(0xFFFFFFFF), reason: 'لا يخرج من الشكل');

      final d = StudioController();
      shape(d, StudioShape.rectangle, const Offset(400, 400), const Offset(600, 600), color: const Color(0xFF111827), filled: true);
      d.addLayer();
      d.begin(const Offset(0, 0), const StudioPen(gradient: true, color: Color(0xFFEF4444), color2: Color(0xFFEF4444)));
      d.move(const Offset(1000, 1000));
      d.end();
      expect(await d.sampleAt(const Offset(100, 100)), const Color(0xFFEF4444));
      d.toggleClip(1);
      expect(await d.sampleAt(const Offset(100, 100)), const Color(0xFFFFFFFF));
      expect(await d.sampleAt(const Offset(500, 500)), const Color(0xFFEF4444));
      final back = StudioController.fromJson(jsonDecode(jsonEncode(d.toJson())))!;
      expect(back.layers[1].clip, isTrue);
      expect(StudioController.fromJson(jsonDecode(jsonEncode(c.toJson())))!.layers[0].alphaLock, isTrue);
    });

    test('ترتيبُ الطبقات بالسحب يُبقي النشطةَ نفسها، والدمجُ يحفظ أثرَ الممحاة', () async {
      final c = StudioController();
      c.addLayer();
      c.addLayer();
      final ids = c.layers.map((l) => l.id).toList();
      c.selectLayer(2);
      c.reorderLayer(2, 0);
      expect(c.layers.map((l) => l.id), [ids[2], ids[0], ids[1]]);
      expect(c.active, 0);
      expect(c.activeLayer.id, ids[2]);

      final m = StudioController();
      shape(m, StudioShape.rectangle, const Offset(100, 100), const Offset(900, 900), color: const Color(0xFF22C55E), filled: true);
      m.addLayer();
      shape(m, StudioShape.rectangle, const Offset(300, 300), const Offset(700, 700), color: const Color(0xFFEF4444), filled: true);
      stroke(m, const StudioPen(brush: StudioBrush.eraser, size: 80), const [Offset(500, 320), Offset(500, 680)]);
      expect(m.mergeDown(), isTrue);
      expect(m.layers.length, 1);
      // ‏الممحاةُ محت الأحمرَ وحده: الأخضرُ تحته باقٍ.
      expect(await m.sampleAt(const Offset(500, 500)), const Color(0xFF22C55E));
      expect(await m.sampleAt(const Offset(350, 500)), const Color(0xFFEF4444));
      await m.prepareForSave();
      final back = StudioController.fromJson(jsonDecode(jsonEncode(m.toJson())))!;
      await StudioImages.ready(back.imageKeys);
      expect(await back.sampleAt(const Offset(350, 500)), const Color(0xFFEF4444));
    });

    test('الفرشُ الجديدة والتناظرُ والمسطرةُ الدائرية', () {
      final c = StudioController();
      for (final brush in [StudioBrush.softPen, StudioBrush.shading, StudioBrush.stars, StudioBrush.hearts, StudioBrush.rainbow, StudioBrush.softEraser]) {
        stroke(c, StudioPen(brush: brush, size: 20, symmetry: StudioSymmetry.radial), const [Offset(100, 100), Offset(200, 180), Offset(320, 260)]);
      }
      expect(c.layers[0].ops.length, 6);
      expect(c.layers[0].ops.first.symmetry, StudioSymmetry.radial);
      final back = StudioController.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      expect(back.layers[0].ops.map((o) => o.brush), c.layers[0].ops.map((o) => o.brush));
      expect(back.layers[0].ops.first.symmetry, StudioSymmetry.radial);

      final r = StudioController()..begin(const Offset(800, 500), const StudioPen(circle: true));
      r.move(const Offset(600, 800));
      r.move(const Offset(100, 500));
      for (final p in r.liveOp!.points) {
        expect((p - const Offset(500, 500)).distance, closeTo(300, 0.01));
      }
      final recorder = ui.PictureRecorder();
      StudioPainter(c).paint(Canvas(recorder), const Size(300, 300));
      recorder.endRecording().dispose();
    });

    test('التحديد: يُرفع ما فيه ويُحرَّك، فيُمحى من مكانه ويظهر في مكانه الجديد', () async {
      final c = StudioController();
      shape(c, StudioShape.rectangle, const Offset(100, 100), const Offset(300, 300), color: const Color(0xFF7C3AED), filled: true);
      c.setSelection(const [Offset(80, 80), Offset(320, 80), Offset(320, 320), Offset(80, 320)]);
      expect(await c.liftSelection(), isTrue);
      expect(c.selection, isNull);
      final f = c.floating!;
      c.updateFloating(f.element.copyWith(grid: studioTransformGrid(f.element.grid, shift: const Offset(500, 500))));
      c.commitFloating();
      expect(await c.sampleAt(const Offset(200, 200)), const Color(0xFFFFFFFF));
      expect(await c.sampleAt(const Offset(700, 700)), const Color(0xFF7C3AED));

      final json = jsonDecode(jsonEncode(c.toJson())) as Map;
      expect((json['img'] as Map).length, 1, reason: 'الصورةُ تُحفظ مرّةً في المشروع');
      final back = StudioController.fromJson(json)!;
      await StudioImages.ready(back.imageKeys);
      expect(await back.sampleAt(const Offset(700, 700)), const Color(0xFF7C3AED));

      c.setSelection(const [Offset(600, 600), Offset(800, 600), Offset(800, 800), Offset(600, 800)]);
      expect(c.clearSelection(), isTrue);
      expect(await c.sampleAt(const Offset(700, 700)), const Color(0xFFFFFFFF));
    });

    test('النصّ عنصرٌ يُحفظ بحروفه', () {
      final c = StudioController();
      final (_, aspect) = studioTextImage('كان يا ما كان', const Color(0xFF111827));
      expect(aspect, greaterThan(1));
      c.startFloating(StudioElement(kind: StudioElementKind.text, text: 'كان يا ما كان', aspect: aspect, grid: studioRectGrid(const Offset(500, 500), 120 * aspect, 120)));
      c.commitFloating();
      final back = StudioController.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
      expect(back.layers[0].ops.single.element!.text, 'كان يا ما كان');
    });
  });

  group('من الشاشة', () {
    Future<DrawingStudioScreenState> open(WidgetTester tester, {Future<bool> Function(String, Uint8List)? saveFile}) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: DrawingStudioScreen(saveFile: saveFile)));
      await tester.pump();
      return tester.state<DrawingStudioScreenState>(find.byType(DrawingStudioScreen));
    }

    testWidgets('ملصقٌ من المكتبة: يُسحب، ويُدار بالمقبض، ويُصبغ، ثم يُثبَّت', (tester) async {
      final state = await open(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('studio-tool-stickers')));
      await tester.tap(find.byKey(const ValueKey('studio-tool-stickers')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('studio-stickers-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('studio-sticker-heart')));
      await tester.pumpAndSettle();
      expect(state.controller.floating, isNotNull);
      expect(find.byKey(const ValueKey('studio-x-apply')), findsOneWidget);

      final before = state.controller.floating!.element.center;
      final board = find.byKey(const ValueKey('studio-board'));
      await tester.dragFrom(tester.getCenter(board), const Offset(60, 30));
      await tester.pump();
      final after = state.controller.floating!.element.center;
      expect(after.dx, greaterThan(before.dx + 20));

      await tester.ensureVisible(find.byKey(const ValueKey('studio-x-mode-skew')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('studio-x-mode-skew')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('studio-x-tint-colorize')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('studio-x-tint-colorize')));
      await tester.pump();
      expect(state.controller.floating!.element.tint, StudioTint.colorize);
      await tester.ensureVisible(find.byKey(const ValueKey('studio-x-flip-h')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('studio-x-flip-h')));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('studio-x-apply')));
      await tester.pump();
      expect(state.controller.floating, isNull);
      expect(state.controller.layers.last.ops.single.element!.sticker, 'heart');
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('النصّ، والتحديد، والطيُّ وملءُ الشاشة، والحفظُ ملفّاً يدمج العنصرَ العائم', (tester) async {
      final state = await open(tester, saveFile: (name, png) async => png.isNotEmpty);
      await tester.ensureVisible(find.byKey(const ValueKey('studio-tool-text')));
      await tester.tap(find.byKey(const ValueKey('studio-tool-text')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('studio-text-field')), 'مغامرة');
      await tester.tap(find.byKey(const ValueKey('studio-text-ok')));
      await tester.pumpAndSettle();
      expect(state.controller.floating!.element.text, 'مغامرة');

      // ‏الحفظ يثبّت العنصرَ أوّلاً ثم يدمج كلَّ شيء في الصورة.
      await tester.tap(find.byKey(const ValueKey('studio-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('studio-save-file')));
      await tester.pumpAndSettle();
      expect(state.controller.floating, isNull);
      expect(state.controller.layers.last.ops.single.kind, StudioOpKind.element);

      await tester.ensureVisible(find.byKey(const ValueKey('studio-tool-select')));
      await tester.tap(find.byKey(const ValueKey('studio-tool-select')));
      await tester.pump();
      final board = find.byKey(const ValueKey('studio-board'));
      await tester.dragFrom(tester.getCenter(board) - const Offset(80, 80), const Offset(160, 160));
      await tester.pump();
      expect(state.controller.selection, isNotNull);
      expect(find.byKey(const ValueKey('studio-sel-transform')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('studio-sel-cancel')));
      await tester.pump();
      expect(state.controller.selection, isNull);

      await tester.tap(find.byKey(const ValueKey('studio-fullscreen')));
      await tester.pump();
      expect(find.byKey(const ValueKey('studio-layer-add')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('studio-fullscreen')));
      await tester.pump();
      expect(find.byKey(const ValueKey('studio-layer-add')), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('قرصةٌ بإصبعين تدير اللوحة، وزرُّ الإعادة يستقيم بها', (tester) async {
      final state = await open(tester);
      final center = tester.getCenter(find.byKey(const ValueKey('studio-board')));
      final a = await tester.startGesture(center - const Offset(60, 0), pointer: 60);
      final b = await tester.startGesture(center + const Offset(60, 0), pointer: 61);
      for (var i = 1; i <= 6; i++) {
        final t = i * 0.12;
        await a.moveTo(center - Offset(60 * _cos(t), 60 * _sin(t)));
        await b.moveTo(center + Offset(60 * _cos(t), 60 * _sin(t)));
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pump();
      expect(state.rotation.abs(), greaterThan(0.5));
      expect(state.controller.isEmpty, isTrue);
      await tester.tap(find.byKey(const ValueKey('studio-reset-view')));
      await tester.pump();
      expect(state.rotation, 0);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('رسمةٌ بملصقٍ تُحفظ في «لوحاتي» كما كانت', (tester) async {
      final state = await open(tester);
      state.controller
        ..startFloating(StudioElement(kind: StudioElementKind.sticker, sticker: 'castle', grid: studioRectGrid(const Offset(500, 500), 300, 300)))
        ..commitFloating();
      await tester.tap(find.byKey(const ValueKey('studio-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('studio-save-project')));
      await tester.pumpAndSettle();
      final gallery = await ColoringGallery.load(owner: 'guest');
      final art = gallery.single as StudioArtwork;
      expect(art.studio.layers.single.ops.single.element!.sticker, 'castle');
      await tester.pump(const Duration(seconds: 4));
    });
  });
}

double _cos(double t) => _c(t, true);
double _sin(double t) => _c(t, false);
double _c(double t, bool cos) {
  // ‏تقريبٌ يكفي الاختبار دون استيراد dart:math باسمٍ ثانٍ.
  var sum = 0.0, term = cos ? 1.0 : t;
  for (var n = cos ? 0 : 1; n < 20; n += 2) {
    sum += term;
    term *= -t * t / ((n + 1) * (n + 2));
  }
  return sum;
}

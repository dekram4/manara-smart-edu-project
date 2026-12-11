import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// مكتبةُ ملصقات «استوديو الرسم»: أشكالٌ هندسية، ونجومٌ وقلوب، وأسهم، وعناصرُ
/// قصصٍ ومغامرات، وزخارف. كلُّ ملصقٍ رسمٌ متّجهٌ في مربّعٍ ضلعه ١٠٠ — يُحفظ
/// بمعرّفه وحده، ويُكبَّر بلا تكسّر.

class StudioSticker {
  const StudioSticker(this.id, this.section, this.ar, this.en, this.paint);

  final String id;

  /// `shapes` أو `stars` أو `arrows` أو `story` أو `decor`.
  final String section;
  final String ar;
  final String en;

  /// يرسم الملصقَ في المربّع (٠،٠)–(١٠٠،١٠٠).
  final void Function(Canvas canvas) paint;
}

const studioStickerSections = <String, (String, String)>{
  'shapes': ('🔷 أشكال هندسية', '🔷 Geometric shapes'),
  'stars': ('⭐ نجوم وقلوب', '⭐ Stars & hearts'),
  'arrows': ('➡️ أسهم', '➡️ Arrows'),
  'story': ('🏰 حكايات ومغامرات', '🏰 Stories & adventures'),
  'decor': ('🌸 زخارف', '🌸 Decorations'),
};

StudioSticker? studioStickerById(String? id) {
  if (id == null) return null;
  for (final s in studioStickers) {
    if (s.id == id) return s;
  }
  return null;
}

// ── أدوات الرسم ──

const _ink = Color(0xFF1F2937);

void _shape(Canvas c, Path p, Color fill, {double line = 3, Color ink = _ink}) {
  c.drawPath(p, Paint()
    ..isAntiAlias = true
    ..color = fill);
  if (line > 0) {
    c.drawPath(
      p,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = line
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = ink,
    );
  }
}

void _line(Canvas c, Path p, {double w = 3, Color color = _ink}) => c.drawPath(
      p,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color,
    );

Path _poly(List<Offset> pts) => Path()..addPolygon(pts, true);

Path _regular(int n, {double r = 44, Offset c = const Offset(50, 50), double start = -math.pi / 2}) => _poly([
      for (var i = 0; i < n; i++) c + Offset.fromDirection(start + i * 2 * math.pi / n, r),
    ]);

Path _star(int points, {double r = 46, double inner = 0.45, Offset c = const Offset(50, 52)}) => _poly([
      for (var i = 0; i < points * 2; i++)
        c + Offset.fromDirection(-math.pi / 2 + i * math.pi / points, i.isOdd ? r * inner : r),
    ]);

Path _heart({Offset c = const Offset(50, 50), double s = 1}) {
  Offset p(double x, double y) => c + Offset(x * s, y * s);
  return Path()
    ..moveTo(p(0, 38).dx, p(0, 38).dy)
    ..cubicTo(p(-46, 8).dx, p(-46, 8).dy, p(-40, -40).dx, p(-40, -40).dy, p(0, -20).dx, p(0, -20).dy)
    ..cubicTo(p(40, -40).dx, p(40, -40).dy, p(46, 8).dx, p(46, 8).dy, p(0, 38).dx, p(0, 38).dy)
    ..close();
}

Path _arrow({double angle = 0}) {
  final base = <Offset>[
    const Offset(8, 38), const Offset(58, 38), const Offset(58, 18), const Offset(94, 50),
    const Offset(58, 82), const Offset(58, 62), const Offset(8, 62),
  ];
  const c = Offset(50, 50);
  return _poly([for (final p in base) c + Offset.fromDirection((p - c).direction + angle, (p - c).distance)]);
}

Path _cloud({Offset c = const Offset(50, 56), double s = 1}) {
  final path = Path();
  for (final (x, y, r) in const [(-22.0, 6.0, 18.0), (0.0, -8.0, 24.0), (22.0, 4.0, 18.0), (-6.0, 12.0, 18.0), (12.0, 14.0, 16.0)]) {
    path.addOval(Rect.fromCircle(center: c + Offset(x * s, y * s), radius: r * s));
  }
  return path;
}

Path _union(Iterable<Path> paths) => paths.reduce((a, b) => Path.combine(PathOperation.union, a, b));

// ── الملصقات ──

final studioStickers = <StudioSticker>[
  // ── أشكال هندسية ──
  StudioSticker('circle', 'shapes', 'دائرة', 'Circle', (c) => _shape(c, Path()..addOval(const Rect.fromLTWH(6, 6, 88, 88)), const Color(0xFF60A5FA))),
  StudioSticker('square', 'shapes', 'مربّع', 'Square', (c) => _shape(c, Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(8, 8, 84, 84), const Radius.circular(8))), const Color(0xFFF87171))),
  StudioSticker('triangle', 'shapes', 'مثلث', 'Triangle', (c) => _shape(c, _poly(const [Offset(50, 6), Offset(95, 90), Offset(5, 90)]), const Color(0xFF34D399))),
  StudioSticker('diamond', 'shapes', 'معيّن', 'Diamond', (c) => _shape(c, _poly(const [Offset(50, 4), Offset(90, 50), Offset(50, 96), Offset(10, 50)]), const Color(0xFFA78BFA))),
  StudioSticker('pentagon', 'shapes', 'خماسي', 'Pentagon', (c) => _shape(c, _regular(5, r: 46, c: const Offset(50, 53)), const Color(0xFFFBBF24))),
  StudioSticker('hexagon', 'shapes', 'سداسي', 'Hexagon', (c) => _shape(c, _regular(6, r: 46), const Color(0xFF2DD4BF))),
  StudioSticker('octagon', 'shapes', 'ثماني', 'Octagon', (c) => _shape(c, _regular(8, r: 46, start: -math.pi / 8), const Color(0xFFFB923C))),
  StudioSticker('oval', 'shapes', 'بيضاوي', 'Oval', (c) => _shape(c, Path()..addOval(const Rect.fromLTWH(4, 22, 92, 56)), const Color(0xFFF472B6))),
  StudioSticker('semicircle', 'shapes', 'نصف دائرة', 'Half circle', (c) => _shape(c, Path()..addArc(const Rect.fromLTWH(6, 24, 88, 88), math.pi, math.pi)..close(), const Color(0xFF818CF8))),
  StudioSticker('ring', 'shapes', 'حلقة', 'Ring', (c) {
    final p = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(const Rect.fromLTWH(6, 6, 88, 88))
      ..addOval(const Rect.fromLTWH(28, 28, 44, 44));
    _shape(c, p, const Color(0xFFFACC15));
  }),
  StudioSticker('plus', 'shapes', 'زائد', 'Plus', (c) => _shape(c, _poly(const [
        Offset(36, 6), Offset(64, 6), Offset(64, 36), Offset(94, 36), Offset(94, 64), Offset(64, 64),
        Offset(64, 94), Offset(36, 94), Offset(36, 64), Offset(6, 64), Offset(6, 36), Offset(36, 36),
      ]), const Color(0xFF4ADE80))),
  StudioSticker('crescent', 'shapes', 'هلال', 'Crescent', (c) => _shape(
        c,
        Path.combine(PathOperation.difference, Path()..addOval(const Rect.fromLTWH(6, 6, 88, 88)), Path()..addOval(const Rect.fromLTWH(30, -2, 80, 80))),
        const Color(0xFFFDE047),
      )),
  StudioSticker('trapezoid', 'shapes', 'شبه منحرف', 'Trapezoid', (c) => _shape(c, _poly(const [Offset(26, 20), Offset(74, 20), Offset(96, 82), Offset(4, 82)]), const Color(0xFF38BDF8))),
  StudioSticker('parallelogram', 'shapes', 'متوازي أضلاع', 'Parallelogram', (c) => _shape(c, _poly(const [Offset(28, 22), Offset(96, 22), Offset(72, 80), Offset(4, 80)]), const Color(0xFFC084FC))),

  // ── نجوم وقلوب ──
  StudioSticker('star5', 'stars', 'نجمة', 'Star', (c) => _shape(c, _star(5), const Color(0xFFFACC15))),
  StudioSticker('star6', 'stars', 'نجمة سداسية', '6-point star', (c) => _shape(c, _star(6, inner: 0.55, c: const Offset(50, 50)), const Color(0xFF60A5FA))),
  StudioSticker('sparkle', 'stars', 'لمعة', 'Sparkle', (c) {
    final p = Path()
      ..moveTo(50, 2)
      ..quadraticBezierTo(56, 44, 98, 50)
      ..quadraticBezierTo(56, 56, 50, 98)
      ..quadraticBezierTo(44, 56, 2, 50)
      ..quadraticBezierTo(44, 44, 50, 2)
      ..close();
    _shape(c, p, const Color(0xFFFDE68A), line: 2.5);
  }),
  StudioSticker('burst', 'stars', 'انفجار', 'Burst', (c) => _shape(c, _star(12, inner: 0.7, c: const Offset(50, 50)), const Color(0xFFFB923C))),
  StudioSticker('star_smile', 'stars', 'نجمة باسمة', 'Smiling star', (c) {
    _shape(c, _star(5), const Color(0xFFFDE047));
    c.drawCircle(const Offset(42, 52), 3.5, Paint()..color = _ink);
    c.drawCircle(const Offset(58, 52), 3.5, Paint()..color = _ink);
    _line(c, Path()..addArc(const Rect.fromLTWH(41, 52, 18, 14), 0.3, math.pi - 0.6), w: 2.5);
  }),
  StudioSticker('heart', 'stars', 'قلب', 'Heart', (c) => _shape(c, _heart(), const Color(0xFFEF4444))),
  StudioSticker('heart_pink', 'stars', 'قلب لامع', 'Shiny heart', (c) {
    _shape(c, _heart(), const Color(0xFFF472B6));
    c.drawOval(const Rect.fromLTWH(24, 26, 14, 9), Paint()..color = const Color(0xCCFFFFFF));
  }),
  StudioSticker('hearts', 'stars', 'قلبان', 'Two hearts', (c) {
    _shape(c, _heart(c: const Offset(38, 56), s: 0.62), const Color(0xFFF87171));
    _shape(c, _heart(c: const Offset(64, 42), s: 0.62), const Color(0xFFFB7185));
  }),
  StudioSticker('shooting_star', 'stars', 'شهاب', 'Shooting star', (c) {
    for (final (dy, color) in const [(-8.0, Color(0xFFF9A8D4)), (0.0, Color(0xFFFDE68A)), (8.0, Color(0xFF93C5FD))]) {
      _line(c, Path()..moveTo(6, 82 + dy)..quadraticBezierTo(30, 70 + dy, 52, 52 + dy), w: 5, color: color);
    }
    _shape(c, _star(5, r: 26, c: const Offset(66, 36)), const Color(0xFFFACC15));
  }),
  StudioSticker('flower_star', 'stars', 'زهرة النجوم', 'Star flower', (c) => _shape(c, _star(8, inner: 0.62, c: const Offset(50, 50)), const Color(0xFFC084FC))),

  // ── أسهم ──
  StudioSticker('arrow_right', 'arrows', 'سهم يمين', 'Right arrow', (c) => _shape(c, _arrow(), const Color(0xFF22C55E))),
  StudioSticker('arrow_left', 'arrows', 'سهم يسار', 'Left arrow', (c) => _shape(c, _arrow(angle: math.pi), const Color(0xFF3B82F6))),
  StudioSticker('arrow_up', 'arrows', 'سهم أعلى', 'Up arrow', (c) => _shape(c, _arrow(angle: -math.pi / 2), const Color(0xFFF97316))),
  StudioSticker('arrow_down', 'arrows', 'سهم أسفل', 'Down arrow', (c) => _shape(c, _arrow(angle: math.pi / 2), const Color(0xFFA855F7))),
  StudioSticker('arrow_double', 'arrows', 'سهم مزدوج', 'Double arrow', (c) => _shape(c, _poly(const [
        Offset(4, 50), Offset(28, 22), Offset(28, 38), Offset(72, 38), Offset(72, 22), Offset(96, 50),
        Offset(72, 78), Offset(72, 62), Offset(28, 62), Offset(28, 78),
      ]), const Color(0xFF14B8A6))),
  StudioSticker('arrow_curved', 'arrows', 'سهم منحنٍ', 'Curved arrow', (c) {
    _line(c, Path()..moveTo(14, 84)..quadraticBezierTo(14, 26, 70, 26), w: 12, color: _ink);
    _line(c, Path()..moveTo(14, 84)..quadraticBezierTo(14, 26, 70, 26), w: 7, color: const Color(0xFFEF4444));
    _shape(c, _poly(const [Offset(64, 6), Offset(96, 26), Offset(64, 46)]), const Color(0xFFEF4444));
  }),
  StudioSticker('arrow_circle', 'arrows', 'سهم دائري', 'Circular arrow', (c) {
    final arc = Path()..addArc(const Rect.fromLTWH(14, 14, 72, 72), -math.pi / 2 + 0.4, 2 * math.pi - 1.1);
    _line(c, arc, w: 12);
    _line(c, arc, w: 7, color: const Color(0xFF0EA5E9));
    _shape(c, _poly(const [Offset(38, 0), Offset(60, 14), Offset(38, 28)]), const Color(0xFF0EA5E9));
  }),
  StudioSticker('chevrons', 'arrows', 'أسهم متتالية', 'Chevrons', (c) {
    for (final x in const [0.0, 28.0, 56.0]) {
      _shape(c, _poly([Offset(6 + x, 18), Offset(24 + x, 18), Offset(44 + x, 50), Offset(24 + x, 82), Offset(6 + x, 82), Offset(26 + x, 50)]), const Color(0xFFFBBF24));
    }
  }),
  StudioSticker('arrow_zigzag', 'arrows', 'سهم متعرّج', 'Zigzag arrow', (c) {
    final p = Path()..moveTo(8, 80)..lineTo(30, 50)..lineTo(48, 70)..lineTo(72, 34);
    _line(c, p, w: 12);
    _line(c, p, w: 7, color: const Color(0xFFEC4899));
    _shape(c, _poly(const [Offset(60, 26), Offset(94, 10), Offset(84, 46)]), const Color(0xFFEC4899));
  }),

  // ── حكايات ومغامرات ──
  StudioSticker('castle', 'story', 'قلعة', 'Castle', (c) {
    final body = _union([
      Path()..addRect(const Rect.fromLTWH(18, 44, 64, 50)),
      Path()..addRect(const Rect.fromLTWH(6, 30, 20, 64)),
      Path()..addRect(const Rect.fromLTWH(74, 30, 20, 64)),
      Path()..addRect(const Rect.fromLTWH(38, 26, 24, 24)),
    ]);
    _shape(c, body, const Color(0xFFD1D5DB));
    for (final x in const [6.0, 74.0]) {
      _shape(c, _poly([Offset(x - 2, 30), Offset(x + 10, 10), Offset(x + 22, 30)]), const Color(0xFF8B5CF6));
    }
    _shape(c, _poly(const [Offset(36, 26), Offset(50, 6), Offset(64, 26)]), const Color(0xFFEC4899));
    _shape(c, Path()..addRRect(RRect.fromRectAndCorners(const Rect.fromLTWH(40, 66, 20, 28), topLeft: const Radius.circular(10), topRight: const Radius.circular(10))), const Color(0xFF92400E));
    _shape(c, Path()..addRect(const Rect.fromLTWH(12, 48, 8, 10)), const Color(0xFF60A5FA), line: 2);
    _shape(c, Path()..addRect(const Rect.fromLTWH(80, 48, 8, 10)), const Color(0xFF60A5FA), line: 2);
  }),
  StudioSticker('crown', 'story', 'تاج', 'Crown', (c) {
    _shape(c, _poly(const [Offset(8, 78), Offset(8, 30), Offset(30, 54), Offset(50, 20), Offset(70, 54), Offset(92, 30), Offset(92, 78)]), const Color(0xFFFACC15));
    for (final (x, color) in const [(30.0, Color(0xFFEF4444)), (50.0, Color(0xFF3B82F6)), (70.0, Color(0xFF22C55E))]) {
      _shape(c, Path()..addOval(Rect.fromCircle(center: Offset(x, 68), radius: 5)), color, line: 2);
    }
  }),
  StudioSticker('sword', 'story', 'سيف', 'Sword', (c) {
    _shape(c, _poly(const [Offset(46, 6), Offset(54, 6), Offset(56, 64), Offset(44, 64)]), const Color(0xFFE5E7EB));
    _shape(c, Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(26, 62, 48, 8), const Radius.circular(4))), const Color(0xFFF59E0B));
    _shape(c, Path()..addRect(const Rect.fromLTWH(46, 70, 8, 18)), const Color(0xFF92400E));
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(50, 92), radius: 5)), const Color(0xFFF59E0B), line: 2);
  }),
  StudioSticker('shield', 'story', 'درع', 'Shield', (c) {
    final p = Path()
      ..moveTo(50, 6)
      ..lineTo(90, 18)
      ..quadraticBezierTo(90, 74, 50, 96)
      ..quadraticBezierTo(10, 74, 10, 18)
      ..close();
    _shape(c, p, const Color(0xFF3B82F6));
    _shape(c, _star(5, r: 18, c: const Offset(50, 46)), const Color(0xFFFACC15), line: 2);
  }),
  StudioSticker('chest', 'story', 'صندوق كنز', 'Treasure chest', (c) {
    _shape(c, Path()..addRRect(RRect.fromRectAndCorners(const Rect.fromLTWH(10, 22, 80, 30), topLeft: const Radius.circular(24), topRight: const Radius.circular(24))), const Color(0xFFB45309));
    _shape(c, Path()..addRect(const Rect.fromLTWH(10, 52, 80, 38)), const Color(0xFF92400E));
    _shape(c, Path()..addRect(const Rect.fromLTWH(10, 48, 80, 8)), const Color(0xFFFACC15), line: 2);
    _shape(c, Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(42, 46, 16, 20), const Radius.circular(3))), const Color(0xFFFDE047), line: 2);
    _shape(c, _star(4, r: 7, inner: 0.35, c: const Offset(26, 14)), const Color(0xFFFEF08A), line: 1.5);
    _shape(c, _star(4, r: 6, inner: 0.35, c: const Offset(76, 12)), const Color(0xFFFEF08A), line: 1.5);
  }),
  StudioSticker('key', 'story', 'مفتاح', 'Key', (c) {
    final p = _union([
      Path()..addOval(Rect.fromCircle(center: const Offset(26, 50), radius: 20)),
      Path()..addRect(const Rect.fromLTWH(40, 45, 52, 10)),
      Path()..addRect(const Rect.fromLTWH(70, 55, 8, 14)),
      Path()..addRect(const Rect.fromLTWH(84, 55, 8, 18)),
    ]);
    final hole = Path.combine(PathOperation.difference, p, Path()..addOval(Rect.fromCircle(center: const Offset(26, 50), radius: 9)));
    _shape(c, hole, const Color(0xFFFBBF24));
  }),
  StudioSticker('map', 'story', 'خريطة كنز', 'Treasure map', (c) {
    _shape(c, _poly(const [Offset(6, 16), Offset(36, 8), Offset(64, 16), Offset(94, 8), Offset(94, 84), Offset(64, 92), Offset(36, 84), Offset(6, 92)]), const Color(0xFFFDE68A));
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = const Color(0xFFB91C1C);
    for (var i = 0; i < 6; i++) {
      c.drawLine(Offset(16 + i * 10.0, 74 - i * 6.0), Offset(20 + i * 10.0, 71 - i * 6.0), dash);
    }
    _line(c, Path()..moveTo(72, 28)..lineTo(84, 40)..moveTo(84, 28)..lineTo(72, 40), w: 4, color: const Color(0xFFB91C1C));
  }),
  StudioSticker('tree', 'story', 'شجرة', 'Tree', (c) {
    _shape(c, Path()..addRect(const Rect.fromLTWH(42, 60, 16, 34)), const Color(0xFF92400E));
    _shape(c, _cloud(c: const Offset(50, 40), s: 1.3), const Color(0xFF22C55E));
    for (final p in const [Offset(36, 34), Offset(62, 30), Offset(52, 50)]) {
      c.drawCircle(p, 4, Paint()..color = const Color(0xFFEF4444));
    }
  }),
  StudioSticker('mountain', 'story', 'جبل', 'Mountain', (c) {
    _shape(c, _poly(const [Offset(2, 92), Offset(36, 30), Offset(56, 62), Offset(70, 40), Offset(98, 92)]), const Color(0xFF6B7280));
    _shape(c, _poly(const [Offset(36, 30), Offset(46, 48), Offset(40, 44), Offset(34, 50), Offset(28, 44)]), const Color(0xFFFFFFFF), line: 2);
  }),
  StudioSticker('sun', 'story', 'شمس', 'Sun', (c) {
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      _line(c, Path()..moveTo(50 + math.cos(a) * 32, 50 + math.sin(a) * 32)..lineTo(50 + math.cos(a) * 46, 50 + math.sin(a) * 46), w: 6, color: const Color(0xFFF59E0B));
    }
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 26)), const Color(0xFFFACC15));
  }),
  StudioSticker('moon', 'story', 'قمر', 'Moon', (c) {
    _shape(
      c,
      Path.combine(PathOperation.difference, Path()..addOval(const Rect.fromLTWH(10, 8, 82, 82)), Path()..addOval(const Rect.fromLTWH(34, 0, 70, 70))),
      const Color(0xFFFEF08A),
    );
    _shape(c, _star(5, r: 9, c: const Offset(78, 70)), const Color(0xFFFDE047), line: 1.5);
  }),
  StudioSticker('cloud', 'story', 'غيمة', 'Cloud', (c) => _shape(c, _union([_cloud()]), const Color(0xFFF1F5F9))),
  StudioSticker('rainbow', 'story', 'قوس قزح', 'Rainbow', (c) {
    const colors = [Color(0xFFEF4444), Color(0xFFF97316), Color(0xFFFACC15), Color(0xFF22C55E), Color(0xFF3B82F6), Color(0xFF8B5CF6)];
    for (var i = 0; i < colors.length; i++) {
      final r = 46.0 - i * 6;
      c.drawArc(Rect.fromCircle(center: const Offset(50, 80), radius: r), math.pi, math.pi, false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6.5
            ..color = colors[i]);
    }
    _shape(c, _cloud(c: const Offset(12, 80), s: 0.45), const Color(0xFFFFFFFF), line: 2);
    _shape(c, _cloud(c: const Offset(88, 80), s: 0.45), const Color(0xFFFFFFFF), line: 2);
  }),
  StudioSticker('rocket', 'story', 'صاروخ', 'Rocket', (c) {
    _shape(c, _poly(const [Offset(34, 62), Offset(18, 84), Offset(36, 78)]), const Color(0xFFEF4444));
    _shape(c, _poly(const [Offset(66, 62), Offset(82, 84), Offset(64, 78)]), const Color(0xFFEF4444));
    final body = Path()
      ..moveTo(50, 4)
      ..quadraticBezierTo(74, 26, 66, 80)
      ..lineTo(34, 80)
      ..quadraticBezierTo(26, 26, 50, 4)
      ..close();
    _shape(c, body, const Color(0xFFE5E7EB));
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(50, 38), radius: 9)), const Color(0xFF60A5FA));
    _shape(c, _poly(const [Offset(40, 80), Offset(50, 98), Offset(60, 80)]), const Color(0xFFF97316), line: 2);
  }),
  StudioSticker('boat', 'story', 'سفينة', 'Sailboat', (c) {
    _shape(c, _poly(const [Offset(4, 66), Offset(96, 66), Offset(80, 88), Offset(20, 88)]), const Color(0xFF92400E));
    _shape(c, _poly(const [Offset(50, 8), Offset(50, 60), Offset(14, 60)]), const Color(0xFFFFFFFF));
    _shape(c, _poly(const [Offset(54, 16), Offset(54, 60), Offset(84, 60)]), const Color(0xFFF87171));
    _line(c, Path()..moveTo(52, 4)..lineTo(52, 66), w: 3);
  }),
  StudioSticker('wand', 'story', 'عصا سحرية', 'Magic wand', (c) {
    _line(c, Path()..moveTo(14, 90)..lineTo(58, 46), w: 9);
    _line(c, Path()..moveTo(14, 90)..lineTo(58, 46), w: 5, color: const Color(0xFF7C3AED));
    _shape(c, _star(5, r: 22, c: const Offset(68, 32)), const Color(0xFFFACC15));
    _shape(c, _star(4, r: 6, inner: 0.3, c: const Offset(28, 22)), const Color(0xFFFDE68A), line: 1.5);
    _shape(c, _star(4, r: 5, inner: 0.3, c: const Offset(92, 66)), const Color(0xFFFDE68A), line: 1.5);
  }),
  StudioSticker('mushroom', 'story', 'فطر', 'Mushroom', (c) {
    _shape(c, Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(36, 50, 28, 42), const Radius.circular(10))), const Color(0xFFFEF3C7));
    final cap = Path()
      ..moveTo(6, 56)
      ..quadraticBezierTo(10, 8, 50, 8)
      ..quadraticBezierTo(90, 8, 94, 56)
      ..close();
    _shape(c, cap, const Color(0xFFEF4444));
    for (final p in const [Offset(30, 32), Offset(56, 22), Offset(72, 42), Offset(46, 44)]) {
      c.drawCircle(p, 6, Paint()..color = const Color(0xFFFFFFFF));
    }
  }),
  StudioSticker('tent', 'story', 'خيمة', 'Tent', (c) {
    _shape(c, _poly(const [Offset(50, 10), Offset(96, 90), Offset(4, 90)]), const Color(0xFFF97316));
    _shape(c, _poly(const [Offset(50, 40), Offset(66, 90), Offset(34, 90)]), const Color(0xFF7C2D12));
    _shape(c, _poly(const [Offset(50, 10), Offset(50, 2), Offset(62, 6)]), const Color(0xFFEF4444), line: 2);
  }),
  StudioSticker('flag', 'story', 'راية', 'Flag', (c) {
    _line(c, Path()..moveTo(18, 6)..lineTo(18, 96), w: 5);
    final p = Path()
      ..moveTo(20, 10)
      ..quadraticBezierTo(46, 0, 58, 14)
      ..quadraticBezierTo(72, 26, 92, 14)
      ..lineTo(92, 50)
      ..quadraticBezierTo(72, 62, 58, 50)
      ..quadraticBezierTo(46, 38, 20, 48)
      ..close();
    _shape(c, p, const Color(0xFF22C55E));
  }),
  StudioSticker('balloon', 'story', 'بالون', 'Balloon', (c) {
    _line(c, Path()..moveTo(50, 70)..quadraticBezierTo(40, 84, 52, 98), w: 2);
    _shape(c, Path()..addOval(const Rect.fromLTWH(22, 4, 56, 66)), const Color(0xFFF43F5E));
    _shape(c, _poly(const [Offset(46, 68), Offset(54, 68), Offset(50, 74)]), const Color(0xFFF43F5E), line: 2);
    c.drawOval(const Rect.fromLTWH(32, 14, 10, 16), Paint()..color = const Color(0x99FFFFFF));
  }),
  StudioSticker('house', 'story', 'بيت', 'House', (c) {
    _shape(c, Path()..addRect(const Rect.fromLTWH(16, 46, 68, 48)), const Color(0xFFFDE68A));
    _shape(c, _poly(const [Offset(6, 50), Offset(50, 10), Offset(94, 50)]), const Color(0xFFDC2626));
    _shape(c, Path()..addRect(const Rect.fromLTWH(42, 66, 16, 28)), const Color(0xFF92400E));
    _shape(c, Path()..addRect(const Rect.fromLTWH(22, 56, 14, 14)), const Color(0xFF93C5FD), line: 2);
    _shape(c, Path()..addRect(const Rect.fromLTWH(64, 56, 14, 14)), const Color(0xFF93C5FD), line: 2);
  }),
  StudioSticker('dragon_egg', 'story', 'بيضة التنين', 'Dragon egg', (c) {
    final egg = Path()
      ..moveTo(50, 4)
      ..cubicTo(84, 4, 92, 62, 86, 74)
      ..cubicTo(78, 96, 22, 96, 14, 74)
      ..cubicTo(8, 62, 16, 4, 50, 4)
      ..close();
    _shape(c, egg, const Color(0xFF34D399));
    for (final p in const [Offset(36, 32), Offset(62, 26), Offset(54, 54), Offset(30, 66), Offset(72, 64)]) {
      _shape(c, Path()..addOval(Rect.fromCircle(center: p, radius: 6)), const Color(0xFF059669), line: 1.5);
    }
  }),
  StudioSticker('compass', 'story', 'بوصلة', 'Compass', (c) {
    _shape(c, Path()..addOval(const Rect.fromLTWH(6, 6, 88, 88)), const Color(0xFFFEF3C7));
    _shape(c, _poly(const [Offset(50, 12), Offset(58, 50), Offset(42, 50)]), const Color(0xFFEF4444), line: 2);
    _shape(c, _poly(const [Offset(50, 88), Offset(58, 50), Offset(42, 50)]), const Color(0xFF64748B), line: 2);
    c.drawCircle(const Offset(50, 50), 4, Paint()..color = _ink);
  }),

  // ── زخارف ──
  StudioSticker('flower', 'decor', 'زهرة', 'Flower', (c) {
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      _shape(c, Path()..addOval(Rect.fromCircle(center: Offset(50 + math.cos(a) * 26, 50 + math.sin(a) * 26), radius: 18)), const Color(0xFFF9A8D4));
    }
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 16)), const Color(0xFFFACC15));
  }),
  StudioSticker('swirl', 'decor', 'دوّامة', 'Swirl', (c) {
    final p = Path()..moveTo(50, 50);
    for (var t = 0.0; t < 4 * math.pi; t += 0.15) {
      final r = 3 + t * 3.4;
      p.lineTo(50 + math.cos(t) * r, 50 + math.sin(t) * r);
    }
    _line(c, p, w: 8);
    _line(c, p, w: 4.5, color: const Color(0xFF8B5CF6));
  }),
  StudioSticker('leaf', 'decor', 'ورقة', 'Leaf', (c) {
    final p = Path()
      ..moveTo(10, 90)
      ..quadraticBezierTo(4, 10, 90, 10)
      ..quadraticBezierTo(96, 90, 10, 90)
      ..close();
    _shape(c, p, const Color(0xFF4ADE80));
    _line(c, Path()..moveTo(10, 90)..quadraticBezierTo(40, 50, 84, 16), w: 2.5);
  }),
  StudioSticker('laurel', 'decor', 'إكليل', 'Laurel', (c) {
    for (final side in const [-1.0, 1.0]) {
      for (var i = 0; i < 6; i++) {
        final a = math.pi / 2 + side * (0.4 + i * 0.36);
        final center = Offset(50 + math.cos(a) * 38, 54 + math.sin(a) * 38);
        c
          ..save()
          ..translate(center.dx, center.dy)
          ..rotate(a + side * 0.9);
        _shape(c, Path()..addOval(const Rect.fromLTWH(-10, -5, 20, 10)), const Color(0xFF16A34A), line: 1.8);
        c.restore();
      }
    }
  }),
  StudioSticker('ribbon', 'decor', 'شريط', 'Ribbon banner', (c) {
    _shape(c, _poly(const [Offset(2, 40), Offset(20, 40), Offset(20, 70), Offset(2, 70), Offset(10, 55)]), const Color(0xFFB91C1C));
    _shape(c, _poly(const [Offset(98, 40), Offset(80, 40), Offset(80, 70), Offset(98, 70), Offset(90, 55)]), const Color(0xFFB91C1C));
    _shape(c, Path()..addRect(const Rect.fromLTWH(14, 32, 72, 30)), const Color(0xFFEF4444));
  }),
  StudioSticker('bow', 'decor', 'فيونكة', 'Bow', (c) {
    _shape(c, _poly(const [Offset(50, 50), Offset(8, 24), Offset(8, 76)]), const Color(0xFFF472B6));
    _shape(c, _poly(const [Offset(50, 50), Offset(92, 24), Offset(92, 76)]), const Color(0xFFF472B6));
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 10)), const Color(0xFFEC4899));
  }),
  StudioSticker('frame_corner', 'decor', 'زاوية إطار', 'Frame corner', (c) {
    final p = Path()
      ..moveTo(8, 92)
      ..lineTo(8, 30)
      ..quadraticBezierTo(8, 8, 30, 8)
      ..lineTo(92, 8);
    _line(c, p, w: 8, color: const Color(0xFFB45309));
    _line(c, Path()..addArc(const Rect.fromLTWH(18, 18, 30, 30), math.pi, math.pi * 1.5), w: 4, color: const Color(0xFFF59E0B));
    c.drawCircle(const Offset(33, 33), 5, Paint()..color = const Color(0xFFF59E0B));
  }),
  StudioSticker('dots_ring', 'decor', 'حلقة نقاط', 'Dot ring', (c) {
    const colors = [Color(0xFFEF4444), Color(0xFFF59E0B), Color(0xFF22C55E), Color(0xFF3B82F6), Color(0xFF8B5CF6)];
    for (var i = 0; i < 15; i++) {
      final a = i * 2 * math.pi / 15;
      _shape(c, Path()..addOval(Rect.fromCircle(center: Offset(50 + math.cos(a) * 40, 50 + math.sin(a) * 40), radius: 6)), colors[i % colors.length], line: 1.5);
    }
  }),
  StudioSticker('zigzag', 'decor', 'خط متعرّج', 'Zigzag', (c) {
    final p = Path()..moveTo(4, 50);
    for (var i = 0; i < 8; i++) {
      p.lineTo(10 + i * 12.0, i.isEven ? 30 : 70);
    }
    _line(c, p, w: 9);
    _line(c, p, w: 5, color: const Color(0xFF06B6D4));
  }),
  StudioSticker('scallop', 'decor', 'دانتيل', 'Scallop', (c) {
    final p = Path();
    for (var i = 0; i < 16; i++) {
      final a = i * 2 * math.pi / 16;
      p.addOval(Rect.fromCircle(center: Offset(50 + math.cos(a) * 36, 50 + math.sin(a) * 36), radius: 10));
    }
    p.addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 38));
    _shape(c, _union([p]), const Color(0xFFFBCFE8));
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 26)), const Color(0xFFFFFFFF), line: 2);
  }),
  StudioSticker('speech', 'decor', 'فقاعة كلام', 'Speech bubble', (c) {
    final p = _union([
      Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(4, 8, 92, 62), const Radius.circular(22))),
      _poly(const [Offset(24, 62), Offset(16, 94), Offset(46, 66)]),
    ]);
    _shape(c, p, const Color(0xFFFFFFFF));
  }),
  StudioSticker('thought', 'decor', 'فقاعة تفكير', 'Thought bubble', (c) {
    _shape(c, _union([_cloud(c: const Offset(54, 40), s: 1.3)]), const Color(0xFFFFFFFF));
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(22, 80), radius: 7)), const Color(0xFFFFFFFF), line: 2.5);
    _shape(c, Path()..addOval(Rect.fromCircle(center: const Offset(10, 94), radius: 4)), const Color(0xFFFFFFFF), line: 2);
  }),
  StudioSticker('butterfly', 'decor', 'فراشة', 'Butterfly', (c) {
    for (final side in const [-1.0, 1.0]) {
      _shape(c, Path()..addOval(Rect.fromCenter(center: Offset(50 + side * 22, 34), width: 40, height: 44)), const Color(0xFFA78BFA));
      _shape(c, Path()..addOval(Rect.fromCenter(center: Offset(50 + side * 18, 70), width: 30, height: 32)), const Color(0xFFF0ABFC));
    }
    _shape(c, Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(46, 20, 8, 64), const Radius.circular(4))), const Color(0xFF374151));
  }),
];


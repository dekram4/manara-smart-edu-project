import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'studio_stickers.dart';

/// عناصرُ «استوديو الرسم» القابلةُ للتحويل: ملصقٌ من المكتبة، أو نصّ، أو صورة
/// (من الجهاز أو قطعةٌ محدَّدةٌ من الرسم).
///
/// ── كيف يُحوَّل العنصر ──
/// العنصرُ صورةٌ تُرسم على شبكةٍ من ٤×٤ نقاطِ تحكّم بوحدات اللوحة. التحريكُ
/// والتكبيرُ والتدويرُ والإمالةُ والمنظورُ كلُّها تحريكٌ لهذه النقاط، والتشويهُ
/// الحرّ (Warp) سحبُ أيٍّ منها وحده. وتُرسم الصورةُ على شبكةٍ أدقّ تُستنبط من
/// نقاط التحكّم بمنحنياتٍ ناعمة ([meshPoint])، فينثني الشكلُ بلا زوايا.
///
/// ── كيف يُحفظ ──
/// الملصقُ والنصُّ يُحفظان بمعرّفهما وحروفهما (بضعة بايتات)، والصورةُ ببايتاتها
/// مرّةً واحدةً في المشروع ([StudioImages]) مهما تكرّرت.

/// نقاطُ التحكّم على كلّ ضلع.
const int studioMeshSide = 4;

enum StudioElementKind { sticker, text, image }

/// إعادةُ التلوين: [solid] يصبغ الشكلَ كلَّه باللون، و[colorize] يُبقي ظلاله
/// ودرجاته ويلوّنها باللون.
enum StudioTint { none, solid, colorize }

@immutable
class StudioElement {
  const StudioElement({
    required this.kind,
    required this.grid,
    this.sticker,
    this.text,
    this.textColor = const Color(0xFF111827),
    this.image,
    this.tint = StudioTint.none,
    this.tintColor = const Color(0xFFEF4444),
    this.aspect = 1,
  });

  final StudioElementKind kind;

  /// ١٦ نقطة تحكّم بوحدات اللوحة، صفّاً صفّاً من الأعلى.
  final List<Offset> grid;
  final String? sticker;
  final String? text;
  final Color textColor;

  /// مفتاحُ الصورة في [StudioImages].
  final String? image;
  final StudioTint tint;
  final Color tintColor;

  /// العرضُ على الارتفاع — للعنصر الجديد.
  final double aspect;

  StudioElement copyWith({List<Offset>? grid, StudioTint? tint, Color? tintColor}) => StudioElement(
        kind: kind,
        grid: grid ?? this.grid,
        sticker: sticker,
        text: text,
        textColor: textColor,
        image: image,
        tint: tint ?? this.tint,
        tintColor: tintColor ?? this.tintColor,
        aspect: aspect,
      );

  Map<String, Object?> toJson() => {
        'ek': kind.name,
        'gr': [for (final p in grid) ...[(p.dx * 2).round(), (p.dy * 2).round()]],
        if (sticker != null) 'st': sticker,
        if (text != null) 'tx': text,
        if (kind == StudioElementKind.text) 'tc': textColor.toARGB32(),
        if (image != null) 'im': image,
        if (tint != StudioTint.none) 'ti': tint.name,
        if (tint != StudioTint.none) 'tic': tintColor.toARGB32(),
        'as': double.parse(aspect.toStringAsFixed(3)),
      };

  static StudioElement? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = StudioElementKind.values.where((k) => k.name == json['ek']).firstOrNull;
    final raw = json['gr'];
    if (kind == null || raw is! List || raw.length != studioMeshSide * studioMeshSide * 2) return null;
    final grid = <Offset>[
      for (var i = 0; i + 1 < raw.length; i += 2)
        Offset(((raw[i] as num?) ?? 0) / 2, ((raw[i + 1] as num?) ?? 0) / 2),
    ];
    final tc = json['tc'], tic = json['tic'];
    return StudioElement(
      kind: kind,
      grid: List.unmodifiable(grid),
      sticker: json['st'] is String ? json['st'] as String : null,
      text: json['tx'] is String ? json['tx'] as String : null,
      textColor: Color(tc is int ? tc : 0xFF111827),
      image: json['im'] is String ? json['im'] as String : null,
      tint: StudioTint.values.where((t) => t.name == json['ti']).firstOrNull ?? StudioTint.none,
      tintColor: Color(tic is int ? tic : 0xFFEF4444),
      aspect: ((json['as'] as num?)?.toDouble() ?? 1).clamp(0.05, 20.0),
    );
  }

  /// أركانُ الشبكة: أعلى اليسار، أعلى اليمين، أسفل اليمين، أسفل اليسار.
  List<Offset> get corners => [grid[0], grid[3], grid[15], grid[12]];

  Offset get center => grid.reduce((a, b) => a + b) / grid.length.toDouble();
}

// ── الشبكات ─────────────────────────────────────────────────────────────

/// شبكةٌ مستطيلةٌ بعرض [width] وارتفاع [height] حول [center]، بزاوية [angle].
List<Offset> studioRectGrid(Offset center, double width, double height, {double angle = 0}) {
  const n = studioMeshSide - 1;
  return List.unmodifiable([
    for (var r = 0; r < studioMeshSide; r++)
      for (var c = 0; c < studioMeshSide; c++)
        center + _rotate(Offset((c / n - 0.5) * width, (r / n - 0.5) * height), angle),
  ]);
}

Offset _rotate(Offset p, double angle) {
  if (angle == 0) return p;
  final cs = math.cos(angle), sn = math.sin(angle);
  return Offset(p.dx * cs - p.dy * sn, p.dx * sn + p.dy * cs);
}

/// يطبّق على كلّ نقاط [grid] تكبيراً [scale] ودوراناً [angle] حول [pivot]
/// ثم إزاحة [shift].
List<Offset> studioTransformGrid(List<Offset> grid, {Offset pivot = Offset.zero, double scale = 1, double angle = 0, Offset shift = Offset.zero}) =>
    List.unmodifiable([for (final p in grid) pivot + _rotate((p - pivot) * scale, angle) + shift]);

/// يقلب الشبكةَ أفقياً ([horizontal]) أو عمودياً حول مركزها، بمحاورها هي لا محاور اللوحة.
List<Offset> studioFlipGrid(List<Offset> grid, {required bool horizontal}) => List.unmodifiable([
      for (var r = 0; r < studioMeshSide; r++)
        for (var c = 0; c < studioMeshSide; c++)
          horizontal ? grid[r * studioMeshSide + (studioMeshSide - 1 - c)] : grid[(studioMeshSide - 1 - r) * studioMeshSide + c],
    ]);

/// شبكةُ المنظور: من أربعة أركان (أعلى اليسار، أعلى اليمين، أسفل اليمين، أسفل
/// اليسار) — كلُّ نقطةٍ داخلها بتحويلٍ إسقاطيٍّ صحيح، فيبدو الشكلُ مائلاً في العمق.
List<Offset> studioPerspectiveGrid(List<Offset> corners) {
  final h = _Homography.squareToQuad(corners);
  const n = studioMeshSide - 1;
  return List.unmodifiable([
    for (var r = 0; r < studioMeshSide; r++)
      for (var c = 0; c < studioMeshSide; c++) h.map(c / n, r / n),
  ]);
}

class _Homography {
  _Homography(this.a, this.b, this.c, this.d, this.e, this.f, this.g, this.h);

  final double a, b, c, d, e, f, g, h;

  static _Homography squareToQuad(List<Offset> q) {
    final x0 = q[0].dx, y0 = q[0].dy, x1 = q[1].dx, y1 = q[1].dy;
    final x2 = q[2].dx, y2 = q[2].dy, x3 = q[3].dx, y3 = q[3].dy;
    final dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3;
    final dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3;
    var g = 0.0, h = 0.0;
    final den = dx1 * dy2 - dx2 * dy1;
    if ((dx3.abs() > 1e-9 || dy3.abs() > 1e-9) && den.abs() > 1e-9) {
      g = (dx3 * dy2 - dx2 * dy3) / den;
      h = (dx1 * dy3 - dx3 * dy1) / den;
    }
    return _Homography(x1 - x0 + g * x1, x3 - x0 + h * x3, x0, y1 - y0 + g * y1, y3 - y0 + h * y3, y0, g, h);
  }

  Offset map(double u, double v) {
    var w = g * u + h * v + 1;
    if (w.abs() < 1e-6) w = 1e-6;
    return Offset((a * u + b * v + c) / w, (d * u + e * v + f) / w);
  }
}

Offset _gridAt(List<Offset> g, int r, int c) {
  const last = studioMeshSide - 1;
  if (r < 0) return _gridAt(g, 0, c) * 2 - _gridAt(g, 1, c);
  if (r > last) return _gridAt(g, last, c) * 2 - _gridAt(g, last - 1, c);
  if (c < 0) return _gridAt(g, r, 0) * 2 - _gridAt(g, r, 1);
  if (c > last) return _gridAt(g, r, last) * 2 - _gridAt(g, r, last - 1);
  return g[r * studioMeshSide + c];
}

Offset _catmull(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
  final t2 = t * t, t3 = t2 * t;
  return (p1 * 2 + (p2 - p0) * t + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 + (p1 * 3 - p0 - p2 * 3 + p3) * t3) * 0.5;
}

/// نقطةُ الشبكة الناعمة عند ([u]، [v]) من ٠ إلى ١ — منحنياتُ Catmull-Rom تمرّ
/// بكلّ نقطة تحكّم، فما يسحبه الإصبعُ يتبعه الشكلُ تماماً.
Offset meshPoint(List<Offset> grid, double u, double v) {
  const n = studioMeshSide - 1;
  final su = u * n, sv = v * n;
  final i = su.floor().clamp(0, n - 1), j = sv.floor().clamp(0, n - 1);
  final tu = su - i, tv = sv - j;
  Offset row(int r) => _catmull(_gridAt(grid, r, i - 1), _gridAt(grid, r, i), _gridAt(grid, r, i + 1), _gridAt(grid, r, i + 2), tu);
  return _catmull(row(j - 1), row(j), row(j + 1), row(j + 2), tv);
}

/// دقّةُ الشبكة المرسومة.
const int _fine = 16;

final Expando<ui.Vertices> _verticesCache = Expando('studio-mesh');
final Expando<(int, int)> _verticesSize = Expando('studio-mesh-size');

ui.Vertices _meshVertices(List<Offset> grid, int texW, int texH) {
  final cached = _verticesCache[grid];
  if (cached != null && _verticesSize[grid] == (texW, texH)) return cached;
  final positions = <Offset>[];
  final tex = <Offset>[];
  for (var r = 0; r <= _fine; r++) {
    for (var c = 0; c <= _fine; c++) {
      final u = c / _fine, v = r / _fine;
      positions.add(meshPoint(grid, u, v));
      tex.add(Offset(u * texW, v * texH));
    }
  }
  final indices = <int>[];
  for (var r = 0; r < _fine; r++) {
    for (var c = 0; c < _fine; c++) {
      final i = r * (_fine + 1) + c;
      indices.addAll([i, i + 1, i + _fine + 1, i + 1, i + _fine + 2, i + _fine + 1]);
    }
  }
  final vertices = ui.Vertices(ui.VertexMode.triangles, positions, textureCoordinates: tex, indices: indices);
  _verticesCache[grid] = vertices;
  _verticesSize[grid] = (texW, texH);
  return vertices;
}

/// الحدُّ الخارجيّ للشبكة الناعمة — للمسة وللإطار.
Path studioMeshOutline(List<Offset> grid) {
  final path = Path();
  const steps = 12;
  final pts = <Offset>[
    for (var k = 0; k < steps; k++) meshPoint(grid, k / steps, 0),
    for (var k = 0; k < steps; k++) meshPoint(grid, 1, k / steps),
    for (var k = steps; k > 0; k--) meshPoint(grid, k / steps, 1),
    for (var k = steps; k > 0; k--) meshPoint(grid, 0, k / steps),
  ];
  path.addPolygon(pts, true);
  return path;
}

// ── رسمُ العنصر ─────────────────────────────────────────────────────────

const int _stickerRes = 640;
final Map<String, ui.Image> _stickerImages = {};
final Map<String, (ui.Image, double)> _textImages = {};

/// الصورةُ التي تُرسم على الشبكة — أو `null` إن لم تُفكّ بعد.
ui.Image? studioElementImage(StudioElement e) {
  switch (e.kind) {
    case StudioElementKind.sticker:
      final sticker = studioStickerById(e.sticker);
      if (sticker == null) return null;
      return _stickerImages.putIfAbsent(sticker.id, () {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..scale(_stickerRes / 100);
        sticker.paint(canvas);
        final picture = recorder.endRecording();
        final image = picture.toImageSync(_stickerRes, _stickerRes);
        picture.dispose();
        return image;
      });
    case StudioElementKind.text:
      return studioTextImage(e.text ?? '', e.textColor).$1;
    case StudioElementKind.image:
      final key = e.image;
      return key == null ? null : StudioImages.image(key);
  }
}

/// صورةُ النصّ [text] ونسبةُ عرضها إلى ارتفاعها.
(ui.Image, double) studioTextImage(String text, Color color) {
  final key = '${color.toARGB32()}|$text';
  return _textImages.putIfAbsent(key, () {
    final painter = TextPainter(
      text: TextSpan(
        text: text.isEmpty ? ' ' : text,
        style: TextStyle(fontSize: 120, fontWeight: FontWeight.w900, color: color, height: 1.15),
      ),
      textDirection: _isRtl(text) ? TextDirection.rtl : TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: 2400);
    final w = math.max(8, painter.width.ceil() + 24);
    final h = math.max(8, painter.height.ceil() + 24);
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), const Offset(12, 12));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(w, h);
    picture.dispose();
    painter.dispose();
    return (image, w / h);
  });
}

bool _isRtl(String text) => RegExp(r'[֐-ࣿ]').hasMatch(text);

/// مصفوفةُ «التلوين مع إبقاء الظلال»: سطوعُ كلّ نقطةٍ مضروباً في اللون.
ColorFilter _colorize(Color c) {
  final r = c.r, g = c.g, b = c.b;
  // ‏السطوعُ مرفوعاً قليلاً كي لا يغمق اللونُ المختار.
  const lr = 0.2126 * 1.25, lg = 0.7152 * 1.25, lb = 0.0722 * 1.25;
  return ColorFilter.matrix(<double>[
    r * lr, r * lg, r * lb, 0, 0,
    g * lr, g * lg, g * lb, 0, 0,
    b * lr, b * lg, b * lb, 0, 0,
    0, 0, 0, 1, 0,
  ]);
}

/// يرسم العنصرَ على شبكته.
void paintStudioElement(Canvas canvas, StudioElement e, {double opacity = 1}) {
  final image = studioElementImage(e);
  if (image == null) return;
  final paint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.medium
    ..shader = ImageShader(image, TileMode.clamp, TileMode.clamp, Matrix4Identity.storage)
    ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0));
  switch (e.tint) {
    case StudioTint.none:
      break;
    case StudioTint.solid:
      paint.colorFilter = ColorFilter.mode(e.tintColor, BlendMode.srcIn);
    case StudioTint.colorize:
      paint.colorFilter = _colorize(e.tintColor);
  }
  canvas.drawVertices(_meshVertices(e.grid, image.width, image.height), BlendMode.srcOver, paint);
}

/// مصفوفةُ الهويّة لظلّال الصورة.
abstract final class Matrix4Identity {
  static final Float64List storage = Float64List.fromList(const [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
}

// ── الصور المحفوظة في المشروع ─────────────────────────────────────────

/// صورُ المشاريع: بايتاتُها لتُحفظ، وصورتُها المفكوكة لتُرسم. المفتاحُ بصمةُ
/// البايتات، فالصورةُ الواحدة تُحفظ مرّةً مهما تكرّرت في الطبقات.
abstract final class StudioImages {
  static final Map<String, Uint8List> _bytes = {};
  static final Map<String, ui.Image> _images = {};
  static final Map<String, Future<void>> _decoding = {};

  /// يزيد كلّما فُكّت صورة — فتُعاد صورُ الطبقات المسجّلة وتُرسم من جديد.
  static final ValueNotifier<int> generation = ValueNotifier(0);

  static String keyOf(Uint8List bytes) => sha1.convert(bytes).toString().substring(0, 20);

  /// يضيف صورةً ببايتاتها (PNG أو JPEG)، و[image] إن كانت مفكوكةً أصلاً.
  static String put(Uint8List bytes, {ui.Image? image}) {
    final key = keyOf(bytes);
    _bytes[key] = bytes;
    if (image != null) {
      _images[key] = image;
    } else {
      unawaited(_decode(key));
    }
    return key;
  }

  /// يسجّل صورةً من ملفّ مشروعٍ محفوظ.
  static void register(String key, Uint8List bytes) {
    if (_bytes.containsKey(key)) return;
    _bytes[key] = bytes;
    unawaited(_decode(key));
  }

  /// صورةٌ مفكوكةٌ بلا بايتاتٍ بعد (طبقةٌ دُمجت): تُرسم من الآن، وتُرمَّز قبل
  /// الحفظ بـ [encodePending].
  static void adopt(String key, ui.Image image) {
    _images[key] = image;
  }

  /// يرمّز PNG كلَّ صورةٍ في [keys] بلا بايتات.
  static Future<void> encodePending(Iterable<String> keys) async {
    for (final key in keys) {
      final image = _images[key];
      if (_bytes.containsKey(key) || image == null) continue;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data != null) _bytes[key] = data.buffer.asUint8List();
    }
  }

  static Uint8List? bytes(String key) => _bytes[key];

  static ui.Image? image(String key) {
    final image = _images[key];
    if (image == null && _bytes.containsKey(key)) unawaited(_decode(key));
    return image;
  }

  static Future<void> _decode(String key) => _decoding.putIfAbsent(key, () async {
        final bytes = _bytes[key];
        if (bytes == null || _images.containsKey(key)) return;
        try {
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          _images[key] = frame.image;
          generation.value++;
        } catch (error) {
          debugPrint('[studio] image not decoded: $error');
        }
      });

  /// ينتظر فكَّ الصور [keys] — قبل التصدير.
  static Future<void> ready(Iterable<String> keys) async {
    for (final key in keys) {
      if (_images.containsKey(key) || !_bytes.containsKey(key)) continue;
      await _decode(key);
    }
  }
}

// ── الدلو الذكي ─────────────────────────────────────────────────────────

/// ملءٌ من البذرة ([sx]، [sy]) في صورةٍ RGBA بعرض [w] وارتفاع [h]: كلُّ نقطةٍ
/// متّصلةٍ لونُها قريبٌ من لون البذرة بحدود [tolerance] (٠–٢٥٥)، ثم يتمدّد
/// [expand] نقطةً كي لا تبقى حافّةٌ بيضاءُ تحت الخطوط الناعمة.
///
/// يعيد المساحةَ أشرطةً أفقية: (y، من x، إلى x) متتالية.
Int32List studioFloodFill(Uint8List rgba, int w, int h, int sx, int sy, {int tolerance = 32, int expand = 1}) {
  if (sx < 0 || sy < 0 || sx >= w || sy >= h) return Int32List(0);
  final mask = Uint8List(w * h);
  final seed = (sy * w + sx) * 4;
  final r0 = rgba[seed], g0 = rgba[seed + 1], b0 = rgba[seed + 2], a0 = rgba[seed + 3];
  bool near(int i) {
    final o = i * 4;
    return (rgba[o] - r0).abs() <= tolerance &&
        (rgba[o + 1] - g0).abs() <= tolerance &&
        (rgba[o + 2] - b0).abs() <= tolerance &&
        (rgba[o + 3] - a0).abs() <= tolerance;
  }

  final stack = <int>[sx, sy];
  while (stack.isNotEmpty) {
    final y = stack.removeLast();
    final x = stack.removeLast();
    var row = y * w;
    if (mask[row + x] == 1 || !near(row + x)) continue;
    var left = x;
    while (left > 0 && mask[row + left - 1] == 0 && near(row + left - 1)) {
      left--;
    }
    var right = x;
    while (right < w - 1 && mask[row + right + 1] == 0 && near(row + right + 1)) {
      right++;
    }
    for (var i = left; i <= right; i++) {
      mask[row + i] = 1;
    }
    for (final ny in [y - 1, y + 1]) {
      if (ny < 0 || ny >= h) continue;
      row = ny * w;
      var open = false;
      for (var i = left; i <= right; i++) {
        final ok = mask[row + i] == 0 && near(row + i);
        if (ok && !open) {
          stack
            ..add(i)
            ..add(ny);
        }
        open = ok;
      }
      row = y * w;
    }
  }
  for (var pass = 0; pass < expand; pass++) {
    final grown = Uint8List.fromList(mask);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (mask[i] == 1) continue;
        if ((x > 0 && mask[i - 1] == 1) ||
            (x < w - 1 && mask[i + 1] == 1) ||
            (y > 0 && mask[i - w] == 1) ||
            (y < h - 1 && mask[i + w] == 1)) {
          grown[i] = 1;
        }
      }
    }
    mask.setAll(0, grown);
  }
  final spans = <int>[];
  for (var y = 0; y < h; y++) {
    var x = 0;
    final row = y * w;
    while (x < w) {
      if (mask[row + x] == 0) {
        x++;
        continue;
      }
      final start = x;
      while (x < w && mask[row + x] == 1) {
        x++;
      }
      spans.addAll([y, start, x]);
    }
  }
  return Int32List.fromList(spans);
}

/// الأشرطةُ مساحةً واحدة: الأشرطةُ المتطابقة في صفوفٍ متتالية تُدمج مستطيلاً واحداً.
Path studioSpansPath(List<int> spans) {
  final path = Path();
  // ‏الشريطُ المفتوح (من، إلى) ← أوّلُ صفوفه.
  var active = <(int, int), int>{};
  var prevY = -2;
  void close(Map<(int, int), int> runs, int lastY) {
    for (final e in runs.entries) {
      path.addRect(Rect.fromLTRB(e.key.$1.toDouble(), e.value.toDouble(), e.key.$2.toDouble(), lastY + 1.0));
    }
  }

  var i = 0;
  while (i + 2 < spans.length) {
    final y = spans[i];
    final next = <(int, int), int>{};
    final follows = y == prevY + 1;
    while (i + 2 < spans.length && spans[i] == y) {
      final run = (spans[i + 1], spans[i + 2]);
      next[run] = (follows ? active.remove(run) : null) ?? y;
      i += 3;
    }
    close(active, prevY);
    active = next;
    prevY = y;
  }
  close(active, prevY);
  return path;
}

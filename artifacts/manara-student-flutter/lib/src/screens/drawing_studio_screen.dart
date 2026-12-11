import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';

import '../services/coloring_canvas.dart';
import '../services/coloring_cloud.dart';
import '../services/drawing_studio.dart';
import '../services/image_compress.dart';
import '../services/student_settings.dart';
import '../services/student_sound_service.dart';
import '../theme/student_theme.dart';

/// «استوديو الرسم»: شاشةٌ مستقلّةٌ عن ألعاب التلوين — طبقات، وفرشٌ احترافية،
/// وأشكالٌ ومسطرة، وتدرّج، وقطّارةٌ ولوحةُ ألوانٍ دقيقة تُحفظ فيها ألوانُ
/// الطالب، وتراجعٌ وإعادة.
class DrawingStudioScreen extends StatefulWidget {
  const DrawingStudioScreen({super.key, this.account, this.saveToPhotos, this.initial, this.saveFile, this.pickImage});

  final ColoringAccount? account;

  /// للاختبار: الحفظُ في الاستوديو.
  final Future<bool> Function(Uint8List png)? saveToPhotos;

  /// مشروعٌ يُفتح بدل ورقةٍ بيضاء.
  final StudioController? initial;

  /// للاختبار: حفظُ ملفّ الصورة أو مشاركتُه.
  final Future<bool> Function(String name, Uint8List png)? saveFile;

  /// للاختبار: صورةٌ تُستورد بدل منتقي الصور.
  final Future<Uint8List?> Function()? pickImage;

  @override
  State<DrawingStudioScreen> createState() => DrawingStudioScreenState();
}

enum StudioTool { brush, fill, shape, gradient, eyedropper, select }

/// تحويلُ العنصر العائم: حرٌّ (تحريكٌ وتكبيرٌ وتدويرٌ ومطّ)، وإمالة، ومنظور،
/// وتشويهٌ بشبكة.
enum StudioTransformMode { free, skew, perspective, warp }

/// التحديد: مستطيلٌ أو حرٌّ باليد (لاسو).
enum StudioSelectShape { rect, lasso }

String _t(String ar, String en) => StudentSettings.isArabic ? ar : en;

class DrawingStudioScreenState extends State<DrawingStudioScreen> {
  late StudioController _controller = widget.initial ?? StudioController();
  StudioTool _tool = StudioTool.brush;
  StudioBrush _brush = StudioBrush.inkPen;
  StudioShape _shape = StudioShape.rectangle;
  bool _filled = false;
  bool _radial = false;
  bool _ruler = false;
  bool _circle = false;
  StudioSymmetry _symmetry = StudioSymmetry.none;

  /// الدلو الذكي: حساسيةُ اللون (٠–١٠٠٪) وتمدّدُ الحافّة بالنقاط.
  double _tolerance = 0.15;
  int _expand = 1;

  StudioTransformMode _xMode = StudioTransformMode.free;
  StudioSelectShape _selectShape = StudioSelectShape.rect;
  final List<Offset> _selDraft = [];

  /// الواجهة: اللوحةُ الجانبية مطويّة، وملءُ الشاشة.
  bool _panelOpen = true;
  bool _fullscreen = false;
  final Set<String> _collapsed = {};

  /// الملصقُ الجديد في طبقةٍ مستقلّة.
  bool _stickerNewLayer = true;

  /// مثبّتُ الخطّ: ٠ بلا تنعيم.
  double _stabilizer = 0.3;

  // ── التكبير والتحريك بإصبعين ──
  double _zoom = 1;
  Offset _pan = Offset.zero;

  /// تدويرُ اللوحة بإصبعين — بالراديان.
  double _rot = 0;
  double _pinchAngle = 0;
  double _pinchRot = 0;
  Offset _pinchAnchor = Offset.zero;

  /// قرصُ العنصر العائم بإصبعين: شبكتُه ونقطةُ البدء بوحدات اللوحة.
  List<Offset>? _pinchGrid;
  Offset _pinchDocFocal = Offset.zero;

  /// سحبُ مقبضٍ من مقابض العنصر العائم.
  _Handle? _drag;
  List<Offset>? _dragGrid;
  Offset _dragFrom = Offset.zero;

  @visibleForTesting
  double get rotation => _rot;
  final Map<int, Offset> _points = {};
  double _pinchDist = 1;
  double _pinchZoom = 1;
  Offset _pinchFocal = Offset.zero;

  @visibleForTesting
  double get zoom => _zoom;
  double _size = 8;
  double _opacity = 1;
  Color _color = const Color(0xFF111827);
  Color _color2 = const Color(0xFFFFFFFF);
  List<Color> _custom = const [];

  /// آخرُ الألوان التي رُسم بها — تلقائياً، الأحدثُ أوّلاً.
  final List<Color> _recent = [];

  // ── اللمسات: إصبعان للتراجع، وثلاثةٌ للإعادة، وضغطةٌ مطوّلةٌ للقطّارة ──
  final Set<int> _touches = {};
  int _maxTouches = 0;
  final Stopwatch _multiClock = Stopwatch();
  bool _multiMoved = false;
  Timer? _holdTimer;
  Offset? _holdAt;
  bool _held = false;

  @visibleForTesting
  List<Color> get recentColors => List.unmodifiable(_recent);
  bool _saving = false;
  int? _pointer;
  String? _message;
  Timer? _messageTimer;

  String get _owner => widget.account?.studentId ?? 'guest';

  @visibleForTesting
  StudioController get controller => _controller;
  @visibleForTesting
  Color get color => _color;
  @visibleForTesting
  StudioTool get tool => _tool;
  @visibleForTesting
  List<Color> get customColors => _custom;

  static const brushes = <StudioBrush, (IconData, String, String)>{
    StudioBrush.inkPen: (Icons.edit_rounded, 'قلم حبر', 'Ink pen'),
    StudioBrush.pencil: (Icons.create_outlined, 'رصاص', 'Pencil'),
    StudioBrush.inking: (Icons.draw_rounded, 'تحبير', 'Inking'),
    StudioBrush.calligraphy: (Icons.history_edu_rounded, 'خطّاط', 'Calligraphy'),
    StudioBrush.oil: (Icons.brush_rounded, 'زيتية', 'Oil'),
    StudioBrush.softBrush: (Icons.lens_blur_rounded, 'ناعمة', 'Soft'),
    StudioBrush.crayon: (Icons.texture_rounded, 'طباشير', 'Crayon'),
    StudioBrush.neon: (Icons.flare_rounded, 'نيون', 'Neon'),
    StudioBrush.watercolor: (Icons.water_drop_rounded, 'مائية', 'Watercolor'),
    StudioBrush.airbrush: (Icons.blur_on_rounded, 'بخّاخ', 'Airbrush'),
    StudioBrush.sketch: (Icons.gesture_rounded, 'قلم تخطيط', 'Sketch'),
    StudioBrush.marker: (Icons.border_color_rounded, 'قلم تحديد', 'Marker'),
    StudioBrush.eraser: (Icons.auto_fix_normal_rounded, 'ممحاة', 'Eraser'),
    StudioBrush.softPen: (Icons.edit_note_rounded, 'حبر ناعم', 'Soft ink'),
    StudioBrush.shading: (Icons.gradient_rounded, 'تظليل', 'Shading'),
    StudioBrush.softEraser: (Icons.blur_circular_rounded, 'ممحاة ناعمة', 'Soft eraser'),
    StudioBrush.stars: (Icons.auto_awesome_rounded, 'نجوم', 'Stars'),
    StudioBrush.hearts: (Icons.favorite_rounded, 'قلوب', 'Hearts'),
    StudioBrush.rainbow: (Icons.looks_rounded, 'قوس قزح', 'Rainbow'),
  };

  static const _symmetries = <StudioSymmetry, (IconData, String, String)>{
    StudioSymmetry.none: (Icons.do_not_disturb_alt_rounded, 'بلا', 'Off'),
    StudioSymmetry.vertical: (Icons.flip_rounded, 'عمودي', 'Vertical'),
    StudioSymmetry.horizontal: (Icons.flip_camera_android_rounded, 'أفقي', 'Horizontal'),
    StudioSymmetry.quad: (Icons.grid_view_rounded, 'رباعي', 'Four-way'),
    StudioSymmetry.radial: (Icons.filter_vintage_rounded, 'دائري', 'Radial'),
  };

  static const _transformModes = <StudioTransformMode, (IconData, String, String)>{
    StudioTransformMode.free: (Icons.open_with_rounded, 'حرّ', 'Free'),
    StudioTransformMode.skew: (Icons.format_italic_rounded, 'إمالة', 'Skew'),
    StudioTransformMode.perspective: (Icons.view_in_ar_rounded, 'منظور', 'Perspective'),
    StudioTransformMode.warp: (Icons.grid_4x4_rounded, 'تشويه شبكي', 'Mesh warp'),
  };

  static const shapes = <StudioShape, (IconData, String, String)>{
    StudioShape.line: (Icons.horizontal_rule_rounded, 'خط', 'Line'),
    StudioShape.rectangle: (Icons.crop_square_rounded, 'مستطيل', 'Rectangle'),
    StudioShape.ellipse: (Icons.circle_outlined, 'بيضاوي', 'Ellipse'),
    StudioShape.triangle: (Icons.change_history_rounded, 'مثلث', 'Triangle'),
    StudioShape.star: (Icons.star_outline_rounded, 'نجمة', 'Star'),
    StudioShape.hexagon: (Icons.hexagon_outlined, 'سداسي', 'Hexagon'),
    StudioShape.arrow: (Icons.arrow_forward_rounded, 'سهم', 'Arrow'),
  };

  static const _blendNames = <StudioBlend, (String, String)>{
    StudioBlend.normal: ('عادي', 'Normal'),
    StudioBlend.multiply: ('ضرب', 'Multiply'),
    StudioBlend.screen: ('تفتيح', 'Screen'),
    StudioBlend.overlay: ('تراكب', 'Overlay'),
    StudioBlend.add: ('إضافة', 'Add'),
    StudioBlend.darken: ('تغميق', 'Darken'),
    StudioBlend.lighten: ('أفتح', 'Lighten'),
  };

  static const quickColors = <Color>[
    Color(0xFF111827), Color(0xFFFFFFFF), Color(0xFF6B7280), Color(0xFFEF4444),
    Color(0xFFF97316), Color(0xFFFACC15), Color(0xFF84CC16), Color(0xFF22C55E),
    Color(0xFF14B8A6), Color(0xFF0EA5E9), Color(0xFF2563EB), Color(0xFF7C3AED),
    Color(0xFFDB2777), Color(0xFF92400E), Color(0xFFFDE0C4), Color(0xFFC68642),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(StudioColors.load(_owner).then((colors) {
      if (mounted) setState(() => _custom = colors);
    }));
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _holdTimer?.cancel();
    if (widget.initial != _controller || widget.initial == null) _controller.dispose();
    super.dispose();
  }

  StudioPen get _pen => StudioPen(
        brush: _brush,
        color: _color,
        color2: _color2,
        size: _size,
        opacity: _opacity,
        shape: _tool == StudioTool.shape ? _shape : null,
        filled: _filled,
        gradient: _tool == StudioTool.gradient,
        radial: _radial,
        ruler: _ruler,
        circle: _circle,
        stabilizer: _stabilizer,
        symmetry: _symmetry,
      );

  void _toast(String text) {
    _messageTimer?.cancel();
    setState(() => _message = text);
    _messageTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _message = null);
    });
  }

  void _setColor(Color c) {
    HapticFeedback.selectionClick();
    // ‏والعنصرُ العائمُ مصبوغ: يتبع اللونَ الجديد.
    final f = _controller.floating;
    if (f != null && f.element.tint != StudioTint.none) _controller.updateFloating(f.element.copyWith(tintColor: c));
    setState(() {
      _color = c;
      if (_tool == StudioTool.eyedropper) _tool = StudioTool.brush;
      if (_brush.isEraser) _brush = StudioBrush.inkPen;
    });
  }

  Future<void> _sample(Offset at) async {
    final picked = await _controller.sampleAt(at);
    if (!mounted || picked == null) return;
    setState(() {
      _color = picked;
      _tool = StudioTool.brush;
      if (_brush.isEraser) _brush = StudioBrush.inkPen;
    });
    _toast(_t('أخذتُ اللون من الرسمة', 'Colour picked from the drawing'));
  }

  Future<void> _saveColor(Color c) async {
    final kept = await StudioColors.add(_owner, c);
    if (mounted) setState(() => _custom = kept);
  }

  // ── الحفظ ──

  Future<void> _save() async {
    final target = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const ValueKey('studio-save-project'),
            leading: const Icon(Icons.folder_rounded),
            title: Text(_t('احفظ في «لوحاتي» بطبقاتها', 'Save to My drawings (keeps layers)')),
            onTap: () => Navigator.pop(context, 'project'),
          ),
          ListTile(
            key: const ValueKey('studio-save-photos'),
            leading: const Icon(Icons.photo_library_rounded),
            title: Text(_t('احفظ صورةً في استوديو الجهاز', 'Save a picture to Photos')),
            onTap: () => Navigator.pop(context, 'photos'),
          ),
          ListTile(
            key: const ValueKey('studio-save-file'),
            leading: const Icon(Icons.ios_share_rounded),
            title: Text(_t('احفظ أو شارك ملفّ صورة', 'Save or share an image file')),
            onTap: () => Navigator.pop(context, 'file'),
          ),
        ]),
      ),
    );
    if (target == null || !mounted) return;
    // ‏العنصرُ العائم يُثبَّت أوّلاً: الحفظُ يدمج كلَّ الطبقات والعناصر.
    if (_controller.floating != null) _controller.commitFloating();
    if (_controller.selection != null) _controller.setSelection(null);
    setState(() => _saving = true);
    try {
      await _controller.prepareForSave();
      if (target == 'file') {
        final png = await _controller.toPng();
        final name = 'manara_studio_${DateTime.now().millisecondsSinceEpoch}.png';
        final saver = widget.saveFile ??
            (String name, Uint8List bytes) async =>
                await FilePicker.platform.saveFile(fileName: name, bytes: bytes, type: FileType.image) != null;
        final ok = png != null && await saver(name, png).catchError((_) => false);
        _toast(ok ? _t('حُفظ ملفّ الصورة ✓', 'Image file saved ✓') : _t('لم يُحفظ الملفّ', 'The file was not saved'));
      } else if (target == 'project') {
        await StudioProjects.save(_owner, _controller);
        // ‏وفي «لوحاتي» نفسِها التي تحفظ فيها «لوحة الألوان»: فتظهر في الدردشة
        // عند «أرسل رسمة» وفي معرض اللوحات. نسخةٌ مستقلّة: ما يُرسم بعد الحفظ لا
        // يغيّرها حتى يُحفظ ثانية.
        final copy = StudioArtwork.fromJson(_controller.toJson());
        final ok = copy != null &&
            await ColoringGallery.save(copy, owner: _owner, replacingId: true);
        copy?.dispose();
        _toast(ok
            ? _t('حُفظت في «لوحاتي» ✓', 'Saved to My drawings ✓')
            : _t('حُفظت في مشاريع الاستوديو، وتعذّر وضعها في «لوحاتي»', 'Saved as a studio project, but not added to My drawings'));
      } else {
        final png = await _controller.toPng();
        final saver = widget.saveToPhotos ??
            (Uint8List bytes) async {
              if (!await Gal.hasPermission() && !await Gal.requestPermission()) return false;
              await Gal.putImageBytes(bytes, name: 'manara_studio_${DateTime.now().millisecondsSinceEpoch}');
              return true;
            };
        final ok = png != null && await saver(png).catchError((_) => false);
        _toast(ok ? _t('حُفظت الصورة في الاستوديو ✓', 'Saved to Photos ✓') : _t('تعذّر الحفظ في الاستوديو', 'Could not save to Photos'));
      }
      StudentSoundService.instance.playTap();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// الدلو: يملأ منطقةَ القالب تحت اللمسة، وبلا قالبٍ يملأ المساحةَ المتّصلة
  /// كما تُرى (الدلو الذكي بحساسيته وتمدّده).
  Future<void> _fill(Offset at) async {
    if (_controller.activeLocked) {
      _toast(_t('🔒 هذه الطبقة مقفلة — افتح القفل لتلوّن عليها', '🔒 This layer is locked — unlock it to paint'));
      return;
    }
    final ok = _controller.templateId != null
        ? _controller.fillAt(at, _color, opacity: _opacity)
        : await _controller.smartFill(at, _color,
            opacity: _opacity, tolerance: (_tolerance * 255).round(), expand: _expand);
    if (!mounted) return;
    if (!ok) {
      _toast(_t('لا مساحة تُملأ هنا', 'Nothing to fill here'));
      return;
    }
    HapticFeedback.lightImpact();
    _remember(_color);
  }

  // ── «لوحاتي»: فتحٌ وحذف ──

  Future<bool> _confirmDelete() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => Directionality(
          textDirection: StudentSettings.direction,
          child: AlertDialog(
            key: const ValueKey('studio-delete-dialog'),
            title: Text(_t('هل تريد حذف هذه الرسمة؟', 'Delete this drawing?')),
            content: Text(_t('ستُحذف من «لوحاتي» نهائياً.', 'It will be removed from My drawings for good.')),
            actions: [
              TextButton(
                key: const ValueKey('studio-delete-cancel'),
                onPressed: () => Navigator.pop(context, false),
                child: Text(_t('إلغاء', 'Cancel')),
              ),
              FilledButton.icon(
                key: const ValueKey('studio-delete-confirm'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.delete_rounded, size: 18),
                label: Text(_t('حذف', 'Delete')),
              ),
            ],
          ),
        ),
      ) ??
      false;

  Future<void> _openProjects() async {
    var projects = await StudioProjects.load(_owner);
    if (!mounted) return;
    final picked = await showModalBottomSheet<StudioController>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('🖼️ ${_t('لوحاتي', 'My drawings')}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Wrap(
                    key: const ValueKey('studio-projects-list'),
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _newProjectTile(context),
                      for (final (i, p) in projects.indexed)
                        SizedBox(
                          width: 118,
                          height: 118,
                          child: Stack(clipBehavior: Clip.none, children: [
                            Positioned(
                              left: 4,
                              top: 4,
                              child: GestureDetector(
                                key: ValueKey('studio-project-$i'),
                                onTap: () => Navigator.pop(context, p),
                                child: Container(
                                  width: 110,
                                  height: 110,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: const Color(0xFF8B5CF6), width: 2),
                                  ),
                                  child: CustomPaint(painter: StudioPainter(p)),
                                ),
                              ),
                            ),
                            // ‏سلّةُ المهملات على كل رسمة، بتأكيدٍ قبل الحذف.
                            PositionedDirectional(
                              top: -6,
                              end: -6,
                              child: Material(
                                color: const Color(0xFFDC2626),
                                shape: const CircleBorder(),
                                elevation: 2,
                                child: IconButton(
                                  key: ValueKey('studio-project-delete-$i'),
                                  tooltip: _t('حذف', 'Delete'),
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 18,
                                  color: Colors.white,
                                  onPressed: () async {
                                    if (!await _confirmDelete()) return;
                                    await StudioProjects.remove(_owner, p.id);
                                    await ColoringGallery.removeId(p.id, owner: _owner);
                                    final fresh = await StudioProjects.load(_owner);
                                    setSheet(() => projects = fresh);
                                    if (mounted) _toast(_t('حُذفت الرسمة', 'Drawing deleted'));
                                  },
                                  icon: const Icon(Icons.delete_rounded),
                                ),
                              ),
                            ),
                          ]),
                        ),
                    ],
                  ),
                ),
              ),
              if (projects.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_t('لا رسومات محفوظة بعد', 'No saved drawings yet'), textAlign: TextAlign.center),
                ),
            ]),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _replaceController(picked);
  }

  void _replaceController(StudioController next) {
    final old = _controller;
    setState(() {
      _controller = next;
      _zoom = 1;
      _pan = Offset.zero;
      _rot = 0;
      _selDraft.clear();
    });
    if (old != widget.initial) old.dispose();
  }

  // ── «قوالب جاهزة» ──

  static const _sections = <String, (String, String)>{
    'characters': ('👧👦 شخصيات', '👧👦 Characters'),
    'animals': ('🐱 حيوانات', '🐱 Animals'),
    'things': ('🏰 أشياء ومشاهد', '🏰 Things & places'),
  };

  Future<void> _openTemplates() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          maxChildSize: 0.95,
          builder: (context, scroll) => ListView(
            key: const ValueKey('studio-templates-sheet'),
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('✨ ${_t('قوالب جاهزة للتلوين والتعديل', 'Templates to colour and change')}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              for (final section in _sections.entries) ...[
                const SizedBox(height: 14),
                Text(_t(section.value.$1, section.value.$2), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final template in studioTemplates.where((t) => t.section == section.key))
                    if (studioTemplateDrawing(template.id) case final drawing?)
                      GestureDetector(
                        key: ValueKey('studio-template-${template.id}'),
                        onTap: () => Navigator.pop(context, template.id),
                        child: SizedBox(
                          width: 104,
                          child: Column(children: [
                            Container(
                              width: 104,
                              height: 104,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: const Color(0xFFC4B5FD), width: 2),
                              ),
                              child: CustomPaint(painter: _TemplateThumb(template.id)),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              StudentSettings.isArabic ? drawing.titleAr : drawing.titleEn,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                            ),
                          ]),
                        ),
                      ),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
    if (id == null || !mounted) return;
    if (!_controller.isEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_t('افتح القالب في لوحة جديدة؟', 'Open the template on a new canvas?')),
          content: Text(_t('رسمتك الحالية تُغلق — احفظها أولاً في «لوحاتي» إن أردتها.',
              'Your current drawing will close — save it to My drawings first if you want it.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(_t('إلغاء', 'Cancel'))),
            FilledButton(
              key: const ValueKey('studio-template-open'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(_t('افتح', 'Open')),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    final next = StudioController.fromTemplate(
      id,
      colorLayer: _t('تلوين', 'Colour'),
      lineLayer: _t('خطوط القالب', 'Line art'),
    );
    if (next == null) return;
    _replaceController(next);
    setState(() => _tool = StudioTool.fill);
    _toast(_t('🎨 اختر لوناً واضغط على أي جزء لتلوينه — وكل الأدوات تعمل عليه',
        '🎨 Pick a colour and tap any part to fill it — every tool works on it'));
  }

  Widget _newProjectTile(BuildContext context) => GestureDetector(
        key: const ValueKey('studio-project-new'),
        onTap: () => Navigator.pop(context, StudioController()),
        child: Container(
          width: 110,
          height: 110,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: const Color(0xFFF5F3FF),
            border: Border.all(color: const Color(0xFF8B5CF6), width: 2),
          ),
          child: const Icon(Icons.add_rounded, size: 40, color: Color(0xFF7C3AED)),
        ),
      );

  // ── لوحةُ الألوان الدقيقة ──

  Future<void> _openPicker() async {
    final chosen = await showModalBottomSheet<Color>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _ColorPickerSheet(
        initial: _color,
        custom: _custom,
        onSave: (c) async {
          await _saveColor(c);
          return _custom;
        },
      ),
    );
    if (chosen != null && mounted) _setColor(chosen);
  }

  // ── الملصقات والنصّ والصور: عناصرُ عائمةٌ تُحوَّل ثم تُثبَّت ──

  /// ضلعُ اللوحة على الشاشة آخرَ ما رُسمت — لوضع العنصر الجديد في منتصف ما يُرى.
  double _side = 1;

  Offset get _viewCenter {
    final c = _toDoc(Offset(_side / 2, _side / 2), _side);
    return Offset(c.dx.clamp(80.0, studioSize - 80), c.dy.clamp(80.0, studioSize - 80));
  }

  void _placeElement(StudioElement element, {required bool newLayer}) {
    if (_controller.floating != null) _controller.commitFloating();
    if (!newLayer && _controller.activeLocked) {
      _toast(_t('🔒 هذه الطبقة مقفلة — افتح القفل لتضع عليها', '🔒 This layer is locked — unlock it first'));
      return;
    }
    _controller
      ..setSelection(null)
      ..startFloating(element, newLayer: newLayer);
    setState(() => _xMode = StudioTransformMode.free);
    _toast(_t('✋ اسحبه، وكبّره أو أدره بإصبعين أو بالمقابض — ثم اضغط ✓',
        '✋ Drag it, pinch or use the handles to resize and rotate — then tap ✓'));
  }

  Future<void> _openStickers() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          builder: (context, scroll) => StatefulBuilder(
            builder: (context, setSheet) => ListView(
              key: const ValueKey('studio-stickers-sheet'),
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text('🌟 ${_t('مكتبة الأشكال والملصقات', 'Shapes & stickers')}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                SwitchListTile(
                  key: const ValueKey('studio-sticker-newlayer'),
                  contentPadding: EdgeInsets.zero,
                  value: _stickerNewLayer,
                  title: Text(_t('ضعه في طبقة مستقلّة', 'Put it on its own layer')),
                  onChanged: (v) {
                    setSheet(() {});
                    setState(() => _stickerNewLayer = v);
                  },
                ),
                for (final section in studioStickerSections.entries) ...[
                  const SizedBox(height: 10),
                  Text(_t(section.value.$1, section.value.$2), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final sticker in studioStickers.where((s) => s.section == section.key))
                      Tooltip(
                        message: _t(sticker.ar, sticker.en),
                        child: GestureDetector(
                          key: ValueKey('studio-sticker-${sticker.id}'),
                          onTap: () => Navigator.pop(context, sticker.id),
                          child: Container(
                            width: 72,
                            height: 72,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFC4B5FD), width: 2),
                            ),
                            child: CustomPaint(painter: _StickerThumb(sticker)),
                          ),
                        ),
                      ),
                  ]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (id == null || !mounted) return;
    _placeElement(
      StudioElement(kind: StudioElementKind.sticker, sticker: id, grid: studioRectGrid(_viewCenter, 300, 300)),
      newLayer: _stickerNewLayer,
    );
  }

  Future<void> _addText() async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) => _TextPrompt(
        title: _t('✍️ اكتب نصّاً', '✍️ Write some text'),
        fieldKey: const ValueKey('studio-text-field'),
        okKey: const ValueKey('studio-text-ok'),
        ok: _t('ضع النصّ', 'Place text'),
        hint: _t('مثلاً: كان يا ما كان…', 'e.g. Once upon a time…'),
        multiline: true,
      ),
    );
    final value = text?.trim() ?? '';
    if (value.isEmpty || !mounted) return;
    final (_, aspect) = studioTextImage(value, _color);
    var h = 120.0;
    var w = h * aspect;
    if (w > 860) {
      w = 860;
      h = w / aspect;
    }
    _remember(_color);
    _placeElement(
      StudioElement(kind: StudioElementKind.text, text: value, textColor: _color, aspect: aspect, grid: studioRectGrid(_viewCenter, w, h)),
      newLayer: true,
    );
  }

  /// يستورد صورةً من الجهاز إلى طبقةٍ جديدة.
  Future<void> _importImage() async {
    Uint8List? bytes;
    try {
      if (widget.pickImage != null) {
        bytes = await widget.pickImage!();
      } else {
        final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2048, maxHeight: 2048);
        bytes = await file?.readAsBytes();
      }
    } catch (error) {
      debugPrint('[studio] image not picked: $error');
    }
    if (bytes == null || bytes.isEmpty || !mounted) return;
    try {
      // ‏صورةٌ صغيرةٌ تبقى كما هي (بشفافيتها)، والكبيرةُ تُصغَّر — المشروعُ يُحفظ على الجهاز.
      final packed = await compressForUpload(bytes, maxBytes: 450 * 1024, maxSide: 1400);
      final codec = await ui.instantiateImageCodec(packed);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      if (!mounted) return;
      final key = StudioImages.put(packed, image: image);
      final aspect = image.width / math.max(1, image.height);
      final w = aspect >= 1 ? 800.0 : 800.0 * aspect;
      _placeElement(
        StudioElement(kind: StudioElementKind.image, image: key, aspect: aspect, grid: studioRectGrid(_viewCenter, w, w / aspect)),
        newLayer: true,
      );
    } catch (error) {
      debugPrint('[studio] image not imported: $error');
      if (mounted) _toast(_t('تعذّر فتح الصورة', 'Could not open the picture'));
    }
  }

  void _applyFloating() {
    if (_controller.commitFloating()) {
      HapticFeedback.lightImpact();
      _toast(_t('✓ ثُبّت', '✓ Placed'));
    }
    setState(() => _drag = null);
  }

  void _cancelFloating() {
    _controller.cancelFloating();
    setState(() => _drag = null);
  }

  void _setTint(StudioTint tint) {
    final f = _controller.floating;
    if (f == null) return;
    _controller.updateFloating(f.element.copyWith(tint: tint, tintColor: _color));
  }

  void _flip({required bool horizontal}) {
    final f = _controller.floating;
    if (f == null) return;
    _controller.updateFloating(f.element.copyWith(grid: studioFlipGrid(f.element.grid, horizontal: horizontal)));
  }

  // ── البناء ──

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: StudentSettings.direction,
      child: Scaffold(
        backgroundColor: StudentSurface.ground(context),
        body: SafeArea(
          child: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth > box.maxHeight * 1.05 && box.maxWidth >= 600;
            final board = Padding(padding: EdgeInsets.all(_fullscreen ? 2 : 8), child: Center(child: _board()));
            final showPanel = _panelOpen && !_fullscreen;
            return Stack(children: [
              Column(children: [
                _topBar(context),
                _quickBar(context),
                ListenableBuilder(listenable: _controller, builder: (context, _) => _contextBar(context)),
                Expanded(
                  child: !showPanel
                      ? board
                      : wide
                          ? Row(children: [
                              Expanded(child: board),
                              SizedBox(
                                width: math.min(360, box.maxWidth * 0.38),
                                child: SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(4, 4, 12, 16), child: _panel(context, wide: wide)),
                              ),
                            ])
                          : Column(children: [
                              Expanded(flex: 5, child: board),
                              Expanded(
                                flex: 4,
                                child: SingleChildScrollView(
                                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: _panel(context, wide: wide)),
                              ),
                            ]),
                ),
              ]),
              if (_message != null)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 24,
                  child: IgnorePointer(
                    child: Container(
                      key: const ValueKey('studio-message'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: const Color(0xEE1F2937), borderRadius: BorderRadius.circular(14)),
                      child: Text(_message!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
            ]);
          }),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 8, 0),
        child: Row(children: [
          IconButton(
            tooltip: _t('رجوع', 'Back'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          Expanded(
            child: _fullscreen
                ? const SizedBox.shrink()
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      '🎨 ${_t('استوديو الرسم', 'Drawing Studio')}',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: StudentSurface.ink(context)),
                    ),
                  ),
          ),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                key: const ValueKey('studio-undo'),
                tooltip: _t('تراجع', 'Undo'),
                // ‏والعنصرُ عائمٌ: التراجعُ يلغي وضعه.
                onPressed: _controller.floating != null
                    ? _cancelFloating
                    : _controller.canUndo
                        ? _controller.undo
                        : null,
                icon: const Icon(Icons.undo_rounded),
              ),
              IconButton(
                key: const ValueKey('studio-redo'),
                tooltip: _t('إعادة', 'Redo'),
                onPressed: _controller.canRedo && _controller.floating == null ? _controller.redo : null,
                icon: const Icon(Icons.redo_rounded),
              ),
            ]),
          ),
          if (!_fullscreen) ...[
            IconButton(
              key: const ValueKey('studio-templates'),
              tooltip: _t('قوالب جاهزة', 'Templates'),
              onPressed: _openTemplates,
              icon: const Icon(Icons.auto_awesome_mosaic_rounded),
            ),
            IconButton(
              key: const ValueKey('studio-projects'),
              tooltip: _t('لوحاتي', 'My drawings'),
              onPressed: _openProjects,
              icon: const Icon(Icons.folder_open_rounded),
            ),
          ],
          FilledButton.icon(
            key: const ValueKey('studio-save'),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_rounded, size: 18),
            label: Text(_t('حفظ', 'Save')),
          ),
        ]),
      );

  /// الشريطُ السريع: طيُّ اللوحة، وملءُ الشاشة، واللون، وحجمُ الفرشاة وشفافيتُها.
  Widget _quickBar(BuildContext context) {
    final sliders = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      child: Row(children: [
        Tooltip(message: _t('الحجم', 'Size'), child: const Icon(Icons.line_weight_rounded, size: 18)),
        Expanded(
          child: Slider(
            key: const ValueKey('studio-quick-size'),
            min: 1,
            max: 80,
            value: _size,
            onChanged: (v) => setState(() => _size = v),
          ),
        ),
        Text('${_size.round()}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
        const SizedBox(width: 4),
        Tooltip(message: _t('الشفافية', 'Opacity'), child: const Icon(Icons.opacity_rounded, size: 18)),
        Expanded(
          child: Slider(
            key: const ValueKey('studio-quick-opacity'),
            min: 0.05,
            max: 1,
            value: _opacity,
            onChanged: (v) => setState(() => _opacity = v),
          ),
        ),
        Text('${(_opacity * 100).round()}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
      ]),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        IconButton(
          key: const ValueKey('studio-panel-toggle'),
          tooltip: _panelOpen ? _t('اطوِ الأدوات', 'Hide tools') : _t('أظهر الأدوات', 'Show tools'),
          visualDensity: VisualDensity.compact,
          onPressed: () => setState(() {
            _panelOpen = !_panelOpen;
            if (_panelOpen) _fullscreen = false;
          }),
          icon: Icon(_panelOpen && !_fullscreen ? Icons.view_sidebar_rounded : Icons.view_sidebar_outlined),
        ),
        IconButton(
          key: const ValueKey('studio-fullscreen'),
          tooltip: _fullscreen ? _t('اخرج من ملء الشاشة', 'Exit full screen') : _t('ملء الشاشة', 'Full screen'),
          visualDensity: VisualDensity.compact,
          onPressed: () => setState(() => _fullscreen = !_fullscreen),
          icon: Icon(_fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
        ),
        _dot(_color, key: const ValueKey('studio-quick-color'), size: 28, onTap: _openPicker, selected: true),
        const SizedBox(width: 4),
        Tooltip(
          message: _t(brushes[_brush]!.$2, brushes[_brush]!.$3),
          child: Icon(_tool == StudioTool.brush ? brushes[_brush]!.$1 : Icons.handyman_rounded, size: 20, color: const Color(0xFF7C3AED)),
        ),
        Expanded(child: sliders),
      ]),
    );
  }

  /// شريطُ ما يُعمل الآن: تحويلُ العنصر العائم، أو ما يُفعل بالتحديد.
  Widget _contextBar(BuildContext context) {
    final f = _controller.floating;
    final sel = _controller.selection;
    if (f == null && sel == null) return const SizedBox.shrink();
    final children = <Widget>[
      if (f != null) ...[
        for (final e in _transformModes.entries)
          _chip(
            key: ValueKey('studio-x-mode-${e.key.name}'),
            icon: e.value.$1,
            label: _t(e.value.$2, e.value.$3),
            selected: _xMode == e.key,
            onTap: () => setState(() => _xMode = e.key),
          ),
        _chip(
          key: const ValueKey('studio-x-flip-h'),
          icon: Icons.swap_horiz_rounded,
          label: _t('اقلب', 'Flip'),
          selected: false,
          onTap: () => _flip(horizontal: true),
        ),
        _chip(
          key: const ValueKey('studio-x-flip-v'),
          icon: Icons.swap_vert_rounded,
          label: _t('اقلب رأسياً', 'Flip V'),
          selected: false,
          onTap: () => _flip(horizontal: false),
        ),
        _chip(
          key: const ValueKey('studio-x-tint-none'),
          icon: Icons.palette_outlined,
          label: _t('ألوانه', 'Original'),
          selected: f.element.tint == StudioTint.none,
          onTap: () => _setTint(StudioTint.none),
        ),
        _chip(
          key: const ValueKey('studio-x-tint-solid'),
          icon: Icons.format_color_fill_rounded,
          label: _t('صبغ باللون', 'Tint'),
          selected: f.element.tint == StudioTint.solid,
          onTap: () => _setTint(StudioTint.solid),
        ),
        _chip(
          key: const ValueKey('studio-x-tint-colorize'),
          icon: Icons.invert_colors_rounded,
          label: _t('تلوين بظلاله', 'Colorize'),
          selected: f.element.tint == StudioTint.colorize,
          onTap: () => _setTint(StudioTint.colorize),
        ),
      ] else ...[
        _chip(
          key: const ValueKey('studio-sel-transform'),
          icon: Icons.transform_rounded,
          label: _t('حرّك وحوّل', 'Transform'),
          selected: false,
          onTap: () async {
            if (!await _controller.liftSelection()) {
              _toast(_t('لا شيء يُرفع من هذه الطبقة', 'Nothing to lift on this layer'));
            } else {
              setState(() => _xMode = StudioTransformMode.free);
            }
          },
        ),
        _chip(
          key: const ValueKey('studio-sel-copy'),
          icon: Icons.copy_rounded,
          label: _t('انسخ', 'Copy'),
          selected: false,
          onTap: () async {
            if (await _controller.liftSelection(cut: false)) setState(() => _xMode = StudioTransformMode.free);
          },
        ),
        _chip(
          key: const ValueKey('studio-sel-clear'),
          icon: Icons.delete_sweep_rounded,
          label: _t('امسح ما فيه', 'Erase inside'),
          selected: false,
          onTap: () {
            if (_controller.clearSelection()) _controller.setSelection(null);
          },
        ),
      ],
    ];
    // ‏التأكيدُ والإلغاءُ ثابتان في آخر الشريط، لا يذهبان مع التمرير.
    final ends = <Widget>[
      if (f != null) ...[
        IconButton.filledTonal(
          key: const ValueKey('studio-x-cancel'),
          tooltip: _t('إلغاء', 'Cancel'),
          onPressed: _cancelFloating,
          icon: const Icon(Icons.close_rounded),
        ),
        FilledButton.icon(
          key: const ValueKey('studio-x-apply'),
          onPressed: _applyFloating,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(_t('تأكيد', 'Apply')),
        ),
      ] else
        IconButton.filledTonal(
          key: const ValueKey('studio-sel-cancel'),
          tooltip: _t('ألغِ التحديد', 'Deselect'),
          onPressed: () => _controller.setSelection(null),
          icon: const Icon(Icons.deselect_rounded),
        ),
    ];
    return Container(
      key: const ValueKey('studio-context-bar'),
      margin: const EdgeInsets.fromLTRB(8, 2, 8, 0),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F3FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFC4B5FD)),
      ),
      child: Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final child in children) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: child),
            ]),
          ),
        ),
        for (final child in ends) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: child),
      ]),
    );
  }

  bool get _viewMoved => (_zoom - 1).abs() > 0.01 || _rot != 0 || _pan.distance > 0.5;

  Matrix4 get _viewMatrix => Matrix4.identity()
    ..translateByDouble(_pan.dx, _pan.dy, 0, 1)
    ..rotateZ(_rot)
    ..scaleByDouble(_zoom, _zoom, 1, 1);

  Widget _board() => LayoutBuilder(builder: (context, box) {
        final side = math.max(1.0, math.min(box.maxWidth, box.maxHeight));
        _side = side;
        return SizedBox.square(
          dimension: side,
          child: Container(
            decoration: BoxDecoration(
              color: _viewMoved ? const Color(0xFFE5E7EB) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFC4B5FD), width: 3),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: Listener(
                key: const ValueKey('studio-board'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _down(e, side),
                onPointerMove: (e) => _move(e, side),
                onPointerUp: (e) => _up(e, side),
                onPointerCancel: (e) => _up(e, side),
                child: Stack(children: [
                  Positioned.fill(
                    child: ClipRect(
                      child: Transform(
                        transform: _viewMatrix,
                        child: SizedBox.square(
                          dimension: side,
                          child: Stack(children: [
                            RepaintBoundary(
                              child: CustomPaint(
                                isComplex: true,
                                willChange: true,
                                size: Size.square(side),
                                painter: StudioPainter(_controller),
                              ),
                            ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  key: const ValueKey('studio-overlay'),
                                  painter: _OverlayPainter(
                                    controller: _controller,
                                    symmetry: _symmetry,
                                    circle: _circle,
                                    draft: List.of(_selDraft),
                                    draftRect: _selectShape == StudioSelectShape.rect,
                                    mode: _xMode,
                                    docPerPx: studioSize / (side * _zoom),
                                  ),
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  if (_viewMoved)
                    PositionedDirectional(
                      top: 8,
                      end: 8,
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('studio-reset-view'),
                        onPressed: () => setState(() {
                          _zoom = 1;
                          _pan = Offset.zero;
                          _rot = 0;
                        }),
                        icon: const Icon(Icons.fit_screen_rounded, size: 18),
                        label: Text(_rot != 0 ? '${(_zoom * 100).round()}% · ${(_rot * 180 / math.pi).round()}°' : '${(_zoom * 100).round()}%'),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        );
      });

  /// الضغطةُ المطوّلة دون حركة: قطّارةٌ في أيّ أداة.
  static const holdToPick = Duration(milliseconds: 550);

  static Offset _rotated(Offset p, double a) {
    if (a == 0) return p;
    final c = math.cos(a), s = math.sin(a);
    return Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c);
  }

  /// موضعٌ على اللوحة (بنقاط الشاشة قبل التكبير والتدوير) من موضع اللمسة.
  Offset _unview(Offset local) => _rotated(local - _pan, -_rot) / _zoom;

  Offset _toDoc(Offset local, double side) => _unview(local) / side * studioSize;

  /// المسافةُ بين أوّل إصبعين، ومنتصفُهما، واتجاهُ ما بينهما.
  (double, Offset, double) _pinch() {
    final ps = _points.values.take(2).toList();
    return ((ps[0] - ps[1]).distance, (ps[0] + ps[1]) / 2, (ps[1] - ps[0]).direction);
  }

  void _startPinch(double side) {
    final (dist, focal, angle) = _pinch();
    _pinchDist = math.max(1, dist);
    _pinchFocal = focal;
    _pinchZoom = _zoom;
    _pinchRot = _rot;
    _pinchAngle = angle;
    _pinchAnchor = _unview(focal);
    final f = _controller.floating;
    _pinchGrid = f?.element.grid;
    _pinchDocFocal = _toDoc(focal, side);
  }

  static double _wrapAngle(double a) {
    var r = a % (2 * math.pi);
    if (r > math.pi) r -= 2 * math.pi;
    return r;
  }

  void _down(PointerDownEvent e, double side) {
    _touches.add(e.pointer);
    _points[e.pointer] = e.localPosition;
    if (_touches.length > 1) {
      // ‏إصبعٌ ثانٍ: ليس رسماً بل إيماءة — يُلغى الخطُّ الذي بدأه الأوّل،
      // ‏وتبدأ القرصةُ للتكبير والتدوير والسحبُ للتحريك (أو لتحويل العنصر العائم).
      _holdTimer?.cancel();
      if (_maxTouches == 1) {
        _controller.cancel();
        _drag = null;
        _dragGrid = null;
        if (_selDraft.isNotEmpty) setState(_selDraft.clear);
        _multiClock
          ..reset()
          ..start();
        _multiMoved = false;
      }
      if (_points.length >= 2) _startPinch(side);
      _maxTouches = math.max(_maxTouches, _touches.length);
      return;
    }
    _maxTouches = 1;
    _held = false;
    _pointer = e.pointer;
    final doc = _toDoc(e.localPosition, side);
    final f = _controller.floating;
    if (f != null) {
      _beginDrag(f.element, doc, side);
      return;
    }
    if (_tool == StudioTool.select) {
      setState(() => _selDraft
        ..clear()
        ..add(doc));
      return;
    }
    if (_tool == StudioTool.eyedropper || _tool == StudioTool.fill) return;
    if (_controller.activeLocked) {
      _toast(_t('🔒 هذه الطبقة مقفلة — افتح القفل لترسم عليها', '🔒 This layer is locked — unlock it to draw'));
      return;
    }
    _controller.begin(doc, _pen);
    _holdAt = e.localPosition;
    _holdTimer?.cancel();
    _holdTimer = Timer(holdToPick, () {
      final at = _holdAt;
      if (_pointer == null || _maxTouches > 1 || at == null) return;
      _held = true;
      _controller.cancel();
      HapticFeedback.mediumImpact();
      unawaited(_sample(_toDoc(at, side)));
    });
  }

  void _move(PointerMoveEvent e, double side) {
    if (_points.containsKey(e.pointer)) _points[e.pointer] = e.localPosition;
    if (_maxTouches > 1) {
      if (_points.length < 2) return;
      final (dist, focal, angle) = _pinch();
      if ((dist - _pinchDist).abs() > 12 || (focal - _pinchFocal).distance > 12 || _wrapAngle(angle - _pinchAngle).abs() > 0.12) {
        _multiMoved = true;
      }
      if (!_multiMoved) return;
      final f = _controller.floating;
      final grid = _pinchGrid;
      if (f != null && grid != null) {
        // ‏العنصرُ العائم يتبع الإصبعين: يُكبَّر ويُدار ويُسحب.
        final docFocal = _toDoc(focal, side);
        _controller.updateFloating(f.element.copyWith(
          grid: studioTransformGrid(grid,
              pivot: _pinchDocFocal,
              scale: (dist / _pinchDist).clamp(0.05, 20.0),
              angle: _wrapAngle(angle - _pinchAngle),
              shift: docFocal - _pinchDocFocal),
        ));
        return;
      }
      final zoom = (_pinchZoom * dist / _pinchDist).clamp(0.5, 8.0);
      var rot = _wrapAngle(_pinchRot + _wrapAngle(angle - _pinchAngle));
      // ‏قريباً من الاستقامة: تستقيم اللوحة.
      if (rot.abs() < 0.08) rot = 0;
      // ‏النقطةُ التي تحت الأصابع تبقى تحتها.
      final pan = focal - _rotated(_pinchAnchor * zoom, rot);
      setState(() {
        _zoom = zoom;
        _rot = rot;
        _pan = pan;
      });
      return;
    }
    if (e.pointer != _pointer || _held) return;
    final doc = _toDoc(e.localPosition, side);
    if (_controller.floating != null) {
      _dragTo(doc);
      return;
    }
    if (_tool == StudioTool.select) {
      if (_selDraft.isEmpty) return;
      setState(() {
        if (_selectShape == StudioSelectShape.rect) {
          if (_selDraft.length < 2) {
            _selDraft.add(doc);
          } else {
            _selDraft[1] = doc;
          }
        } else if ((_selDraft.last - doc).distance > 3) {
          _selDraft.add(doc);
        }
      });
      return;
    }
    if (_tool == StudioTool.eyedropper || _tool == StudioTool.fill) return;
    final hold = _holdAt;
    if (hold != null && (e.localPosition - hold).distance > 8) {
      _holdTimer?.cancel();
      _holdAt = null;
    }
    _controller.move(doc);
  }

  void _up(PointerEvent e, double side) {
    _touches.remove(e.pointer);
    _points.remove(e.pointer);
    if (_maxTouches > 1) {
      if (_touches.isEmpty) {
        final quick = _multiClock.elapsed < const Duration(milliseconds: 450);
        if (quick && !_multiMoved && e is PointerUpEvent && _controller.floating == null) {
          if (_maxTouches == 2 && _controller.canUndo) {
            _controller.undo();
            _toast(_t('↩️ تراجع', '↩️ Undo'));
          } else if (_maxTouches >= 3 && _controller.canRedo) {
            _controller.redo();
            _toast(_t('↪️ إعادة', '↪️ Redo'));
          }
        }
        _maxTouches = 0;
        _pointer = null;
        _pinchGrid = null;
        _multiClock.stop();
      } else if (_points.length >= 2) {
        _startPinch(side);
      }
      return;
    }
    if (e.pointer != _pointer) return;
    _pointer = null;
    _maxTouches = 0;
    _holdTimer?.cancel();
    _holdAt = null;
    if (_held) {
      _held = false;
      return;
    }
    if (_controller.floating != null) {
      setState(() {
        _drag = null;
        _dragGrid = null;
      });
      return;
    }
    if (_tool == StudioTool.select) {
      _finishSelection();
      return;
    }
    if (_tool == StudioTool.eyedropper) {
      if (e is PointerUpEvent) unawaited(_sample(_toDoc(e.localPosition, side)));
      return;
    }
    if (_tool == StudioTool.fill) {
      if (e is PointerUpEvent) unawaited(_fill(_toDoc(e.localPosition, side)));
      return;
    }
    if (e is! PointerUpEvent) {
      _controller.cancel();
      return;
    }
    final drew = _controller.liveOp != null;
    _controller.end();
    if (drew && !_brush.isEraser) _remember(_color);
  }

  void _finishSelection() {
    final draft = List.of(_selDraft);
    setState(_selDraft.clear);
    List<Offset>? polygon;
    if (_selectShape == StudioSelectShape.rect && draft.length >= 2) {
      final r = Rect.fromPoints(draft[0], draft[1]);
      if (r.width > 4 && r.height > 4) polygon = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
    } else if (_selectShape == StudioSelectShape.lasso && draft.length >= 3) {
      final b = (Path()..addPolygon(draft, true)).getBounds();
      if (b.width > 4 && b.height > 4) polygon = draft;
    }
    _controller.setSelection(polygon);
  }

  // ── مقابضُ التحويل ──

  void _beginDrag(StudioElement element, Offset doc, double side) {
    final handles = _studioHandles(element, _xMode, studioSize / (side * _zoom));
    final reach = 22 * studioSize / (side * _zoom);
    _Handle? hit;
    var best = reach;
    for (final h in handles) {
      final d = (h.pos - doc).distance;
      if (d <= best) {
        best = d;
        hit = h;
      }
    }
    _drag = hit ?? const _Handle(_HandleKind.move, 0, Offset.zero);
    _dragGrid = element.grid;
    _dragFrom = doc;
  }

  void _dragTo(Offset doc) {
    final f = _controller.floating;
    final handle = _drag;
    final g0 = _dragGrid;
    if (f == null || handle == null || g0 == null) return;
    final d = doc - _dragFrom;
    const n = studioMeshSide - 1;
    List<Offset> grid;
    switch (handle.kind) {
      case _HandleKind.move:
        grid = studioTransformGrid(g0, shift: d);
      case _HandleKind.rotate:
        final c = _centerOf(g0);
        grid = studioTransformGrid(g0, pivot: c, angle: _wrapAngle((doc - c).direction - (_dragFrom - c).direction));
      case _HandleKind.corner:
        if (_xMode == StudioTransformMode.perspective) {
          final corners = [g0[0], g0[n], g0[studioMeshSide * studioMeshSide - 1], g0[n * studioMeshSide]];
          corners[handle.index] += d;
          grid = studioPerspectiveGrid(corners);
        } else {
          // ‏الركنُ في الوضع الحرّ: تكبيرٌ وتدويرٌ معاً حول المركز.
          final c = _centerOf(g0);
          final from = _dragFrom - c, to = doc - c;
          final scale = from.distance < 1 ? 1.0 : (to.distance / from.distance).clamp(0.05, 20.0);
          grid = studioTransformGrid(g0, pivot: c, scale: scale, angle: _wrapAngle(to.direction - from.direction));
        }
      case _HandleKind.edge:
        // ‏الإمالة: الضلعُ يتحرّك كما يتحرّك الإصبع. والوضعُ الحرّ: مطٌّ على محوره وحده.
        var shift = d;
        if (_xMode != StudioTransformMode.skew) {
          final a = handle.index.isEven ? meshPoint(g0, 0.5, 1) - meshPoint(g0, 0.5, 0) : meshPoint(g0, 1, 0.5) - meshPoint(g0, 0, 0.5);
          final axis = a.distance < 0.001 ? const Offset(1, 0) : a / a.distance;
          shift = axis * (d.dx * axis.dx + d.dy * axis.dy);
        }
        grid = List.unmodifiable([
          for (var r = 0; r < studioMeshSide; r++)
            for (var c = 0; c < studioMeshSide; c++)
              g0[r * studioMeshSide + c] +
                  shift *
                      switch (handle.index) {
                        0 => 1 - r / n,
                        1 => c / n,
                        2 => r / n,
                        _ => 1 - c / n,
                      },
        ]);
      case _HandleKind.mesh:
        grid = List.of(g0);
        grid[handle.index] += d;
        grid = List.unmodifiable(grid);
    }
    _controller.updateFloating(f.element.copyWith(grid: grid));
  }

  static Offset _centerOf(List<Offset> grid) => grid.reduce((a, b) => a + b) / grid.length.toDouble();

  void _remember(Color c) {
    if (_recent.isNotEmpty && _recent.first == c) return;
    setState(() {
      _recent
        ..remove(c)
        ..insert(0, c);
      if (_recent.length > 10) _recent.removeLast();
    });
  }

  /// قسمٌ في اللوحة الجانبية، يُطوى بلمسة عنوانه.
  Widget _section(BuildContext context, String title, Widget child, {String? id}) {
    final key = id ?? title;
    final collapsed = _collapsed.contains(key);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: ValueKey('studio-section-$key'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => collapsed ? _collapsed.remove(key) : _collapsed.add(key)),
          child: Row(children: [
            Expanded(
              child: Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: StudentSurface.mutedInk(context))),
            ),
            Icon(collapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded, size: 18, color: StudentSurface.mutedInk(context)),
          ]),
        ),
        if (!collapsed) ...[
          const SizedBox(height: 6),
          child,
        ],
      ]),
    );
  }

  Widget _chip({required Key key, required IconData icon, required String label, required bool selected, required VoidCallback onTap}) =>
      GestureDetector(
        key: key,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEDE9FE) : StudentSurface.card(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? const Color(0xFF7C3AED) : StudentSurface.outline(context), width: selected ? 2 : 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: selected ? const Color(0xFF7C3AED) : StudentSurface.ink(context)),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: StudentSurface.ink(context))),
          ]),
        ),
      );

  Widget _dot(Color c, {required Key key, VoidCallback? onTap, double size = 30, bool selected = false}) => GestureDetector(
        key: key,
        onTap: onTap ?? () => _setColor(c),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: Border.all(color: selected ? const Color(0xFF7C3AED) : const Color(0x33000000), width: selected ? 3 : 1),
          ),
        ),
      );

  Widget _panel(BuildContext context, {required bool wide}) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: StudentSurface.glass(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: StudentSurface.outline(context)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          _section(
            context,
            _t('الفرش', 'Brushes'),
            id: 'brushes',
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in brushes.entries)
                _chip(
                  key: ValueKey('studio-brush-${e.key.name}'),
                  icon: e.value.$1,
                  label: _t(e.value.$2, e.value.$3),
                  selected: _tool == StudioTool.brush && _brush == e.key,
                  onTap: () => setState(() {
                    _tool = StudioTool.brush;
                    _brush = e.key;
                  }),
                ),
            ]),
          ),
          _section(
            context,
            _t('أدوات', 'Tools'),
            id: 'tools',
            Wrap(spacing: 6, runSpacing: 6, children: [
              _chip(
                key: const ValueKey('studio-tool-fill'),
                icon: Icons.format_color_fill_rounded,
                label: _t('دلو', 'Fill'),
                selected: _tool == StudioTool.fill,
                onTap: () => setState(() => _tool = StudioTool.fill),
              ),
              _chip(
                key: const ValueKey('studio-tool-shape'),
                icon: Icons.category_rounded,
                label: _t('أشكال', 'Shapes'),
                selected: _tool == StudioTool.shape,
                onTap: () => setState(() => _tool = StudioTool.shape),
              ),
              _chip(
                key: const ValueKey('studio-tool-gradient'),
                icon: Icons.gradient_rounded,
                label: _t('تدرّج', 'Gradient'),
                selected: _tool == StudioTool.gradient,
                onTap: () => setState(() => _tool = StudioTool.gradient),
              ),
              _chip(
                key: const ValueKey('studio-tool-eyedropper'),
                icon: Icons.colorize_rounded,
                label: _t('قطّارة', 'Eyedropper'),
                selected: _tool == StudioTool.eyedropper,
                onTap: () => setState(() => _tool = StudioTool.eyedropper),
              ),
              _chip(
                key: const ValueKey('studio-tool-select'),
                icon: Icons.highlight_alt_rounded,
                label: _t('تحديد', 'Select'),
                selected: _tool == StudioTool.select,
                onTap: () => setState(() => _tool = StudioTool.select),
              ),
              _chip(
                key: const ValueKey('studio-tool-stickers'),
                icon: Icons.emoji_symbols_rounded,
                label: _t('ملصقات', 'Stickers'),
                selected: false,
                onTap: _openStickers,
              ),
              _chip(
                key: const ValueKey('studio-tool-text'),
                icon: Icons.text_fields_rounded,
                label: _t('نصّ', 'Text'),
                selected: false,
                onTap: _addText,
              ),
              _chip(
                key: const ValueKey('studio-tool-import'),
                icon: Icons.add_photo_alternate_rounded,
                label: _t('صورة', 'Picture'),
                selected: false,
                onTap: _importImage,
              ),
              _chip(
                key: const ValueKey('studio-ruler'),
                icon: Icons.straighten_rounded,
                label: _t('مسطرة', 'Ruler'),
                selected: _ruler,
                onTap: () => setState(() {
                  _ruler = !_ruler;
                  if (_ruler) _circle = false;
                }),
              ),
              _chip(
                key: const ValueKey('studio-circle-ruler'),
                icon: Icons.radio_button_unchecked_rounded,
                label: _t('مسطرة دائرية', 'Circle ruler'),
                selected: _circle,
                onTap: () => setState(() {
                  _circle = !_circle;
                  if (_circle) _ruler = false;
                }),
              ),
              _chip(
                key: const ValueKey('studio-mirror'),
                icon: Icons.flip_rounded,
                label: _t('تماثل', 'Symmetry'),
                selected: _symmetry != StudioSymmetry.none,
                onTap: () => setState(() => _symmetry = _symmetry == StudioSymmetry.none ? StudioSymmetry.vertical : StudioSymmetry.none),
              ),
            ]),
          ),
          if (_symmetry != StudioSymmetry.none)
            _section(
              context,
              _t('نوع التناظر', 'Symmetry'),
              id: 'symmetry',
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in _symmetries.entries)
                  _chip(
                    key: ValueKey('studio-symmetry-${e.key.name}'),
                    icon: e.value.$1,
                    label: _t(e.value.$2, e.value.$3),
                    selected: _symmetry == e.key,
                    onTap: () => setState(() => _symmetry = e.key),
                  ),
              ]),
            ),
          if (_tool == StudioTool.select)
            _section(
              context,
              _t('ارسم حول ما تريد تحريكه أو تحويله', 'Draw around what you want to move or transform'),
              id: 'select',
              Wrap(spacing: 6, runSpacing: 6, children: [
                _chip(
                  key: const ValueKey('studio-select-rect'),
                  icon: Icons.crop_square_rounded,
                  label: _t('مستطيل', 'Rectangle'),
                  selected: _selectShape == StudioSelectShape.rect,
                  onTap: () => setState(() => _selectShape = StudioSelectShape.rect),
                ),
                _chip(
                  key: const ValueKey('studio-select-lasso'),
                  icon: Icons.gesture_rounded,
                  label: _t('حرّ (لاسو)', 'Lasso'),
                  selected: _selectShape == StudioSelectShape.lasso,
                  onTap: () => setState(() => _selectShape = StudioSelectShape.lasso),
                ),
              ]),
            ),
          if (_tool == StudioTool.fill)
            _section(
              context,
              _controller.templateId != null
                  ? _t('الدلو يلوّن أجزاء القالب', 'The bucket fills the template parts')
                  : _t('الدلو الذكي', 'Smart fill'),
              id: 'fill',
              _controller.templateId != null
                  ? const SizedBox.shrink()
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('${_t('الحساسية', 'Tolerance')}: ${(_tolerance * 100).round()}%',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      Slider(
                        key: const ValueKey('studio-fill-tolerance'),
                        value: _tolerance,
                        onChanged: (v) => setState(() => _tolerance = v),
                      ),
                      Text('${_t('التمدّد', 'Expand')}: $_expand',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      Slider(
                        key: const ValueKey('studio-fill-expand'),
                        min: 0,
                        max: 4,
                        divisions: 4,
                        value: _expand.toDouble(),
                        onChanged: (v) => setState(() => _expand = v.round()),
                      ),
                    ]),
            ),
          if (_tool == StudioTool.shape)
            _section(
              context,
              _t('الشكل', 'Shape'),
              id: 'shape',
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in shapes.entries)
                  _chip(
                    key: ValueKey('studio-shape-${e.key.name}'),
                    icon: e.value.$1,
                    label: _t(e.value.$2, e.value.$3),
                    selected: _shape == e.key,
                    onTap: () => setState(() => _shape = e.key),
                  ),
                _chip(
                  key: const ValueKey('studio-shape-filled'),
                  icon: _filled ? Icons.square_rounded : Icons.check_box_outline_blank_rounded,
                  label: _t('مملوء', 'Filled'),
                  selected: _filled,
                  onTap: () => setState(() => _filled = !_filled),
                ),
              ]),
            ),
          if (_tool == StudioTool.gradient)
            _section(
              context,
              _t('اسحب على اللوحة: من اللون الأوّل إلى الثاني', 'Drag across the canvas: first colour to second'),
              id: 'gradient',
              Wrap(spacing: 6, runSpacing: 6, children: [
                _chip(
                  key: const ValueKey('studio-gradient-linear'),
                  icon: Icons.linear_scale_rounded,
                  label: _t('خطّي', 'Linear'),
                  selected: !_radial,
                  onTap: () => setState(() => _radial = false),
                ),
                _chip(
                  key: const ValueKey('studio-gradient-radial'),
                  icon: Icons.radio_button_checked_rounded,
                  label: _t('دائري', 'Radial'),
                  selected: _radial,
                  onTap: () => setState(() => _radial = true),
                ),
                _chip(
                  key: const ValueKey('studio-gradient-clear'),
                  icon: Icons.opacity_rounded,
                  label: _t('إلى شفّاف', 'To clear'),
                  selected: _color2.a == 0,
                  onTap: () => setState(() => _color2 = _color2.a == 0 ? const Color(0xFFFFFFFF) : const Color(0x00FFFFFF)),
                ),
              ]),
            ),
          _section(
            context,
            '${_t('الحجم', 'Size')}: ${_size.round()}',
            id: 'size',
            Slider(
              key: const ValueKey('studio-size'),
              min: 1,
              max: 80,
              value: _size,
              onChanged: (v) => setState(() => _size = v),
            ),
          ),
          _section(
            context,
            '${_t('الشفافية', 'Opacity')}: ${(_opacity * 100).round()}%',
            id: 'opacity',
            Slider(
              key: const ValueKey('studio-opacity'),
              min: 0.05,
              max: 1,
              value: _opacity,
              onChanged: (v) => setState(() => _opacity = v),
            ),
          ),
          _section(
            context,
            '${_t('مثبّت الخطّ', 'Stabilizer')}: ${(_stabilizer * 10).round()}',
            id: 'stabilizer',
            Slider(
              key: const ValueKey('studio-stabilizer'),
              min: 0,
              max: 0.9,
              divisions: 9,
              value: _stabilizer,
              onChanged: (v) => setState(() => _stabilizer = v),
            ),
          ),
          _section(
            context,
            _t('الألوان', 'Colours'),
            id: 'colours',
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                // ‏اللونان: الأوّلُ للرسم، والثاني للتدرّج — لمسةٌ تبادلهما.
                SizedBox(
                  width: 58,
                  height: 50,
                  child: Stack(children: [
                    Positioned(right: 0, bottom: 0, child: _dot(_color2, key: const ValueKey('studio-color2'), size: 32, onTap: _swapColors)),
                    Positioned(left: 0, top: 0, child: _dot(_color, key: const ValueKey('studio-color1'), size: 38, onTap: _openPicker, selected: true)),
                  ]),
                ),
                const SizedBox(width: 8),
                IconButton(
                  key: const ValueKey('studio-swap-colors'),
                  tooltip: _t('بدّل اللونين', 'Swap colours'),
                  onPressed: _swapColors,
                  icon: const Icon(Icons.swap_horiz_rounded),
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  key: const ValueKey('studio-color-picker'),
                  onPressed: _openPicker,
                  icon: const Icon(Icons.palette_rounded, size: 18),
                  label: Text(_t('لوحة دقيقة', 'Fine picker')),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (i, c) in quickColors.indexed)
                  _dot(c, key: ValueKey('studio-quick-$i'), selected: c == _color),
              ]),
              if (_recent.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_t('آخر الألوان', 'Recent'),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: StudentSurface.mutedInk(context))),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final (i, c) in _recent.indexed) _dot(c, key: ValueKey('studio-recent-$i'), size: 26, selected: c == _color),
                ]),
              ],
              const SizedBox(height: 4),
              Text(
                _t('💡 اضغط مطوّلاً على الرسمة لأخذ لونها · إصبعان للتراجع · ثلاثة للإعادة · قرصٌ بإصبعين للتكبير والتدوير',
                    '💡 Hold on the drawing to pick its colour · two-finger tap undo · three-finger redo · pinch to zoom and rotate'),
                key: const ValueKey('studio-gesture-hint'),
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: StudentSurface.mutedInk(context)),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Text(_t('ألواني', 'My colours'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: StudentSurface.mutedInk(context))),
                const SizedBox(width: 6),
                IconButton(
                  key: const ValueKey('studio-save-color'),
                  tooltip: _t('احفظ اللون الحالي', 'Save current colour'),
                  onPressed: () => unawaited(_saveColor(_color)),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
              ]),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (i, c) in _custom.indexed) _dot(c, key: ValueKey('studio-custom-$i'), selected: c == _color),
              ]),
            ]),
          ),
          _section(context, _t('الطبقات', 'Layers'), id: 'layers', _layersPanel(context)),
        ]),
      );

  void _swapColors() {
    HapticFeedback.selectionClick();
    setState(() {
      final c = _color;
      _color = _color2.a == 0 ? _color2.withValues(alpha: 1) : _color2;
      _color2 = c;
    });
  }

  Widget _layersPanel(BuildContext context) => ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final layers = _controller.layers;
          final n = layers.length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 4, runSpacing: 4, children: [
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-add'),
                tooltip: _t('طبقة جديدة', 'New layer'),
                onPressed: n >= StudioController.maxLayers ? null : () => _controller.addLayer(),
                icon: const Icon(Icons.add_rounded),
              ),
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-duplicate'),
                tooltip: _t('نسخ الطبقة', 'Duplicate layer'),
                onPressed: n >= StudioController.maxLayers ? null : _controller.duplicateLayer,
                icon: const Icon(Icons.copy_rounded),
              ),
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-import'),
                tooltip: _t('صورة من الجهاز في طبقة', 'Picture from the device'),
                onPressed: n >= StudioController.maxLayers ? null : _importImage,
                icon: const Icon(Icons.add_photo_alternate_rounded),
              ),
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-up'),
                tooltip: _t('ارفع الطبقة', 'Move layer up'),
                onPressed: _controller.active < n - 1 ? () => _controller.moveLayer(1) : null,
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-down'),
                tooltip: _t('أنزل الطبقة', 'Move layer down'),
                onPressed: _controller.active > 0 ? () => _controller.moveLayer(-1) : null,
                icon: const Icon(Icons.arrow_downward_rounded),
              ),
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-clear'),
                tooltip: _t('امسح الطبقة', 'Clear layer'),
                onPressed: _controller.clearLayer,
                icon: const Icon(Icons.cleaning_services_rounded),
              ),
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-merge'),
                tooltip: _t('ادمج مع الطبقة التي تحتها', 'Merge down'),
                onPressed: _controller.active > 0
                    ? () {
                        if (!_controller.mergeDown()) {
                          _toast(_t('اجعل الطبقة عاديّة وبشفافية كاملة وبلا قصّ لتُدمج',
                              'Set the layer to Normal at 100% without clipping to merge'));
                        }
                      }
                    : null,
                icon: const Icon(Icons.merge_rounded),
              ),
              IconButton.filledTonal(
                key: const ValueKey('studio-layer-delete'),
                tooltip: _t('احذف الطبقة', 'Delete layer'),
                onPressed: _controller.removeLayer,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ]),
            const SizedBox(height: 6),
            // ‏الأعلى أوّلاً، كما في برامج الرسم — وتُرتَّب بسحب المقبض.
            ReorderableListView.builder(
              key: const ValueKey('studio-layers-list'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: n,
              onReorderItem: (oldIndex, newIndex) => _controller.reorderLayer(n - 1 - oldIndex, n - 1 - newIndex),
              itemBuilder: (context, d) {
                final i = n - 1 - d;
                final layer = layers[i];
                final selected = i == _controller.active;
                return Padding(
                  key: ValueKey('studio-layer-item-${layer.id}'),
                  padding: EdgeInsetsDirectional.only(bottom: 6, start: layer.clip ? 18 : 0),
                  child: Container(
                    key: ValueKey('studio-layer-$i'),
                    padding: const EdgeInsets.fromLTRB(2, 2, 6, 2),
                    decoration: BoxDecoration(
                      color: selected ? const Color(0xFFEDE9FE) : StudentSurface.card(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? const Color(0xFF7C3AED) : StudentSurface.outline(context),
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Row(children: [
                      ReorderableDragStartListener(
                        index: d,
                        child: Padding(
                          key: ValueKey('studio-layer-drag-$i'),
                          padding: const EdgeInsets.all(4),
                          child: const Icon(Icons.drag_indicator_rounded, size: 20),
                        ),
                      ),
                      Column(mainAxisSize: MainAxisSize.min, children: [
                        _tinyToggle(
                          key: ValueKey('studio-layer-visible-$i'),
                          icon: layer.visible ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                          tooltip: _t('إظهار/إخفاء', 'Show/hide'),
                          onTap: () => _controller.toggleVisible(i),
                        ),
                        _tinyToggle(
                          key: ValueKey('studio-layer-lock-$i'),
                          icon: layer.locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                          tooltip: _t('قفل الطبقة', 'Lock layer'),
                          color: layer.locked ? const Color(0xFFB91C1C) : null,
                          onTap: () => _controller.toggleLocked(i),
                        ),
                      ]),
                      GestureDetector(
                        key: ValueKey('studio-layer-select-$i'),
                        onTap: () => _controller.selectLayer(i),
                        child: Container(
                          width: 40,
                          height: 40,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0x33000000))),
                          child: CustomPaint(painter: _LayerThumb(layer)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _controller.selectLayer(i),
                          onLongPress: () => _renameLayer(i),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Row(children: [
                              Expanded(
                                child: Text('${_t('طبقة', 'Layer')} ${layer.name} · ${(layer.opacity * 100).round()}%',
                                    maxLines: 1,
                                    overflow: TextOverflow.fade,
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: StudentSurface.ink(context))),
                              ),
                              DropdownButton<StudioBlend>(
                                key: ValueKey('studio-layer-blend-$i'),
                                value: layer.blend,
                                isDense: true,
                                underline: const SizedBox.shrink(),
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: StudentSurface.ink(context)),
                                items: [
                                  for (final b in StudioBlend.values)
                                    DropdownMenuItem(value: b, child: Text(_t(_blendNames[b]!.$1, _blendNames[b]!.$2))),
                                ],
                                onChanged: (b) {
                                  if (b != null) _controller.setBlend(i, b);
                                },
                              ),
                            ]),
                            Row(children: [
                              _tinyToggle(
                                key: ValueKey('studio-layer-alpha-$i'),
                                icon: Icons.texture_rounded,
                                tooltip: _t('قفل الشفافية: ارسم داخل ما في الطبقة فقط', 'Alpha lock: paint only inside what is there'),
                                color: layer.alphaLock ? const Color(0xFF7C3AED) : StudentSurface.mutedInk(context),
                                active: layer.alphaLock,
                                onTap: () => _controller.toggleAlphaLock(i),
                              ),
                              _tinyToggle(
                                key: ValueKey('studio-layer-clip-$i'),
                                icon: Icons.subdirectory_arrow_right_rounded,
                                tooltip: _t('قناع القصّ: تظهر داخل الطبقة التي تحتها', 'Clipping mask: show only inside the layer below'),
                                color: layer.clip ? const Color(0xFF7C3AED) : StudentSurface.mutedInk(context),
                                active: layer.clip,
                                onTap: i == 0 ? null : () => _controller.toggleClip(i),
                              ),
                              Expanded(
                                child: SizedBox(
                                  height: 28,
                                  child: Slider(
                                    key: ValueKey('studio-layer-opacity-$i'),
                                    value: layer.opacity,
                                    onChangeStart: (_) => _controller.beginOpacityChange(),
                                    onChanged: (v) => _controller.setOpacity(i, v),
                                  ),
                                ),
                              ),
                            ]),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                );
              },
            ),
            Text(
              _t('↕️ اسحب المقبض لترتيب الطبقات · اضغط مطوّلاً على الاسم لإعادة تسميتها',
                  '↕️ Drag the handle to reorder · long-press a name to rename'),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: StudentSurface.mutedInk(context)),
            ),
          ]);
        },
      );

  Widget _tinyToggle({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
    Color? color,
    bool active = false,
  }) =>
      Tooltip(
        message: tooltip,
        child: InkResponse(
          key: key,
          onTap: onTap,
          radius: 18,
          child: Container(
            width: 30,
            height: 26,
            decoration: active ? BoxDecoration(color: const Color(0x227C3AED), borderRadius: BorderRadius.circular(8)) : null,
            child: Icon(icon, size: 18, color: onTap == null ? StudentSurface.outline(context) : color),
          ),
        ),
      );

  Future<void> _renameLayer(int index) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _TextPrompt(
        title: _t('اسم الطبقة', 'Layer name'),
        fieldKey: const ValueKey('studio-layer-name'),
        okKey: const ValueKey('studio-layer-name-ok'),
        ok: _t('حفظ', 'Save'),
        initial: _controller.layers[index].name,
      ),
    );
    if (name != null && mounted && index < _controller.layers.length) _controller.rename(index, name);
  }
}

/// نافذةُ كتابةٍ قصيرة تملك حقلَها: يبقى حيّاً حتى تنتهي حركةُ إغلاقها.
class _TextPrompt extends StatefulWidget {
  const _TextPrompt({
    required this.title,
    required this.fieldKey,
    required this.okKey,
    required this.ok,
    this.hint,
    this.initial = '',
    this.multiline = false,
  });

  final String title;
  final Key fieldKey;
  final Key okKey;
  final String ok;
  final String? hint;
  final String initial;
  final bool multiline;

  @override
  State<_TextPrompt> createState() => _TextPromptState();
}

class _TextPromptState extends State<_TextPrompt> {
  late final TextEditingController _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: StudentSettings.direction,
        child: AlertDialog(
          title: Text(widget.title),
          content: TextField(
            key: widget.fieldKey,
            controller: _field,
            autofocus: true,
            maxLines: widget.multiline ? 3 : 1,
            minLines: 1,
            decoration: InputDecoration(hintText: widget.hint),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(_t('إلغاء', 'Cancel'))),
            FilledButton(key: widget.okKey, onPressed: () => Navigator.pop(context, _field.text), child: Text(widget.ok)),
          ],
        ),
      );
}

// ── المقابض والطبقةُ العلوية ─────────────────────────────────────────────

enum _HandleKind { move, corner, edge, rotate, mesh }

class _Handle {
  const _Handle(this.kind, this.index, this.pos);

  final _HandleKind kind;
  final int index;
  final Offset pos;
}

/// مقابضُ العنصر العائم في الوضع [mode] — بوحدات اللوحة؛ [docPerPx] وحداتُ
/// اللوحة في نقطة الشاشة الواحدة (لمقبض التدوير فوق الإطار).
List<_Handle> _studioHandles(StudioElement e, StudioTransformMode mode, double docPerPx) {
  final g = e.grid;
  const n = studioMeshSide - 1;
  final corners = [g[0], g[n], g[studioMeshSide * studioMeshSide - 1], g[n * studioMeshSide]];
  final edges = [meshPoint(g, 0.5, 0), meshPoint(g, 1, 0.5), meshPoint(g, 0.5, 1), meshPoint(g, 0, 0.5)];
  switch (mode) {
    case StudioTransformMode.free:
      final center = e.center;
      final out = edges[0] - center;
      final up = out.distance < 0.001 ? const Offset(0, -1) : out / out.distance;
      return [
        _Handle(_HandleKind.rotate, 0, edges[0] + up * (36 * docPerPx)),
        for (var i = 0; i < 4; i++) _Handle(_HandleKind.corner, i, corners[i]),
        for (var i = 0; i < 4; i++) _Handle(_HandleKind.edge, i, edges[i]),
      ];
    case StudioTransformMode.skew:
      return [for (var i = 0; i < 4; i++) _Handle(_HandleKind.edge, i, edges[i])];
    case StudioTransformMode.perspective:
      return [for (var i = 0; i < 4; i++) _Handle(_HandleKind.corner, i, corners[i])];
    case StudioTransformMode.warp:
      return [for (var i = 0; i < g.length; i++) _Handle(_HandleKind.mesh, i, g[i])];
  }
}

/// ما يُرسم فوق اللوحة ولا يُحفظ: أدلّةُ التناظر والمسطرة الدائرية، والتحديد،
/// وإطارُ العنصر العائم ومقابضُه.
class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.controller,
    required this.symmetry,
    required this.circle,
    required this.draft,
    required this.draftRect,
    required this.mode,
    required this.docPerPx,
  }) : super(repaint: controller);

  final StudioController controller;
  final StudioSymmetry symmetry;
  final bool circle;
  final List<Offset> draft;
  final bool draftRect;
  final StudioTransformMode mode;
  final double docPerPx;

  static const _violet = Color(0xFF7C3AED);

  void _dashed(Canvas canvas, Path path, double width) {
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * 2
        ..color = const Color(0xCCFFFFFF),
    );
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = _violet;
    final step = 8 * docPerPx;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += step * 2) {
        canvas.drawPath(metric.extractPath(d, math.min(d + step, metric.length)), dash);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.shortestSide / studioSize);
    final w = 1.5 * docPerPx;
    const c = Offset(studioSize / 2, studioSize / 2);
    final guide = Paint()
      ..strokeWidth = w
      ..color = const Color(0x887C3AED);
    switch (symmetry) {
      case StudioSymmetry.none:
        break;
      case StudioSymmetry.vertical:
        canvas.drawLine(const Offset(studioSize / 2, 0), const Offset(studioSize / 2, studioSize), guide);
      case StudioSymmetry.horizontal:
        canvas.drawLine(const Offset(0, studioSize / 2), const Offset(studioSize, studioSize / 2), guide);
      case StudioSymmetry.quad:
        canvas
          ..drawLine(const Offset(studioSize / 2, 0), const Offset(studioSize / 2, studioSize), guide)
          ..drawLine(const Offset(0, studioSize / 2), const Offset(studioSize, studioSize / 2), guide);
      case StudioSymmetry.radial:
        for (var k = 0; k < 3; k++) {
          final d = Offset.fromDirection(-math.pi / 2 + k * math.pi / 3, studioSize * 0.75);
          canvas.drawLine(c - d, c + d, guide);
        }
    }
    if (circle) {
      canvas
        ..drawCircle(c, 6 * docPerPx, guide..style = PaintingStyle.stroke)
        ..drawLine(c - Offset(12 * docPerPx, 0), c + Offset(12 * docPerPx, 0), guide)
        ..drawLine(c - Offset(0, 12 * docPerPx), c + Offset(0, 12 * docPerPx), guide);
    }
    final selection = controller.selection;
    if (selection != null) _dashed(canvas, Path()..addPolygon(selection, true), w);
    if (draft.length >= 2) {
      final path = Path();
      if (draftRect) {
        path.addRect(Rect.fromPoints(draft[0], draft[1]));
      } else {
        path.addPolygon(draft, false);
      }
      _dashed(canvas, path, w);
    }
    final f = controller.floating;
    if (f != null) {
      final e = f.element;
      if (mode == StudioTransformMode.warp) {
        final line = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.8
          ..color = const Color(0x997C3AED);
        for (var k = 1; k < studioMeshSide - 1; k++) {
          final t = k / (studioMeshSide - 1);
          canvas
            ..drawPath(Path()..addPolygon([for (var s = 0; s <= 12; s++) meshPoint(e.grid, s / 12, t)], false), line)
            ..drawPath(Path()..addPolygon([for (var s = 0; s <= 12; s++) meshPoint(e.grid, t, s / 12)], false), line);
        }
      }
      _dashed(canvas, studioMeshOutline(e.grid), w);
      final r = 9 * docPerPx;
      final fill = Paint()..color = Colors.white;
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * docPerPx
        ..color = _violet;
      for (final h in _studioHandles(e, mode, docPerPx)) {
        switch (h.kind) {
          case _HandleKind.rotate:
            canvas
              ..drawLine(meshPoint(e.grid, 0.5, 0), h.pos, ring)
              ..drawCircle(h.pos, r, Paint()..color = _violet)
              ..drawCircle(h.pos, r * 0.45, fill);
          case _HandleKind.edge:
            final rect = Rect.fromCenter(center: h.pos, width: r * 1.6, height: r * 1.6);
            canvas
              ..drawRect(rect, fill)
              ..drawRect(rect, ring);
          case _HandleKind.corner:
          case _HandleKind.mesh:
          case _HandleKind.move:
            canvas
              ..drawCircle(h.pos, h.kind == _HandleKind.mesh ? r * 0.75 : r, fill)
              ..drawCircle(h.pos, h.kind == _HandleKind.mesh ? r * 0.75 : r, ring);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.controller != controller ||
      old.symmetry != symmetry ||
      old.circle != circle ||
      old.draft.length != draft.length ||
      (draft.isNotEmpty && old.draft.last != draft.last) ||
      old.draftRect != draftRect ||
      old.mode != mode ||
      old.docPerPx != docPerPx;
}

/// صورةٌ مصغّرةٌ لملصق.
class _StickerThumb extends CustomPainter {
  _StickerThumb(this.sticker);

  final StudioSticker sticker;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.shortestSide / 100);
    sticker.paint(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StickerThumb old) => old.sticker.id != sticker.id;
}

/// صورةٌ مصغّرةٌ لطبقةٍ واحدة على شبكة الشفافية.
class _LayerThumb extends CustomPainter {
  _LayerThumb(this.layer);

  final StudioLayer layer;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 4;
    for (var x = 0; x < 4; x++) {
      for (var y = 0; y < 4; y++) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell),
            Paint()..color = (x + y).isEven ? const Color(0xFFFFFFFF) : const Color(0xFFE5E7EB));
      }
    }
    canvas
      ..save()
      ..scale(size.shortestSide / studioSize)
      ..saveLayer(const Rect.fromLTWH(0, 0, studioSize, studioSize), Paint())
      ..drawPicture(StudioController.pictureOf(layer))
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(_LayerThumb old) => old.layer != layer;
}

/// لوحةُ ألوانٍ دقيقة: درجةٌ وتشبّعٌ وسطوع، وشفافية، وكتابةُ الرمز السداسيّ،
/// وحفظُ اللون في «ألواني».
class _ColorPickerSheet extends StatefulWidget {
  const _ColorPickerSheet({required this.initial, required this.custom, required this.onSave});

  final Color initial;
  final List<Color> custom;
  final Future<List<Color>> Function(Color) onSave;

  @override
  State<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<_ColorPickerSheet> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late List<Color> _custom = widget.custom;
  late final TextEditingController _hex = TextEditingController(text: _hexOf(widget.initial));

  static String _hexOf(Color c) => (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  Color get _color => _hsv.toColor();

  Widget _swatchRow(String title, String key, List<Color> colors) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 92, child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
          Expanded(
            child: Wrap(spacing: 5, runSpacing: 5, children: [
              for (final (i, c) in colors.indexed)
                GestureDetector(
                  key: ValueKey('studio-picker-$key-$i'),
                  onTap: () => _set(HSVColor.fromColor(c).withAlpha(_hsv.alpha)),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 1),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.black26),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      );

  void _set(HSVColor hsv) {
    setState(() => _hsv = hsv);
    _hex.text = _hexOf(hsv.toColor());
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(key: const ValueKey('studio-picker-sheet'), mainAxisSize: MainAxisSize.min, children: [
            LayoutBuilder(builder: (context, box) {
              final w = math.min(box.maxWidth, 420.0);
              const h = 200.0;
              void pick(Offset p) => _set(_hsv
                  .withSaturation((p.dx / w).clamp(0.0, 1.0))
                  .withValue(1 - (p.dy / h).clamp(0.0, 1.0)));
              return GestureDetector(
                key: const ValueKey('studio-picker-sv'),
                onPanDown: (d) => pick(d.localPosition),
                onPanUpdate: (d) => pick(d.localPosition),
                child: SizedBox(
                  width: w,
                  height: h,
                  child: Stack(children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: LinearGradient(colors: [Colors.white, HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor()]),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), Color(0xFF000000)],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: _hsv.saturation * w - 10,
                      top: (1 - _hsv.value) * h - 10,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                      ),
                    ),
                  ]),
                ),
              );
            }),
            const SizedBox(height: 10),
            // ‏شريطُ الدرجة.
            LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth;
              void pick(Offset p) => _set(_hsv.withHue((p.dx / w).clamp(0.0, 1.0) * 359.9));
              return GestureDetector(
                key: const ValueKey('studio-picker-hue'),
                onPanDown: (d) => pick(d.localPosition),
                onPanUpdate: (d) => pick(d.localPosition),
                child: Container(
                  height: 28,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(colors: [
                      for (var h = 0; h <= 6; h++) HSVColor.fromAHSV(1, (h * 60.0) % 360, 1, 1).toColor(),
                    ]),
                  ),
                  child: Align(
                    alignment: Alignment(_hsv.hue / 180 - 1, 0),
                    child: Container(
                      width: 10,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5), border: Border.all(color: Colors.black26)),
                    ),
                  ),
                ),
              );
            }),
            const SizedBox(height: 10),
            _swatchRow(_t('درجاتُه', 'Shades'), 'shade', [
              for (var i = 0; i < 9; i++)
                HSLColor.fromColor(_color).withLightness(0.1 + 0.1 * i).toColor(),
            ]),
            _swatchRow(_t('ألوانٌ تناسبه', 'Goes well with'), 'harmony', [
              for (final shift in const [180.0, 120.0, 240.0, 30.0, -30.0])
                _hsv.withHue((_hsv.hue + shift) % 360).toColor(),
            ]),
            Row(children: [
              Text(_t('الشفافية', 'Opacity')),
              Expanded(
                child: Slider(
                  key: const ValueKey('studio-picker-alpha'),
                  min: 0.05,
                  max: 1,
                  value: _hsv.alpha.clamp(0.05, 1.0),
                  onChanged: (v) => setState(() => _hsv = _hsv.withAlpha(v)),
                ),
              ),
            ]),
            Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: _color, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.black26)),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 130,
                child: TextField(
                  key: const ValueKey('studio-picker-hex'),
                  controller: _hex,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(prefixText: '#', isDense: true, border: OutlineInputBorder()),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onChanged: (v) {
                    if (v.length != 6) return;
                    final parsed = int.tryParse(v, radix: 16);
                    if (parsed != null) setState(() => _hsv = HSVColor.fromColor(Color(0xFF000000 | parsed)).withAlpha(_hsv.alpha));
                  },
                ),
              ),
              const Spacer(),
              IconButton(
                key: const ValueKey('studio-picker-save'),
                tooltip: _t('احفظ في ألواني', 'Save to my colours'),
                onPressed: () async {
                  final kept = await widget.onSave(_color);
                  if (mounted) setState(() => _custom = kept);
                },
                icon: const Icon(Icons.bookmark_add_rounded),
              ),
            ]),
            if (_custom.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final c in _custom)
                  GestureDetector(
                    onTap: () => _set(HSVColor.fromColor(c)),
                    child: Container(width: 28, height: 28, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.black26))),
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('studio-picker-use'),
                onPressed: () => Navigator.pop(context, _color),
                child: Text(_t('استخدم هذا اللون', 'Use this colour')),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// صورةٌ مصغّرةٌ لقالبٍ في المكتبة: خطوطُه على ورقٍ أبيض.
class _TemplateThumb extends CustomPainter {
  _TemplateThumb(this.id);

  final String id;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.shortestSide / studioSize);
    StudioController.paintOp(
      canvas,
      StudioOp(kind: StudioOpKind.template, points: const [Offset.zero], color: const Color(0xFF2B2B3A), template: id),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TemplateThumb old) => old.id != id;
}

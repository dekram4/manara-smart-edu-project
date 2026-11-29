import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// زرُّ «تغيير الدرس» في رأس الواجهة: كبسولةٌ بتدرّج، وتوهّجٌ يتنفّس بهدوء يدلّ
/// عليه، وتنضغط تحت الإصبع، وتدور أيقونةُ المسار مع الضغطة.
///
/// [narrow] للشريط الضيّق: الأيقونةُ وحدها في دائرة، كما كان — كي لا يفيض الشريط.
/// و[large] زرٌّ كبيرٌ بارز (النسخة المفتوحة): تدرّجٌ ذهبيٌّ برتقاليّ، وتوهّجٌ
/// أقوى، ونبضٌ خفيف — ويبقى الافتراضيُّ كما كان.
class ChangeLessonButton extends StatefulWidget {
  const ChangeLessonButton({
    required this.label,
    required this.onPressed,
    this.narrow = false,
    this.large = false,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;
  final bool narrow;
  final bool large;

  @override
  State<ChangeLessonButton> createState() => _ChangeLessonButtonState();
}

class _ChangeLessonButtonState extends State<ChangeLessonButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool _down = false;
  int _turns = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (still) {
      _breath.stop();
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final large = widget.large && !widget.narrow;
    final from = large ? const Color(0xFFF59E0B) : const Color(0xFF0E5F6B);
    final to = large ? const Color(0xFFEA580C) : const Color(0xFF14B8A6);
    final icon = AnimatedRotation(
      turns: _turns * 0.5,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      child: Text('🎒', style: TextStyle(fontSize: large ? 30 : (widget.narrow ? 22 : 20))),
    );
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () {
          HapticFeedback.lightImpact();
          setState(() => _turns += 1);
          widget.onPressed();
        },
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: const Duration(milliseconds: 130),
          child: AnimatedBuilder(
            animation: _breath,
            builder: (context, child) {
              final glow = Curves.easeInOut.transform(_breath.value);
              final box = Container(
                padding: widget.narrow
                    ? const EdgeInsets.all(10)
                    : large
                        ? const EdgeInsets.symmetric(horizontal: 28, vertical: 14)
                        : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [from, to]),
                  borderRadius: BorderRadius.circular(widget.narrow ? 999 : (large ? 30 : 22)),
                  border: large ? Border.all(color: Colors.white, width: 2.5) : null,
                  boxShadow: [
                    BoxShadow(
                      color: to.withValues(alpha: (large ? 0.35 : 0.25) + (large ? 0.35 : 0.25) * glow),
                      blurRadius: large ? 14 + 18 * glow : 8 + 10 * glow,
                      spreadRadius: large ? 1 + glow * 4 : glow * 1.5,
                      offset: Offset(0, large ? 5 : 3),
                    ),
                  ],
                ),
                child: child,
              );
              // ‏الكبيرُ ينبض نبضاً خفيفاً مع توهّجه.
              return large ? Transform.scale(scale: 1 + 0.035 * glow, child: box) : box;
            },
            child: widget.narrow
                ? icon
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      icon,
                      SizedBox(width: large ? 10 : 6),
                      Text(
                        widget.label,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: large ? 22 : 14,
                          shadows: large ? const [Shadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 2))] : null,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

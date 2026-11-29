import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/motion.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/student_profile.dart';
import '../l10n/student_strings.dart';
import '../services/student_avatar_store.dart';
import '../services/student_content_service.dart';
import '../services/student_settings.dart';
import '../services/student_sound_service.dart';
import '../theme/student_theme.dart';
import '../widgets/portal_watermark.dart';
import '../widgets/student_experience.dart';
import '../services/demo_mode.dart';
import '../widgets/demo_lock.dart';
import '../config/edition.dart';

/// A child-friendly editor for the appearance stored with a student profile.
///
/// [creatorUrl] is optional so the local editor remains useful when a Ready
/// Player Me application subdomain has not been configured.
class StudentPersonalityScreen extends StatefulWidget {
  const StudentPersonalityScreen({
    required this.profile,
    required this.contentService,
    this.creatorUrl,
    super.key,
  });

  final StudentProfile profile;
  final StudentContentService contentService;
  final String? creatorUrl;

  @override
  State<StudentPersonalityScreen> createState() =>
      _StudentPersonalityScreenState();
}

class _StudentPersonalityScreenState extends State<StudentPersonalityScreen> {

  late Map<String, dynamic> _appearance;
  bool _loadingAppearance = true;
  bool _saving = false;

  /// The character the student has marked but not yet saved. Starts at
  /// whatever is currently in force, so opening the screen and leaving
  /// changes nothing.
  StudentAvatar _staged = StudentAvatars.selected.value;

  Future<void> _saveAvatar() async {
    StudentSoundService.instance.play(StudentSoundCue.success);
    await _chooseAvatar(_staged);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(trf('character.saved', {'label': _staged.label})),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF0E9F6E),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _appearance = Map<String, dynamic>.from(widget.profile.appearance ?? {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _loadingAppearance = false);
    });
  }


  bool get _canOpenCreator => _validCreatorUrl(widget.creatorUrl) != null;

  Future<void> _save(Map<String, dynamic> next) async {
    setState(() => _saving = true);
    try {
      await widget.contentService.saveAppearance(
        profile: widget.profile,
        appearance: next,
      );
      if (!mounted) return;
      setState(() => _appearance = Map<String, dynamic>.from(next));
      StudentSoundService.instance.play(StudentSoundCue.success);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('character.savedShort'))));
    } catch (error) {
      if (!mounted) return;
      StudentSoundService.instance.play(StudentSoundCue.warning);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('character.saveFailed', {'error': error}))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Applies the pick here and records it with the student's profile.
  ///
  /// Kept beside the shape and colour in the same `appearance` map, so one
  /// save carries everything this screen decides — and the character is
  /// waiting on the next sign-in, on this device or any other. A failed
  /// save says so: it still applies locally, but silence would promise a
  /// permanence that is not there.
  Future<void> _chooseAvatar(StudentAvatar avatar) async {
    await StudentAvatars.select(avatar);
    final next = <String, dynamic>{
      ..._appearance,
      StudentAvatars.appearanceKey: avatar.id,
    };
    try {
      await widget.contentService.saveAppearance(
        profile: widget.profile,
        appearance: next,
      );
      if (!mounted) return;
      setState(() => _appearance = next);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('character.saveFailed', {'error': error}))),
      );
    }
  }

  Future<void> _openCreator() async {
    final url = _validCreatorUrl(widget.creatorUrl);
    if (url == null) return;
    StudentSoundService.instance.playTap();
    final export = await Navigator.of(context).push<_ReadyPlayerMeExport>(
      StudentPageRoute<_ReadyPlayerMeExport>(
        builder: (_) => _ReadyPlayerMeCreatorScreen(creatorUrl: url),
      ),
    );
    if (export == null || !mounted) return;
    await _save(<String, dynamic>{
      ..._appearance,
      'readyPlayerMeAvatarUrl': export.modelUrl,
      'readyPlayerMeAvatarId': export.avatarId,
      'readyPlayerMeAvatarImageUrl': export.imageUrl,
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingAppearance) {
      // No longer const: the direction is read at build time now rather
      // than baked in, because it follows the chosen language.
      return Directionality(
        textDirection: StudentSettings.direction,
        child: Scaffold(
          backgroundColor: StudentSurface.ground(context),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: Color(0xFF9B3E68)),
                const SizedBox(height: 14),
                Text(
                  tr('character.preparing'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: StudentSurface.ink(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: StudentSettings.direction,
      child: Scaffold(
        backgroundColor: StudentSurface.ground(context),
        appBar: AppBar(
          title: Text(tr('character.title')),
          centerTitle: true,
          actions: const [StudentSoundToggle()],
        ),
        body: Stack(
          children: [
            const PortalWatermark(asset: PortalBackgrounds.personality),
            ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            StudentScreenHero(
              title: tr('character.pick'),
              subtitle: tr('character.pickHint'),
              icon: Icons.face_retouching_natural_rounded,
              colors: [Color(0xFF9B3E68), Color(0xFFE05A86)],
            ),
            const SizedBox(height: 20),
            // Tapping marks a character; the save button below is what
            // commits it. Keeping the two steps apart means a child can
            // browse the nine without their picture changing under them
            // on every tap.
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: StudentAvatars.all.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 170,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.82,
              ),
              itemBuilder: (context, index) {
                final avatar = StudentAvatars.all[index];
                // مواصفة الحركة §5.2: الشخصياتُ تظهر تباعاً (80ms بين كل
                // واحدة، 200ms لكلٍّ) بعد 60% من تحوّل الحاوية، وغيرُ
                // المختارة بنصف شفافية. الشخصياتُ نفسُها كما هي.
                return MotionStaggeredPick(
                  index: index,
                  selected: avatar.id == _staged.id,
                  startDelay: MotionDurations.morph * 0.6,
                  child: DemoLocked(
                    // ‏الزائر: شخصيتان.
                    locked: DemoMode.active && index >= DemoMode.avatars,
                    child: _AvatarTile(
                    avatar: avatar,
                    selected: avatar.id == _staged.id,
                    // Tapping a character *is* choosing it.
                    //
                    // The tap used to only stage the pick; it reached disk
                    // only if the student then found and pressed the save
                    // button underneath. A child who tapped a character and
                    // left saw it revert on the next launch, which reads as
                    // the app forgetting. It is written through immediately
                    // now — the save button below stays, because it is also
                    // what confirms a character built in the 3D creator.
                    onTap: () {
                      StudentSoundService.instance.playTap();
                      setState(() => _staged = avatar);
                      unawaited(_chooseAvatar(avatar));
                    },
                  ),
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            StudentEntrance(
              delay: const Duration(milliseconds: 200),
              child: _SaveAvatarButton(
                label: _staged.label,
                dirty: _staged.id != StudentAvatars.selected.value.id,
                onPressed: _saveAvatar,
              ),
            ),
            if (_canOpenCreator) ...[
              const SizedBox(height: 18),
              StudentEntrance(
                delay: const Duration(milliseconds: 250),
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : _openCreator,
                  icon: const Icon(Icons.view_in_ar_rounded),
                  label: Text(tr('character.design3d')),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    textStyle: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AppearancePreview extends StatefulWidget {
  const _AppearancePreview({
    required this.emoji,
    required this.color,
    required this.imageUrl,
    required this.outfit,
    required this.accessory,
    required this.motion,
    required this.level,
    required this.gems,
    required this.levelProgress,
  });

  final String emoji;
  final Color color;
  final String? imageUrl;
  final String outfit;
  final String accessory;
  final String motion;
  final int level;
  final int gems;
  final int levelProgress;

  @override
  State<_AppearancePreview> createState() => _AppearancePreviewState();
}

class _AppearancePreviewState extends State<_AppearancePreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _AppearancePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motion != widget.motion) {
      _controller
        ..duration = widget.motion == 'celebrate'
            ? const Duration(milliseconds: 700)
            : const Duration(milliseconds: 1400)
        ..repeat(reverse: true);
    }
  }

  void _playInteraction() {
    StudentSoundService.instance.playTap();
    _controller
      ..stop()
      ..forward(from: 0).whenComplete(() {
        if (mounted) _controller.repeat(reverse: true);
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = widget.imageUrl;
    return StudentPressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _playInteraction,
        child: Container(
        height: 330,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              StudentPalette.deepIndigo,
              StudentPalette.indigo,
              StudentPalette.sky,
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: widget.color.withAlpha(90),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const _GameRoomBackdrop(),
            Padding(
              padding: const EdgeInsets.only(top: 38, bottom: 62),
              child: Center(
                child: imageUrl != null
                    ? _networkAvatar(imageUrl)
                    : _animatedAvatarPreview(),
              ),
            ),
            // ‏النسخةُ المفتوحة: لا مستوى ولا جواهر.
            if (!openEditionActive)
            PositionedDirectional(
              top: 16,
              start: 16,
              child: _RoomBadge(
                icon: Icons.workspace_premium_rounded,
                label: trf('character.level', {'level': widget.level}),
                color: StudentPalette.orange,
              ),
            ),
            if (!openEditionActive)
            PositionedDirectional(
              top: 16,
              end: 16,
              child: _RoomBadge(
                icon: Icons.diamond_rounded,
                label: '${widget.gems}',
                color: StudentPalette.cyan,
              ),
            ),
            Positioned(
              right: 18,
              left: 18,
              bottom: 18,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        tr('character.progress'),
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${widget.levelProgress}%',
                        style: const TextStyle(
                          color: Color(0xFFFFE08A),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      value: widget.levelProgress / 100,
                      minHeight: 10,
                      color: StudentPalette.orange,
                      backgroundColor: const Color(0x44FFFFFF),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    tr('character.tapHero'),
                    style: TextStyle(
                      color: Color(0xFFDFF8FF),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _networkAvatar(String imageUrl) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) {
      final progress = Curves.easeInOut.transform(_controller.value);
      final offset = widget.motion == 'celebrate'
          ? -12 * progress
          : -3 * progress;
      final angle = widget.motion == 'wave'
          ? -0.035 + (0.07 * progress)
          : 0.0;
      return Transform.translate(
        offset: Offset(0, offset),
        child: Transform.rotate(angle: angle, child: child),
      );
    },
    child: Image.network(
      imageUrl,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => _animatedAvatarPreview(),
    ),
  );

  Widget _animatedAvatarPreview() => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) {
      final progress = Curves.easeInOut.transform(_controller.value);
      final translateY = widget.motion == 'celebrate'
          ? -14 * progress
          : -3 * progress;
      final angle = widget.motion == 'wave'
          ? (-0.035 + (0.07 * progress))
          : 0.0;
      return Transform.translate(
        offset: Offset(0, translateY),
        child: Transform.rotate(angle: angle, child: child),
      );
    },
    child: const Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [_SelectedAvatarPreview(size: 168)],
    ),
  );
}

/// The preview on this screen used to show a fixed illustration, which sat
/// oddly next to the nine characters the student picks from just below it —
/// two different "you" on one screen. It now previews the character the
/// student actually chose, and follows a new pick immediately.
///
/// The colour wash is deliberately gone with it: it was there to give the
/// colour choices *some* visible effect on a generic figure, and tinting
/// the student's own character only muddies it. The chosen emoji, outfit,
/// accessory and colour are all still shown as their own selected chips
/// below.
class _SelectedAvatarPreview extends StatelessWidget {
  const _SelectedAvatarPreview({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StudentAvatar>(
      valueListenable: StudentAvatars.selected,
      builder: (context, avatar, _) => SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          avatar.asset,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => Icon(
            Icons.person_rounded,
            size: size * 0.6,
            color: const Color(0xFF0B8693),
          ),
        ),
      ),
    );
  }
}

class _GameRoomBackdrop extends StatelessWidget {
  const _GameRoomBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -55,
            left: -35,
            child: Container(
              width: 170,
              height: 170,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0x3322D3EE),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x4422D3EE),
                    blurRadius: 50,
                    spreadRadius: 12,
                  ),
                ],
              ),
            ),
          ),
          const Positioned(
            top: 78,
            right: 28,
            child: Icon(
              Icons.auto_awesome_rounded,
              color: Color(0xAAFFE08A),
              size: 28,
            ),
          ),
          const Positioned(
            top: 116,
            left: 34,
            child: Icon(
              Icons.sports_esports_rounded,
              color: Color(0x887DD3FC),
              size: 38,
            ),
          ),
          Positioned(
            right: 30,
            left: 30,
            bottom: 62,
            child: Container(
              height: 14,
              decoration: BoxDecoration(
                color: const Color(0x55172554),
                borderRadius: BorderRadius.circular(50),
                boxShadow: const [
                  BoxShadow(color: Color(0x99000000), blurRadius: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomBadge extends StatelessWidget {
  const _RoomBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xCC172554),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}


class _ReadyPlayerMeCreatorScreen extends StatefulWidget {
  const _ReadyPlayerMeCreatorScreen({required this.creatorUrl});

  final Uri creatorUrl;

  @override
  State<_ReadyPlayerMeCreatorScreen> createState() =>
      _ReadyPlayerMeCreatorScreenState();
}

class _ReadyPlayerMeCreatorScreenState
    extends State<_ReadyPlayerMeCreatorScreen> {
  bool _loaded = false;
  String? _message;

  void _onMessage(List<dynamic> arguments) {
    if (arguments.isEmpty || arguments.first is! Map) return;
    final payload = Map<String, dynamic>.from(arguments.first as Map);
    if (payload['source'] != 'readyplayerme' ||
        payload['eventName'] != 'v1.avatar.exported' ||
        payload['origin'] != widget.creatorUrl.origin) {
      return;
    }
    final data = payload['data'];
    if (data is! Map) return;
    final export = _readyPlayerMeExport(data['url']?.toString());
    if (export == null) {
      setState(() => _message = tr('character.badAvatarLink'));
      return;
    }
    Navigator.of(context).pop(export);
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: StudentSettings.direction,
    child: Scaffold(
      backgroundColor: StudentSurface.ground(context),
      appBar: AppBar(
        title: Text(tr('character.designerTitle')),
        backgroundColor: const Color(0xFF17364F),
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          InAppWebView(
            initialUrlRequest: URLRequest(
              url: WebUri(_creatorWithFrameApi().toString()),
            ),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              supportMultipleWindows: false,
              javaScriptCanOpenWindowsAutomatically: false,
            ),
            onWebViewCreated: (controller) {
              controller.addJavaScriptHandler(
                handlerName: 'manaraReadyPlayerMe',
                callback: _onMessage,
              );
            },
            onLoadStop: (controller, _) async {
              await controller.evaluateJavascript(
                source: '''
                    window.addEventListener('message', function(event) {
                      var data = event.data;
                      if (typeof data === 'string') {
                        try { data = JSON.parse(data); } catch (_) { return; }
                      }
                      if (data && data.source === 'readyplayerme' &&
                          window.flutter_inappwebview) {
                        window.flutter_inappwebview.callHandler(
                           'manaraReadyPlayerMe', {
                             source: data.source,
                             eventName: data.eventName,
                             data: data.data,
                             origin: event.origin
                           });
                      }
                    });
                    window.parent.postMessage(JSON.stringify({
                      target: 'readyplayerme', type: 'subscribe',
                      eventName: 'v1.avatar.exported'
                    }), '*');
                  ''',
              );
              if (mounted) setState(() => _loaded = true);
            },
          ),
          if (!_loaded) const Center(child: CircularProgressIndicator()),
          if (_message != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF7F1D1D),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _message ?? tr('character.designFailed'),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Uri _creatorWithFrameApi() {
    final parameters =
        Map<String, String>.from(widget.creatorUrl.queryParameters)
          ..['frameApi'] = ''
          ..['source'] = 'manara';
    return widget.creatorUrl.replace(queryParameters: parameters);
  }
}

class _ReadyPlayerMeExport {
  const _ReadyPlayerMeExport({
    required this.modelUrl,
    required this.avatarId,
    required this.imageUrl,
  });

  final String modelUrl;
  final String avatarId;
  final String imageUrl;
}

Uri? _validCreatorUrl(String? value) {
  final uri = Uri.tryParse(value?.trim() ?? '');
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
      ? uri
      : null;
}

_ReadyPlayerMeExport? _readyPlayerMeExport(String? value) {
  final uri = Uri.tryParse(value?.trim() ?? '');
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.toLowerCase() != 'models.readyplayer.me' ||
      !uri.path.toLowerCase().endsWith('.glb')) {
    return null;
  }
  final filename = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
  final avatarId = filename.substring(0, filename.length - 4);
  if (!RegExp(r'^[A-Za-z0-9-]+$').hasMatch(avatarId)) return null;
  return _ReadyPlayerMeExport(
    modelUrl: uri.toString(),
    avatarId: avatarId,
    imageUrl:
        'https://models.readyplayer.me/$avatarId.png?camera=fullbody&size=512',
  );
}

/// One character in the picker. The chosen one is marked by a glowing rim
/// and a check badge rather than by a colour change alone, so the state is
/// legible to a child at a glance.
class _AvatarTile extends StatelessWidget {
  const _AvatarTile({
    required this.avatar,
    required this.selected,
    required this.onTap,
  });

  final StudentAvatar avatar;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFE05A86);
    return StudentPressScale(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: Colors.white.withValues(alpha: selected ? 0.95 : 0.72),
            border: Border.all(
              color: selected ? accent : Colors.white,
              width: selected ? 3 : 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: (selected ? accent : const Color(0xFF9B3E68))
                    .withValues(alpha: selected ? 0.38 : 0.14),
                blurRadius: selected ? 20 : 10,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Image.asset(
                        avatar.asset,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.person_rounded,
                          size: 40,
                          color: Color(0xFF9B3E68),
                        ),
                      ),
                    ),
                    if (selected)
                      const Positioned(
                        top: 0,
                        left: 0,
                        child: Icon(
                          Icons.check_circle_rounded,
                          color: accent,
                          size: 22,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  avatar.label,
                  maxLines: 1,
                  style: TextStyle(
                    color: selected ? accent : const Color(0xFF5A7286),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Commits the marked character. Prominent while there is an unsaved
/// change, and visibly settled once there is not — so the student can tell
/// whether their pick is in force without reading anything.
class _SaveAvatarButton extends StatelessWidget {
  const _SaveAvatarButton({
    required this.label,
    required this.dirty,
    required this.onPressed,
  });

  final String label;
  final bool dirty;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ledge = dirty ? const Color(0xFF7A2247) : const Color(0xFF04543A);
    final face = dirty
        ? const [Color(0xFFE05A86), Color(0xFF9B3E68)]
        : const [Color(0xFF34D399), Color(0xFF0E9F6E)];
    return StudentPressScale(
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.only(bottom: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            color: ledge,
            boxShadow: [
              BoxShadow(
                color: ledge.withValues(alpha: 0.42),
                blurRadius: 18,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: Container(
            height: 56,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: face,
              ),
              border:
                  Border.all(color: Colors.white.withValues(alpha: 0.6), width: 1.6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.26),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.7)),
                  ),
                  child: Icon(
                    dirty ? Icons.save_rounded : Icons.verified_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      dirty
                          ? tr('character.save')
                          : trf('character.current', {'label': label}),
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        shadows: [
                          Shadow(color: Color(0x55000000), blurRadius: 4),
                        ],
                      ),
                    ),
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

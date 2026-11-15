import 'package:flutter/material.dart';

import '../../core/theme/watoto_theme.dart';

/// Visual backdrop theme for story illustrations.
enum StorySceneTheme { savanna, nightSky, river }

/// Picks a fitting painted backdrop theme from a page's illustration key or text.
StorySceneTheme storySceneThemeFor(String? illustration, String narration) {
  final key = '${illustration ?? ''} $narration'.toLowerCase();
  if (key.contains('star') ||
      key.contains('moon') ||
      key.contains('night') ||
      key.contains('sleep')) {
    return StorySceneTheme.nightSky;
  }
  if (key.contains('rain') ||
      key.contains('cloud') ||
      key.contains('river') ||
      key.contains('water') ||
      key.contains('duck') ||
      key.contains('fish')) {
    return StorySceneTheme.river;
  }
  return StorySceneTheme.savanna;
}

/// Wraps a story illustration with a multi-layer savanna backdrop (drifting
/// clouds, warm sunbeams, and sparkle accents) and spring bounce on tap, making
/// every storybook page feel alive and responsive while settling cleanly.
class AnimatedStoryScene extends StatefulWidget {
  const AnimatedStoryScene({
    super.key,
    required this.child,
    this.calmMode = false,
    this.theme = StorySceneTheme.savanna,
    this.onTap,
  });

  final Widget child;
  final bool calmMode;
  final StorySceneTheme theme;
  final VoidCallback? onTap;

  @override
  State<AnimatedStoryScene> createState() => _AnimatedStorySceneState();
}

class _AnimatedStorySceneState extends State<AnimatedStoryScene>
    with TickerProviderStateMixin {
  late final AnimationController _ctl;
  late final AnimationController _breezeCtl;
  bool _sparkled = false;

  @override
  void initState() {
    super.initState();
    _ctl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _breezeCtl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (!widget.calmMode) {
      _breezeCtl.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedStoryScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != widget.child && !widget.calmMode) {
      _breezeCtl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    _breezeCtl.dispose();
    super.dispose();
  }

  void _trigger() {
    widget.onTap?.call();
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (widget.calmMode || reduce) return;
    setState(() => _sparkled = true);
    _breezeCtl.forward(from: 0);
    _ctl.forward(from: 0).then((_) {
      if (mounted) setState(() => _sparkled = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final showAmbient = !widget.calmMode && !reduce;
    return GestureDetector(
      onTap: _trigger,
      child: AnimatedBuilder(
        animation: Listenable.merge([_ctl, _breezeCtl]),
        builder: (context, child) {
          final scale = 1.0 +
              0.06 *
                  Curves.easeOut
                      .transform(1 - (_ctl.value - 0.5).abs() * 2)
                      .clamp(0.0, 1.0);
          final drift = Curves.easeOutCubic.transform(_breezeCtl.value);
          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              boxShadow: _sparkled
                  ? [
                      BoxShadow(
                        color: WatotoColors.mango.withValues(alpha: 0.35),
                        blurRadius: 18,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: CustomPaint(
                painter: _StorySceneBackdropPainter(
                  calmMode: widget.calmMode,
                  theme: widget.theme,
                ),
                child: Transform.scale(
                  scale: scale,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (showAmbient) ...[
                        Positioned(
                          top: 6,
                          left: 10 + 12 * drift,
                          child: const Opacity(
                            opacity: 0.55,
                            child: Text('☁️', style: TextStyle(fontSize: 20)),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 14 + 8 * (1 - drift),
                          child: const Opacity(
                            opacity: 0.65,
                            child: Text('🌤️', style: TextStyle(fontSize: 20)),
                          ),
                        ),
                      ],
                      child!,
                      if (_sparkled)
                        const Positioned(
                          top: 8,
                          right: 12,
                          child: Text('✨', style: TextStyle(fontSize: 24)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _StorySceneBackdropPainter extends CustomPainter {
  const _StorySceneBackdropPainter({
    required this.calmMode,
    required this.theme,
  });
  final bool calmMode;
  final StorySceneTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final topColor = switch (theme) {
      StorySceneTheme.nightSky => WatotoColors.deep.withValues(alpha: calmMode ? 0.10 : 0.20),
      StorySceneTheme.river => WatotoColors.sky.withValues(alpha: calmMode ? 0.08 : 0.18),
      StorySceneTheme.savanna =>
        calmMode ? WatotoColors.cloud : WatotoColors.sky.withValues(alpha: 0.14),
    };
    final bottomColor = switch (theme) {
      StorySceneTheme.nightSky => WatotoColors.sky.withValues(alpha: 0.10),
      StorySceneTheme.river => WatotoColors.leaf.withValues(alpha: 0.10),
      StorySceneTheme.savanna => WatotoColors.mango.withValues(alpha: 0.12),
    };
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [topColor, bottomColor],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, skyPaint);

    if (!calmMode) {
      if (theme == StorySceneTheme.nightSky) {
        // Crescent moon & stars.
        final moonCenter = Offset(size.width * 0.84, size.height * 0.20);
        canvas.drawCircle(
          moonCenter,
          size.shortestSide * 0.09,
          Paint()..color = WatotoColors.sun.withValues(alpha: 0.45),
        );
        canvas.drawCircle(
          moonCenter + Offset(size.shortestSide * 0.035, -size.shortestSide * 0.02),
          size.shortestSide * 0.075,
          Paint()..color = topColor,
        );
      } else {
        // Soft golden savanna sun glow in top-right corner.
        canvas.drawCircle(
          Offset(size.width * 0.85, size.height * 0.18),
          size.shortestSide * 0.14,
          Paint()..color = WatotoColors.sun.withValues(alpha: 0.22),
        );
      }
    }

    // Gentle rolling savanna hills or river waves at the bottom third.
    final hillPath = Path()
      ..moveTo(0, size.height * 0.78)
      ..quadraticBezierTo(
        size.width * 0.3,
        size.height * 0.66,
        size.width * 0.62,
        size.height * 0.77,
      )
      ..quadraticBezierTo(
        size.width * 0.84,
        size.height * 0.84,
        size.width,
        size.height * 0.74,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    final groundColor = switch (theme) {
      StorySceneTheme.river => WatotoColors.sky,
      StorySceneTheme.nightSky => WatotoColors.deep,
      StorySceneTheme.savanna => WatotoColors.leaf,
    };
    canvas.drawPath(
      hillPath,
      Paint()..color = groundColor.withValues(alpha: calmMode ? 0.10 : 0.18),
    );
  }

  @override
  bool shouldRepaint(covariant _StorySceneBackdropPainter oldDelegate) =>
      oldDelegate.calmMode != calmMode || oldDelegate.theme != theme;
}

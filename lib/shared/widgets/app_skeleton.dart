import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';
import 'app_surface.dart';

/// Shows placeholder shapes while content loads.
///
/// The shapes breathe softly, or stay still when animations are turned off. A
/// screen reader hears [label] once instead of a list of empty shapes.
class AppSkeleton extends StatefulWidget {
  const AppSkeleton({super.key, required this.child, this.label = 'Loading'});

  final Widget child;
  final String label;

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: AppMotion.pulse,
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 1,
    end: 0.45,
  ).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: FadeTransition(opacity: _opacity, child: widget.child),
      ),
    );
  }
}

/// One placeholder shape inside an [AppSkeleton].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.widthFactor,
    required this.height,
    this.radius = AppRadius.xs,
  }) : assert(width == null || widthFactor == null);

  /// A fixed width. Without it the shape fills [widthFactor] of its space.
  final double? width;
  final double? widthFactor;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    if (width != null) return box;
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor ?? 1,
      child: box,
    );
  }
}

/// A placeholder for one list card: an optional leading mark and text lines.
class SkeletonTile extends StatelessWidget {
  const SkeletonTile({super.key, this.leading = false, this.lines = 2});

  final bool leading;

  /// How many lines of text to suggest, including the title.
  final int lines;

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      radius: AppRadius.lg,
      child: Row(
        children: [
          if (leading) ...[
            const SkeletonBox(width: 40, height: 40, radius: AppRadius.md),
            const SizedBox(width: AppSpacing.md),
          ],
          Expanded(child: SkeletonLines(count: lines)),
        ],
      ),
    );
  }
}

/// Text placeholder: a title line, then shorter and thinner lines.
class SkeletonLines extends StatelessWidget {
  const SkeletonLines({super.key, this.count = 2});

  static const _widths = [0.55, 0.85, 0.35];

  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var line = 0; line < count; line++) ...[
          if (line > 0) const SizedBox(height: AppSpacing.sm),
          SkeletonBox(
            widthFactor: line == count - 1 && line > 0
                ? _widths.last
                : _widths[line % 2],
            height: line == 0 ? AppSpacing.md : AppSpacing.sm,
          ),
        ],
      ],
    );
  }
}

/// A full page of [SkeletonTile]s, laid out like the app's card lists.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.count = 5,
    this.leading = false,
    this.lines = 2,
    this.label = 'Loading',
  });

  final int count;
  final bool leading;
  final int lines;
  final String label;

  @override
  Widget build(BuildContext context) {
    return AppSkeleton(
      label: label,
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          for (var index = 0; index < count; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: SkeletonTile(leading: leading, lines: lines),
            ),
        ],
      ),
    );
  }
}

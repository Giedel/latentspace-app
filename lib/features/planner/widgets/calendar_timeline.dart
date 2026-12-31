import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../providers/calendar_providers.dart';
import '../utils/calendar_layout.dart';
import '../utils/planner_display.dart';

/// The hours of one day with its events. Overlapping events sit side by side.
///
/// Tapping a free hour highlights a quick-create block with top and bottom
/// handles so the user can adjust the time before opening the form. Existing
/// events also have top and bottom resize handles and can be dragged to move.
class CalendarTimeline extends StatefulWidget {
  const CalendarTimeline({
    super.key,
    required this.day,
    required this.clock,
    required this.events,
    required this.onOpen,
    required this.onCreateAt,
    this.onCreateRange,
    this.onReschedule,
  });

  final DateTime day;
  final DateTime Function() clock;
  final List<UpcomingItem> events;
  final ValueChanged<UpcomingItem> onOpen;
  final ValueChanged<DateTime> onCreateAt;

  /// Called when the user confirms a highlighted quick-create block.
  final void Function(DateTime start, DateTime end)? onCreateRange;

  /// Called after dragging or resizing an event block (snapped to 15 minutes).
  final void Function(UpcomingItem item, DateTime start, DateTime end)?
  onReschedule;

  static const _firstHour = 7;
  static const _lastHour = 21;
  static const double _hourHeight = 72;
  static const double _labelWidth = 48;

  /// An event is drawn at least as tall as a touch target.
  static const _minMinutes = 40;

  @override
  State<CalendarTimeline> createState() => _CalendarTimelineState();
}

class _CalendarTimelineState extends State<CalendarTimeline> {
  int? _draftStartMinute;
  int? _draftEndMinute;

  void _selectHour(int hour) {
    setState(() {
      _draftStartMinute = hour * 60;
      _draftEndMinute = (hour + 1) * 60;
    });
  }

  void _confirmDraft() {
    final startM = _draftStartMinute;
    final endM = _draftEndMinute;
    if (startM == null || endM == null) return;
    final day = widget.day;
    final start = DateTime(day.year, day.month, day.day, 0, startM);
    final end = DateTime(day.year, day.month, day.day, 0, endM);
    setState(() {
      _draftStartMinute = null;
      _draftEndMinute = null;
    });
    if (widget.onCreateRange case final cb?) {
      cb(start, end);
    } else {
      widget.onCreateAt(start);
    }
  }

  void _updateDraft(int startMinute, int endMinute) {
    final clampedStart = startMinute.clamp(0, 23 * 60 + 30);
    final clampedEnd = endMinute.clamp(clampedStart + 30, 24 * 60);
    setState(() {
      _draftStartMinute = clampedStart;
      _draftEndMinute = clampedEnd;
    });
  }

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final use24HourFormat = MediaQuery.alwaysUse24HourFormatOf(context);
    // Bigger text needs taller hours.
    final scale = (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(
      1.0,
      2.0,
    );
    final hourHeight = CalendarTimeline._hourHeight * scale;
    final labelWidth = CalendarTimeline._labelWidth * scale;

    final blocks = layoutTimeline(
      widget.events,
      day,
      minMinutes: CalendarTimeline._minMinutes,
    );
    var first = CalendarTimeline._firstHour;
    var last = CalendarTimeline._lastHour;
    for (final block in blocks) {
      first = math.min(first, block.startMinute ~/ 60);
      final end = math.max(
        block.endMinute,
        block.startMinute + CalendarTimeline._minMinutes,
      );
      last = math.max(last, (end / 60).ceil());
    }
    if (_draftStartMinute != null && _draftEndMinute != null) {
      first = math.min(first, _draftStartMinute! ~/ 60);
      last = math.max(last, (_draftEndMinute! / 60).ceil());
    }
    double top(int minute) => (minute / 60 - first) * hourHeight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - labelWidth;
        return SizedBox(
          height: (last - first) * hourHeight,
          child: Stack(
            children: [
              for (var hour = first; hour < last; hour++)
                Positioned(
                  top: top(hour * 60),
                  left: 0,
                  right: 0,
                  height: hourHeight,
                  child: _HourRow(
                    key: ValueKey('calendar-hour-$hour'),
                    label: plannerHourLabel(
                      hour,
                      use24HourFormat: use24HourFormat,
                    ),
                    labelWidth: labelWidth,
                    onTap: () => _selectHour(hour),
                  ),
                ),
              for (final gap in timelineGaps(blocks))
                Positioned(
                  top: top(gap.startMinute),
                  left: labelWidth,
                  right: 0,
                  height: top(gap.endMinute) - top(gap.startMinute),
                  child: IgnorePointer(
                    child: Center(
                      child: Text(
                        gap.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              for (final block in blocks)
                Positioned(
                  top: top(block.startMinute) + AppSizes.hairline,
                  left: labelWidth + width / block.columns * block.column,
                  width: width / block.columns - AppSpacing.xxs,
                  height:
                      math.max(
                            block.endMinute - block.startMinute,
                            CalendarTimeline._minMinutes,
                          ) /
                          60 *
                          hourHeight -
                      AppSpacing.xxs,
                  child: _EventBlock(
                    key: ValueKey('calendar-event-${block.item.key}'),
                    item: block.item,
                    hourHeight: hourHeight,
                    onTap: () => widget.onOpen(block.item),
                    onReschedule: widget.onReschedule == null || block.item.isBill
                        ? null
                        : (start, end) =>
                              widget.onReschedule!(block.item, start, end),
                  ),
                ),
              if (_draftStartMinute != null && _draftEndMinute != null)
                Positioned(
                  top: top(_draftStartMinute!) + AppSizes.hairline,
                  left: labelWidth,
                  width: width,
                  height:
                      math.max(
                            _draftEndMinute! - _draftStartMinute!,
                            CalendarTimeline._minMinutes,
                          ) /
                          60 *
                          hourHeight -
                      AppSpacing.xxs,
                  child: _QuickCreateBlock(
                    day: day,
                    startMinute: _draftStartMinute!,
                    endMinute: _draftEndMinute!,
                    hourHeight: hourHeight,
                    use24HourFormat: use24HourFormat,
                    onTap: _confirmDraft,
                    onDismiss: () => setState(() {
                      _draftStartMinute = null;
                      _draftEndMinute = null;
                    }),
                    onAdjust: _updateDraft,
                  ),
                ),
              _NowLine(
                day: day,
                clock: widget.clock,
                left: labelWidth,
                topOf: top,
                height: (last - first) * hourHeight,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HourRow extends StatelessWidget {
  const _HourRow({
    super.key,
    required this.label,
    required this.labelWidth,
    required this.onTap,
  });

  final String label;
  final double labelWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      label: 'Add an event at $label',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: labelWidth,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: Divider(
                height: AppSizes.hairline,
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventBlock extends StatefulWidget {
  const _EventBlock({
    super.key,
    required this.item,
    required this.hourHeight,
    required this.onTap,
    this.onReschedule,
  });

  final UpcomingItem item;
  final double hourHeight;
  final VoidCallback onTap;
  final void Function(DateTime start, DateTime end)? onReschedule;

  @override
  State<_EventBlock> createState() => _EventBlockState();
}

class _EventBlockState extends State<_EventBlock> {
  double _moveDeltaPx = 0;
  double _topResizeDeltaPx = 0;
  double _bottomResizeDeltaPx = 0;

  void _commitMove() {
    final cb = widget.onReschedule;
    final rawMinutes = (_moveDeltaPx / widget.hourHeight * 60).round();
    final snappedMinutes = (rawMinutes / 15).round() * 15;
    setState(() => _moveDeltaPx = 0);
    if (cb == null || snappedMinutes == 0) return;
    final start = widget.item.at.toLocal().add(
      Duration(minutes: snappedMinutes),
    );
    final end =
        (widget.item.endAt ?? widget.item.at.add(const Duration(hours: 1)))
            .toLocal()
            .add(Duration(minutes: snappedMinutes));
    cb(start, end);
  }

  void _commitTopResize() {
    final cb = widget.onReschedule;
    final rawMinutes = (_topResizeDeltaPx / widget.hourHeight * 60).round();
    final snappedMinutes = (rawMinutes / 15).round() * 15;
    setState(() => _topResizeDeltaPx = 0);
    if (cb == null || snappedMinutes == 0) return;
    final origStart = widget.item.at.toLocal();
    final end =
        (widget.item.endAt ?? widget.item.at.add(const Duration(hours: 1)))
            .toLocal();
    final maxStart = end.subtract(const Duration(minutes: 30));
    final candidate = origStart.add(Duration(minutes: snappedMinutes));
    cb(candidate.isAfter(maxStart) ? maxStart : candidate, end);
  }

  void _commitBottomResize() {
    final cb = widget.onReschedule;
    final rawMinutes = (_bottomResizeDeltaPx / widget.hourHeight * 60).round();
    final snappedMinutes = (rawMinutes / 15).round() * 15;
    setState(() => _bottomResizeDeltaPx = 0);
    if (cb == null || snappedMinutes == 0) return;
    final start = widget.item.at.toLocal();
    final origEnd =
        (widget.item.endAt ?? widget.item.at.add(const Duration(hours: 1)))
            .toLocal();
    final minEnd = start.add(const Duration(minutes: 30));
    final candidate = origEnd.add(Duration(minutes: snappedMinutes));
    cb(start, candidate.isBefore(minEnd) ? minEnd : candidate);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = eventColorOf(context, item.color);
    final time = plannerTimeRangeLabel(
      item.at,
      item.endAt,
      use24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final detail = [time, ?item.location].join(' · ');

    final block = Semantics(
      button: true,
      excludeSemantics: true,
      label: [
        item.title,
        time,
        if (item.location case final location?) 'at $location',
        if (item.isRecurring) 'repeats',
      ].join(', '),
      onTap: widget.onTap,
      child: Material(
        color: Color.alphaBlend(AppCategoryColors.tint(color), colors.surface),
        borderRadius: BorderRadius.circular(AppRadius.xs),
        elevation:
            _moveDeltaPx != 0 ||
                _topResizeDeltaPx != 0 ||
                _bottomResizeDeltaPx != 0
            ? 4
            : 0,
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: InkWell(
                onTap: widget.onTap,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: color, width: AppSpacing.xs),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final line = MediaQuery.textScalerOf(context)
                            .scale(AppSizes.iconMd);
                        final lines = constraints.maxHeight ~/ line;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Flexible(
                              child: Text(
                                item.title,
                                maxLines: lines > 2 ? lines - 1 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            if (lines > 1)
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      detail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                  if (item.isRecurring) ...[
                                    const SizedBox(width: AppSpacing.xs),
                                    Icon(
                                      Symbols.repeat_rounded,
                                      size: AppSizes.iconSm,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ],
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onReschedule != null) ...[
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 14,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (details) => setState(
                    () => _topResizeDeltaPx += details.delta.dy,
                  ),
                  onVerticalDragEnd: (_) => _commitTopResize(),
                  onVerticalDragCancel: () =>
                      setState(() => _topResizeDeltaPx = 0),
                  child: Center(
                    child: Container(
                      width: 28,
                      height: 3,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 14,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (details) => setState(
                    () => _bottomResizeDeltaPx += details.delta.dy,
                  ),
                  onVerticalDragEnd: (_) => _commitBottomResize(),
                  onVerticalDragCancel: () =>
                      setState(() => _bottomResizeDeltaPx = 0),
                  child: Center(
                    child: Container(
                      width: 28,
                      height: 3,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    if (widget.onReschedule == null) return block;

    return Transform.translate(
      offset: Offset(0, _moveDeltaPx),
      child: GestureDetector(
        onLongPressMoveUpdate: (details) => setState(
          () => _moveDeltaPx = details.localOffsetFromOrigin.dy,
        ),
        onLongPressEnd: (_) => _commitMove(),
        onLongPressCancel: () => setState(() => _moveDeltaPx = 0),
        child: block,
      ),
    );
  }
}

/// Highlighted quick-create block with top and bottom drag handles.
class _QuickCreateBlock extends StatefulWidget {
  const _QuickCreateBlock({
    required this.day,
    required this.startMinute,
    required this.endMinute,
    required this.hourHeight,
    required this.use24HourFormat,
    required this.onTap,
    required this.onDismiss,
    required this.onAdjust,
  });

  final DateTime day;
  final int startMinute;
  final int endMinute;
  final double hourHeight;
  final bool use24HourFormat;
  final VoidCallback onTap;
  final VoidCallback onDismiss;
  final void Function(int startMinute, int endMinute) onAdjust;

  @override
  State<_QuickCreateBlock> createState() => _QuickCreateBlockState();
}

class _QuickCreateBlockState extends State<_QuickCreateBlock> {
  double _topPx = 0;
  double _bottomPx = 0;

  void _commitTop() {
    final delta = ((_topPx / widget.hourHeight * 60) / 15).round() * 15;
    _topPx = 0;
    if (delta != 0) widget.onAdjust(widget.startMinute + delta, widget.endMinute);
  }

  void _commitBottom() {
    final delta = ((_bottomPx / widget.hourHeight * 60) / 15).round() * 15;
    _bottomPx = 0;
    if (delta != 0) widget.onAdjust(widget.startMinute, widget.endMinute + delta);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final start = DateTime(
      widget.day.year,
      widget.day.month,
      widget.day.day,
      0,
      widget.startMinute,
    );
    final end = DateTime(
      widget.day.year,
      widget.day.month,
      widget.day.day,
      0,
      widget.endMinute,
    );
    final time = plannerTimeRangeLabel(
      start,
      end,
      use24HourFormat: widget.use24HourFormat,
    );

    return Material(
      color: colors.primaryContainer.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(AppRadius.xs),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: InkWell(
              onTap: widget.onTap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.primary, width: 1.5),
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'New event · $time',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: 'Cancel',
                        onPressed: widget.onDismiss,
                        icon: Icon(
                          Symbols.close_rounded,
                          size: 16,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 14,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => _topPx += d.delta.dy,
              onVerticalDragEnd: (_) => _commitTop(),
              onVerticalDragCancel: () => _topPx = 0,
              child: Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 14,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => _bottomPx += d.delta.dy,
              onVerticalDragEnd: (_) => _commitBottom(),
              onVerticalDragCancel: () => _bottomPx = 0,
              child: Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A line at the current time, moved every minute.
class _NowLine extends StatefulWidget {
  const _NowLine({
    required this.day,
    required this.clock,
    required this.left,
    required this.topOf,
    required this.height,
  });

  final DateTime day;
  final DateTime Function() clock;
  final double left;
  final double Function(int minute) topOf;
  final double height;

  @override
  State<_NowLine> createState() => _NowLineState();
}

class _NowLineState extends State<_NowLine> {
  late final Timer _timer = Timer.periodic(
    const Duration(minutes: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _timer;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  /// Late in the day the current hour is far down, so the view opens there.
  void _reveal() {
    final box = mounted ? context.findRenderObject() : null;
    final position = Scrollable.maybeOf(context)?.position;
    if (!_isShown || box == null || position == null) return;
    double offset(double place) =>
        RenderAbstractViewport.of(box).getOffsetToReveal(box, place).offset;
    // Whole days and to-dos on top stay in view as long as this hour does too.
    if (offset(0.7) > position.pixels) {
      position.jumpTo(offset(0.3).clamp(0, position.maxScrollExtent));
    }
  }

  double get _top {
    final now = widget.clock().toLocal();
    return widget.topOf(now.hour * 60 + now.minute);
  }

  bool get _isShown =>
      calendarDay(widget.clock()) == widget.day &&
      _top >= 0 &&
      _top <= widget.height;

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isShown) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.error;
    return Positioned(
      key: const ValueKey('calendar-now'),
      top: _top - AppSpacing.xs,
      left: widget.left - AppSpacing.xs,
      right: 0,
      height: AppSpacing.sm,
      child: IgnorePointer(
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: AppSpacing.sm),
            ),
            Expanded(
              child: Divider(
                height: AppSpacing.xxs,
                thickness: AppSpacing.xxs,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

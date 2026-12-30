import 'dart:async';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';

/// Lets an open detail hold on to unsaved work.
///
/// The page owns it and asks [canLeave] before showing something else. The
/// detail registers itself with [guard] and keeps [blocksLeaving] up to date.
class DetailPaneController {
  /// Whether leaving now would lose work or interrupt a running action.
  final ValueNotifier<bool> blocksLeaving = ValueNotifier(false);
  Future<bool> Function()? _confirm;

  void guard(Future<bool> Function() confirm) => _confirm = confirm;

  Future<bool> canLeave() async =>
      !blocksLeaving.value || (await _confirm?.call() ?? true);

  /// Forgets the current detail. Call it whenever the detail changes.
  void reset() {
    _confirm = null;
    blocksLeaving.value = false;
  }

  void dispose() => blocksLeaving.dispose();
}

/// What a detail page can learn about the [TwoPaneLayout] that shows it.
class DetailPane extends InheritedWidget {
  const DetailPane({
    super.key,
    required this.controller,
    required this.isWide,
    required this.messenger,
    required this.onClose,
    required super.child,
  });

  final DetailPaneController controller;

  /// Whether the detail sits beside its list instead of covering it.
  final bool isWide;

  /// Shows messages that stay visible after the detail has closed.
  final ScaffoldMessengerState messenger;

  /// Closes the detail without asking.
  final VoidCallback onClose;

  /// Null when the page was opened as a route of its own.
  static DetailPane? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DetailPane>();

  /// The close or back button for the detail's app bar, or null outside a
  /// pane, where the app bar adds its own.
  static Widget? leadingOf(BuildContext context) {
    final pane = maybeOf(context);
    if (pane == null) return null;
    Future<void> close() async {
      if (await pane.controller.canLeave()) pane.onClose();
    }

    return pane.isWide
        ? IconButton(
            key: const ValueKey('detail-pane-close'),
            tooltip: 'Close',
            onPressed: close,
            icon: const Icon(Symbols.close_rounded),
          )
        : BackButton(onPressed: close);
  }

  @override
  bool updateShouldNotify(DetailPane oldWidget) =>
      isWide != oldWidget.isWide || controller != oldWidget.controller;
}

/// Tells a [TwoPaneLayout] whether its page is the one on screen.
///
/// Tabs stay alive while hidden, and a hidden page must not cover the others.
class PaneVisibility extends InheritedWidget {
  const PaneVisibility({
    super.key,
    required this.isVisible,
    required super.child,
  });

  final bool isVisible;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneVisibility>()?.isVisible ??
      true;

  @override
  bool updateShouldNotify(PaneVisibility oldWidget) =>
      isVisible != oldWidget.isVisible;
}

/// A list with the selected item beside it on wide windows, or over it on
/// narrow ones.
///
/// Resizing moves the same detail between the two places, so the selected
/// item, its scroll position and unsaved text stay as they are.
class TwoPaneLayout extends StatefulWidget {
  const TwoPaneLayout({
    super.key,
    required this.controller,
    required this.list,
    required this.detail,
    required this.placeholder,
    required this.onCloseDetail,
    this.isListWide = false,
  });

  final DetailPaneController controller;
  final Widget list;

  /// Gives [list] the free space and the detail a fixed width, for a list that
  /// is the page itself, such as a calendar.
  final bool isListWide;

  /// The selected item, or null when nothing is selected. Give each item its
  /// own key, so one item's state is not reused for the next.
  final Widget? detail;

  /// Fills the detail side of a wide window while nothing is selected.
  final Widget placeholder;
  final VoidCallback onCloseDetail;

  /// Whether the window has room for both.
  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= AppBreakpoints.wide;

  @override
  State<TwoPaneLayout> createState() => _TwoPaneLayoutState();
}

class _TwoPaneLayoutState extends State<TwoPaneLayout>
    with SingleTickerProviderStateMixin {
  // Global keys let the same elements move when the layout changes.
  final GlobalKey _listKey = GlobalKey();
  final GlobalKey _detailKey = GlobalKey();

  // Always showing, with an empty child when nothing should cover the page.
  final OverlayPortalController _portal = OverlayPortalController()..show();
  late final AnimationController _cover = AnimationController(vsync: this);

  /// The detail that is still sliding away after it was closed.
  Widget? _leaving;

  @override
  void initState() {
    super.initState();
    if (widget.detail != null) _cover.value = 1;
    _cover.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) {
        setState(() => _leaving = null);
      } else if (status == AnimationStatus.completed) {
        setState(() {});
      }
    });
  }

  @override
  void didUpdateWidget(TwoPaneLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    final opened = oldWidget.detail == null && widget.detail != null;
    final closed = oldWidget.detail != null && widget.detail == null;
    if (!opened && !closed) return;
    final animate =
        !TwoPaneLayout.isWide(context) &&
        !MediaQuery.disableAnimationsOf(context);
    if (opened) {
      _leaving = null;
      animate
          ? _cover.animateTo(1, duration: AppMotion.base)
          : _cover.value = 1;
    } else if (animate) {
      _leaving = oldWidget.detail;
      _cover.animateBack(0, duration: AppMotion.fast);
    } else {
      _leaving = null;
      _cover.value = 0;
    }
  }

  @override
  void dispose() {
    _cover.dispose();
    super.dispose();
  }

  Future<void> _onBack() async {
    if (await widget.controller.canLeave() && mounted) widget.onCloseDetail();
  }

  @override
  Widget build(BuildContext context) {
    final isWide = TwoPaneLayout.isWide(context);
    final isVisible = PaneVisibility.of(context);
    final isOpen = widget.detail != null;
    final shown = widget.detail ?? (isWide ? null : _leaving);
    final detail = shown == null
        ? null
        : DetailPane(
            controller: widget.controller,
            isWide: isWide,
            messenger: ScaffoldMessenger.of(context),
            onClose: widget.onCloseDetail,
            child: KeyedSubtree(key: _detailKey, child: shown),
          );
    final list = KeyedSubtree(key: _listKey, child: widget.list);

    return ValueListenableBuilder(
      valueListenable: widget.controller.blocksLeaving,
      builder: (context, blocks, child) => PopScope(
        canPop: !isVisible || !isOpen || (isWide && !blocks),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && isVisible && isOpen) unawaited(_onBack());
        },
        child: child!,
      ),
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (_) => detail == null || isWide
            ? const SizedBox.shrink()
            : Offstage(offstage: !isVisible, child: _overPage(detail)),
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.isListWide)
                    Expanded(child: list)
                  else
                    SizedBox(width: AppSizes.listPaneWidth, child: list),
                  const VerticalDivider(
                    width: AppSizes.hairline,
                    indent: AppSpacing.xl,
                    endIndent: AppSpacing.xl,
                  ),
                  if (widget.isListWide)
                    SizedBox(
                      width: AppSizes.listPaneWidth,
                      child: _pane(context, detail),
                    )
                  else
                    Expanded(child: _pane(context, detail)),
                ],
              )
            : Offstage(offstage: isOpen && _cover.isCompleted, child: list),
      ),
    );
  }

  /// The detail beside the list, on the page's own background.
  Widget _pane(BuildContext context, Widget? detail) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        appBarTheme: theme.appBarTheme.copyWith(
          backgroundColor: Colors.transparent,
        ),
      ),
      child:
          detail ??
          Center(child: SingleChildScrollView(child: widget.placeholder)),
    );
  }

  /// The detail over the whole window, like a page of its own.
  Widget _overPage(Widget detail) {
    final position = CurvedAnimation(parent: _cover, curve: AppMotion.entrance);
    return IgnorePointer(
      ignoring: widget.detail == null,
      child: BlockSemantics(
        child: FadeTransition(
          opacity: position,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(position),
            // The page around this one has already used up the keyboard and
            // status bar insets, so they are read from the window again.
            child: MediaQuery.fromView(
              view: View.of(context),
              child: ScaffoldMessenger(child: detail),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/scheduling_errors.dart';
import '../../../core/scheduling/scheduling_service.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/discard_dialog.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../models/planner_item.dart';
import '../providers/planner_providers.dart';
import '../utils/planner_display.dart';
import 'planner_date_time_field.dart';
import 'planner_item_fields.dart';

/// Creates or edits one event, reminder or to-do.
///
/// All writes go through [PlannerController]; failures become one safe
/// sentence, never a raw exception.
class PlannerItemSheet extends ConsumerStatefulWidget {
  const PlannerItemSheet({super.key, this.draft});

  /// Null creates a new item; otherwise the item to edit.
  final PlannerDraft? draft;

  @override
  ConsumerState<PlannerItemSheet> createState() => _PlannerItemSheetState();
}

class _PlannerItemSheetState extends ConsumerState<PlannerItemSheet> {
  late UpcomingKind _kind;
  late final TextEditingController _title;
  DateTime? _at;
  DateTime? _endAt;
  String? _recurrenceRule;
  String? _error;
  bool _saving = false;

  /// A to-do due date was changed, so a null value now means "clear it".
  bool _dueAtChanged = false;

  /// Set when the form sits in a pane instead of a sheet.
  DetailPane? _pane;

  PlannerDraft? get _draft => widget.draft;

  bool get _isEditing => _draft?.isEditing ?? false;

  bool get _isEvent => _kind == UpcomingKind.event;

  bool get _hasParent => _draft?.parentTitle != null;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    _kind = draft?.kind ?? UpcomingKind.todo;
    _title = TextEditingController(text: draft?.title ?? '');
    _at = draft?.at;
    _endAt = draft?.endAt;
    _recurrenceRule = draft?.recurrenceRule;
    _title.addListener(_reportToPane);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pane = DetailPane.maybeOf(context)?..controller.guard(_confirmLeave);
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _reportToPane();
  }

  bool get _hasUnsavedChanges {
    final draft = _draft;
    if (draft == null) return _title.text.trim().isNotEmpty;
    return _title.text != draft.title ||
        _at != draft.at ||
        _endAt != draft.endAt;
  }

  void _reportToPane() =>
      _pane?.controller.blocksLeaving.value = _saving || _hasUnsavedChanges;

  Future<bool> _confirmLeave() async =>
      !_saving && await confirmDiscard(context, keyPrefix: 'planner');

  Future<void> _requestClose() async {
    final pane = _pane;
    if (pane == null) {
      await Navigator.of(context).maybePop();
    } else if (await pane.controller.canLeave()) {
      pane.onClose();
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// The next full hour, the default instant for a new timed item.
  DateTime _nextHour() {
    final now = ref.read(plannerClockProvider)();
    return DateTime(now.year, now.month, now.day, now.hour + 1);
  }

  void _selectKind(UpcomingKind kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      _error = null;
      _recurrenceRule = null;
      switch (kind) {
        case UpcomingKind.event:
          _at = _nextHour();
          _endAt = _at!.add(const Duration(hours: 1));
        case UpcomingKind.reminder:
          _at = _nextHour();
          _endAt = null;
        case UpcomingKind.todo:
          _at = null;
          _endAt = null;
      }
    });
  }

  void _setStart(DateTime? value) {
    setState(() {
      _error = null;
      _dueAtChanged = true;
      _at = value;
      if (_isEvent && value != null) {
        final end = _endAt;
        if (end == null || end.isBefore(value)) {
          _endAt = value.add(const Duration(hours: 1));
        }
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;

    final title = _title.text.trim();
    if (title.isEmpty && !(_kind == UpcomingKind.reminder && _hasParent)) {
      setState(() => _error = 'Give it a title.');
      return;
    }
    if (_kind != UpcomingKind.todo && _at == null) {
      setState(() => _error = 'Choose when it should happen.');
      return;
    }
    final rangeError = _isEvent ? plannerEventRangeError(_at, _endAt) : null;
    if (rangeError != null) {
      setState(() => _error = rangeError);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final draft = PlannerDraft(
      kind: _kind,
      id: _draft?.id,
      title: title,
      at: _at,
      endAt: _isEvent ? (_endAt ?? _at) : null,
      recurrenceRule: _isEditing ? null : _recurrenceRule,
      parentTitle: _draft?.parentTitle,
      clearDueAt:
          _isEditing &&
          _kind == UpcomingKind.todo &&
          _dueAtChanged &&
          _at == null,
    );

    try {
      final alert = await ref.read(plannerControllerProvider).save(draft);
      if (!mounted) return;
      final notice = plannerAlertNotice(alert);
      if (notice != null) {
        (_pane?.messenger ?? ScaffoldMessenger.of(context)).showSnackBar(
          SnackBar(content: Text(notice)),
        );
      }
      final pane = _pane;
      pane == null ? Navigator.of(context).pop() : pane.onClose();
    } on PastReminderException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'That time has already passed. Choose a later one.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'This item could not be saved. Your changes were not applied.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parentTitle = _draft?.parentTitle;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    !_isEditing
                        ? 'New item'
                        : _recurrenceRule != null
                        ? 'Edit series'
                        : 'Edit item',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: _saving ? null : _requestClose,
                  icon: const Icon(Symbols.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!_isEditing) ...[
              PlannerTypeSelector(selected: _kind, onSelected: _selectKind),
              const SizedBox(height: AppSpacing.md),
            ],
            if (parentTitle != null) ...[
              PlannerParentContext(title: parentTitle),
              const SizedBox(height: AppSpacing.sm),
            ],
            TextField(
              key: const ValueKey('planner-title-field'),
              controller: _title,
              enabled: !_saving,
              autofocus: !_isEditing,
              maxLength: SchedulingService.maxTitleLength,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'Title',
                hintText: _kind == UpcomingKind.reminder && _hasParent
                    ? parentTitle
                    : null,
                counterText: '',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ..._timeFields(),
            if (!_isEditing && _isEvent) ...[
              PlannerRepeatPicker(
                value: _recurrenceRule,
                onChanged: _saving
                    ? (_) {}
                    : (value) => setState(() => _recurrenceRule = value),
              ),
              const SizedBox(height: AppSpacing.md),
            ] else if (_isEditing && _recurrenceRule != null) ...[
              Text(
                plannerRepeatLabel(_recurrenceRule!),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Changes apply to the whole series.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (_error != null) ...[
              PlannerFormError(message: _error!),
              const SizedBox(height: AppSpacing.md),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : _requestClose,
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('planner-save'),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: AppSizes.iconSm,
                            height: AppSizes.iconSm,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _timeFields() {
    if (_isEvent) {
      return [
        PlannerDateTimeField(
          key: const ValueKey('planner-start-field'),
          label: 'Starts',
          value: _at,
          onChanged: _setStart,
        ),
        const SizedBox(height: AppSpacing.md),
        PlannerDateTimeField(
          key: const ValueKey('planner-end-field'),
          label: 'Ends',
          value: _endAt,
          onChanged: (value) => setState(() => _endAt = value),
        ),
        const SizedBox(height: AppSpacing.md),
      ];
    }
    if (_kind == UpcomingKind.reminder) {
      return [
        PlannerDateTimeField(
          key: const ValueKey('planner-start-field'),
          label: 'Remind me at',
          value: _at,
          onChanged: _setStart,
        ),
        const SizedBox(height: AppSpacing.md),
      ];
    }
    return [
      PlannerDateTimeField(
        key: const ValueKey('planner-start-field'),
        label: 'Due date',
        value: _at,
        hint: 'No due date',
        allowClear: true,
        onChanged: _setStart,
      ),
      const SizedBox(height: AppSpacing.md),
    ];
  }
}

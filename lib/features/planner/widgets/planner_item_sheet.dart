import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart' show Note;
import '../../../core/scheduling/event_details.dart';
import '../../../core/scheduling/scheduling_errors.dart';
import '../../../core/scheduling/scheduling_service.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/discard_dialog.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../library/providers/library_providers.dart';
import '../models/planner_item.dart';
import '../providers/planner_providers.dart';
import '../providers/reminder_note_links_provider.dart';
import '../utils/calendar_layout.dart';
import '../utils/planner_display.dart';
import 'planner_date_time_field.dart';
import 'planner_event_fields.dart';
import 'planner_list_picker.dart';
import 'planner_item_fields.dart';

/// Creates or edits one event, reminder or to-do.
///
/// All writes go through [PlannerController]; failures become one safe
/// sentence, never a raw exception.
class PlannerItemSheet extends ConsumerStatefulWidget {
  const PlannerItemSheet({super.key, this.draft, this.onDelete});

  /// Null creates a new item; otherwise the item to edit.
  final PlannerDraft? draft;

  /// Asks and deletes the item. True means it is gone and the form can close.
  final Future<bool> Function()? onDelete;

  @override
  ConsumerState<PlannerItemSheet> createState() => _PlannerItemSheetState();
}

class _PlannerItemSheetState extends ConsumerState<PlannerItemSheet> {
  late UpcomingKind _kind;
  late final TextEditingController _title;
  late final TextEditingController _location;
  DateTime? _at;
  DateTime? _endAt;
  String? _recurrenceRule;
  bool _allDay = false;
  EventColor? _color;
  Duration? _reminderLead;
  String? _listId;
  String? _linkedNoteId;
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
    _location = TextEditingController(text: draft?.location ?? '');
    _allDay = draft?.allDay ?? false;
    _color = draft?.color;
    _reminderLead = draft?.reminderLead;
    _listId = draft?.listId;
    if (draft?.id case final id?) {
      final key = '${draft!.kind.name}:$id';
      _linkedNoteId = ref.read(reminderNoteLinksProvider)[key];
    }
    _title.addListener(_reportToPane);
    _location.addListener(_reportToPane);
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
    if (draft == null) {
      return _title.text.trim().isNotEmpty || _location.text.trim().isNotEmpty;
    }
    return _title.text != draft.title ||
        _location.text != (draft.location ?? '') ||
        _allDay != draft.allDay ||
        _color != draft.color ||
        _reminderLead != draft.reminderLead ||
        _listId != draft.listId ||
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
    _location.dispose();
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
      _allDay = false;
      _reminderLead = null;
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
          _endAt = _allDay ? value : value.add(const Duration(hours: 1));
        }
      }
    });
  }

  void _setAllDay(bool allDay) {
    setState(() {
      _error = null;
      _allDay = allDay;
      final start = _at ?? _nextHour();
      final end = _endAt ?? start;
      if (allDay) {
        _at = calendarDay(start);
        _endAt = calendarDay(end);
      } else {
        final hour = _nextHour().hour;
        _at = DateTime(start.year, start.month, start.day, hour);
        _endAt = DateTime(end.year, end.month, end.day, hour + 1);
      }
      final lead = _reminderLead;
      if (lead != null && !plannerLeadOptions(allDay: allDay).contains(lead)) {
        _reminderLead = Duration.zero;
      }
    });
  }

  Future<void> _delete() async {
    final delete = widget.onDelete;
    if (delete == null || _saving) return;
    if (!await delete() || !mounted) return;
    final pane = _pane;
    pane == null ? Navigator.of(context).pop() : pane.onClose();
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
    final rangeError = !_isEvent
        ? null
        : _allDay
        ? (_endAt!.isBefore(_at!)
              ? 'The last day must not be before the first day.'
              : null)
        : plannerEventRangeError(_at, _endAt);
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
      allDay: _allDay,
      location: _isEvent && _location.text.trim().isNotEmpty
          ? _location.text.trim()
          : null,
      color: _isEvent ? _color : null,
      reminderLead: _isEvent ? _reminderLead : null,
      isReminderChanged:
          _isEvent && (!_isEditing || _reminderLead != _draft?.reminderLead),
      listId: _kind == UpcomingKind.todo ? _listId : null,
      isListChanged: _kind == UpcomingKind.todo && _listId != _draft?.listId,
    );

    try {
      final result = await ref
          .read(plannerControllerProvider)
          .saveWithId(draft);
      if (_kind != UpcomingKind.event && result.id != null) {
        final key = '${_kind.name}:${result.id}';
        await ref
            .read(reminderNoteLinksProvider.notifier)
            .setLink(key, _linkedNoteId);
      }
      if (!mounted) return;
      final notice = plannerAlertNotice(result.alert);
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
        _error = _isEvent
            ? 'The time for this reminder has already passed. Choose another '
                  'one or no reminder.'
            : 'That time has already passed. Choose a later one.';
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
                if (_isEditing && widget.onDelete != null)
                  IconButton(
                    key: const ValueKey('planner-form-delete'),
                    tooltip: 'Delete',
                    onPressed: _saving ? null : _delete,
                    icon: const Icon(Symbols.delete_rounded),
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
            if (_isEvent) ..._eventFields(),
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

  List<Widget> _eventFields() => [
    TextField(
      key: const ValueKey('planner-location-field'),
      controller: _location,
      enabled: !_saving,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(
        labelText: 'Location (optional)',
        prefixIcon: Icon(Symbols.location_on_rounded),
      ),
    ),
    const SizedBox(height: AppSpacing.md),
    PlannerLeadPicker(
      value: _reminderLead,
      allDay: _allDay,
      onChanged: _saving
          ? null
          : (lead) => setState(() => _reminderLead = lead),
    ),
    const SizedBox(height: AppSpacing.md),
    PlannerColorPicker(
      value: _color,
      onChanged: _saving ? null : (color) => setState(() => _color = color),
    ),
    const SizedBox(height: AppSpacing.md),
  ];

  List<Widget> _timeFields() {
    if (_isEvent) {
      return [
        SwitchListTile(
          key: const ValueKey('planner-all-day'),
          contentPadding: EdgeInsets.zero,
          title: const Text('All day'),
          value: _allDay,
          onChanged: _saving ? null : _setAllDay,
        ),
        PlannerDateTimeField(
          key: const ValueKey('planner-start-field'),
          label: _allDay ? 'First day' : 'Starts',
          isDateOnly: _allDay,
          value: _at,
          onChanged: _setStart,
        ),
        const SizedBox(height: AppSpacing.md),
        PlannerDateTimeField(
          key: const ValueKey('planner-end-field'),
          label: _allDay ? 'Last day' : 'Ends',
          isDateOnly: _allDay,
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
        _checklistNotePicker(),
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
      PlannerListPicker(
        value: _listId,
        onChanged: _saving ? null : (id) => setState(() => _listId = id),
      ),
      const SizedBox(height: AppSpacing.md),
      _checklistNotePicker(),
      const SizedBox(height: AppSpacing.md),
    ];
  }

  Widget _checklistNotePicker() {
    final notes = ref.watch(activeNotesProvider).value ?? const <Note>[];
    final checklistNotes = [
      for (final note in notes)
        if (ReminderNoteLinksController.checklistProgress(note).total > 0) note,
    ];
    final options = checklistNotes.isNotEmpty ? checklistNotes : notes;
    final hasSelected =
        _linkedNoteId != null &&
        options.any((note) => note.id == _linkedNoteId);

    return DropdownButtonFormField<String>(
      key: const ValueKey('planner-linked-note'),
      initialValue: hasSelected ? _linkedNoteId : '',
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Checklist note (optional)',
        helperText: 'Auto-completes when all checkboxes are done',
        prefixIcon: Icon(Symbols.checklist_rounded),
      ),
      items: [
        const DropdownMenuItem(value: '', child: Text('None')),
        for (final note in options)
          DropdownMenuItem(
            value: note.id,
            child: Text(note.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _saving
          ? null
          : (value) => setState(
              () => _linkedNoteId = (value == null || value.isEmpty)
                  ? null
                  : value,
            ),
    );
  }
}

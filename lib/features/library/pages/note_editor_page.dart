import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/notes/notes_service.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/discard_dialog.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../providers/library_providers.dart';
import '../utils/note_display.dart';

/// Creates a new note, or edits and deletes an existing one.
///
/// All writes go through [NotesLibraryController], never the database.
class NoteEditorPage extends ConsumerWidget {
  const NoteEditorPage({super.key, this.noteId, this.onSaved});

  /// Null creates a note; otherwise the active note to edit.
  final String? noteId;

  /// Decides what a pane shows after saving. A route of its own just closes.
  final ValueChanged<Note>? onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = noteId;
    if (id == null) {
      return _NoteEditor(note: null, onSaved: onSaved);
    }

    final note = ref.watch(noteByIdProvider(id));
    return note.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => const _EditorFrame(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.xl),
          child: AppSkeleton(
            label: 'Loading note',
            child: SkeletonLines(count: 3),
          ),
        ),
      ),
      error: (_, _) => _EditorFrame(
        child: EmptyState(
          icon: Symbols.error_rounded,
          title: 'This note could not be opened',
          message:
              'Something went wrong while loading the note. It was not '
              'changed.',
          action: TextButton(
            onPressed: () => ref.invalidate(noteByIdProvider(id)),
            child: const Text('Try again'),
          ),
        ),
      ),
      data: (note) => note == null
          ? const _EditorFrame(
              child: EmptyState(
                icon: Symbols.note_stack_rounded,
                title: 'Note not found',
                message: 'It may have been deleted from your notes.',
              ),
            )
          : _NoteEditor(note: note, onSaved: onSaved),
    );
  }
}

/// Plain editor frame used while the note is loading or unavailable.
class _EditorFrame extends StatelessWidget {
  const _EditorFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: DetailPane.leadingOf(context),
        title: const Text('Note'),
      ),
      body: Center(child: child),
    );
  }
}

class _NoteEditor extends ConsumerStatefulWidget {
  const _NoteEditor({required this.note, required this.onSaved});

  final Note? note;
  final ValueChanged<Note>? onSaved;

  @override
  ConsumerState<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<_NoteEditor> {
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  bool _saving = false;
  bool _deleting = false;
  String? _error;

  /// The stored note that the text is compared with.
  Note? _stored;
  DetailPane? _pane;

  bool get _isEditing => widget.note != null;

  bool get _busy => _saving || _deleting;

  @override
  void initState() {
    super.initState();
    _stored = widget.note;
    _titleController = TextEditingController(text: widget.note?.title ?? '');
    _contentController = TextEditingController(
      text: widget.note?.content ?? '',
    );
    _titleController.addListener(_reportToPane);
    _contentController.addListener(_reportToPane);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pane = DetailPane.maybeOf(context)?..controller.guard(_confirmLeave);
  }

  /// Shows a change made elsewhere, unless the user has typed something.
  @override
  void didUpdateWidget(_NoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final note = widget.note;
    if (note == null || note == _stored) return;
    if (_blocksLeaving) return;
    _stored = note;
    // After this frame, because the fields may not change while it builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showText(note);
    });
  }

  void _showText(Note note) {
    if (_titleController.text != note.title) _titleController.text = note.title;
    if (_contentController.text != note.content) {
      _contentController.text = note.content;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  bool get _hasUnsavedChanges =>
      _titleController.text != (_stored?.title ?? '') ||
      _contentController.text != (_stored?.content ?? '');

  bool get _blocksLeaving => _busy || _hasUnsavedChanges;

  /// Asks before closing would drop text the user typed.
  Future<bool> _confirmLeave() async =>
      !_busy && await confirmDiscard(context, keyPrefix: 'note');

  Future<void> _confirmDiscard() async {
    if (await _confirmLeave() && mounted) Navigator.of(context).pop();
  }

  /// Leaves after the note was deleted, or saved in a page of its own.
  void _close() {
    final pane = _pane;
    pane == null ? Navigator.of(context).pop() : pane.onClose();
  }

  void _reportToPane() =>
      _pane?.controller.blocksLeaving.value = _blocksLeaving;

  Future<void> _save() async {
    if (_busy) return;

    final title = _titleController.text.trim();
    final content = _contentController.text;
    final derivedTitle = NotesService.titleFromContent(content);

    if (title.isEmpty && derivedTitle.isEmpty) {
      setState(() => _error = 'Add a title or start the note with some text.');
      return;
    }
    if (title.length > NotesService.maxTitleLength) {
      setState(
        () => _error =
            'Keep the title to ${NotesService.maxTitleLength} characters or '
            'fewer.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    _reportToPane();

    try {
      final controller = ref.read(notesLibraryControllerProvider);
      final note = widget.note;
      final Note saved;
      if (note == null) {
        saved = await controller.createNote(
          title: title.isEmpty ? null : title,
          content: content,
        );
      } else {
        saved = await controller.updateNote(
          note.id,
          title: title.isEmpty ? derivedTitle : title,
          // Leaving it out keeps the formatting.
          content: content == _stored?.content ? null : content,
        );
      }
      if (!mounted) return;
      final onSaved = widget.onSaved;
      if (_pane == null || onSaved == null) return _close();
      setState(() {
        _saving = false;
        _stored = saved;
      });
      _showText(saved);
      _reportToPane();
      onSaved(saved);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'The note could not be saved. Your text is still here.';
      });
      _reportToPane();
    }
  }

  Future<void> _confirmDelete() async {
    final note = widget.note;
    if (note == null || _busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('"${note.title}" will be removed from your notes.'),
        actions: [
          TextButton(
            key: const ValueKey('note-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('note-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _error = null;
    });
    _reportToPane();

    try {
      await ref.read(notesLibraryControllerProvider).deleteNote(note.id);
      unawaited(AppHaptics.deleted());
      if (mounted) _close();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = 'The note could not be deleted. Nothing was removed.';
      });
      _reportToPane();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = widget.note;

    return ListenableBuilder(
      listenable: Listenable.merge([_titleController, _contentController]),
      builder: (context, child) => PopScope(
        // In a pane, the layout around it handles Back.
        canPop: _pane != null || !_blocksLeaving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _pane == null) _confirmDiscard();
        },
        child: child!,
      ),
      child: Scaffold(
        appBar: AppBar(
          leading: DetailPane.leadingOf(context),
          title: Text(_isEditing ? 'Edit note' : 'New note'),
          actions: [
            if (note != null)
              IconButton(
                key: const ValueKey('note-delete'),
                tooltip: 'Delete note',
                onPressed: _busy ? null : _confirmDelete,
                icon: const Icon(Symbols.delete_outline_rounded),
              ),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.md),
              child: FilledButton(
                key: const ValueKey('note-save'),
                onPressed: _busy ? null : _save,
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
        body: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.lg,
            AppSpacing.xl,
            AppSpacing.xxxl,
          ),
          children: [
            if (note != null) ...[
              Text(
                'Updated ${formatNoteUpdatedAt(note.updatedAt)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            TextField(
              key: const ValueKey('note-title-field'),
              controller: _titleController,
              enabled: !_busy,
              maxLength: NotesService.maxTitleLength,
              textInputAction: TextInputAction.next,
              style: theme.textTheme.titleLarge,
              decoration: const InputDecoration(
                hintText: 'Title',
                counterText: '',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('note-content-field'),
              controller: _contentController,
              enabled: !_busy,
              minLines: 12,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
              decoration: const InputDecoration(
                hintText: 'Start writing…',
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              _EditorError(message: _error!),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditorError extends StatelessWidget {
  const _EditorError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const ValueKey('note-editor-error'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Symbols.error_rounded,
            size: AppSizes.iconSm,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

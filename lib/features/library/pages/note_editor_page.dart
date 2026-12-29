import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/notes/notes_service.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/empty_state.dart';
import '../providers/library_providers.dart';
import '../utils/note_display.dart';

/// Creates a new note, or edits and deletes an existing one.
///
/// All writes go through [NotesLibraryController], never the database.
class NoteEditorPage extends ConsumerWidget {
  const NoteEditorPage({super.key, this.noteId});

  /// Null creates a note; otherwise the active note to edit.
  final String? noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = noteId;
    if (id == null) {
      return const _NoteEditor(note: null);
    }

    final note = ref.watch(noteByIdProvider(id));
    return note.when(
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
                message: 'It may have been deleted from your library.',
              ),
            )
          : _NoteEditor(note: note),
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
      appBar: AppBar(title: const Text('Note')),
      body: Center(child: child),
    );
  }
}

class _NoteEditor extends ConsumerStatefulWidget {
  const _NoteEditor({required this.note});

  final Note? note;

  @override
  ConsumerState<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<_NoteEditor> {
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  bool _saving = false;
  bool _deleting = false;
  String? _error;

  bool get _isEditing => widget.note != null;

  bool get _busy => _saving || _deleting;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note?.title ?? '');
    _contentController = TextEditingController(
      text: widget.note?.content ?? '',
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  bool get _hasUnsavedChanges =>
      _titleController.text != (widget.note?.title ?? '') ||
      _contentController.text != (widget.note?.content ?? '');

  /// Asks before closing would drop text the user typed.
  Future<void> _confirmDiscard() async {
    if (_busy) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard your changes?'),
        content: const Text('What you typed has not been saved.'),
        actions: [
          TextButton(
            key: const ValueKey('note-discard-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard'),
          ),
          FilledButton(
            key: const ValueKey('note-discard-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    Navigator.of(context).pop();
  }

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

    try {
      final controller = ref.read(notesLibraryControllerProvider);
      final note = widget.note;
      if (note == null) {
        await controller.createNote(
          title: title.isEmpty ? null : title,
          content: content,
        );
      } else {
        await controller.updateNote(
          note.id,
          title: title.isEmpty ? derivedTitle : title,
          content: content,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'The note could not be saved. Your text is still here.';
      });
    }
  }

  Future<void> _confirmDelete() async {
    final note = widget.note;
    if (note == null || _busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('"${note.title}" will be removed from your library.'),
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

    try {
      await ref.read(notesLibraryControllerProvider).deleteNote(note.id);
      unawaited(AppHaptics.deleted());
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = 'The note could not be deleted. Nothing was removed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = widget.note;

    return ListenableBuilder(
      listenable: Listenable.merge([_titleController, _contentController]),
      builder: (context, child) => PopScope(
        canPop: !_busy && !_hasUnsavedChanges,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmDiscard();
        },
        child: child!,
      ),
      child: Scaffold(
        appBar: AppBar(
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

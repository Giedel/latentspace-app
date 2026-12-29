import '../../application_knowledge/application_knowledge_catalog.dart';
import 'action_directory.dart';

/// Recognises what a plainly worded request asks for.
///
/// The model often opened "add" for "Rename my note". English only, a safety net
/// next to the instruction: whatever is not clear is left to the model.
abstract final class RequestWords {
  static const _polite =
      r"^\W*(?:(?:please|hey|hi|ok|okay|can you|could you|would you|will you|"
      r"i want to|i need to|i would like to|i['’]d like to)\b\W*)*";

  static final _change = RegExp(
    '$_polite(?:(?:change(?! of\\b)|move(?! on\\b)|rename|update(?! me\\b)|'
    'edit|reschedule|postpone|complete|(?:tick|check) off)\\b|'
    'mark\\b.*\\b(?:done|completed?|finished|paid)\\b)',
    caseSensitive: false,
  );
  static final _delete = RegExp(
    '$_polite(?:delete|remove|cancel|erase)\\b',
    caseSensitive: false,
  );

  /// The request may be about something new as well.
  static final _alsoAdds = RegExp(
    r'\b(?:add|create|save|record|remind me)\b',
    caseSensitive: false,
  );

  /// Changing or deleting, when that is clearly what [text] asks for.
  static DomainAction? actionIn(String text) {
    if (_alsoAdds.hasMatch(text)) return null;
    if (_change.hasMatch(text)) return DomainAction.change;
    if (_delete.hasMatch(text)) return DomainAction.delete;
    return null;
  }

  static final _page = () {
    final names = [
      for (final destination in ApplicationKnowledgeCatalog.destinations)
        if (!destination.requiresTaskId) destination.label,
    ].join('|');
    const page = '(?:page|screen|tab)';
    return RegExp(
      '$_polite(?:'
      '(?:open|go to|take me to|switch to) (?:(?:my|the) )?(?:$names)(?: $page)?|'
      'show (?:me )?(?:(?:my|the) )?(?:$names) $page)\\W*\$',
      caseSensitive: false,
    );
  }();

  /// Whether [text] asks to open one of the app's pages and nothing else.
  static bool opensPage(String text) => _page.hasMatch(text);

  static final _back = RegExp(
    r'^\W*(?:it|(?:this|that|the)(?: (?:one|note|event|appointment|meeting|'
    r'reminder|to-?do|task|expense|income|transaction))?)\W*$',
    caseSensitive: false,
  );

  /// Whether [text] names nothing itself, such as "it" or "that note".
  static bool pointsBack(String text) => _back.hasMatch(text);
}

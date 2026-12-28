import 'dart:async';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/conversation_dao.dart';
import 'conversation_status.dart';

/// Owns conversation and message lifecycle rules.
///
/// Persistence remains in [ConversationDao]. This service validates lifecycle
/// transitions so UI code never writes message rows directly.
class ConversationManager {
  ConversationManager(this._dao, {Uuid? uuid, DateTime Function()? clock})
    : _uuid = uuid ?? const Uuid(),
      _clock = clock ?? DateTime.now;

  final ConversationDao _dao;
  final Uuid _uuid;
  final DateTime Function() _clock;

  Future<Conversation> createConversation({String? title}) async {
    final now = _clock();
    final id = _uuid.v4();
    await _dao.insertConversation(
      ConversationsCompanion.insert(
        id: id,
        title: Value(_normalizeTitle(title)),
        createdAt: now,
        updatedAt: now,
      ),
    );
    final created = await _dao.findById(id);
    if (created == null) {
      throw StateError('Failed to read back created conversation $id');
    }
    return created;
  }

  Future<Conversation?> findById(String id) => _dao.findById(id);

  Stream<Conversation?> watchById(String id) => _dao.watchById(id);

  Future<List<Conversation>> listConversations({int? limit}) {
    return _dao.getConversations(limit: limit);
  }

  Stream<List<Conversation>> watchConversations() => _dao.watchConversations();

  Future<void> renameConversation(String id, String title) async {
    final normalized = title.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(title, 'title', 'Title must not be empty');
    }
    await _requireConversation(id);
    await _dao.updateConversation(
      id,
      title: Value(normalized),
      updatedAt: _clock(),
    );
  }

  Future<void> deleteConversation(String id) async {
    await _requireConversation(id);
    final now = _clock();
    await _dao.updateConversation(id, deletedAt: Value(now), updatedAt: now);
  }

  Future<void> restoreConversation(String id) async {
    await _requireConversation(id, includeDeleted: true);
    await _dao.updateConversation(
      id,
      deletedAt: const Value(null),
      updatedAt: _clock(),
    );
  }

  Future<ConversationMessage> saveUserMessage(
    String conversationId,
    String content,
  ) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        content,
        'content',
        'Message must not be empty',
      );
    }
    final conversation = await _requireConversation(conversationId);
    final message = await _insertMessage(
      conversationId: conversationId,
      role: ConversationRole.user,
      content: trimmed,
      status: ConversationMessageStatus.completed,
      completedAt: _clock(),
    );
    final title = conversation.title;
    if (title == null || title.trim().isEmpty) {
      await _dao.updateConversation(
        conversationId,
        title: Value(_titleFromMessage(trimmed)),
        updatedAt: _clock(),
      );
    } else {
      await _touch(conversationId);
    }
    return message;
  }

  Future<ConversationMessage> startAssistantMessage(
    String conversationId,
  ) async {
    await _requireConversation(conversationId);
    await _touch(conversationId);
    return _insertMessage(
      conversationId: conversationId,
      role: ConversationRole.assistant,
      content: '',
      status: ConversationMessageStatus.generating,
    );
  }

  Future<ConversationMessage?> findMessage(String id) {
    return _dao.findMessageById(id);
  }

  Stream<ConversationMessage?> watchMessage(String id) {
    return _dao.watchMessageById(id);
  }

  Stream<List<ConversationMessage>> watchMessages(String conversationId) {
    return _dao.watchMessages(conversationId);
  }

  Future<List<ConversationMessage>> getMessages(String conversationId) {
    return _dao.getMessages(conversationId);
  }

  /// Returns only completed messages, in sequence order, for normal AI context.
  Future<List<ConversationMessage>> getContextMessages(String conversationId) {
    return _dao.getMessages(conversationId, onlyCompleted: true);
  }

  Future<void> updateAssistantContent(String messageId, String content) async {
    await _requireGeneratingAssistantMessage(messageId);
    await _dao.updateMessage(messageId, content: Value(content));
  }

  Future<void> completeAssistantMessage(
    String messageId, {
    required String content,
  }) {
    return _finishAssistantMessage(
      messageId,
      status: ConversationMessageStatus.completed,
      content: content,
    );
  }

  Future<void> cancelAssistantMessage(
    String messageId, {
    required String content,
  }) {
    return _finishAssistantMessage(
      messageId,
      status: ConversationMessageStatus.cancelled,
      content: content,
    );
  }

  Future<void> failAssistantMessage(
    String messageId, {
    required String content,
  }) {
    return _finishAssistantMessage(
      messageId,
      status: ConversationMessageStatus.failed,
      content: content,
    );
  }

  Future<void> _finishAssistantMessage(
    String messageId, {
    required String status,
    required String content,
  }) async {
    final message = await _requireGeneratingAssistantMessage(messageId);
    await _dao.updateMessage(
      messageId,
      content: Value(content),
      status: Value(status),
      completedAt: Value(_clock()),
    );
    await _touch(message.conversationId);
  }

  Future<ConversationMessage> _insertMessage({
    required String conversationId,
    required String role,
    required String content,
    required String status,
    DateTime? completedAt,
  }) async {
    final now = _clock();
    final id = _uuid.v4();
    final sequence = await _dao.nextSequence(conversationId);
    await _dao.insertMessage(
      ConversationMessagesCompanion.insert(
        id: id,
        conversationId: conversationId,
        sequence: sequence,
        role: role,
        content: Value(content),
        status: status,
        createdAt: now,
        completedAt: completedAt == null
            ? const Value.absent()
            : Value(completedAt),
      ),
    );
    final created = await _dao.findMessageById(id);
    if (created == null) {
      throw StateError('Failed to read back created message $id');
    }
    return created;
  }

  Future<ConversationMessage> _requireGeneratingAssistantMessage(
    String messageId,
  ) async {
    final message = await _dao.findMessageById(messageId);
    if (message == null) {
      throw StateError('Conversation message $messageId does not exist');
    }
    if (message.role != ConversationRole.assistant) {
      throw StateError('Message $messageId is not an assistant message');
    }
    if (message.status != ConversationMessageStatus.generating) {
      throw StateError('Message $messageId is already ${message.status}');
    }
    return message;
  }

  Future<Conversation> _requireConversation(
    String id, {
    bool includeDeleted = false,
  }) async {
    final conversation = await _dao.findById(id);
    if (conversation == null) {
      throw StateError('Conversation $id does not exist');
    }
    if (!includeDeleted && conversation.deletedAt != null) {
      throw StateError('Conversation $id is deleted');
    }
    return conversation;
  }

  Future<void> _touch(String conversationId) {
    return _dao.updateConversation(conversationId, updatedAt: _clock());
  }

  String? _normalizeTitle(String? title) {
    final trimmed = title?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed;
  }

  String _titleFromMessage(String message) {
    final singleLine = message.replaceAll(RegExp(r'\s+'), ' ');
    return singleLine.length > 60
        ? '${singleLine.substring(0, 57)}...'
        : singleLine;
  }
}

/// Buffers streamed assistant tokens before persisting them.
///
/// The timer batches tokens; [flush] allows callers or tests to persist the
/// latest content deterministically.
class StreamingMessageBuffer {
  StreamingMessageBuffer({
    required this._manager,
    required this.messageId,
    this.flushInterval = const Duration(milliseconds: 500),
  }) : assert(flushInterval > Duration.zero);

  final ConversationManager _manager;
  final String messageId;
  final Duration flushInterval;
  final StringBuffer _content = StringBuffer();
  Timer? _timer;
  Future<void>? _pendingFlush;
  bool _finished = false;

  String get content => _content.toString();

  void append(String token) {
    if (_finished || token.isEmpty) return;
    _content.write(token);
    _timer ??= Timer(flushInterval, () {
      _timer = null;
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    if (_finished) return;
    _timer?.cancel();
    _timer = null;
    final current = _pendingFlush;
    if (current != null) {
      await current;
      return;
    }
    final future = _manager.updateAssistantContent(messageId, content);
    _pendingFlush = future;
    try {
      await future;
    } finally {
      if (identical(_pendingFlush, future)) {
        _pendingFlush = null;
      }
    }
  }

  Future<void> complete() => _finish(
    (content) => _manager.completeAssistantMessage(messageId, content: content),
  );

  Future<void> cancel() => _finish(
    (content) => _manager.cancelAssistantMessage(messageId, content: content),
  );

  Future<void> fail() => _finish(
    (content) => _manager.failAssistantMessage(messageId, content: content),
  );

  /// Stops writing without finishing the message, so another owner can.
  Future<void> release() async {
    _finished = true;
    _timer?.cancel();
    _timer = null;
    await _pendingFlush;
  }

  Future<void> _finish(Future<void> Function(String content) persist) async {
    await release();
    await persist(content);
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/speech/speech_service.dart';
import '../models/chat_state.dart';
import '../services/spoken_turns.dart';
import 'chat_controller.dart';
import 'read_aloud_controller.dart';
import 'voice_input_controller.dart';

enum VoiceConversationPhase { connecting, listening, thinking, speaking, ended }

@immutable
class VoiceConversationState {
  const VoiceConversationState({
    this.isOpen = false,
    this.phase = VoiceConversationPhase.connecting,
    this.heard = '',
    this.speaking = '',
    this.isInterruptible = false,
    this.isMuted = false,
    this.problem,
    this.canDownloadLanguage = false,
  });

  final bool isOpen;
  final VoiceConversationPhase phase;

  /// The user's words, also while they can still change.
  final String heard;

  /// The sentence that is being read.
  final String speaking;

  /// Whether talking interrupts the assistant. Otherwise a tap does.
  final bool isInterruptible;
  final bool isMuted;

  /// What went wrong, in plain words for the user.
  final String? problem;

  /// Whether downloading the language solves [problem].
  final bool canDownloadLanguage;

  VoiceConversationState copyWith({
    VoiceConversationPhase? phase,
    String? heard,
    String? speaking,
    bool? isInterruptible,
    bool? isMuted,
    String? Function()? problem,
    bool? canDownloadLanguage,
  }) => VoiceConversationState(
    isOpen: isOpen,
    phase: phase ?? this.phase,
    heard: heard ?? this.heard,
    speaking: speaking ?? this.speaking,
    isInterruptible: isInterruptible ?? this.isInterruptible,
    isMuted: isMuted ?? this.isMuted,
    problem: problem == null ? this.problem : problem(),
    canDownloadLanguage: canDownloadLanguage ?? this.canDownloadLanguage,
  );
}

/// A spoken conversation in which the user can talk at any time.
///
/// It is a voice for the chat: every message goes through [ChatController], so
/// it is saved, and permissions work as for a typed one. Approvals need a tap,
/// because a misheard word must not allow anything.
class VoiceConversationController extends Notifier<VoiceConversationState> {
  StreamSubscription<HeardSpeech>? _hearing;

  /// Changes when the user takes the turn, so that older work stops.
  int _turn = 0;

  /// The answer to the last message has not been read completely.
  bool _awaitsAnswer = false;
  String? _previousAnswerId;
  var _cutter = SentenceCutter();
  final _toRead = <String>[];
  bool _isReading = false;

  /// What the microphone may still pick up of the assistant's voice.
  String _lastRead = '';

  /// The current utterance began while the assistant was talking.
  bool _overlaps = false;

  /// A message without any answer yet. Words that follow belong to it.
  String? _unanswered;

  /// Said while a task was running. Sent once its result was read.
  String? _waiting;

  /// The approval the user was already told about.
  Object? _announced;

  /// Utterances are handled one after another.
  Future<void> _utterances = Future.value();
  Future<void> _interruption = Future.value();

  SpeechService get _speech => ref.read(speechServiceProvider);
  ChatController get _chat => ref.read(chatControllerProvider.notifier);

  @override
  VoiceConversationState build() {
    final speech = ref.watch(speechServiceProvider);
    ref.listen(chatControllerProvider, (_, chat) => _follow(chat));
    ref.onDispose(() {
      unawaited(_hearing?.cancel());
      speech.stopSpeaking().ignore();
    });
    return const VoiceConversationState();
  }

  Future<void> open() async {
    if (state.isOpen) return;
    state = const VoiceConversationState(isOpen: true);
    final turn = ++_turn;
    final speech = _speech;
    await ref.read(voiceInputControllerProvider.notifier).cancel();
    await ref.read(readAloudControllerProvider.notifier).stop();
    final isPossible = await speech.canListen() && await speech.canSpeak();
    if (!ref.mounted || turn != _turn) return;
    if (!isPossible) {
      _end('This device cannot hold a voice conversation offline.');
      return;
    }
    _chat.setSpoken(isSpoken: true);
    _listen();
  }

  void _listen() {
    _hearing = _speech
        .converse(
          onInterruptible: (isInterruptible) {
            if (!ref.mounted || !state.isOpen) return;
            state = state.copyWith(
              isInterruptible: isInterruptible,
              phase: state.phase == VoiceConversationPhase.connecting
                  ? VoiceConversationPhase.listening
                  : null,
            );
          },
        )
        .listen(
          (heard) => _utterances = _utterances.then((_) => _onHeard(heard)),
          onError: (Object error) {
            _hearing = null;
            final problem = error is SpeechException
                ? error.problem
                : SpeechProblem.failed;
            final message = speechProblemMessage(problem);
            // Leaving the app or a phone call ends it without a message.
            message == null
                ? unawaited(close())
                : _end(
                    message,
                    canDownloadLanguage:
                        problem == SpeechProblem.languageDownloadable,
                  );
          },
        );
  }

  /// Ends the conversation. The chat and a running task stay.
  Future<void> close() async {
    if (!state.isOpen) return;
    _release();
    state = const VoiceConversationState();
  }

  void _end(String problem, {bool canDownloadLanguage = false}) {
    _release();
    state = state.copyWith(
      phase: VoiceConversationPhase.ended,
      heard: '',
      speaking: '',
      problem: () => problem,
      canDownloadLanguage: canDownloadLanguage,
    );
  }

  void _release() {
    _turn++;
    _awaitsAnswer = false;
    _toRead.clear();
    _unanswered = null;
    _waiting = null;
    _lastRead = '';
    _overlaps = false;
    _announced = null;
    final hearing = _hearing;
    _hearing = null;
    hearing?.cancel().ignore();
    _speech.stopSpeaking().ignore();
    _chat.setSpoken(isSpoken: false);
  }

  Future<void> retry() async {
    state = const VoiceConversationState();
    await open();
  }

  /// Switches the microphone itself off, not only what is done with the words.
  void toggleMute() {
    if (!state.isOpen || state.phase == VoiceConversationPhase.ended) return;
    if (state.isMuted) {
      state = state.copyWith(isMuted: false);
      _listen();
    } else {
      final hearing = _hearing;
      _hearing = null;
      hearing?.cancel().ignore();
      state = state.copyWith(isMuted: true, heard: '');
    }
  }

  /// Stops the assistant so that the user can talk.
  Future<void> interrupt() => _interruption = _interrupt();

  Future<void> _interrupt() async {
    if (state.phase != VoiceConversationPhase.speaking &&
        state.phase != VoiceConversationPhase.thinking) {
      return;
    }
    final chat = ref.read(chatControllerProvider);
    _turn++;
    // A task goes on, because stopping it halfway could leave a change
    // unfinished. Its result is still read.
    _awaitsAnswer = chat.hasActiveAgent;
    _toRead.clear();
    state = state.copyWith(
      phase: VoiceConversationPhase.listening,
      speaking: '',
    );
    await _stopReading();
    if (chat.isGenerating) {
      await _chat.cancelChat(keepsAnswer: true);
    }
  }

  Future<void> _stopReading() async {
    try {
      await _speech.stopSpeaking();
    } on SpeechException catch (error) {
      debugPrint('The voice could not be stopped: $error');
    }
  }

  Future<void> _onHeard(HeardSpeech heard) async {
    await _interruption;
    if (!ref.mounted || !state.isOpen || state.isMuted) return;
    if (state.phase == VoiceConversationPhase.speaking) _overlaps = true;
    final overlaps = _overlaps;
    if (heard.isFinal) _overlaps = false;
    switch (state.phase) {
      case VoiceConversationPhase.speaking:
        if (!SpokenTurns.interrupts(heard.text, spoken: _lastRead)) return;
        await interrupt();
      case VoiceConversationPhase.thinking:
        // More of the same request, or a new thought. Not a cough.
        if (!SpokenTurns.interrupts(heard.text, spoken: '')) return;
        await interrupt();
      case _:
    }
    if (!ref.mounted || !state.isOpen) return;
    final text = SpokenTurns.withoutEcho(
      heard.text,
      spoken: _lastRead,
      isSpeaking: overlaps,
    );
    if (!heard.isFinal) {
      state = state.copyWith(heard: text);
      return;
    }
    if (text.isEmpty || SpokenTurns.isStop(text)) {
      _unanswered = null;
      state = state.copyWith(heard: '');
      return;
    }
    _send(text);
  }

  void _send(String text) {
    final chat = ref.read(chatControllerProvider);
    if (chat.isBusy) {
      _waiting = [?_waiting, text].join(' ');
      state = state.copyWith(
        heard: _waiting,
        phase: VoiceConversationPhase.thinking,
      );
      _awaitsAnswer = true;
      return;
    }
    final message = [?_unanswered, text].join(' ');
    _unanswered = message;
    _awaitsAnswer = true;
    _previousAnswerId = _lastAnswer(chat)?.id;
    _cutter = SentenceCutter();
    _lastRead = '';
    state = state.copyWith(
      heard: message,
      phase: VoiceConversationPhase.thinking,
      problem: () => null,
    );
    if (chat.errorMessage != null) _chat.clearError();
    unawaited(_chat.sendMessage(message));
  }

  static ConversationMessage? _lastAnswer(ChatState chat) => chat.messages
      .where((message) => message.role == ConversationRole.assistant)
      .lastOrNull;

  /// Reads the answer while it is being written.
  void _follow(ChatState chat) {
    if (!state.isOpen || !_awaitsAnswer) return;
    final approval = chat.agent.permissionRequest ?? chat.agent.proposal;
    if (approval != null && !identical(approval, _announced)) {
      _announced = approval;
      _read(const ['I need your OK on the screen.']);
      return;
    }
    if (chat.errorMessage case final error? when !chat.isBusy) {
      _awaitsAnswer = false;
      _unanswered = null;
      state = state.copyWith(problem: () => error);
      _read([error]);
      return;
    }
    final saved = _lastAnswer(chat);
    final isNew = saved != null && saved.id != _previousAnswerId;
    final isComplete =
        !chat.isBusy &&
        isNew &&
        saved.status != ConversationMessageStatus.generating;
    // Finished, but the last words are still being saved.
    if (!chat.isBusy && !isComplete) return;
    final answer = isComplete
        ? saved.content
        : chat.streamingContent ?? (isNew ? saved.content : '');
    if (isComplete) _awaitsAnswer = false;
    _read(_cutter.take(answer, isComplete: isComplete));
  }

  void _read(List<String> sentences) {
    _toRead.addAll(sentences);
    if (!_isReading) unawaited(_readAll());
  }

  Future<void> _readAll() async {
    _isReading = true;
    try {
      while (_toRead.isNotEmpty && state.isOpen) {
        final turn = _turn;
        final sentence = plainForSpeech(_toRead.removeAt(0));
        if (sentence.isEmpty) continue;
        _unanswered = null;
        // The end of the sentence before can still be in the air.
        _lastRead = '${state.speaking} $sentence';
        state = state.copyWith(
          phase: VoiceConversationPhase.speaking,
          speaking: sentence,
          heard: '',
        );
        try {
          await _speech.speak(sentence);
        } on SpeechException catch (error) {
          if (!ref.mounted) return;
          if (turn == _turn && error.problem != SpeechProblem.cancelled) {
            debugPrint('The answer could not be read: $error');
            _toRead.clear();
            state = state.copyWith(
              problem: () =>
                  'The answer could not be read aloud. You can read it in the '
                  'chat.',
            );
          }
        }
        if (!ref.mounted) return;
      }
    } finally {
      _isReading = false;
    }
    if (!state.isOpen) return;
    if (_waiting case final waiting? when !_awaitsAnswer) {
      _waiting = null;
      _send(waiting);
      return;
    }
    if (state.phase != VoiceConversationPhase.speaking &&
        state.phase != VoiceConversationPhase.thinking) {
      return;
    }
    state = state.copyWith(
      phase: _awaitsAnswer
          ? VoiceConversationPhase.thinking
          : VoiceConversationPhase.listening,
      speaking: '',
    );
  }
}

final voiceConversationControllerProvider =
    NotifierProvider<VoiceConversationController, VoiceConversationState>(
      VoiceConversationController.new,
    );

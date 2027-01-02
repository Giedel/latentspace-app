import 'inference_engine.dart';

/// Engine that can run a structured turn with native tool calling.
///
/// Separate from [InferenceEngine] so prompt-only engines stay valid.
abstract interface class StructuredInferenceEngine implements InferenceEngine {
  /// Runs one model step for [request] and closes when the step finishes.
  ///
  /// The engine only reports tool calls. It never executes them: validation,
  /// permission, and audit stay with the application.
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request);

  /// Processes [preface] ahead of time, so a following turn that starts with it
  /// only has to read its new message.
  ///
  /// This only saves time. A turn gives the same result without it.
  Future<void> prepareTurn(InferenceTurnPreface preface);
}

/// Engine that can report the real token count of a preface it holds open.
abstract interface class CountsTokens {
  /// The real size of [preface] in tokens when the engine holds exactly that
  /// conversation open and has counted it, otherwise null.
  int? heldTokens(InferenceTurnPreface preface);
}

/// Everything the model reads before the message it answers.
class InferenceTurnPreface {
  InferenceTurnPreface({
    required this.systemInstruction,
    List<InferenceMessage> history = const [],
    List<InferenceToolDeclaration> tools = const [],
  }) : history = List.unmodifiable(history),
       tools = List.unmodifiable(tools);

  final String systemInstruction;

  /// Oldest first.
  final List<InferenceMessage> history;
  final List<InferenceToolDeclaration> tools;
}

/// Everything the model sees in one step. Requests are always complete, even
/// when the engine can continue an open conversation.
class InferenceTurnRequest {
  InferenceTurnRequest({
    required this.systemInstruction,
    required List<InferenceMessage> messages,
    List<InferenceToolDeclaration> tools = const [],
  }) : messages = List.unmodifiable(messages),
       tools = List.unmodifiable(tools) {
    if (messages.isEmpty || messages.last is InferenceModelMessage) {
      throw ArgumentError.value(
        messages.length,
        'messages',
        'Must end with a user message or tool results',
      );
    }
  }

  final String systemInstruction;

  /// Oldest first. The last message is the one the model answers.
  final List<InferenceMessage> messages;
  final List<InferenceToolDeclaration> tools;

  InferenceTurnPreface get preface => InferenceTurnPreface(
    systemInstruction: systemInstruction,
    history: messages.sublist(0, messages.length - 1),
    tools: tools,
  );

  InferenceTurnRequest copyWithMessages(List<InferenceMessage> next) {
    return InferenceTurnRequest(
      systemInstruction: systemInstruction,
      messages: next,
      tools: tools,
    );
  }
}

sealed class InferenceMessage {
  const InferenceMessage();
}

class InferenceUserMessage extends InferenceMessage {
  const InferenceUserMessage(this.text);

  final String text;
}

class InferenceModelMessage extends InferenceMessage {
  const InferenceModelMessage({this.text = '', this.toolCalls = const []});

  final String text;
  final List<InferenceToolCall> toolCalls;
}

/// Results for the tool calls of the preceding model message, in call order.
class InferenceToolResultsMessage extends InferenceMessage {
  const InferenceToolResultsMessage(this.results);

  final List<InferenceToolResult> results;
}

/// A function the model may call, with JSON-schema [parameters].
class InferenceToolDeclaration {
  const InferenceToolDeclaration({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, Object?> parameters;

  Map<String, Object?> toJson() => {
    'name': name,
    'description': description,
    'parameters': parameters,
  };
}

/// An unvalidated request from the model. It carries no authorization.
class InferenceToolCall {
  const InferenceToolCall({required this.name, required this.arguments});

  final String name;
  final Map<String, Object?> arguments;
}

class InferenceToolResult {
  const InferenceToolResult({required this.name, required this.response});

  final String name;
  final Map<String, Object?> response;
}

sealed class InferenceTurnEvent {
  const InferenceTurnEvent();
}

class InferenceTextDelta extends InferenceTurnEvent {
  const InferenceTextDelta(this.text);

  final String text;
}

class InferenceToolCallsRequested extends InferenceTurnEvent {
  const InferenceToolCallsRequested(this.calls);

  final List<InferenceToolCall> calls;
}

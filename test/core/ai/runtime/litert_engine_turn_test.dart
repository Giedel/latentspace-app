import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/engines/litert/litert_engine.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methods = MethodChannel('com.latentspace/inference');
  const events = EventChannel('com.latentspace/token_stream');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<String> order;
  late Map<Object?, Object?> sent;
  late MockStreamHandlerEventSink sink;
  late void Function(int turnId) emitTurn;
  PlatformException? startError;

  setUp(() {
    order = [];
    startError = null;
    emitTurn = (turnId) => sink.success({'turnId': turnId, 'done': true});
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, eventSink) {
          order.add('listen');
          sink = eventSink;
        },
        onCancel: (_) => order.add('unlisten'),
      ),
    );
    messenger.setMockMethodCallHandler(methods, (call) async {
      order.add(call.method);
      if (startError != null) throw startError!;
      if (call.method == 'generate') {
        // Sent before the method call returns, as a fast native side can.
        sink.success('early');
        sink.success('endOfStream');
      }
      if (call.method == 'prepareTurn') {
        sent = call.arguments as Map<Object?, Object?>;
      }
      if (call.method == 'generateTurn') {
        sent = call.arguments as Map<Object?, Object?>;
        emitTurn(sent['turnId']! as int);
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  InferenceTurnRequest request([List<InferenceMessage>? messages]) {
    return InferenceTurnRequest(
      systemInstruction: 'Rules',
      messages: messages ?? const [InferenceUserMessage('Hi')],
      tools: const [
        InferenceToolDeclaration(
          name: 'create_todo',
          description: 'Create a to-do.',
          parameters: {'type': 'object'},
        ),
      ],
    );
  }

  test('generate keeps tokens sent before the native call returns', () async {
    expect(await LiteRtEngine().generate('Hello').toList(), ['early']);
    expect(order.take(2), ['listen', 'generate']);
  });

  test('encodes the instruction, replayed history, and declarations', () async {
    await LiteRtEngine()
        .generateTurn(
          request(const [
            InferenceUserMessage('Add milk'),
            InferenceModelMessage(
              toolCalls: [
                InferenceToolCall(
                  name: 'create_todo',
                  arguments: {'title': 'Milk'},
                ),
              ],
            ),
            InferenceToolResultsMessage([
              InferenceToolResult(name: 'create_todo', response: {'id': 1}),
            ]),
          ]),
        )
        .drain<void>();

    expect(sent['systemInstruction'], 'Rules');
    expect(sent['continues'], isNull);
    expect(sent['history'], [
      {'role': 'user', 'text': 'Add milk'},
      {
        'role': 'model',
        'text': '',
        'toolCalls': [
          {
            'name': 'create_todo',
            'arguments': {'title': 'Milk'},
          },
        ],
      },
    ]);
    expect(sent['message'], {
      'role': 'tool',
      'results': [
        {'name': 'create_todo', 'response': '{"id":1}'},
      ],
    });
    expect(sent['tools'], [
      '{"name":"create_todo","description":"Create a to-do.",'
          '"parameters":{"type":"object"}}',
    ]);
  });

  test('continues a conversation only when its history matches', () async {
    final engine = LiteRtEngine();
    emitTurn = (turnId) => sink
      ..success({'turnId': turnId, 'text': 'Hel'})
      ..success({'turnId': turnId, 'text': 'lo'})
      ..success({'turnId': turnId, 'done': true});

    await engine.prepareTurn(request().preface);
    final prepared = sent['turnId'];
    expect(sent, isNot(contains('message')));
    await engine.generateTurn(request()).drain<void>();
    expect(sent['continues'], prepared);
    final answered = sent['turnId'];

    const followUp = [
      InferenceUserMessage('Hi'),
      InferenceModelMessage(text: 'Hello'),
      InferenceUserMessage('More'),
    ];
    await engine.generateTurn(request(followUp)).drain<void>();
    expect(sent['continues'], answered);
    // The native side may have lost it, so the history is always sent.
    expect(sent['history'], hasLength(2));

    await engine.generateTurn(request(followUp)).drain<void>();
    expect(sent['continues'], isNull);
  });

  test('a failed turn is never continued', () async {
    final engine = LiteRtEngine();
    await engine.prepareTurn(request().preface);
    startError = PlatformException(code: 'GENERATE_FAILED');
    await expectLater(
      engine.prepareTurn(
        request(const [
          InferenceUserMessage('Hi'),
          InferenceModelMessage(text: 'Hello'),
          InferenceUserMessage('More'),
        ]).preface,
      ),
      throwsA(isA<InferenceEngineException>()),
    );
    startError = null;
    await engine
        .generateTurn(
          request(const [
            InferenceUserMessage('Hi'),
            InferenceModelMessage(text: 'Hello'),
            InferenceUserMessage('More'),
          ]),
        )
        .drain<void>();
    expect(sent['continues'], isNull);
  });

  test('emits text and typed tool calls, ignoring other turns', () async {
    emitTurn = (turnId) {
      sink
        ..success({'turnId': turnId - 1, 'text': 'stale'})
        ..success({'turnId': turnId - 1, 'done': true})
        ..success({'turnId': turnId, 'text': 'endOfStream'})
        ..success({
          'turnId': turnId,
          'toolCalls': [
            {
              'name': 'create_transaction',
              'arguments': {
                'amount': 1250,
                'ratio': 0.5,
                'tags': ['a'],
                'nested': {'note': '買い物 "x"'},
              },
            },
          ],
        })
        ..success({'turnId': turnId, 'done': true});
    };

    final received = await LiteRtEngine().generateTurn(request()).toList();

    expect(received, hasLength(2));
    expect((received[0] as InferenceTextDelta).text, 'endOfStream');
    final call = (received[1] as InferenceToolCallsRequested).calls.single;
    expect(call.name, 'create_transaction');
    expect(call.arguments, {
      'amount': 1250,
      'ratio': 0.5,
      'tags': ['a'],
      'nested': {'note': '買い物 "x"'},
    });
    expect(call.arguments['amount'], isA<int>());
    expect(call.arguments['nested'], isA<Map<String, Object?>>());
  });

  test('reports start, stream, and malformed-event failures', () async {
    Matcher failure(String code) => throwsA(
      isA<InferenceEngineException>().having((e) => e.code, 'code', code),
    );
    final engine = LiteRtEngine();

    emitTurn = (_) => sink.error(code: 'GENERATE_FAILED', message: 'boom');
    await expectLater(
      engine.generateTurn(request()).toList(),
      failure('GENERATE_FAILED'),
    );

    emitTurn = (turnId) => sink.success({
      'turnId': turnId,
      'toolCalls': [
        {'name': 'x'},
      ],
    });
    await expectLater(
      engine.generateTurn(request()).toList(),
      failure('INVALID_EVENT'),
    );

    startError = PlatformException(code: 'MODEL_NOT_LOADED');
    await expectLater(
      engine.generateTurn(request()).toList(),
      failure('MODEL_NOT_LOADED'),
    );
  });

  test('a late error from a stopped turn does not fail the next one', () async {
    emitTurn = (turnId) => sink
      ..error(
        code: 'GENERATE_FAILED',
        message: 'StandaloneCoroutine was cancelled',
        details: turnId - 1,
      )
      ..success({'turnId': turnId, 'text': 'Hi'})
      ..success({'turnId': turnId, 'done': true});
    final events = await LiteRtEngine().generateTurn(request()).toList();
    expect((events.single as InferenceTextDelta).text, 'Hi');

    emitTurn = (turnId) =>
        sink.error(code: 'GENERATE_FAILED', message: 'boom', details: turnId);
    await expectLater(
      LiteRtEngine().generateTurn(request()).toList(),
      throwsA(isA<InferenceEngineException>()),
    );
  });

  test('a turn must end with something for the model to answer', () {
    expect(() => request(const []), throwsArgumentError);
    expect(
      () => request(const [InferenceModelMessage(text: 'Hi')]),
      throwsArgumentError,
    );
  });
}

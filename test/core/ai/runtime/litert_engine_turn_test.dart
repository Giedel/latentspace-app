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
    expect(sent['messages'], [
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
      {
        'role': 'tool',
        'results': [
          {'name': 'create_todo', 'response': '{"id":1}'},
        ],
      },
    ]);
    expect(sent['tools'], [
      '{"name":"create_todo","description":"Create a to-do.",'
          '"parameters":{"type":"object"}}',
    ]);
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

  test('a turn must end with something for the model to answer', () {
    expect(() => request(const []), throwsArgumentError);
    expect(
      () => request(const [InferenceModelMessage(text: 'Hi')]),
      throwsArgumentError,
    );
  });
}

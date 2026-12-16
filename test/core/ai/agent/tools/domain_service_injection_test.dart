import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';

import '../../../../helpers/domain_tool_test_doubles.dart';

void main() {
  group('FakeDomainTool constructor injection', () {
    late FakeDomainService service;
    late FakeDomainTool tool;
    late ToolExecutor executor;

    setUp(() {
      service = FakeDomainService();
      tool = FakeDomainTool(service);
      executor = ToolExecutor(registry: ToolRegistry()..register(tool));
    });

    test('receives its service through the constructor', () {
      expect(tool.service, same(service));
    });

    test('declares no environmental capability requirement', () {
      expect(tool.availability.requiredCapabilities, isEmpty);
    });

    test('executes with a bare ToolContext and calls the service', () async {
      final result = await executor.execute(
        toolName: 'fake_domain_write',
        arguments: const {'value': 'hello'},
        context: const ToolContext(),
      );

      expect(service.calls, 1);
      expect(service.lastValue, 'hello');
      expect(result.toJson(), {'stored': 'stored:hello'});
    });

    test('runs through the production validation path', () async {
      await expectLater(
        executor.execute(
          toolName: 'fake_domain_write',
          arguments: const {},
          context: const ToolContext(),
        ),
        throwsA(isA<ToolValidationException>()),
      );

      expect(service.calls, 0);
    });
  });

  group('domain tool double dependency guard', () {
    test('imports no persistence layer', () {
      final helper = File('test/helpers/domain_tool_test_doubles.dart');
      expect(helper.existsSync(), isTrue);

      final directives = helper
          .readAsLinesSync()
          .map((line) => line.trimLeft())
          .where(
            (line) => line.startsWith('import ') || line.startsWith('export '),
          )
          .join('\n');

      expect(directives, isNot(contains('core/database')));
      expect(directives, isNot(contains('drift')));
      expect(directives, isNot(contains('daos')));
      expect(directives, isNot(contains('repositories')));
    });
  });
}

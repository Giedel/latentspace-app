import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/tool_arguments.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';

void main() {
  const schema = <String, Object?>{
    'type': 'object',
    'properties': {
      'name': {'type': 'string', 'minLength': 2, 'maxLength': 5},
      'count': {'type': 'integer', 'minimum': 1, 'maximum': 10},
      'enabled': {'type': 'boolean'},
      'tags': {
        'type': 'array',
        'items': {'type': 'string'},
        'minItems': 1,
        'maxItems': 2,
      },
      'mode': {
        'type': 'string',
        'enum': ['a', 'b'],
      },
      'nested': {
        'type': 'object',
        'properties': {
          'flag': {'type': 'boolean'},
        },
        'required': ['flag'],
        'additionalProperties': false,
      },
    },
    'required': ['name'],
    'additionalProperties': false,
  };

  group('ToolArgumentValidator', () {
    test('accepts valid arguments', () {
      expect(
        ToolArgumentValidator.validate({
          'name': 'abc',
          'count': 3,
          'enabled': true,
          'tags': ['x'],
          'mode': 'a',
          'nested': {'flag': false},
        }, schema),
        isEmpty,
      );
    });

    test('reports missing required fields', () {
      final errors = ToolArgumentValidator.validate({}, schema);
      expect(errors, contains('arguments.name is required'));
    });

    test('reports wrong primitive types', () {
      final errors = ToolArgumentValidator.validate({
        'name': 1,
        'count': '3',
        'enabled': 'yes',
      }, schema);
      expect(errors, contains('arguments.name must be a string'));
      expect(errors, contains('arguments.count must be an integer'));
      expect(errors, contains('arguments.enabled must be a boolean'));
    });

    test('rejects unknown arguments', () {
      final errors = ToolArgumentValidator.validate({
        'name': 'abc',
        'extra': true,
      }, schema);
      expect(errors, contains('arguments.extra is not an allowed argument'));
    });

    test('enforces string length, numeric range, and enum', () {
      final errors = ToolArgumentValidator.validate({
        'name': 'a',
        'count': 11,
        'mode': 'c',
      }, schema);
      expect(errors, contains('arguments.name must be at least 2 characters'));
      expect(errors, contains('arguments.count must be at most 10'));
      expect(errors, contains('arguments.mode must be one of: a, b'));
    });

    test('validates arrays and nested objects', () {
      final errors = ToolArgumentValidator.validate({
        'name': 'abc',
        'tags': [1],
        'nested': {'unexpected': true},
      }, schema);
      expect(errors, contains('arguments.tags[0] must be a string'));
      expect(errors, contains('arguments.nested.flag is required'));
      expect(
        errors,
        contains('arguments.nested.unexpected is not an allowed argument'),
      );
    });

    test('enforces item count bounds', () {
      final errors = ToolArgumentValidator.validate({
        'name': 'abc',
        'tags': <String>[],
      }, schema);
      expect(errors, contains('arguments.tags must contain at least 1 items'));
    });
  });

  group('ToolArguments', () {
    test('returns typed values', () {
      final args = <String, Object?>{
        'text': 'value',
        'count': 2,
        'flag': true,
      };
      expect(ToolArguments.requireString(args, 'text'), 'value');
      expect(ToolArguments.optionalString(args, 'missing'), isNull);
      expect(ToolArguments.optionalInt(args, 'count'), 2);
      expect(ToolArguments.optionalBool(args, 'flag'), isTrue);
      expect(
        ToolArguments.optionalBool(args, 'missing', defaultValue: true),
        isTrue,
      );
    });

    test('throws validation errors for wrong types', () {
      final args = <String, Object?>{'text': 1, 'count': '2', 'flag': 'yes'};
      expect(
        () => ToolArguments.requireString(args, 'text'),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => ToolArguments.optionalInt(args, 'count'),
        throwsA(isA<ToolValidationException>()),
      );
      expect(
        () => ToolArguments.optionalBool(args, 'flag'),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });
}

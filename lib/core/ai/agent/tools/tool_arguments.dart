import 'tool_exceptions.dart';

/// Validates tool arguments against a small JSON-schema-like subset.
///
/// Supported keys: `type` (`object`, `string`, `integer`, `number`, `boolean`,
/// `array`), `properties`, `required`, `additionalProperties`, `enum`,
/// `minimum`, `maximum`, `minLength`, `maxLength`, `items`, `minItems`, and
/// `maxItems`.
abstract final class ToolArgumentValidator {
  static List<String> validate(
    Map<String, Object?> arguments,
    Map<String, Object?> schema,
  ) {
    final errors = <String>[];
    final location = 'arguments';
    final operation = arguments['operation'];
    final requiredByOperation = schema['requiredByOperation'];
    if (operation is String && requiredByOperation is Map) {
      final requirements = requiredByOperation[operation];
      if (requirements is List) {
        for (final key in requirements) {
          if (key is String && !arguments.containsKey(key)) {
            errors.add('$location.$key is required');
          }
        }
      }
    }
    _validateValue(arguments, schema, location, errors);
    return errors;
  }

  static void _validateValue(
    Object? value,
    Map<String, Object?> schema,
    String location,
    List<String> errors,
  ) {
    final type = schema['type'];
    if (type == null) {
      return;
    }
    if (type is! String) {
      errors.add('$location: schema type must be a string');
      return;
    }

    if (type == 'object') {
      _validateObject(value, schema, location, errors);
    } else if (type == 'string') {
      if (value is! String) {
        errors.add('$location must be a string');
        return;
      }
      _validateString(value, schema, location, errors);
    } else if (type == 'integer') {
      if (value is! int) {
        errors.add('$location must be an integer');
        return;
      }
      _validateRange(value, schema, location, errors);
    } else if (type == 'number') {
      if (value is! num) {
        errors.add('$location must be a number');
        return;
      }
      _validateRange(value, schema, location, errors);
    } else if (type == 'boolean') {
      if (value is! bool) {
        errors.add('$location must be a boolean');
      }
    } else if (type == 'array') {
      _validateArray(value, schema, location, errors);
    } else {
      errors.add('$location: unsupported schema type "$type"');
    }
    _validateEnum(value, schema, location, errors);
  }

  static void _validateObject(
    Object? value,
    Map<String, Object?> schema,
    String location,
    List<String> errors,
  ) {
    if (value is! Map) {
      errors.add('$location must be an object');
      return;
    }
    final properties = schema['properties'];
    final propertySchemas = properties is Map
        ? properties
        : const <Object?, Object?>{};
    final required = schema['required'];
    if (required is List) {
      for (final key in required) {
        if (key is String && !value.containsKey(key)) {
          errors.add('$location.$key is required');
        }
      }
    }

    final allowAdditional = schema['additionalProperties'] != false;
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) {
        errors.add('$location keys must be strings');
        continue;
      }
      final childSchema = propertySchemas[key];
      if (childSchema == null) {
        if (!allowAdditional) {
          errors.add('$location.$key is not an allowed argument');
        }
        continue;
      }
      if (childSchema is! Map) {
        errors.add('$location.$key has an invalid schema');
        continue;
      }
      _validateValue(
        entry.value,
        childSchema.cast<String, Object?>(),
        '$location.$key',
        errors,
      );
    }
  }

  static void _validateString(
    String value,
    Map<String, Object?> schema,
    String location,
    List<String> errors,
  ) {
    final minLength = schema['minLength'];
    if (minLength is int && value.length < minLength) {
      errors.add('$location must be at least $minLength characters');
    }
    final maxLength = schema['maxLength'];
    if (maxLength is int && value.length > maxLength) {
      errors.add('$location must be at most $maxLength characters');
    }
  }

  static void _validateRange(
    num value,
    Map<String, Object?> schema,
    String location,
    List<String> errors,
  ) {
    final minimum = schema['minimum'];
    if (minimum is num && value < minimum) {
      errors.add('$location must be at least $minimum');
    }
    final maximum = schema['maximum'];
    if (maximum is num && value > maximum) {
      errors.add('$location must be at most $maximum');
    }
  }

  static void _validateArray(
    Object? value,
    Map<String, Object?> schema,
    String location,
    List<String> errors,
  ) {
    if (value is! List) {
      errors.add('$location must be an array');
      return;
    }
    final minItems = schema['minItems'];
    if (minItems is int && value.length < minItems) {
      errors.add('$location must contain at least $minItems items');
    }
    final maxItems = schema['maxItems'];
    if (maxItems is int && value.length > maxItems) {
      errors.add('$location must contain at most $maxItems items');
    }
    final itemSchema = schema['items'];
    if (itemSchema is Map) {
      for (var i = 0; i < value.length; i++) {
        _validateValue(
          value[i],
          itemSchema.cast<String, Object?>(),
          '$location[$i]',
          errors,
        );
      }
    }
  }

  static void _validateEnum(
    Object? value,
    Map<String, Object?> schema,
    String location,
    List<String> errors,
  ) {
    final allowed = schema['enum'];
    if (allowed is List && !allowed.contains(value)) {
      errors.add('$location must be one of: ${allowed.join(', ')}');
    }
  }
}

/// Typed accessors used by tools after validation has passed.
abstract final class ToolArguments {
  static String requireString(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value is! String) {
      throw ToolValidationException('$key must be a string');
    }
    return value;
  }

  static String? optionalString(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value == null) {
      return null;
    }
    if (value is! String) {
      throw ToolValidationException('$key must be a string');
    }
    return value;
  }

  static int? optionalInt(Map<String, Object?> arguments, String key) {
    final value = arguments[key];
    if (value == null) {
      return null;
    }
    if (value is! int) {
      throw ToolValidationException('$key must be an integer');
    }
    return value;
  }

  static bool optionalBool(
    Map<String, Object?> arguments,
    String key, {
    bool defaultValue = false,
  }) {
    final value = arguments[key];
    if (value == null) {
      return defaultValue;
    }
    if (value is! bool) {
      throw ToolValidationException('$key must be a boolean');
    }
    return value;
  }
}

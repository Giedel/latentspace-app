Map<String, Object?> redactAuditPayload(Map<String, Object?> payload) {
  return _redactMap(payload);
}

const _sensitiveKeys = {
  'title',
  'content',
  'body',
  'text',
  'note',
  'value',
  'memory',
  'memorykey',
  'source',
  'reason',
  'password',
  'secret',
  'token',
  'credential',
  'path',
  'url',
  'query',
  'oldtext',
  'newtext',
  'description',
  'snippet',
  'file',
};

Map<String, Object?> _redactMap(Map<String, Object?> value) {
  return {
    for (final entry in value.entries)
      entry.key: _redactValue(entry.key, entry.value),
  };
}

Object? _redactValue(String key, Object? value) {
  final normalized = key.replaceAll('_', '').replaceAll('-', '').toLowerCase();
  if (_sensitiveKeys.contains(normalized)) {
    return '[redacted]';
  }
  if (value is Map<String, Object?>) {
    return _redactMap(value);
  }
  if (value is List<Object?>) {
    return [
      for (final item in value)
        item is Map<String, Object?> ? _redactMap(item) : item,
    ];
  }
  return value;
}

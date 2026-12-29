import 'dart:async';

import 'package:latentspace/core/speech/voice_pack.dart';
import 'package:latentspace/core/speech/voice_pack_service.dart';

/// Voice packs whose states a test sets.
class FakeVoicePackService implements VoicePackService {
  final _changes = StreamController<Map<String, VoicePackState>>.broadcast();
  Map<String, VoicePackState> _states = const {};

  /// 'download' and 'remove' with the file of the pack.
  final requests = <String>[];
  bool fails = false;

  void set(VoicePack pack, VoicePackState state) =>
      _changes.add(_states = {..._states, pack.file: state});

  void breakDown() => _changes.addError(StateError('no storage'));

  @override
  Stream<Map<String, VoicePackState>> watch() async* {
    yield _states;
    yield* _changes.stream;
  }

  @override
  Future<void> download(VoicePack pack) async => _request('download', pack);

  @override
  Future<void> remove(VoicePack pack) async {
    _request('remove', pack);
    set(pack, VoicePackState.absent);
  }

  void _request(String name, VoicePack pack) {
    if (fails) throw VoicePackException(name);
    requests.add('$name ${pack.file}');
  }
}

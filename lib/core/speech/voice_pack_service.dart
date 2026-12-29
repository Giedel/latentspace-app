import 'package:flutter/services.dart';

import 'voice_pack.dart';

enum VoicePackStatus { absent, waiting, downloading, installed, failed }

enum VoicePackProblem { storage, damaged, download }

/// Whether a [VoicePack] is on the device.
class VoicePackState {
  const VoicePackState(this.status, {this.downloadedBytes = 0, this.problem});

  static const absent = VoicePackState(VoicePackStatus.absent);

  final VoicePackStatus status;
  final int downloadedBytes;

  /// Why the download failed.
  final VoicePackProblem? problem;
}

/// The request did not work, and nothing was changed.
class VoicePackException implements Exception {
  const VoicePackException(this.message);

  final String message;

  @override
  String toString() => 'VoicePackException: $message';
}

abstract interface class VoicePackService {
  /// The state of every pack by [VoicePack.file], now and after each change.
  Stream<Map<String, VoicePackState>> watch();

  /// Continues an earlier download. Goes on while the app is closed.
  Future<void> download(VoicePack pack);

  /// Deletes the pack, or ends its download.
  Future<void> remove(VoicePack pack);
}

class PlatformVoicePackService implements VoicePackService {
  static const _methods = MethodChannel('com.latentspace/voice_download');
  static const _events = EventChannel(
    'com.latentspace/voice_download_progress',
  );

  @override
  Stream<Map<String, VoicePackState>> watch() async* {
    var states = <String, VoicePackState>{};
    final files = [for (final pack in voicePacks) pack.file];
    await for (final event in _events.receiveBroadcastStream(files)) {
      final map = event as Map;
      states = {...states, map['file'] as String: _stateOf(map)};
      // Complete from the start, so that no pack looks absent by mistake.
      if (states.length == files.length) yield states;
    }
  }

  static VoicePackState _stateOf(Map<dynamic, dynamic> event) => VoicePackState(
    VoicePackStatus.values.asNameMap()[event['status']] ??
        VoicePackStatus.absent,
    downloadedBytes: event['downloadedBytes'] as int? ?? 0,
    problem: event['status'] == 'failed'
        ? VoicePackProblem.values.asNameMap()[event['error']] ??
              VoicePackProblem.download
        : null,
  );

  @override
  Future<void> download(VoicePack pack) => _call('download', {
    'file': pack.file,
    'url': pack.url,
    'size': pack.sizeBytes,
    'sha256': pack.sha256,
  });

  @override
  Future<void> remove(VoicePack pack) => _call('remove', {'file': pack.file});

  Future<void> _call(String method, Map<String, Object> arguments) async {
    try {
      await _methods.invokeMethod<void>(method, arguments);
    } on PlatformException catch (error) {
      throw VoicePackException('$method: ${error.code}');
    } on MissingPluginException {
      throw VoicePackException('$method: not available');
    }
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/services/service_providers.dart';
import '../../../core/speech/speech_service.dart';

/// Asks Android to download the language for offline speech recognition.
class LanguageDownloadButton extends ConsumerStatefulWidget {
  const LanguageDownloadButton({super.key});

  @override
  ConsumerState<LanguageDownloadButton> createState() =>
      _LanguageDownloadButtonState();
}

class _LanguageDownloadButtonState
    extends ConsumerState<LanguageDownloadButton> {
  bool _isRequested = false;
  bool _hasFailed = false;

  Future<void> _download() async {
    setState(() {
      _isRequested = true;
      _hasFailed = false;
    });
    try {
      await ref.read(speechServiceProvider).downloadLanguage();
    } on SpeechException catch (error) {
      debugPrint('The language could not be requested: $error');
      if (!mounted) return;
      setState(() {
        _isRequested = false;
        _hasFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_isRequested) {
      return Semantics(
        liveRegion: true,
        child: Text(
          'Android was asked to download it. Try again in a few minutes.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return TextButton(
      onPressed: _download,
      child: Text(_hasFailed ? 'Try the download again' : 'Download'),
    );
  }
}

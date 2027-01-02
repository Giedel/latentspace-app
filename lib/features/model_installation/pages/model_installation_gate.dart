import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/runtime/model_lifecycle/model_artifact_config.dart';
import '../../../core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/glint_text.dart';
import '../../backup/widgets/restore_result_notice.dart';
import '../../legal/pages/terms_page.dart';
import '../../legal/providers/terms_providers.dart';
import '../../shell/pages/app_shell.dart';

class ModelInstallationGate extends ConsumerStatefulWidget {
  const ModelInstallationGate({super.key});

  @override
  ConsumerState<ModelInstallationGate> createState() =>
      _ModelInstallationGateState();
}

class _ModelInstallationGateState extends ConsumerState<ModelInstallationGate> {
  bool _notificationPermissionRequested = false;

  @override
  void initState() {
    super.initState();
    final timing = ref.read(startupTimingProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      timing.mark('flutter.first_frame');
    });
    // Notification setup is independent of shell readiness and never blocks
    // the first frame or model startup.
    unawaited(ref.read(notificationStartupProvider.future));
    unawaited(ref.read(memoryMaintenanceProvider.future));
    unawaited(ref.read(trashMaintenanceProvider.future));
  }

  @override
  Widget build(BuildContext context) {
    // Keep the existing model startup independent of database recovery and
    // settings. The gate still withholds the interactive shell until both
    // paths have reached their real readiness conditions.
    final lifecycle = ref.watch(modelLifecycleStateProvider);
    final startup = ref.watch(startupPrerequisitesProvider);
    if (startup.hasError) {
      return _StartupRecoveryFailurePage(
        onRetry: () => ref.invalidate(startupRecoveryProvider),
      );
    }
    if (startup.isLoading) return const _ModelStartupCheckingPage();

    final termsAccepted = ref.watch(termsAcceptanceControllerProvider);
    if (termsAccepted.isLoading) return const _ModelStartupCheckingPage();
    if (termsAccepted.hasError || termsAccepted.value != true) {
      return const TermsPage(requireAcceptance: true);
    }

    final state = lifecycle.value;
    if (state?.phase == ModelLifecyclePhase.downloading) {
      unawaited(_requestDownloadNotificationPermission());
    }
    if (state == null) {
      return const _ModelStartupCheckingPage();
    }

    if (state.phase == ModelLifecyclePhase.checkingInstallation) {
      return const _ModelStartupCheckingPage();
    }

    if (state.phase == ModelLifecyclePhase.ready ||
        (state.keepAppVisible &&
            (state.phase == ModelLifecyclePhase.verifying ||
                state.phase == ModelLifecyclePhase.loading))) {
      final timing = ref.read(startupTimingProvider);
      if (state.phase == ModelLifecyclePhase.ready) {
        timing.mark('model.ready');
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        timing.mark('home.interactive');
      });
      return const RestoreResultNotice(child: AppShell());
    }

    return ModelInstallationPage(
      state: state,
      onRetry:
          (_canRetry(state.phase) ||
              (state.phase == ModelLifecyclePhase.downloading &&
                  state.downloadStatus == 'waitingForConnection'))
          ? () => ref.read(modelLifecycleManagerProvider).retry()
          : null,
    );
  }

  bool _canRetry(ModelLifecyclePhase phase) => switch (phase) {
    ModelLifecyclePhase.downloadFailed ||
    ModelLifecyclePhase.verificationFailed ||
    ModelLifecyclePhase.loadingFailed ||
    ModelLifecyclePhase.insufficientStorage => true,
    _ => false,
  };

  Future<void> _requestDownloadNotificationPermission() async {
    if (_notificationPermissionRequested) return;
    _notificationPermissionRequested = true;
    try {
      final gateway = ref.read(notificationGatewayProvider);
      await gateway.initialize();
      if (!await gateway.permissionsGranted()) {
        await gateway.requestPermissions();
      }
    } catch (_) {
      // The download stays available if notification permission is declined.
    }
  }
}

class _StartupRecoveryFailurePage extends StatelessWidget {
  const _StartupRecoveryFailurePage({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storage_rounded, size: AppSizes.iconXl),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'LatentSpace could not finish checking interrupted tasks.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              const Text(
                'Chat and task history will stay unavailable until this check succeeds. Retry startup to continue.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry startup'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelStartupCheckingPage extends StatelessWidget {
  const _ModelStartupCheckingPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [GlintText('Starting LatentSpace…')],
        ),
      ),
    );
  }
}

class ModelInstallationPage extends StatelessWidget {
  const ModelInstallationPage({super.key, required this.state, this.onRetry});

  final ModelLifecycleState state;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final phase = state.phase;
    final hasError = onRetry != null;
    final title = switch (phase) {
      ModelLifecyclePhase.checkingInstallation => 'Preparing your model',
      ModelLifecyclePhase.notInstalled => 'Installing your model',
      ModelLifecyclePhase.downloading => 'Downloading the required model',
      ModelLifecyclePhase.verifying => 'Checking the downloaded model',
      ModelLifecyclePhase.loading => 'Starting your model',
      ModelLifecyclePhase.ready => 'Model ready',
      ModelLifecyclePhase.downloadFailed => 'Download interrupted',
      ModelLifecyclePhase.verificationFailed => 'Couldn’t verify the model',
      ModelLifecyclePhase.loadingFailed => 'Couldn’t start the model',
      ModelLifecyclePhase.insufficientStorage => 'More storage is needed',
    };
    final description = switch (phase) {
      ModelLifecyclePhase.checkingInstallation ||
      ModelLifecyclePhase.notInstalled => 'LatentSpace needs Gemma 4 E2B IT to power Chat and Agent. An internet connection is needed for this first download.',
      ModelLifecyclePhase.downloading
          when state.downloadStatus == 'waitingForConnection' =>
        'An internet connection is needed for the first download. Connect to the internet and try again.',
      ModelLifecyclePhase.downloading => 'The download can continue while you use another app. Android may pause or delay background work based on device conditions.',
      ModelLifecyclePhase.verifying =>
        'Checking the downloaded file before it can be used.',
      ModelLifecyclePhase.loading =>
        'The model is being prepared for Chat and Agent.',
      ModelLifecyclePhase.ready => 'Your model is ready.',
      ModelLifecyclePhase.downloadFailed =>
        'Check your internet connection, then try the download again.',
      ModelLifecyclePhase.verificationFailed => 'The downloaded file did not pass its integrity check. Download it again to repair the installation.',
      ModelLifecyclePhase.loadingFailed => 'The model could not be started. Your download is still installed, so you can retry loading it.',
      ModelLifecyclePhase.insufficientStorage => 'Free up space on this device, then retry. The model needs about 2.5 GB plus temporary download space.',
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    hasError
                        ? Icons.cloud_off_rounded
                        : Icons.auto_awesome_rounded,
                    size: AppSizes.iconXl,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  if (hasError || phase == ModelLifecyclePhase.ready)
                    Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    )
                  else
                    GlintText(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Gemma 4 E2B IT',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  if (phase == ModelLifecyclePhase.downloading) ...[
                    const SizedBox(height: AppSpacing.xl),
                    LinearProgressIndicator(value: state.progress),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_downloadActivityLabel(state.downloadStatus)),
                        Text(
                          '${_formatBytes(state.downloadedBytes)} / '
                          '${_formatBytes(state.totalBytes ?? ModelArtifactConfig.expectedSizeBytes)}',
                        ),
                      ],
                    ),
                  ],
                  if (hasError) ...[
                    const SizedBox(height: AppSpacing.xl),
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(
                        phase == ModelLifecyclePhase.loadingFailed
                            ? 'Retry loading'
                            : state.downloadStatus == 'waitingForConnection'
                            ? 'Try again'
                            : 'Retry installation',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _downloadActivityLabel(String? status) {
    return switch (status) {
      'running' => 'Downloading now',
      'waitingForConnection' => 'Waiting for internet connection',
      _ => 'Waiting to download',
    };
  }

  String _formatBytes(int bytes) {
    if (bytes < 1_000_000) return '${(bytes / 1_000).toStringAsFixed(0)} KB';
    return '${(bytes / 1_000_000_000).toStringAsFixed(2)} GB';
  }
}

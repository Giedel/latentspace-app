import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/runtime/model_manager/model_catalog.dart';
import '../../../core/ai/runtime/model_manager/model_runtime_controller.dart';
import '../../../core/ai/runtime/model_manager/model_runtime_state.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../testing/pages/ai_runtime_test_page.dart';
import '../widgets/model_option_tile.dart';

class ModelSetupPage extends ConsumerStatefulWidget {
  const ModelSetupPage({super.key});

  @override
  ConsumerState<ModelSetupPage> createState() => _ModelSetupPageState();
}

class _ModelSetupPageState extends ConsumerState<ModelSetupPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(modelRuntimeControllerProvider.notifier).initialize(),
        );
      }
    });
  }

  void _selectModel(String modelId) {
    unawaited(
      ref.read(modelRuntimeControllerProvider.notifier).installModel(modelId),
    );
  }

  void _retry(ModelRuntimeState state) {
    final modelId = state.selectedModelId ?? ModelCatalog.models.first.id;
    _selectModel(modelId);
  }

  void _openTroubleshooting() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AiRuntimeTestPage()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final runtime = ref.watch(modelRuntimeControllerProvider);
    final content = _buildStatusContent(context, runtime);

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.modelSetupTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.md,
          AppSpacing.xl,
          AppSpacing.xxxl,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    AppStrings.modelSetupIntro,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  content,
                  if (runtime.status == ModelRuntimeStatus.needsSetup) ...[
                    const SizedBox(height: AppSpacing.lg),
                    for (final model in ModelCatalog.models)
                      ModelOptionTile(
                        model: model,
                        onSelect: () => _selectModel(model.id),
                      ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _openTroubleshooting,
                      icon: const Icon(Symbols.info_rounded),
                      label: const Text(AppStrings.openTroubleshooting),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusContent(BuildContext context, ModelRuntimeState runtime) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    switch (runtime.status) {
      case ModelRuntimeStatus.checking:
        return _StatusSurface(
          icon: Symbols.memory_rounded,
          title: AppStrings.assistantModelChecking,
          message: AppStrings.assistantModelCheckingDescription,
          child: const LinearProgressIndicator(),
        );
      case ModelRuntimeStatus.needsSetup:
        return _StatusSurface(
          icon: Symbols.download_rounded,
          title: AppStrings.assistantModelNeedsSetup,
          message: AppStrings.assistantModelNeedsSetupDescription,
        );
      case ModelRuntimeStatus.downloading:
        final progress = runtime.downloadProgress;
        final fraction = progress == null || !progress.isTotalKnown
            ? null
            : progress.receivedBytes / progress.totalBytes;
        final percent = fraction == null
            ? null
            : (fraction * 100).round().clamp(0, 100);
        return _StatusSurface(
          icon: Symbols.downloading_rounded,
          title: 'Downloading ${runtime.selectedModelName ?? 'your model'}',
          message: percent == null
              ? AppStrings.assistantModelDownloadingDescription
              : '$percent% downloaded',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LinearProgressIndicator(value: fraction),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                onPressed: () => ref
                    .read(modelRuntimeControllerProvider.notifier)
                    .cancelDownload(),
                child: const Text(AppStrings.cancelDownload),
              ),
            ],
          ),
        );
      case ModelRuntimeStatus.loading:
        return _StatusSurface(
          icon: Symbols.memory_rounded,
          title: AppStrings.assistantModelLoading,
          message: AppStrings.assistantModelLoadingDescription,
          child: const LinearProgressIndicator(),
        );
      case ModelRuntimeStatus.ready:
        return _StatusSurface(
          icon: Symbols.check_circle_outline_rounded,
          title: AppStrings.assistantModelReady,
          message: AppStrings.assistantModelReadyDescription,
          child: FilledButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Done'),
          ),
        );
      case ModelRuntimeStatus.failed:
        return _StatusSurface(
          icon: Symbols.error_outline_rounded,
          title: AppStrings.assistantModelFailed,
          message:
              runtime.errorMessage ??
              'The model could not be loaded. Retry or open troubleshooting.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: () => _retry(runtime),
                child: const Text(AppStrings.retryDownload),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Your downloaded data is kept so a retry can continue safely.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
    }
  }
}

class _StatusSurface extends StatelessWidget {
  const _StatusSurface({
    required this.icon,
    required this.title,
    required this.message,
    this.child,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppSurface(
      tone: AppSurfaceTone.plain,
      padding: const EdgeInsets.all(AppSpacing.lg),
      border: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: AppSizes.iconLg, color: colors.primary),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      message,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (child != null) ...[const SizedBox(height: AppSpacing.lg), child!],
        ],
      ),
    );
  }
}

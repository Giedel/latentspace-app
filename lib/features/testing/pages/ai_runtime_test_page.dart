import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/status_chip.dart';
import '../controllers/ai_runtime_test_controller.dart';
import '../models/ai_runtime_test_state.dart';

/// Temporary screen for testing the LiteRT-LM runtime on a physical Android device.
class AiRuntimeTestPage extends ConsumerStatefulWidget {
  const AiRuntimeTestPage({super.key});

  @override
  ConsumerState<AiRuntimeTestPage> createState() => _AiRuntimeTestPageState();
}

class _AiRuntimeTestPageState extends ConsumerState<AiRuntimeTestPage> {
  late final TextEditingController _promptController;

  @override
  void initState() {
    super.initState();
    _promptController = TextEditingController(
      text: 'Explain what an offline AI assistant is.',
    );
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiRuntimeTestControllerProvider);
    final controller = ref.read(aiRuntimeTestControllerProvider.notifier);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Runtime Test'),
        actions: [
          IconButton(
            icon: const Icon(Symbols.refresh_rounded),
            tooltip: 'Refresh models',
            onPressed: state.isGenerating || state.isLoadingModel
                ? null
                : controller.refreshModels,
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.xxxl,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LOCAL INFERENCE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.primary,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'A small, honest window into the on-device model runtime.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (state.errorMessage != null) ...[
            AppSurface(
              tone: AppSurfaceTone.raised,
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Icon(Symbols.error_outline_rounded, color: colors.error),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      state.errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss error',
                    icon: const Icon(Symbols.close_rounded),
                    onPressed: controller.clearError,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIconBadge(
                      icon: Symbols.memory_rounded,
                      size: 38,
                      iconSize: AppSizes.iconSm,
                      color: state.isModelLoaded ? Colors.green : null,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        'Runtime Status',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    StatusChip(
                      label: state.isModelLoaded
                          ? 'Loaded'
                          : state.isLoadingModel
                          ? 'Loading...'
                          : 'Not Loaded',
                      color: state.isModelLoaded
                          ? Colors.green
                          : state.isLoadingModel
                          ? Colors.orange
                          : Colors.grey,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Model: ${state.selectedModel?.displayName ?? "None selected"}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Status: ${state.statusMessage}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          letterSpacing: 0.1,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Model Management', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.md),
                if (state.isImporting) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: LinearProgressIndicator(
                      value: state.importProgress > 0
                          ? state.importProgress
                          : null,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    state.importMessage ?? 'Importing model...',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (state.availableModels.isNotEmpty) ...[
                  _ModelPicker(state: state, controller: controller),
                  const SizedBox(height: AppSpacing.md),
                ],
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Symbols.file_upload_rounded),
                      label: const Text('Import Model (SAF)'),
                      onPressed:
                          state.isImporting ||
                              state.isGenerating ||
                              state.isLoadingModel
                          ? null
                          : controller.pickAndImportModel,
                    ),
                    FilledButton.icon(
                      icon: state.isLoadingModel
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Symbols.download_done_rounded),
                      label: const Text('Load Model'),
                      onPressed:
                          state.selectedModel == null ||
                              state.isModelLoaded ||
                              state.isLoadingModel
                          ? null
                          : controller.loadModel,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Symbols.close_rounded),
                      label: const Text('Unload Model'),
                      onPressed: !state.isModelLoaded || state.isGenerating
                          ? null
                          : controller.unloadModel,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Prompt & Inference',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    if (state.isGenerating)
                      Row(
                        children: [
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Streaming...',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _promptController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'Enter prompt for Gemma 4...',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton.icon(
                      icon: const Icon(Symbols.play_arrow_rounded),
                      label: const Text('Generate'),
                      onPressed: !state.isModelLoaded || state.isGenerating
                          ? null
                          : () => controller.generate(_promptController.text),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Symbols.stop_rounded),
                      label: const Text('Cancel'),
                      onPressed: state.isGenerating
                          ? controller.cancelGeneration
                          : null,
                    ),
                    TextButton.icon(
                      icon: const Icon(Symbols.clear_all_rounded),
                      label: const Text('Clear'),
                      onPressed: state.streamedResponse.isEmpty
                          ? null
                          : controller.clearResponse,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Response Output', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.md),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(
                    minHeight: 120,
                    maxHeight: 360,
                  ),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      state.streamedResponse.isEmpty
                          ? (state.isGenerating
                                ? 'Waiting for first token...'
                                : 'No response generated yet.')
                          : state.streamedResponse,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelPicker extends StatelessWidget {
  const _ModelPicker({required this.state, required this.controller});

  final AiRuntimeTestState state;
  final AiRuntimeTestNotifier controller;

  @override
  Widget build(BuildContext context) {
    final uniqueMap = {
      for (final model in state.availableModels) model.modelPath: model,
    };
    final nameCounts = <String, int>{};
    for (final model in uniqueMap.values) {
      nameCounts[model.displayName] = (nameCounts[model.displayName] ?? 0) + 1;
    }
    final selectedPath = uniqueMap.containsKey(state.selectedModel?.modelPath)
        ? state.selectedModel?.modelPath
        : uniqueMap.keys.firstOrNull;

    return DropdownButtonFormField<String>(
      key: ValueKey('model_dropdown_${selectedPath}_${uniqueMap.length}'),
      initialValue: selectedPath,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Available .litertlm Models',
      ),
      items: uniqueMap.values.map((model) {
        final isDuplicateName = (nameCounts[model.displayName] ?? 0) > 1;
        final label = isDuplicateName
            ? '${model.displayName} (${model.modelPath})'
            : model.displayName;
        return DropdownMenuItem<String>(
          value: model.modelPath,
          child: Text(label, overflow: TextOverflow.ellipsis),
        );
      }).toList(),
      onChanged: state.isModelLoaded || state.isLoadingModel
          ? null
          : (path) {
              if (path != null) controller.selectModelByPath(path);
            },
    );
  }
}

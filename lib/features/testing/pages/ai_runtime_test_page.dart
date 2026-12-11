import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/ai_runtime_test_controller.dart';
import '../../../shared/widgets/status_chip.dart';

import 'package:material_symbols_icons/symbols.dart';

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
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          if (state.errorMessage != null) ...[
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Row(
                  children: [
                    Icon(
                      Symbols.error_outline_rounded,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        state.errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Symbols.close_rounded),
                      onPressed: controller.clearError,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Card(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        state.isModelLoaded
                            ? Symbols.memory_rounded
                            : Symbols.memory_rounded,
                        color: state.isModelLoaded
                            ? Colors.green
                            : theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Runtime Status',
                        style: theme.textTheme.titleMedium,
                      ),
                      const Spacer(),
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
                  const Divider(height: 20),
                  Text(
                    'Model: ${state.selectedModel?.displayName ?? "None selected"}',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Status: ${state.statusMessage}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // 3. Model Management Section
          Card(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Model Management', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  if (state.isImporting) ...[
                    LinearProgressIndicator(
                      value: state.importProgress > 0
                          ? state.importProgress
                          : null,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      state.importMessage ?? 'Importing model...',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (state.availableModels.isNotEmpty) ...[
                    Builder(
                      builder: (context) {
                        final uniqueMap = {
                          for (final m in state.availableModels) m.modelPath: m,
                        };
                        final nameCounts = <String, int>{};
                        for (final m in uniqueMap.values) {
                          nameCounts[m.displayName] =
                              (nameCounts[m.displayName] ?? 0) + 1;
                        }
                        final selectedPath =
                            uniqueMap.containsKey(
                              state.selectedModel?.modelPath,
                            )
                            ? state.selectedModel?.modelPath
                            : uniqueMap.keys.firstOrNull;

                        return DropdownButtonFormField<String>(
                          key: ValueKey(
                            'model_dropdown_${selectedPath}_${uniqueMap.length}',
                          ),
                          initialValue: selectedPath,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Available .litertlm Models',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          items: uniqueMap.values.map((model) {
                            final isDuplicateName =
                                (nameCounts[model.displayName] ?? 0) > 1;
                            final label = isDuplicateName
                                ? '${model.displayName} (${model.modelPath})'
                                : model.displayName;
                            return DropdownMenuItem<String>(
                              value: model.modelPath,
                              child: Text(
                                label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: state.isModelLoaded || state.isLoadingModel
                              ? null
                              : (path) {
                                  if (path != null) {
                                    controller.selectModelByPath(path);
                                  }
                                },
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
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
          ),
          const SizedBox(height: 16),
          // 4. Generation Controls Section
          Card(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Prompt & Inference',
                        style: theme.textTheme.titleMedium,
                      ),
                      const Spacer(),
                      if (state.isGenerating)
                        const Row(
                          children: [
                            SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Streaming...',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.blue,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _promptController,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Enter prompt for Gemma 4...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Symbols.play_arrow_rounded),
                        label: const Text('Generate'),
                        onPressed: !state.isModelLoaded || state.isGenerating
                            ? null
                            : () => controller.generate(_promptController.text),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Symbols.stop_rounded),
                        label: const Text('Cancel'),
                        onPressed: state.isGenerating
                            ? controller.cancelGeneration
                            : null,
                      ),
                      const SizedBox(width: 8),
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
          ),
          const SizedBox(height: 16),
          // 5. Streamed Response Area
          Card(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Response Output', style: theme.textTheme.titleMedium),
                  const Divider(height: 16),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(
                      minHeight: 120,
                      maxHeight: 360,
                    ),
                    padding: const EdgeInsets.all(12.0),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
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
                          height: 1.4,
                        ),
                      ),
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
}

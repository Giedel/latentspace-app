import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/legal/terms_content.dart';
import '../../../core/theme/app_tokens.dart';
import '../providers/terms_providers.dart';

/// Displays the bundled Terms and Conditions.
///
/// When [requireAcceptance] is true, the page acts as a blocking gate with an
/// acknowledgement checkbox and accept button. Otherwise it opens read-only
/// from Settings or About.
class TermsPage extends ConsumerStatefulWidget {
  const TermsPage({super.key, this.requireAcceptance = false});

  final bool requireAcceptance;

  @override
  ConsumerState<TermsPage> createState() => _TermsPageState();
}

class _TermsPageState extends ConsumerState<TermsPage> {
  bool _checked = false;
  bool _submitting = false;
  String? _error;

  Future<void> _accept() async {
    if (!_checked || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(termsAcceptanceControllerProvider.notifier).accept();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Could not save your acceptance. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return PopScope(
      canPop: !widget.requireAcceptance,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.requireAcceptance,
          title: const Text(AppStrings.termsRowTitle),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.maxContentWidth,
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.xl,
                        AppSpacing.md,
                        AppSpacing.xl,
                        AppSpacing.xxl,
                      ),
                      children: [
                        Row(
                          children: [
                            Icon(
                              Symbols.gavel_rounded,
                              size: AppSizes.iconLg,
                              color: colors.primary,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    TermsContent.title,
                                    style: theme.textTheme.titleLarge,
                                  ),
                                  Text(
                                    'Version ${TermsContent.currentVersion} · '
                                    'Updated ${TermsContent.lastUpdated}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          TermsContent.intro,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        for (final section in TermsContent.sections) ...[
                          Text(
                            section.heading,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            section.body,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                      ],
                    ),
                  ),
                  if (widget.requireAcceptance)
                    _AcceptanceBar(
                      checked: _checked,
                      submitting: _submitting,
                      error: _error,
                      onChanged: _submitting
                          ? null
                          : (value) =>
                              setState(() => _checked = value ?? false),
                      onAccept: _checked && !_submitting ? _accept : null,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AcceptanceBar extends StatelessWidget {
  const _AcceptanceBar({
    required this.checked,
    required this.submitting,
    required this.error,
    required this.onChanged,
    required this.onAccept,
  });

  final bool checked;
  final bool submitting;
  final String? error;
  final ValueChanged<bool?>? onChanged;
  final VoidCallback? onAccept;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: colors.surface,
      shape: Border(top: BorderSide(color: colors.outlineVariant)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.md,
          AppSpacing.xl,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CheckboxListTile(
              key: const ValueKey('terms-accept-checkbox'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: checked,
              onChanged: onChanged,
              title: Text(
                AppStrings.termsAcceptCheckbox,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                error!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            FilledButton(
              key: const ValueKey('terms-accept-button'),
              onPressed: onAccept,
              child: submitting
                  ? const SizedBox.square(
                      dimension: AppSizes.iconSm,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(AppStrings.termsAcceptButton),
            ),
          ],
        ),
      ),
    );
  }
}

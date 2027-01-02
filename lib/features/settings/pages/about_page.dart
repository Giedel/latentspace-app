import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/assistant_badge.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../legal/pages/terms_page.dart';
import '../widgets/settings_row.dart';

/// Dedicated About page, opened from the About row in Settings.
///
/// It only repeats information that already exists in the app constants and
/// strings; no version or build number is shown because the app does not read
/// package metadata at runtime yet.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.aboutSection)),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.lg,
          AppSpacing.xl,
          AppSpacing.xxxl,
        ),
        children: [
          AppReveal(
            child: Row(
              children: [
                AssistantBadge(
                  size: 52,
                  iconSize: 24,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppConstants.appTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        AppConstants.appTagline,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          letterSpacing: 0.2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          AppReveal(
            offset: 10,
            child: Text(
              AppStrings.aboutDescription,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          SettingsRow(
            icon: Symbols.gavel_rounded,
            title: AppStrings.termsRowTitle,
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const TermsPage())),
          ),
        ],
      ),
    );
  }
}

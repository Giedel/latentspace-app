/// One titled section of the Terms and Conditions document.
class TermsSection {
  const TermsSection({required this.heading, required this.body});

  final String heading;
  final String body;
}

/// Versioned Terms and Conditions bundled with the application.
///
/// Bump [currentVersion] whenever material changes require existing users to
/// review and accept the updated terms again on next launch.
///
/// NOTE: Replace placeholder organization, jurisdiction, and contact details
/// with reviewed legal copy before public store release.
abstract final class TermsContent {
  /// Monotonic identifier stored in settings when the user accepts.
  static const String currentVersion = '1.0.0';

  static const String lastUpdated = 'January 2, 2027';

  static const String title = 'Terms and Conditions';

  static const String intro =
      'Please read these Terms and Conditions carefully before using '
      'LatentSpace. By tapping "Accept and continue", you agree to these terms.';

  static const List<TermsSection> sections = [
    TermsSection(
      heading: '1. Local-First Data Ownership',
      body:
          'LatentSpace is designed to store your notes, schedules, tasks, '
          'finances, memories, and conversations locally on your device. '
          'You retain ownership of the data you create and are responsible '
          'for keeping backups of important records.',
    ),
    TermsSection(
      heading: '2. Optional Google Drive Backup',
      body:
          'If you choose to connect Google Drive, LatentSpace uploads '
          'database backup snapshots to your own private Google Drive app '
          'data folder. LatentSpace does not operate a central server storing '
          'your backups. Your use of Google Drive is also subject to Google '
          'Terms of Service and Privacy Policy.',
    ),
    TermsSection(
      heading: '3. On-Device AI and Receipt OCR',
      body:
          'AI responses and receipt text recognition (OCR) run locally on '
          'your device. Outputs may be incomplete or inaccurate, including '
          'extracted amounts, currencies, dates, or merchants. Always review '
          'extracted receipt data and assistant actions before saving or '
          'relying on them.',
    ),
    TermsSection(
      heading: '4. Not Financial or Legal Advice',
      body:
          'LatentSpace helps you organize personal information and track '
          'finances, but it does not provide financial, accounting, tax, '
          'medical, or legal advice.',
    ),
    TermsSection(
      heading: '5. Acceptable Use',
      body:
          'You agree to use LatentSpace only for lawful purposes and in '
          'compliance with applicable laws. You must not attempt to reverse '
          'engineer, disrupt, or misuse third-party integrations accessed '
          'through the app.',
    ),
    TermsSection(
      heading: '6. Disclaimers and Limitation of Liability',
      body:
          'LatentSpace is provided "as is" and "as available" without '
          'warranties of any kind, express or implied. To the fullest extent '
          'permitted by applicable law, [Legal Entity Name] is not liable for '
          'data loss, inaccurate OCR or AI results, or indirect, incidental, '
          'or consequential damages arising from your use of the app.',
    ),
    TermsSection(
      heading: '7. Updates to These Terms',
      body:
          'We may update these Terms and Conditions from time to time. When '
          'material changes are made, you will be asked to review and accept '
          'the new version before continuing to use the app.',
    ),
    TermsSection(
      heading: '8. Contact',
      body:
          'Questions about these terms may be sent to [support@example.com]. '
          'Governing law: [Jurisdiction].',
    ),
  ];
}

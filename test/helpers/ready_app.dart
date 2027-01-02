import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/legal/providers/terms_providers.dart';

class _AcceptedTermsController extends TermsAcceptanceController {
  @override
  Future<bool> build() async => true;
}

/// Overrides that let a full `LatentSpaceApp` reach its shell in a test.
///
/// `ModelInstallationGate` waits for the on-device model and Terms acceptance.
/// No model exists in a test, so without these the gate keeps its looping
/// startup animation or blocks on Terms and `pumpAndSettle` never reaches the
/// shell.
List<Override> readyAppOverrides(AppDatabase database) => [
  appDatabaseProvider.overrideWithValue(database),
  modelLifecycleStateProvider.overrideWith(
    (ref) => Stream.value(
      const ModelLifecycleState(phase: ModelLifecyclePhase.ready),
    ),
  ),
  termsAcceptanceControllerProvider.overrideWith(_AcceptedTermsController.new),
  // Real notification startup needs platform plugins.
  notificationStartupProvider.overrideWith((ref) async {}),
];

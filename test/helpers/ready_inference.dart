import 'dart:async';

import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';

/// A coordinator whose model is loaded, which generation requires.
///
/// A scripted engine loads at once, so this is ready before the first
/// asynchronous step of a test completes.
InferenceCoordinator readyInferenceCoordinator(InferenceEngine engine) {
  final coordinator = InferenceCoordinator(engine);
  unawaited(coordinator.loadModel('test-model'));
  return coordinator;
}

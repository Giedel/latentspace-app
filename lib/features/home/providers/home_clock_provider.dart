import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The clock behind the greeting and the date; tests replace it.
final homeClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Compatibility facade for pre-model routing callers.
///
/// Chat routing now consumes [AssistantIntentRouter] and must not use
/// trigger-word patterns. This type is retained only until the final call
/// surface is migrated.
abstract final class AssistantRequestRouter {}

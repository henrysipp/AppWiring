/// Sends an intent to its handler. The sender never learns who that is.
public protocol IntentDispatcher: Sendable {
  @MainActor func send(_ intent: some Sendable)
}

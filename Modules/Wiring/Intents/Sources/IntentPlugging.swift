/// Where a feature's generated `plugHandlers` registers its handlers. The app's router conforms.
public protocol IntentPlugging {
  /// `make` runs each time `intent` is sent.
  @MainActor func plug<I>(_ intent: I.Type, _ make: @escaping @MainActor () -> some IntentHandler<I>)
}

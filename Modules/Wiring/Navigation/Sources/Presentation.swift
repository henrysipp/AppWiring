import CoreGraphics

public enum Presentation: Sendable {
  /// Goes on the top-most stack: the sheet's if one is up, otherwise the selected tab's.
  case push(PushOptions = PushOptions())
  case sheet(SheetOptions = SheetOptions())
  case fullScreen(CoverOptions = CoverOptions())

  public static var push: Self {
    .push()
  }

  public static var sheet: Self {
    .sheet()
  }

  public static var fullScreen: Self {
    .fullScreen()
  }

  public static var replace: Self {
    .push(PushOptions(placement: .replacingTop))
  }
}

public struct PushOptions: Sendable {
  public enum Placement: Sendable {
    case onTop
    /// Back goes to the screen below the one replaced.
    case replacingTop
    /// Clears the stack down to this screen.
    case asRoot
  }

  public var placement: Placement
  public var animated: Bool
  public var hidesTabBar: Bool

  public init(placement: Placement = .onTop, animated: Bool = true, hidesTabBar: Bool = false) {
    self.placement = placement
    self.animated = animated
    self.hidesTabBar = hidesTabBar
  }
}

public struct SheetOptions: Sendable {
  /// Gives the sheet its own stack, so a later `.push` goes inside it.
  public var wrapsInStack: Bool
  public var detents: Set<SheetDetent>
  public var showsDragIndicator: Bool
  public var allowsSwipeToDismiss: Bool
  public var backgroundInteraction: SheetBackgroundInteraction
  public var cornerRadius: CGFloat?
  /// Added to what the presenter's container already has. Screens pushed inside the sheet get it too.
  public var environment: ScreenEnvironment

  public init(
    wrapsInStack: Bool = true,
    detents: Set<SheetDetent> = [.large],
    showsDragIndicator: Bool = false,
    allowsSwipeToDismiss: Bool = true,
    backgroundInteraction: SheetBackgroundInteraction = .disabled,
    cornerRadius: CGFloat? = nil,
    environment: ScreenEnvironment = .none
  ) {
    self.wrapsInStack = wrapsInStack
    self.detents = detents
    self.showsDragIndicator = showsDragIndicator
    self.allowsSwipeToDismiss = allowsSwipeToDismiss
    self.backgroundInteraction = backgroundInteraction
    self.cornerRadius = cornerRadius
    self.environment = environment
  }
}

public enum SheetDetent: Hashable, Sendable {
  case medium
  case large
  /// A share of the tallest height a sheet can have, from 0 to 1.
  case fraction(CGFloat)
  case height(CGFloat)
}

/// Whether touches reach the screen behind a sheet.
public enum SheetBackgroundInteraction: Hashable, Sendable {
  case disabled
  /// Taller detents dim and block the screen behind.
  case enabledUpThrough(SheetDetent)
}

public struct CoverOptions: Sendable {
  /// Gives the cover its own stack, so a later `.push` goes inside it.
  public var wrapsInStack: Bool
  public var transition: PresentationTransition
  /// Added to what the presenter's container already has. Screens pushed inside the cover get it too.
  public var environment: ScreenEnvironment

  public init(wrapsInStack: Bool = true, transition: PresentationTransition = .standard, environment: ScreenEnvironment = .none) {
    self.wrapsInStack = wrapsInStack
    self.transition = transition
    self.environment = environment
  }

  public static func zoom(from source: ZoomSourceID, wrapsInStack: Bool = true) -> Self {
    CoverOptions(wrapsInStack: wrapsInStack, transition: .zoom(from: source))
  }
}

public enum PresentationTransition: Hashable, Sendable {
  case standard
  /// Grows out of the view marked with `zoomSource(_:)` and shrinks back into it. Without one on
  /// screen it is the standard transition.
  case zoom(from: ZoomSourceID)
}

import Navigation
import UIKit

/// One screen in a stack, as the engine's state reports it.
public struct Entry: Identifiable {
  public let id: Screen.ID
  public let presentation: Presentation
  /// What a caller attached when presenting, such as the legacy destination the screen was built from.
  public let tag: AnyHashable?
}

/// A sheet or cover that is up.
public struct Container: Identifiable {
  /// The id of the screen it was presented with.
  public let id: Screen.ID
  public let root: Entry
  /// Screens pushed inside it. Always empty when it has no stack of its own.
  public let pushed: [Entry]
}

struct Record {
  let entry: Entry
  let controller: UIViewController

  var id: Screen.ID {
    entry.id
  }
}

struct Sheet {
  let root: Record
  var pushed: [Record] = []
  /// What UIKit presents: `stack` when there is one, otherwise a plain wrapper around the root.
  let container: UIViewController
  let stack: UINavigationController?
  /// Everything inherited from the containers below plus this one's own.
  let environment: ScreenEnvironment
  /// The root stack the bottom sheet went up over.
  let origin: StackID

  var ids: [Screen.ID] {
    [root.id] + pushed.map(\.id)
  }
}

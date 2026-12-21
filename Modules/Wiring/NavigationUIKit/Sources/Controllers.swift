import UIKit

/// Reports back-swipes and back-button taps, which change a stack without the engine asking.
@MainActor
final class NavigationObserver: NSObject, UINavigationControllerDelegate {
  weak var engine: NavigationEngine?

  func navigationController(_ controller: UINavigationController, didShow _: UIViewController, animated _: Bool) {
    engine?.stackDidShow(controller)
  }
}

final class SheetStackController: UINavigationController {
  var onDismissed: (() -> Void)?

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isBeingDismissed { onDismissed?() }
  }
}

/// Holds a sheet's root when the sheet has no stack, so any view controller can report its own dismissal.
final class SheetContainerController: UIViewController {
  var onDismissed: (() -> Void)?
  private let content: UIViewController

  init(content: UIViewController) {
    self.content = content
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder _: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    addChild(content)
    content.view.frame = view.bounds
    content.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(content.view)
    content.didMove(toParent: self)
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isBeingDismissed { onDismissed?() }
  }
}

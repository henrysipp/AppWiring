import Navigation
import UIKit

extension SheetOptions {
  @MainActor
  func apply(to controller: UIViewController) {
    controller.modalPresentationStyle = .pageSheet
    controller.isModalInPresentation = !allowsSwipeToDismiss
    guard let sheet = controller.sheetPresentationController else { return }
    // UIKit wants at least one, smallest first.
    let ordered = detents.sorted { $0.nominalHeight < $1.nominalHeight }
    sheet.detents = ordered.isEmpty ? [.large()] : ordered.map(\.detent)
    sheet.prefersGrabberVisible = showsDragIndicator
    sheet.preferredCornerRadius = cornerRadius
    if case .enabledUpThrough(let detent) = backgroundInteraction {
      sheet.largestUndimmedDetentIdentifier = detent.identifier
    }
  }
}

extension SheetDetent {
  var identifier: UISheetPresentationController.Detent.Identifier {
    switch self {
    case .medium: .medium
    case .large: .large
    case .fraction(let fraction): .init("fraction-\(fraction)")
    case .height(let height): .init("height-\(height)")
    }
  }

  /// Only for ordering. A fraction is taken of a typical phone's sheet height.
  var nominalHeight: CGFloat {
    switch self {
    case .medium: 400
    case .large: 800
    case .fraction(let fraction): 800 * fraction
    case .height(let height): height
    }
  }

  @MainActor var detent: UISheetPresentationController.Detent {
    switch self {
    case .medium: .medium()
    case .large: .large()
    case .fraction(let fraction): .custom(identifier: identifier) { $0.maximumDetentValue * fraction }
    case .height(let height): .custom(identifier: identifier) { _ in height }
    }
  }
}

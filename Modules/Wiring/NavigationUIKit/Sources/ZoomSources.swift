import Navigation
import SwiftUI
import UIKit

/// The views on screen that a zoom transition can start from.
@MainActor
final class ZoomSources {
  private final class Weak {
    weak var view: UIView?

    init(_ view: UIView) {
      self.view = view
    }
  }

  private var views: [ZoomSourceID: [Weak]] = [:]

  func add(_ view: UIView, for id: ZoomSourceID) {
    views[id, default: []].removeAll { $0.view == nil || $0.view === view }
    views[id, default: []].append(Weak(view))
  }

  func remove(_ view: UIView) {
    for id in views.keys {
      views[id]?.removeAll { $0.view == nil || $0.view === view }
    }
    views = views.filter { !$0.value.isEmpty }
  }

  /// The same id can be on a screen further down the stack too, so the newest one in a window wins.
  func view(for id: ZoomSourceID) -> UIView? {
    views[id]?.last { $0.view?.window != nil }?.view
  }
}

struct ZoomSourceAnchor: UIViewRepresentable {
  let id: ZoomSourceID
  let sources: ZoomSources

  func makeUIView(context _: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: UIView, context _: Context) {
    sources.remove(view)
    sources.add(view, for: id)
  }
}

import Navigation
@testable import NavigationUIKit
import Testing
import UIKit

@MainActor
struct ZoomSourcesTests {
  private static let photo = ZoomSourceID("photos/1")

  private static func window(with views: UIView...) -> UIWindow {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
    views.forEach(window.addSubview)
    return window
  }

  @Test
  func view_forRegisteredSourceOnScreen_returnsIt() {
    // Given a source in a window
    let sources = ZoomSources()
    let view = UIView()
    let window = Self.window(with: view)
    sources.add(view, for: Self.photo)

    // When the source is looked up
    let found = sources.view(for: Self.photo)

    // Then it is the registered view
    #expect(found === view)
    _ = window
  }

  @Test
  func view_forSourceOffScreen_returnsNil() {
    // Given a source that is not in a window
    let sources = ZoomSources()
    let view = UIView()
    sources.add(view, for: Self.photo)

    // When the source is looked up
    let found = sources.view(for: Self.photo)

    // Then there is nothing to zoom from
    #expect(found == nil)
  }

  @Test
  func view_withTheSameIdOnTwoScreens_returnsTheNewest() {
    // Given the same id registered by an older and a newer view, both on screen
    let sources = ZoomSources()
    let older = UIView()
    let newer = UIView()
    let window = Self.window(with: older, newer)
    sources.add(older, for: Self.photo)
    sources.add(newer, for: Self.photo)

    // When the source is looked up
    let found = sources.view(for: Self.photo)

    // Then the newest one wins
    #expect(found === newer)
    _ = window
  }

  @Test
  func remove_dropsTheView() {
    // Given a registered source on screen
    let sources = ZoomSources()
    let view = UIView()
    let window = Self.window(with: view)
    sources.add(view, for: Self.photo)

    // When it is removed
    sources.remove(view)

    // Then it can no longer be found
    #expect(sources.view(for: Self.photo) == nil)
    _ = window
  }

  @Test
  func view_afterTheSourceIsReleased_returnsNil() {
    // Given a source that has gone away
    let sources = ZoomSources()
    var view: UIView? = UIView()
    if let view { sources.add(view, for: Self.photo) }
    view = nil

    // When the source is looked up
    let found = sources.view(for: Self.photo)

    // Then nothing is returned
    #expect(found == nil)
  }
}

import Navigation
@testable import NavigationUIKit
import SwiftUI
import Testing
import UIKit

@MainActor
struct NavigationEngineTests {
  private static let projects = StackID("projects")
  private static let more = StackID("more")

  private static func screen(_ presentation: Presentation = .push) -> Screen {
    Screen(presentation: presentation) { Text("Screen") }
  }

  private static func tags(_ entries: [Entry]) -> [String] {
    entries.compactMap { $0.tag as? String }
  }

  @Test
  func present_push_appendsToSelectedStack() {
    // Given an engine on the projects stack
    let engine = NavigationEngine(selectedStack: Self.projects)

    // When two screens are pushed
    engine.present(Self.screen(), tag: "a")
    engine.present(Self.screen(), tag: "b")

    // Then both are on the projects stack in order, and other stacks are empty
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["a", "b"])
    #expect(engine.entries(in: Self.more).isEmpty)
  }

  @Test
  func present_replace_swapsTheTopScreen() {
    // Given a stack with two screens
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(), tag: "a")
    engine.present(Self.screen(), tag: "b")

    // When a screen is presented as a replacement
    engine.present(Self.screen(.replace), tag: "c")

    // Then it takes the top screen's place
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["a", "c"])
  }

  @Test
  func present_asRoot_clearsTheStack() {
    // Given a stack with two screens
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(), tag: "a")
    engine.present(Self.screen(), tag: "b")

    // When a screen is pushed as the root
    engine.present(Self.screen(.push(PushOptions(placement: .asRoot))), tag: "c")

    // Then it is the only screen left
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["c"])
  }

  @Test
  func present_pushWhileSheetIsUp_goesInsideTheSheet() {
    // Given a sheet over a stack with one screen
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(), tag: "a")
    engine.present(Self.screen(.sheet), tag: "sheet")

    // When a screen is pushed
    engine.present(Self.screen(), tag: "b")

    // Then it is in the sheet and the stack underneath is unchanged
    #expect(Self.tags(engine.containers.flatMap(\.pushed)) == ["b"])
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["a"])
  }

  @Test
  func present_pushOntoSheetWithoutStack_dropsTheScreen() {
    // Given a sheet that has no stack of its own
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(.sheet(SheetOptions(wrapsInStack: false))), tag: "sheet")

    // When a screen is pushed
    engine.present(Self.screen(), tag: "b")

    // Then it goes nowhere
    #expect(engine.containers.flatMap(\.pushed).isEmpty)
    #expect(engine.entries(in: Self.projects).isEmpty)
  }

  @Test
  func pop_whileSheetIsUp_popsInsideTheSheet() {
    // Given a sheet with a pushed screen over a stack with one screen
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(), tag: "a")
    engine.present(Self.screen(.sheet), tag: "sheet")
    engine.present(Self.screen(), tag: "b")

    // When popping twice
    engine.pop()
    engine.pop()

    // Then only the sheet's pushed screen is gone
    #expect(engine.containers.count == 1)
    #expect(engine.containers.flatMap(\.pushed).isEmpty)
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["a"])
  }

  @Test
  func dismiss_closesOnlyTheTopSheet() {
    // Given two stacked sheets
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(.sheet), tag: "first")
    engine.present(Self.screen(.fullScreen), tag: "second")

    // When dismissing
    engine.dismiss()

    // Then the first sheet is still up
    #expect(Self.tags(engine.containers.map(\.root)) == ["first"])
  }

  @Test
  func hidesTabBar_followsTheTopScreenOfTheSelectedStack() {
    // Given a screen that hides the tab bar on top of the projects stack
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen())
    engine.present(Self.screen(.push(PushOptions(hidesTabBar: true))))
    let hiddenOnTop = engine.hidesTabBar

    // When another tab is selected, then the screen is popped
    engine.selectedStack = Self.more
    let hiddenOnOtherTab = engine.hidesTabBar
    engine.selectedStack = Self.projects
    engine.pop(animated: false)

    // Then the tab bar is hidden only while that screen is on top of the selected stack
    #expect(hiddenOnTop)
    #expect(!hiddenOnOtherTab)
    #expect(!engine.hidesTabBar)
  }

  @Test
  func popTo_leavesTheNamedScreenOnTop() {
    // Given a stack with three screens
    let engine = NavigationEngine(selectedStack: Self.projects)
    let first = Self.screen()
    engine.present(first, tag: "a")
    engine.present(Self.screen(), tag: "b")
    engine.present(Self.screen(), tag: "c")

    // When popping to the first, then to a screen that is not there
    let found = engine.pop(to: first.id)
    let missing = engine.pop(to: UUID())

    // Then the first is on top and the unknown id reports false
    #expect(found)
    #expect(!missing)
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["a"])
  }

  @Test
  func close_stackScreen_removesItAndEverythingAbove() {
    // Given a stack with three screens and a sheet over it
    let engine = NavigationEngine(selectedStack: Self.projects)
    let second = Self.screen()
    engine.present(Self.screen(), tag: "a")
    engine.present(second, tag: "b")
    engine.present(Self.screen(), tag: "c")
    engine.present(Self.screen(.sheet), tag: "sheet")

    // When the second screen is closed
    engine.close(second.id)

    // Then it, the screen above it and the sheet are gone
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["a"])
    #expect(engine.containers.isEmpty)
  }

  @Test
  func setEntries_replacesTheStack() {
    // Given a stack with one screen
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(), tag: "a")

    // When its entries are set
    engine.setEntries([(Self.screen(), "x"), (Self.screen(), "y")], in: Self.projects)

    // Then the stack holds the new screens
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["x", "y"])
  }

  @Test
  func controller_followsTheStack() {
    // Given a stack with one screen pushed before its controller exists
    let engine = NavigationEngine(selectedStack: Self.projects)
    engine.present(Self.screen(), tag: "a")
    let controller = engine.controller(for: Self.projects) { Text("Root") }

    // When another screen is pushed and then the stack is popped to its root
    engine.present(Self.screen(), tag: "b")
    let pushed = controller.viewControllers.count
    engine.popToRoot()

    // Then the controller held the root plus both screens, and now only the root
    #expect(pushed == 3)
    #expect(controller.viewControllers.count == 1)
  }

  @Test
  func stackDidShow_dropsScreensUIKitPopped() {
    // Given a stack with two screens shown by a controller
    let engine = NavigationEngine(selectedStack: Self.projects)
    let controller = engine.controller(for: Self.projects) { Text("Root") }
    engine.present(Self.screen(), tag: "a")
    engine.present(Self.screen(), tag: "b")

    // When UIKit pops one on its own, as a back swipe does
    controller.popViewController(animated: false)
    engine.stackDidShow(controller)

    // Then the engine's state matches
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["a"])
  }

  @Test
  func presentForResult_finish_returnsTheValueAndClosesTheScreen() async {
    // Given a screen presented for a result
    let engine = NavigationEngine(selectedStack: Self.projects)
    var finish: Finish<String>?
    let result = Task {
      await engine.present(.sheet, tag: nil) { (handle: Finish<String>) in
        finish = handle
        return Text("Picker")
      }
    }
    while finish == nil {
      await Task.yield()
    }

    // When the screen finishes twice
    finish?("picked")
    finish?("ignored")

    // Then the first value comes back and the sheet is closed
    #expect(await result.value == "picked")
    #expect(engine.containers.isEmpty)
  }

  @Test
  func presentForResult_poppedWithoutFinishing_returnsNil() async {
    // Given a pushed screen presented for a result
    let engine = NavigationEngine(selectedStack: Self.projects)
    let result = Task {
      await engine.present(.push, tag: nil) { (_: Finish<String>) in Text("Picker") }
    }
    while engine.entries(in: Self.projects).isEmpty {
      await Task.yield()
    }

    // When it is popped
    engine.pop()

    // Then the caller gets nil
    #expect(await result.value == nil)
  }

  @Test
  func presentForResult_sheetDismissedByUIKit_returnsNil() async {
    // Given a sheet presented for a result
    let engine = NavigationEngine(selectedStack: Self.projects)
    let result = Task {
      await engine.present(.sheet, tag: nil) { (_: Finish<String>) in Text("Picker") }
    }
    while engine.containers.isEmpty {
      await Task.yield()
    }

    // When UIKit reports the sheet dismissed, as a swipe down does
    engine.sheetDidDismiss(engine.containers[0].id)

    // Then the caller gets nil and the sheet is gone
    #expect(await result.value == nil)
    #expect(engine.containers.isEmpty)
  }

  @Test
  func presentForResult_callerCancelled_closesTheScreenAndReturnsNil() async {
    // Given a sheet presented for a result
    let engine = NavigationEngine(selectedStack: Self.projects)
    let result = Task {
      await engine.present(.sheet, tag: nil) { (_: Finish<String>) in Text("Picker") }
    }
    while engine.containers.isEmpty {
      await Task.yield()
    }

    // When the caller is cancelled
    result.cancel()

    // Then it gets nil and the sheet is closed
    #expect(await result.value == nil)
    #expect(engine.containers.isEmpty)
  }

  @Test
  func presentForResult_optionalResultFinishedWithNil_isNotTheSameAsClosed() async {
    // Given a screen whose result is optional
    let engine = NavigationEngine(selectedStack: Self.projects)
    var finish: Finish<String?>?
    let result = Task {
      await engine.present(.sheet, tag: nil) { (handle: Finish<String?>) in
        finish = handle
        return Text("Picker")
      }
    }
    while finish == nil {
      await Task.yield()
    }

    // When it finishes with nil
    finish?(nil)

    // Then the caller can tell it finished
    #expect(await result.value == .some(nil))
  }

  @Test
  func stackDidShow_screenPushedDuringABackSwipe_stays() async throws {
    // Given a stack in a window showing one screen
    let engine = NavigationEngine(selectedStack: Self.projects)
    let controller = engine.controller(for: Self.projects) { Text("Root") }
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
    window.rootViewController = controller
    window.makeKeyAndVisible()
    engine.present(Screen(presentation: .push(PushOptions(animated: false))) { Text("A") }, tag: "a")

    // When UIKit reports a back swipe that finished just as another screen was pushed
    engine.present(Self.screen(), tag: "b")
    controller.setViewControllers([controller.viewControllers[0]], animated: false)
    engine.stackDidShow(controller)

    // Then only the screen the swipe removed is gone, and the controller ends up showing the new one
    #expect(Self.tags(engine.entries(in: Self.projects)) == ["b"])
    try await Task.sleep(for: .seconds(1))
    #expect(controller.viewControllers.count == 2)
  }

  @Test
  func presentSheet_beforeTheStackIsInAWindow_showsOnceItIs() {
    // Given a sheet requested before the stack is on screen
    let engine = NavigationEngine(selectedStack: Self.projects)
    let controller = engine.controller(for: Self.projects) { Text("Root") }
    engine.present(Self.screen(.sheet), tag: "sheet")
    #expect(controller.presentedViewController == nil)

    // When the stack appears in a window
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
    window.rootViewController = controller
    window.makeKeyAndVisible()
    engine.stackDidShow(controller)

    // Then the sheet is presented
    #expect(controller.presentedViewController != nil)
    #expect(engine.containers.count == 1)
  }

  @Test
  func close_stackScreenOnAnotherTab_leavesTheSheetUp() {
    // Given a screen on one tab and a sheet opened from another
    let engine = NavigationEngine(selectedStack: Self.projects)
    let screen = Self.screen()
    engine.present(screen, tag: "a")
    engine.selectedStack = Self.more
    engine.present(Self.screen(.sheet), tag: "sheet")

    // When the first tab's screen is closed
    engine.close(screen.id)

    // Then the sheet stays
    #expect(engine.entries(in: Self.projects).isEmpty)
    #expect(engine.containers.count == 1)
  }

  @Test
  func reset_closesEverythingAndRebuildsRoots() async {
    // Given a stack with a screen, a sheet and a caller waiting on it
    let engine = NavigationEngine(selectedStack: Self.projects)
    let before = engine.controller(for: Self.projects) { Text("Root") }
    engine.present(Self.screen(), tag: "a")
    let result = Task {
      await engine.present(.sheet, tag: nil) { (_: Finish<String>) in Text("Picker") }
    }
    while engine.containers.isEmpty {
      await Task.yield()
    }

    // When the engine is reset
    engine.reset()

    // Then nothing is left, the caller gets nil and the stack gets a new controller
    #expect(engine.entries(in: Self.projects).isEmpty)
    #expect(engine.containers.isEmpty)
    #expect(await result.value == nil)
    #expect(engine.controller(for: Self.projects) { Text("Root") } !== before)
  }

  @Test
  func resizeSheet_selectsTheSizeOnTheTopSheet() {
    // Given a half-height sheet on screen that can also be full height
    let engine = NavigationEngine(selectedStack: Self.projects)
    let controller = engine.controller(for: Self.projects) { Text("Root") }
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 640))
    window.rootViewController = controller
    window.makeKeyAndVisible()
    engine.present(Self.screen(.sheet(SheetOptions(detents: [.medium, .large]))), tag: "sheet")

    // When it is resized to full height
    engine.resizeSheet(to: .large)

    // Then UIKit has that size selected
    #expect(controller.presentedViewController?.sheetPresentationController?.selectedDetentIdentifier == .large)
  }

  @Test
  func sheetOptions_detentsAreAppliedSmallestFirst() {
    // Given a sheet that asks for three sizes
    let controller = UIViewController()
    let options = SheetOptions(detents: [.large, .fraction(0.25), .medium])

    // When they are applied
    options.apply(to: controller)

    // Then UIKit gets them in height order
    let identifiers = controller.sheetPresentationController?.detents.map(\.identifier)
    #expect(identifiers == [SheetDetent.fraction(0.25).identifier, .medium, .large])
  }

  @Test
  func navigator_presentOnMainThread_appliesBeforeReturning() {
    // Given the engine seen as a feature's navigator
    let engine = NavigationEngine(selectedStack: Self.projects)
    let navigator: any Navigator = engine

    // When a feature presents and pops through it
    navigator.present(.push) { Text("One") }
    navigator.present(.push) { Text("Two") }
    navigator.pop()

    // Then the stack already reflects it
    #expect(engine.entries(in: Self.projects).count == 1)
  }
}

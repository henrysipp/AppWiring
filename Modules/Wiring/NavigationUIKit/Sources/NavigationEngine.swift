import Navigation
import SwiftUI
import UIKit

/// Owns every navigation controller in the app. Its state is the source of truth and UIKit follows it.
@Observable
@MainActor
public final class NavigationEngine {
  /// Applied to every screen made after it is set.
  public var environment: ScreenEnvironment

  /// The root stack that `.push` goes to while no sheet or cover is up.
  public var selectedStack: StackID

  /// Where the first sheet or cover is presented from when the selected stack is not on screen.
  @ObservationIgnored public var fallbackPresenter: (@MainActor () -> UIViewController?)?

  /// Sheets and covers, bottom first.
  public var containers: [Container] {
    sheets.map { Container(id: $0.root.id, root: $0.root.entry, pushed: $0.pushed.map(\.entry)) }
  }

  /// Whether the screen on top of the selected stack asked for the tab bar to go away.
  public var hidesTabBar: Bool {
    guard case .push(let options) = stacks[selectedStack]?.last?.entry.presentation else { return false }
    return options.hidesTabBar
  }

  private var stacks: [StackID: [Record]] = [:]
  private var sheets: [Sheet] = []

  @ObservationIgnored private var controllers: [StackID: UINavigationController] = [:]
  @ObservationIgnored private var roots: [StackID: UIHostingController<AnyView>] = [:]
  /// Each resumes a caller of the result-returning `present` with nil.
  @ObservationIgnored private var waiters: [Screen.ID: () -> Void] = [:]
  /// Screens UIKit has finished putting on a stack. One that is missing from a stack before then was not popped.
  @ObservationIgnored private var shown: Set<Screen.ID> = []
  @ObservationIgnored let zoomSources = ZoomSources()
  @ObservationIgnored private let observer = NavigationObserver()

  // UIKit drops a present or dismiss that starts while another is animating, so they run one at a time.
  @ObservationIgnored private var modalQueue: [(_ done: @escaping () -> Void) -> Void] = []
  @ObservationIgnored private var modalBusy = false

  public init(selectedStack: StackID, environment: ScreenEnvironment = .none) {
    self.selectedStack = selectedStack
    self.environment = environment
    observer.engine = self
  }

  // MARK: - Root stacks

  /// The controller for a root stack, made on first use with `root` as its bottom screen.
  public func controller(for stack: StackID, root: @escaping @MainActor () -> some View) -> UINavigationController {
    if let controller = controllers[stack] { return controller }
    let rootHost = host(root(), in: .none)
    let controller = UINavigationController(rootViewController: rootHost)
    controller.delegate = observer
    controllers[stack] = controller
    roots[stack] = rootHost
    sync(controller, with: stacks[stack] ?? [], animated: false)
    return controller
  }

  /// Renders the bottom screen of `stack` again with new inputs. Its SwiftUI state is kept.
  public func updateRoot(of stack: StackID, root: @MainActor () -> some View) {
    roots[stack]?.rootView = content(root(), in: .none)
  }

  /// Closes every screen and forgets every stack, for when the signed-in session ends.
  public func reset() {
    let ids = sheets.flatMap(\.ids) + stacks.values.flatMap { $0.map(\.id) }
    if let bottom = sheets.first?.container {
      enqueueModal { done in
        guard let presenter = bottom.presentingViewController else { return done() }
        presenter.dismiss(animated: false) { done() }
      }
    }
    sheets = []
    stacks = [:]
    controllers = [:]
    roots = [:]
    closed(ids)
  }

  public func entries(in stack: StackID) -> [Entry] {
    (stacks[stack] ?? []).map(\.entry)
  }

  /// Replaces everything above the first `count` screens of `stack`. The screens kept are not rebuilt.
  public func setEntries(
    _ screens: [(screen: Screen, tag: AnyHashable?)],
    in stack: StackID,
    keeping count: Int = 0,
    animated: Bool = false
  ) {
    let old = stacks[stack] ?? []
    let records = Array(old.prefix(count)) + records(for: screens, in: .none)
    stacks[stack] = records
    sync(controllers[stack], with: records, animated: animated)
    closed(old.dropFirst(count).map(\.id))
  }

  /// The same for the screens pushed inside the top-most sheet or cover.
  public func setContainerEntries(
    _ screens: [(screen: Screen, tag: AnyHashable?)],
    keeping count: Int = 0,
    animated: Bool = false
  ) {
    guard let top = sheets.indices.last, let stack = sheets[top].stack else { return }
    let old = sheets[top].pushed
    let records = Array(old.prefix(count)) + records(for: screens, in: sheets[top].environment)
    sheets[top].pushed = records
    sync(stack, with: records, animated: animated)
    closed(old.dropFirst(count).map(\.id))
  }

  // MARK: - Presenting

  public func present(_ screen: Screen, tag: AnyHashable? = nil) {
    present(Entry(id: screen.id, presentation: screen.presentation, tag: tag)) { environment in
      self.host(screen.content, in: environment)
    }
  }

  /// For legacy screens that are still view controllers.
  public func present(_ viewController: UIViewController, as presentation: Presentation, tag: AnyHashable? = nil) {
    present(Entry(id: UUID(), presentation: presentation, tag: tag)) { _ in viewController }
  }

  /// Returns what the screen finished with, or nil if it closed any other way.
  public func present<Result: Sendable>(
    _ presentation: Presentation,
    tag: AnyHashable?,
    @ViewBuilder _ screen: @escaping @MainActor (Finish<Result>) -> some View
  ) async -> Result? {
    let id = UUID()
    // A cancelled caller closes the screen, which resumes it with nil.
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        guard !Task.isCancelled else { return continuation.resume(returning: nil) }
        waiters[id] = { continuation.resume(returning: nil) }
        let finish = Finish<Result> { [weak self] result in
          guard let self, waiters.removeValue(forKey: id) != nil else { return }
          continuation.resume(returning: result)
          close(id)
        }
        present(Screen(id: id, presentation: presentation) { screen(finish) }, tag: tag)
      }
    } onCancel: {
      Task { @MainActor in self.close(id) }
    }
  }

  // MARK: - Closing

  /// Removes the top screen of the top-most stack.
  public func pop(animated: Bool = true) {
    if let top = sheets.indices.last {
      guard let removed = sheets[top].pushed.popLast() else { return }
      sync(sheets[top].stack, with: sheets[top].pushed, animated: animated)
      closed([removed.id])
    } else {
      guard let removed = stacks[selectedStack]?.popLast() else { return }
      sync(controllers[selectedStack], with: stacks[selectedStack] ?? [], animated: animated)
      closed([removed.id])
    }
  }

  /// Leaves the entry with `id` on top of its stack. Returns false when no stack holds it.
  @discardableResult
  public func pop(to id: Screen.ID, animated: Bool = true) -> Bool {
    switch locate(id) {
    case .sheetRoot(let sheet):
      trim(sheet: sheet, to: 0, animated: animated)
    case .sheetPushed(let sheet, let index):
      trim(sheet: sheet, to: index + 1, animated: animated)
    case .stack(let stack, let index):
      trim(stack: stack, to: index + 1, animated: animated)
    case nil:
      return false
    }
    return true
  }

  /// Nil means the selected stack.
  public func popToRoot(of stack: StackID? = nil, animated: Bool = true) {
    trim(stack: stack ?? selectedStack, to: 0, animated: animated)
  }

  /// Closes the top-most sheet or cover.
  public func dismiss(animated: Bool = true) {
    removeSheets(from: sheets.count - 1, animated: animated)
  }

  /// Resizes the top-most sheet to one of the sizes it was presented with.
  public func resizeSheet(to detent: SheetDetent) {
    guard let sheet = sheets.last?.container.sheetPresentationController else { return }
    sheet.animateChanges { sheet.selectedDetentIdentifier = detent.identifier }
  }

  public func dismissAll(animated: Bool = true) {
    removeSheets(from: 0, animated: animated)
  }

  /// Closes the screen with `id` wherever it is, along with anything on top of it.
  public func close(_ id: Screen.ID, animated: Bool = true) {
    switch locate(id) {
    case .sheetRoot(let sheet):
      removeSheets(from: sheet, animated: animated)
    case .sheetPushed(let sheet, let index):
      removeSheets(from: sheet + 1, animated: animated)
      trim(sheet: sheet, to: index, animated: animated)
    case .stack(let stack, let index):
      if sheets.first?.origin == stack { removeSheets(from: 0, animated: animated) }
      trim(stack: stack, to: index, animated: animated)
    case nil:
      break
    }
  }

  // MARK: - Private

  private enum Location {
    case sheetRoot(sheet: Int)
    case sheetPushed(sheet: Int, index: Int)
    case stack(StackID, index: Int)
  }

  private func locate(_ id: Screen.ID) -> Location? {
    for (sheet, value) in sheets.enumerated() {
      if value.root.id == id { return .sheetRoot(sheet: sheet) }
      if let index = value.pushed.firstIndex(where: { $0.id == id }) { return .sheetPushed(sheet: sheet, index: index) }
    }
    for (stack, records) in stacks {
      if let index = records.firstIndex(where: { $0.id == id }) { return .stack(stack, index: index) }
    }
    return nil
  }

  private func records(for screens: [(screen: Screen, tag: AnyHashable?)], in container: ScreenEnvironment) -> [Record] {
    screens.map { screen, tag in
      Record(
        entry: Entry(id: screen.id, presentation: screen.presentation, tag: tag),
        controller: host(screen.content, in: container)
      )
    }
  }

  func host(_ view: some View, in container: ScreenEnvironment) -> UIHostingController<AnyView> {
    UIHostingController(rootView: content(view, in: container))
  }

  func content(_ view: some View, in container: ScreenEnvironment) -> AnyView {
    let sources = zoomSources
    return AnyView(
      environment.adding(container).apply(to: view)
        .environment(\.navigator, self)
        .environment(\.zoomSourceAnchor) { AnyView(ZoomSourceAnchor(id: $0, sources: sources)) }
    )
  }

  private func present(_ entry: Entry, content: (ScreenEnvironment) -> UIViewController) {
    switch entry.presentation {
    case .push(let options):
      push(entry, options: options, content: content)
    case .sheet(let options):
      presentModal(entry, wrapsInStack: options.wrapsInStack, environment: options.environment, content: content) {
        options.apply(to: $0)
      }
    case .fullScreen(let options):
      presentModal(entry, wrapsInStack: options.wrapsInStack, environment: options.environment, content: content) {
        $0.modalPresentationStyle = .fullScreen
        guard case .zoom(let source) = options.transition else { return }
        let sources = zoomSources
        // A nil source makes UIKit fall back to its standard transition.
        $0.preferredTransition = .zoom { _ in sources.view(for: source) }
      }
    }
  }

  private func push(_ entry: Entry, options: PushOptions, content: (ScreenEnvironment) -> UIViewController) {
    if let top = sheets.indices.last {
      // A sheet without a stack has nowhere to push to, so the screen closes before it shows.
      guard let stack = sheets[top].stack else { return closed([entry.id]) }
      let controller = content(sheets[top].environment)
      var records = sheets[top].pushed
      let removed = Self.place(Record(entry: entry, controller: controller), options.placement, in: &records)
      sheets[top].pushed = records
      sync(stack, with: records, animated: options.animated)
      closed(removed)
    } else {
      let controller = content(.none)
      var records = stacks[selectedStack] ?? []
      let removed = Self.place(Record(entry: entry, controller: controller), options.placement, in: &records)
      stacks[selectedStack] = records
      sync(controllers[selectedStack], with: records, animated: options.animated)
      closed(removed)
    }
  }

  private static func place(_ record: Record, _ placement: PushOptions.Placement, in records: inout [Record]) -> [Screen.ID] {
    var removed: [Record] = []
    switch placement {
    case .onTop:
      break
    case .replacingTop:
      if let top = records.popLast() { removed = [top] }
    case .asRoot:
      removed = records
      records = []
    }
    records.append(record)
    return removed.map(\.id)
  }

  private func trim(sheet: Int, to count: Int, animated: Bool) {
    guard sheets.indices.contains(sheet), sheets[sheet].pushed.count > count else { return }
    let gone = sheets[sheet].pushed[count...].map(\.id)
    sheets[sheet].pushed.removeSubrange(count...)
    sync(sheets[sheet].stack, with: sheets[sheet].pushed, animated: animated)
    closed(gone)
  }

  private func trim(stack: StackID, to count: Int, animated: Bool) {
    guard let records = stacks[stack], records.count > count else { return }
    stacks[stack] = Array(records[..<count])
    sync(controllers[stack], with: stacks[stack] ?? [], animated: animated)
    closed(records[count...].map(\.id))
  }

  /// Makes `controller` show its root followed by `records`. UIKit picks a push or pop animation from the difference.
  private func sync(_ controller: UINavigationController?, with records: [Record], animated: Bool) {
    guard let controller, let root = controller.viewControllers.first else { return }
    let wanted = [root] + records.map(\.controller)
    guard controller.viewControllers != wanted else { return }
    let animates = animated && controller.viewIfLoaded?.window != nil
    controller.setViewControllers(wanted, animated: animates)
    if !animates { shown.formUnion(records.map(\.id)) }
  }

  private func closed(_ ids: [Screen.ID]) {
    shown.subtract(ids)
    for id in ids {
      waiters.removeValue(forKey: id)?()
    }
  }

  private func enqueueModal(_ work: @escaping (_ done: @escaping () -> Void) -> Void) {
    modalQueue.append(work)
    runModalQueue()
  }

  private func runModalQueue() {
    guard !modalBusy, !modalQueue.isEmpty else { return }
    modalBusy = true
    let work = modalQueue.removeFirst()
    work { [weak self] in
      self?.modalBusy = false
      self?.runModalQueue()
    }
  }
}

// MARK: - Sheets and covers

extension NavigationEngine {
  private func presentModal(
    _ entry: Entry,
    wrapsInStack: Bool,
    environment added: ScreenEnvironment,
    content: (ScreenEnvironment) -> UIViewController,
    configure: (UIViewController) -> Void
  ) {
    let environment = (sheets.last?.environment ?? .none).adding(added)
    let root = Record(entry: entry, controller: content(environment))
    let onDismissed = { [weak self] in
      guard let self else { return }
      sheetDidDismiss(entry.id)
    }

    let container: UIViewController
    var stack: UINavigationController?
    if wrapsInStack {
      let controller = SheetStackController(rootViewController: root.controller)
      controller.delegate = observer
      controller.onDismissed = onDismissed
      container = controller
      stack = controller
    } else {
      let controller = SheetContainerController(content: root.controller)
      controller.onDismissed = onDismissed
      container = controller
    }
    configure(container)
    let origin = sheets.first?.origin ?? selectedStack
    sheets.append(Sheet(root: root, container: container, stack: stack, environment: environment, origin: origin))
    enqueuePresentation(of: entry.id)
  }

  /// Shows a recorded sheet. One with nothing on screen to present from stays recorded until a stack appears.
  private func enqueuePresentation(of id: Screen.ID) {
    enqueueModal { [weak self] done in
      guard let self, let index = sheets.firstIndex(where: { $0.root.id == id }) else { return done() }
      let container = sheets[index].container
      guard container.presentingViewController == nil, let presenter = presenter(forSheetAt: index) else { return done() }
      // UIKit drops a present that starts during another transition and never calls its completion.
      if let transition = presenter.transitionCoordinator {
        transition.animate(alongsideTransition: nil) { [weak self] _ in
          done()
          self?.enqueuePresentation(of: id)
        }
        return
      }
      var isDone = false
      let finish = {
        guard !isDone else { return }
        isDone = true
        done()
      }
      presenter.present(container, animated: true) { [weak self] in
        finish()
        // A sheet requested above this one had nothing to present from until now.
        self?.presentPendingSheets()
      }
      if container.presentingViewController == nil {
        // UIKit refused, so the sheet will never show.
        sheetDidDismiss(id)
        finish()
      }
    }
  }

  private func presenter(forSheetAt index: Int) -> UIViewController? {
    if index > 0 {
      let below = sheets[index - 1].container
      return below.presentingViewController == nil ? nil : below
    }
    let stack = controllers[sheets[index].origin]
    var top = stack?.viewIfLoaded?.window == nil ? fallbackPresenter?() : stack
    // Something the engine does not own, such as a file importer, may already be up.
    while let presented = top?.presentedViewController, !presented.isBeingDismissed {
      top = presented
    }
    return top
  }

  func presentPendingSheets() {
    for sheet in sheets where sheet.container.presentingViewController == nil {
      enqueuePresentation(of: sheet.root.id)
    }
  }

  private func removeSheets(from index: Int, animated: Bool) {
    guard sheets.indices.contains(index) else { return }
    let container = sheets[index].container
    let gone = sheets[index...].flatMap(\.ids)
    sheets.removeSubrange(index...)
    enqueueModal { done in
      guard let presenter = container.presentingViewController else { return done() }
      presenter.dismiss(animated: animated) { done() }
    }
    closed(gone)
  }
}

// MARK: - Changes UIKit made on its own

extension NavigationEngine {
  func stackDidShow(_ controller: UINavigationController) {
    let onStack = Set(controller.viewControllers.map(ObjectIdentifier.init))
    // A screen pushed while a back swipe was finishing is missing too, but UIKit never showed it, so it stays.
    func split(_ records: [Record]) -> (kept: [Record], gone: [Screen.ID]) {
      let popped = records.filter { shown.contains($0.id) && !onStack.contains(ObjectIdentifier($0.controller)) }
      let gone = Set(popped.map(\.id))
      let kept = records.filter { !gone.contains($0.id) }
      shown.formUnion(kept.filter { onStack.contains(ObjectIdentifier($0.controller)) }.map(\.id))
      return (kept, Array(gone))
    }
    if let stack = controllers.first(where: { $0.value === controller })?.key {
      let (kept, gone) = split(stacks[stack] ?? [])
      if !gone.isEmpty {
        stacks[stack] = kept
        closed(gone)
      }
      sync(controller, with: kept, animated: true)
    } else if let sheet = sheets.firstIndex(where: { $0.stack === controller }) {
      let (kept, gone) = split(sheets[sheet].pushed)
      if !gone.isEmpty {
        sheets[sheet].pushed = kept
        closed(gone)
      }
      sync(controller, with: kept, animated: true)
    }
    presentPendingSheets()
  }

  /// A swipe down, `@Environment(\.dismiss)` and a legacy `dismiss(animated:)` all end up here.
  func sheetDidDismiss(_ id: Screen.ID) {
    guard let index = sheets.firstIndex(where: { $0.root.id == id }) else { return }
    let gone = sheets[index...].flatMap(\.ids)
    sheets.removeSubrange(index...)
    closed(gone)
  }
}

import Navigation
import SwiftUI
import UIKit

/// One tab of a `TabsView`.
public struct TabItem: Identifiable {
  public let id: StackID
  let title: String
  let image: UIImage?
  let badge: String?
  let makeController: @MainActor (NavigationEngine) -> UIViewController
  let update: @MainActor (NavigationEngine, UIViewController) -> Void

  /// A tab that shows one of the engine's root stacks.
  public static func stack(
    _ id: StackID,
    title: String,
    image: UIImage?,
    badge: String? = nil,
    @ViewBuilder root: @escaping @MainActor () -> some View
  ) -> TabItem {
    TabItem(
      id: id,
      title: title,
      image: image,
      badge: badge,
      makeController: { $0.controller(for: id, root: root) },
      update: { engine, _ in engine.updateRoot(of: id, root: root) }
    )
  }

  /// A tab that lays out its own content, which can still embed the stack for `id` with a `StackView`.
  public static func view(
    _ id: StackID,
    title: String,
    image: UIImage?,
    badge: String? = nil,
    @ViewBuilder content: @escaping @MainActor () -> some View
  ) -> TabItem {
    TabItem(
      id: id,
      title: title,
      image: image,
      badge: badge,
      makeController: { $0.host(content(), in: .none) },
      update: { engine, controller in
        (controller as? UIHostingController<AnyView>)?.rootView = engine.environment.apply(to: content())
      }
    )
  }
}

/// The app's tab bar. A SwiftUI `TabView` drops the titles and toolbars of screens hosted in a
/// `UINavigationController`, so the tabs are UIKit's as well.
public struct TabsView: View {
  private let engine: NavigationEngine
  private let tint: Color?
  private let accessory: AnyView?
  private let items: [TabItem]

  public init(engine: NavigationEngine, tint: Color? = nil, accessory: AnyView? = nil, items: [TabItem]) {
    self.engine = engine
    self.tint = tint
    self.accessory = accessory
    self.items = items
  }

  public var body: some View {
    TabsRepresentable(
      engine: engine,
      items: items,
      selected: engine.selectedStack,
      hidesTabBar: engine.hidesTabBar,
      tint: tint,
      accessory: accessory
    )
    .ignoresSafeArea()
  }
}

private struct TabsRepresentable: UIViewControllerRepresentable {
  let engine: NavigationEngine
  let items: [TabItem]
  let selected: StackID
  let hidesTabBar: Bool
  let tint: Color?
  let accessory: AnyView?

  func makeCoordinator() -> Coordinator {
    Coordinator(engine: engine)
  }

  func makeUIViewController(context: Context) -> UITabBarController {
    let controller = UITabBarController()
    controller.delegate = context.coordinator
    controller.viewControllers = items.map { item in
      let content = item.makeController(engine)
      content.tabBarItem = UITabBarItem(title: item.title, image: item.image, selectedImage: nil)
      context.coordinator.stacks[ObjectIdentifier(content)] = item.id
      return content
    }
    return controller
  }

  func updateUIViewController(_ controller: UITabBarController, context: Context) {
    // Matched by position, so `items` has to keep its order and count.
    for (item, content) in zip(items, controller.viewControllers ?? []) {
      content.tabBarItem.title = item.title
      content.tabBarItem.image = item.image
      content.tabBarItem.badgeValue = item.badge
      item.update(engine, content)
    }
    if let index = items.firstIndex(where: { $0.id == selected }), controller.selectedIndex != index {
      controller.selectedIndex = index
    }
    controller.tabBar.tintColor = tint.map { UIColor($0) }
    if controller.isTabBarHidden != hidesTabBar {
      controller.setTabBarHidden(hidesTabBar, animated: true)
    }
    context.coordinator.show(accessory, in: controller, environment: engine.environment)
  }

  @MainActor
  final class Coordinator: NSObject, UITabBarControllerDelegate {
    let engine: NavigationEngine
    var stacks: [ObjectIdentifier: StackID] = [:]
    private var accessoryHost: UIHostingController<AnyView>?

    init(engine: NavigationEngine) {
      self.engine = engine
    }

    func tabBarController(_: UITabBarController, didSelect viewController: UIViewController) {
      guard let stack = stacks[ObjectIdentifier(viewController)], engine.selectedStack != stack else { return }
      engine.selectedStack = stack
    }

    func show(_ accessory: AnyView?, in controller: UITabBarController, environment: ScreenEnvironment) {
      guard let accessory else {
        if accessoryHost != nil {
          accessoryHost = nil
          controller.setBottomAccessory(nil, animated: true)
        }
        return
      }
      if let accessoryHost {
        accessoryHost.rootView = environment.apply(to: accessory)
      } else {
        let host = UIHostingController(rootView: environment.apply(to: accessory))
        host.view.backgroundColor = .clear
        accessoryHost = host
        controller.setBottomAccessory(UITabAccessory(contentView: host.view), animated: true)
      }
    }
  }
}

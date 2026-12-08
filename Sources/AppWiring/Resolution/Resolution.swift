import SwiftUI

/// What opening an intent leads to.
public enum Resolution {
    /// Show this screen.
    case view(AnyView)
    /// Open a different intent instead (feature flag, sign-in, replacement screen).
    case redirect(AnyRouteIntent)
    /// The intent can't be opened (missing, not permitted). Shown in place of the screen.
    case unavailable(reason: String)

    public static func show(_ view: some View) -> Self {
        .view(AnyView(view))
    }

    public static func redirect(to intent: some RouteIntent) -> Self {
        .redirect(AnyRouteIntent(intent))
    }

    /// The redirect target, if this is a redirect.
    public var redirectTarget: AnyRouteIntent? {
        guard case let .redirect(intent) = self else { return nil }
        return intent
    }

    public var isView: Bool {
        guard case .view = self else { return false }
        return true
    }

    /// The reason, if the intent couldn't be opened.
    public var unavailableReason: String? {
        guard case let .unavailable(reason) = self else { return nil }
        return reason
    }
}

/// Turns an intent into a `Resolution`. Owned by the feature that handles the intent.
///
/// Use a resolver (rather than a plain view registration) when opening the intent needs a
/// decision first: fetch to check the target exists or is permitted, check a feature flag,
/// or redirect. Ordinary content loading still belongs in the view model's `start()`.
@MainActor
public protocol RouteResolver<Intent> {
    associatedtype Intent: RouteIntent

    /// `tools.router` is the router of the stack the screen will show in.
    func resolve(_ intent: Intent, tools: Toolbox) async -> Resolution
}

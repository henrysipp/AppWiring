import Intents
import Navigation
import os

public struct LoggedOutToolbox: Sendable {
    public let logger: Logger
    public let dispatcher: any IntentDispatcher
    public let navigator: any Navigator

    public init(logger: Logger, dispatcher: any IntentDispatcher, navigator: any Navigator) {
        self.logger = logger
        self.dispatcher = dispatcher
        self.navigator = navigator
    }
}

public struct Toolbox: Sendable {
    public let logger: Logger
    public let dispatcher: any IntentDispatcher
    public let navigator: any Navigator
    public let session: UserSession

    public init(logger: Logger, dispatcher: any IntentDispatcher, navigator: any Navigator, session: UserSession) {
        self.logger = logger
        self.dispatcher = dispatcher
        self.navigator = navigator
        self.session = session
    }
}

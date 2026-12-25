import Foundation
import Intents
import NotesInterface

public struct DeleteNoteHandler: IntentHandler {
  public init(toolbox _: LoggedOutToolbox) {}

  public func handle(_ intent: DeleteNoteIntent) {
    guard let id = UUID(uuidString: intent.id) else { return }
    Sockets.noteStore.delete(id)
  }
}

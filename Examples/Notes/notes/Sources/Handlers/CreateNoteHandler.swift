import Intents
import NotesInterface
import os

public struct CreateNoteHandler: IntentHandler {
  private let toolbox: LoggedOutToolbox

  public init(toolbox: LoggedOutToolbox) {
    self.toolbox = toolbox
  }

  public func handle(_ intent: CreateNoteIntent) {
    Sockets.noteStore.save(Note(body: intent.body))
    toolbox.logger.debug("Created a note")
  }
}

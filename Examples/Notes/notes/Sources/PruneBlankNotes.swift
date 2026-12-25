import NotesInterface
import StartupInterface

public struct PruneBlankNotes: StartupJob {
  static func plug() -> Self { Self() }

  public func run() async {
    let store = Sockets.noteStore
    for note in store.all() where note.isBlank {
      store.delete(note.id)
    }
  }
}

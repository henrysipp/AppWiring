import Foundation
import NotesInterface
import StartupInterface

public struct SampleNotes: StartupJob {
  static func plug() -> Self { Self() }

  public func run() async {
    let store = Sockets.noteStore
    guard store.all().isEmpty else { return }
    let bodies = [
      "Groceries\noat milk, coffee, two lemons",
      "Trip ideas\n\nLisbon in April or the coast in June",
    ]
    for (offset, body) in bodies.enumerated() {
      store.save(Note(body: body, modified: Date(timeIntervalSinceNow: -60 * Double(offset))))
    }
  }
}

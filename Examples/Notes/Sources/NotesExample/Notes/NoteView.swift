import SwiftUI

struct NoteView: View {
    let note: Note

    var body: some View {
        Text(note.title)
            .font(.largeTitle)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(note.title)
    }
}

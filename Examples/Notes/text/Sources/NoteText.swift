/// Runs of letters and digits, so "oat-milk" counts as two.
public func wordCount(of text: String) -> Int {
  text.split { !$0.isLetter && !$0.isNumber }.count
}

/// The first line with visible text, or nil for a blank note.
public func title(of text: String) -> String? {
  text.split(whereSeparator: \.isNewline)
    .lazy
    .map { $0.trimmingPrefix(while: \.isWhitespace) }
    .first { !$0.isEmpty }
    .map { String($0.reversed().drop(while: \.isWhitespace).reversed()) }
}

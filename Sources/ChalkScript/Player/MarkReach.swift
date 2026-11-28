import Foundation

/// Which marks of a line a speech synthesizer has reached, from the character range of each word it
/// is about to speak (EXP-10). A synthesizer that reports where it is in the text needs nothing
/// more to tell a player that the voice has reached a mark.
public struct MarkReach: Sendable {
    private var pending: [(offset: Int, name: String)]

    /// A line's marks, positioned by UTF-16 offset in its spoken form, which is how a synthesizer
    /// counts the characters of the text it is given.
    public init(_ line: Line) {
        let spoken = line.spoken?.unicodeScalars ?? String.UnicodeScalarView()
        pending = line.marks.map { mark in
            (String(String.UnicodeScalarView(spoken.prefix(mark.offset))).utf16.count, mark.name)
        }.sorted { $0.offset < $1.offset }
    }

    /// The marks the voice has reached now that it is about to speak the word that begins at
    /// `location` (a UTF-16 offset), each only once, in order. A mark after the last word is never
    /// reached this way; the end of the line releases it.
    public mutating func reached(wordAt location: Int) -> [String] {
        var out: [String] = []
        while let next = pending.first, next.offset <= location {
            out.append(next.name)
            pending.removeFirst()
        }
        return out
    }
}

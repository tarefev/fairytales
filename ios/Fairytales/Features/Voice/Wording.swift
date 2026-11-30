import Foundation

nonisolated extension String {
    /// The same words with every word of one or two letters holding on to the word after it,
    /// so that no «a», «no», «of» or «in» is left at the end of a line (decided 2026-11-18;
    /// owner: «маленькие слова подклеивать»). For the app's own lines and the server's answers,
    /// never for the person's words. A short word with punctuation on it, «no,», is left alone.
    var gluedShortWords: String {
        let words = split(separator: " ", omittingEmptySubsequences: false)
        var glued = ""
        for (index, word) in words.enumerated() {
            glued += word
            guard index < words.count - 1 else { break }
            let holds = !word.isEmpty && word.count <= 2 && word.allSatisfy(\.isLetter) && !words[index + 1].isEmpty
            glued += holds ? "\u{00A0}" : " "
        }
        return glued
    }
}

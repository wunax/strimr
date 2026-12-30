import Foundation

/// Cuts a long text into pieces small enough to be focused one after another, which is how a remote scrolls it.
enum ReviewTextChunks {
    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…"]
    /// Followed by the next sentence without a space.
    private static let fullWidthSentenceEnds: Set<Character> = ["。", "！", "？"]

    /// Ends each piece at a paragraph, else at a sentence, else at a space. Only a text without any is cut anywhere.
    static func split(_ text: String, limit: Int = 280) -> [String] {
        text
            .split(whereSeparator: \.isNewline)
            .flatMap { split(paragraph: $0, limit: max(limit, 1)) }
    }

    private static func split(paragraph: Substring, limit: Int) -> [String] {
        var chunks: [String] = []
        var rest = paragraph
        while rest.count > limit {
            let head = rest.prefix(limit)
            let cut = sentenceCut(in: head) ?? head.lastIndex(where: \.isWhitespace) ?? head.endIndex
            // A space at the very start would leave an empty piece and never get further.
            let end = cut > rest.startIndex ? cut : head.endIndex
            append(rest[..<end], to: &chunks)
            rest = rest[end...]
        }
        append(rest, to: &chunks)
        return chunks
    }

    /// After the last sentence that ends in the second half, so pieces do not get tiny.
    private static func sentenceCut(in head: Substring) -> Substring.Index? {
        let middle = head.index(head.startIndex, offsetBy: head.count / 2)
        return head.indices.reversed()
            .prefix { $0 >= middle }
            .first { index in
                if fullWidthSentenceEnds.contains(head[index]) {
                    return true
                }
                // Not the point in "3.5".
                let next = head.index(after: index)
                return sentenceEnds.contains(head[index]) && next < head.endIndex && head[next].isWhitespace
            }
            .map { head.index(after: $0) }
    }

    private static func append(_ piece: Substring, to chunks: inout [String]) {
        let trimmed = piece.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            chunks.append(trimmed)
        }
    }
}

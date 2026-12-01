enum HunkLines {
    struct Line: Hashable {
        let number: Int?
        let text: String
    }

    /// Removed lines have no place on the new side and added ones none on the old; without `line` none is numbered.
    static func numbered(_ lines: [String], endingAt line: Int?, left: Bool) -> [Line] {
        var next = line
        var out: [Line] = []
        for text in lines.reversed() {
            let onSide = !text.hasPrefix(left ? "+" : "-")
            out.append(Line(number: onSide ? next : nil, text: text))
            if onSide { next = next.map { $0 - 1 } }
        }
        return out.reversed()
    }

    static func isAdded(_ text: String) -> Bool { text.hasPrefix("+") }

    static func isRemoved(_ text: String) -> Bool { text.hasPrefix("-") }
}

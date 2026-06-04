import SwiftUI
import SwiftUIMath

struct MathMarkdownBlockView: View {
    let block: String
    let theme: MDVTheme
    let scale: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MathMarkdownParser.lines(from: block).enumerated()), id: \.offset) { _, line in
                lineView(line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func lineView(_ line: MathMarkdownLine) -> some View {
        switch line {
        case .displayMath(let expression):
            DisplayMathFormulaView(expression: expression, theme: theme, scale: scale)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•")
                    .font(.system(size: bodySize, weight: .regular))
                    .foregroundStyle(theme.text)
                MathInlineTextView(text: text, theme: theme, scale: scale)
            }
            .padding(.leading, 22)
        case .numbered(let number, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number).")
                    .font(.system(size: bodySize, weight: .regular))
                    .foregroundStyle(theme.text)
                    .frame(minWidth: 22, alignment: .trailing)
                MathInlineTextView(text: text, theme: theme, scale: scale)
            }
        case .plain(let text):
            MathInlineTextView(text: text, theme: theme, scale: scale)
        }
    }

    private var bodySize: CGFloat {
        theme.baseFontSize * CGFloat(scale)
    }
}

struct MathInlineTextView: View {
    let text: String
    let theme: MDVTheme
    let scale: Double

    var body: some View {
        InlineFlowLayout(lineSpacing: lineSpacing) {
            ForEach(Array(MathMarkdownParser.inlineAtoms(from: text).enumerated()), id: \.offset) { _, atom in
                atomView(atom)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func atomView(_ atom: MathInlineAtom) -> some View {
        switch atom {
        case .text(let text, let style):
            Text(text)
                .font(textFont(for: style))
                .foregroundStyle(theme.text)
                .fixedSize(horizontal: true, vertical: true)
        case .math(let expression):
            MathFormulaView(expression: expression, display: false, theme: theme, scale: scale)
        }
    }

    private var bodySize: CGFloat {
        theme.baseFontSize * CGFloat(scale)
    }

    private var lineSpacing: CGFloat {
        max(4, bodySize * 0.22)
    }

    private func textFont(for style: MathInlineTextStyle) -> Font {
        switch style {
        case .regular:
            return .system(size: bodySize, weight: .regular)
        case .italic:
            return .system(size: bodySize, weight: .regular).italic()
        case .bold:
            return .system(size: bodySize, weight: .bold)
        case .boldItalic:
            return .system(size: bodySize, weight: .bold).italic()
        }
    }
}

struct InlineFlowLayout: Layout {
    var lineSpacing: CGFloat = 4

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        arrange(subviews: subviews, proposal: proposal).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let arrangement = arrange(subviews: subviews, proposal: ProposedViewSize(width: bounds.width, height: nil))
        for (index, frame) in arrangement.frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(subviews: Subviews, proposal: ProposedViewSize) -> (size: CGSize, frames: [CGRect]) {
        let maxWidth = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? .greatestFiniteMagnitude
        var rows: [[InlineFlowItem]] = [[]]
        var rowWidth: CGFloat = 0

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let item = InlineFlowItem(index: index, size: size)

            if rowWidth > 0, rowWidth + size.width > maxWidth {
                rows.append([item])
                rowWidth = size.width
            } else {
                rows[rows.count - 1].append(item)
                rowWidth += size.width
            }
        }

        var frames = Array(repeating: CGRect.zero, count: subviews.count)
        var y: CGFloat = 0
        var usedWidth: CGFloat = 0

        for row in rows where !row.isEmpty {
            let rowHeight = row.map(\.size.height).max() ?? 0
            var x: CGFloat = 0
            for item in row {
                let yOffset = max(0, (rowHeight - item.size.height) / 2)
                frames[item.index] = CGRect(
                    origin: CGPoint(x: x, y: y + yOffset),
                    size: item.size
                )
                x += item.size.width
            }
            usedWidth = max(usedWidth, x)
            y += rowHeight + lineSpacing
        }

        if y > 0 {
            y -= lineSpacing
        }

        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? usedWidth
        return (CGSize(width: width, height: y), frames)
    }
}

private struct InlineFlowItem {
    let index: Int
    let size: CGSize
}

struct DisplayMathFormulaView: View {
    let expression: String
    let theme: MDVTheme
    let scale: Double

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            MathFormulaView(expression: expression, display: true, theme: theme, scale: scale)
                .fixedSize(horizontal: true, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .defaultScrollAnchor(.center)
        .frame(maxWidth: .infinity, alignment: .center)
        .scrollClipDisabled()
    }
}

struct MathFormulaView: View {
    let expression: String
    let display: Bool
    let theme: MDVTheme
    let scale: Double

    var body: some View {
        Math(expression)
            .mathTypesettingStyle(display ? .display : .text)
            .mathFont(Math.Font(name: .latinModern, size: fontSize))
            .foregroundStyle(theme.text)
            .fixedSize(horizontal: true, vertical: true)
    }

    private var fontSize: CGFloat {
        theme.baseFontSize * CGFloat(scale) * (display ? 1.08 : 1.0)
    }
}

enum MathMarkdownLine {
    case displayMath(String)
    case plain(String)
    case bullet(String)
    case numbered(Int, String)
}

enum MathInlineSegment {
    case text(String)
    case math(String)
}

enum MathInlineTextStyle {
    case regular
    case italic
    case bold
    case boldItalic

    func adding(_ other: MathInlineTextStyle) -> MathInlineTextStyle {
        switch (self, other) {
        case (.boldItalic, _), (_, .boldItalic):
            return .boldItalic
        case (.bold, .italic), (.italic, .bold):
            return .boldItalic
        case (.bold, _), (_, .bold):
            return .bold
        case (.italic, _), (_, .italic):
            return .italic
        case (.regular, .regular):
            return .regular
        }
    }
}

enum MathInlineAtom {
    case text(String, MathInlineTextStyle)
    case math(String)
}

enum MathMarkdownParser {
    static func containsMath(_ text: String) -> Bool {
        containsDisplayMath(text) || containsInlineMath(text)
    }

    static func containsDisplayMath(_ text: String) -> Bool {
        text.components(separatedBy: "\n").contains { line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("$$$")
        }
    }

    private static func containsInlineMath(_ text: String) -> Bool {
        var i = text.startIndex

        while i < text.endIndex {
            if text[i] == "\\" {
                i = text.index(after: i)
                if i < text.endIndex {
                    i = text.index(after: i)
                }
                continue
            }

            if text[i] == "$" {
                let next = text.index(after: i)
                guard next < text.endIndex, text[next] == "$" else {
                    i = next
                    continue
                }

                let third = text.index(after: next)
                if third < text.endIndex, text[third] == "$" {
                    i = text.index(after: third)
                    continue
                }

                if text.range(of: "$$", range: third..<text.endIndex) != nil {
                    return true
                }

                i = third
                continue
            }

            i = text.index(after: i)
        }

        return false
    }

    static func markdownByRenderingInlineMath(in text: String) -> String {
        var result = ""
        var i = text.startIndex

        while i < text.endIndex {
            if text[i] == "\\" {
                result.append(text[i])
                i = text.index(after: i)
                if i < text.endIndex {
                    result.append(text[i])
                    i = text.index(after: i)
                }
                continue
            }

            if text[i] == "$" {
                let next = text.index(after: i)
                guard next < text.endIndex, text[next] == "$" else {
                    result.append(text[i])
                    i = next
                    continue
                }

                let third = text.index(after: next)
                if third < text.endIndex, text[third] == "$" {
                    result.append("$$$")
                    i = text.index(after: third)
                    continue
                }

                if let end = text.range(of: "$$", range: third..<text.endIndex) {
                    let expression = String(text[third..<end.lowerBound])
                    result.append(renderedInlineExpression(expression))
                    i = end.upperBound
                    continue
                }
            }

            result.append(text[i])
            i = text.index(after: i)
        }

        return result
    }

    static func lines(from block: String) -> [MathMarkdownLine] {
        var result: [MathMarkdownLine] = []
        var displayBuffer: [String]? = nil

        for rawLine in block.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if var buffer = displayBuffer {
                if line.hasSuffix("$$$") {
                    buffer.append(String(line.dropLast(3)).trimmingCharacters(in: .whitespaces))
                    result.append(.displayMath(buffer.joined(separator: " ").trimmingCharacters(in: .whitespaces)))
                    displayBuffer = nil
                } else {
                    buffer.append(line)
                    displayBuffer = buffer
                }
                continue
            }

            if line.hasPrefix("$$$") {
                let afterOpen = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if afterOpen.hasSuffix("$$$") {
                    result.append(.displayMath(String(afterOpen.dropLast(3)).trimmingCharacters(in: .whitespaces)))
                } else {
                    displayBuffer = [afterOpen]
                }
                continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                result.append(.bullet(String(line.dropFirst(2))))
                continue
            }
            if let match = line.range(of: #"^[0-9]+\.\s+"#, options: .regularExpression) {
                let numberText = String(line[..<match.upperBound]).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                result.append(.numbered(Int(numberText) ?? 0, String(line[match.upperBound...])))
                continue
            }
            result.append(.plain(rawLine))
        }

        if let displayBuffer {
            result.append(.plain("$$$ " + displayBuffer.joined(separator: "\n")))
        }

        return result
    }

    static func inlineSegments(from text: String) -> [MathInlineSegment] {
        var result: [MathInlineSegment] = []
        var i = text.startIndex
        var plain = ""

        func flushPlain() {
            if !plain.isEmpty {
                result.append(.text(plain))
                plain.removeAll()
            }
        }

        while i < text.endIndex {
            if text[i] == "$" {
                let next = text.index(after: i)
                if next < text.endIndex, text[next] == "$" {
                    let third = text.index(after: next)
                    if third < text.endIndex, text[third] == "$" {
                        if let end = text.range(of: "$$$", range: text.index(after: third)..<text.endIndex) {
                            flushPlain()
                            result.append(.math(String(text[text.index(after: third)..<end.lowerBound])))
                            i = end.upperBound
                            continue
                        }
                    } else if let end = text.range(of: "$$", range: third..<text.endIndex) {
                        flushPlain()
                        result.append(.math(String(text[third..<end.lowerBound])))
                        i = end.upperBound
                        continue
                    }
                }
            }
            plain.append(text[i])
            i = text.index(after: i)
        }
        flushPlain()
        return result
    }

    static func inlineAtoms(from text: String) -> [MathInlineAtom] {
        inlineSegments(from: text).flatMap { segment in
            switch segment {
            case .text(let text):
                return textAtoms(from: text, style: .regular)
            case .math(let expression):
                return [.math(expression)]
            }
        }
    }

    private static func textAtoms(from text: String, style: MathInlineTextStyle) -> [MathInlineAtom] {
        var atoms: [MathInlineAtom] = []
        var i = text.startIndex
        var plain = ""

        func flushPlain() {
            guard !plain.isEmpty else { return }
            atoms.append(contentsOf: wordAtoms(from: plain, style: style))
            plain.removeAll()
        }

        while i < text.endIndex {
            if text[i] == "*" {
                let next = text.index(after: i)
                if next < text.endIndex, text[next] == "*",
                   let end = text.range(of: "**", range: text.index(after: next)..<text.endIndex) {
                    flushPlain()
                    let inner = String(text[text.index(after: next)..<end.lowerBound])
                    atoms.append(contentsOf: textAtoms(from: inner, style: style.adding(.bold)))
                    i = end.upperBound
                    continue
                }

                if let end = text.range(of: "*", range: next..<text.endIndex) {
                    flushPlain()
                    let inner = String(text[next..<end.lowerBound])
                    atoms.append(contentsOf: textAtoms(from: inner, style: style.adding(.italic)))
                    i = end.upperBound
                    continue
                }
            }

            plain.append(text[i])
            i = text.index(after: i)
        }

        flushPlain()
        return atoms
    }

    private static func wordAtoms(from text: String, style: MathInlineTextStyle) -> [MathInlineAtom] {
        var atoms: [MathInlineAtom] = []
        var i = text.startIndex
        var pendingWhitespace = ""

        while i < text.endIndex {
            if text[i].isWhitespace {
                pendingWhitespace.append(text[i])
                i = text.index(after: i)
                continue
            }

            var word = pendingWhitespace
            pendingWhitespace.removeAll()
            while i < text.endIndex, !text[i].isWhitespace {
                word.append(text[i])
                i = text.index(after: i)
            }

            atoms.append(.text(word, style))
        }

        if !pendingWhitespace.isEmpty {
            if let last = atoms.popLast(), case .text(let text, let lastStyle) = last {
                atoms.append(.text(text + pendingWhitespace, lastStyle))
            } else {
                atoms.append(.text(pendingWhitespace, style))
            }
        }

        return atoms
    }

    static func renderedInlineExpression(_ expression: String) -> String {
        var s = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        let textCommands = extractTextCommands(in: s)
        s = textCommands.text
        s = s
            .replacingOccurrences(of: #"\\times"#, with: "\u{00D7}", options: .regularExpression)
            .replacingOccurrences(of: #"\\cdot"#, with: "\u{00B7}", options: .regularExpression)
            .replacingOccurrences(of: #"\\approx"#, with: "\u{2248}", options: .regularExpression)
            .replacingOccurrences(of: #"\\%"#, with: "%", options: .regularExpression)
            .replacingOccurrences(of: #"\\left"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\\right"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\\,"#, with: " ", options: .regularExpression)
        s = replaceFractions(in: s)
        s = applyScripts(in: s)
        s = italicizeMathLetters(in: s)
        return restoreTextCommands(in: s, replacements: textCommands.replacements)
    }

    private static func extractTextCommands(in input: String) -> (text: String, replacements: [String]) {
        var output = input
        var replacements: [String] = []
        let commands = ["mathrm", "text", "textrm", "mathbf"]
        for command in commands {
            while let range = output.range(of: #"\\\#(command)\{([^{}]*)\}"#, options: .regularExpression) {
                let match = String(output[range])
                let prefix = "\\\(command){"
                let body = String(match.dropFirst(prefix.count).dropLast())
                    .replacingOccurrences(of: #"\\%"#, with: "%", options: .regularExpression)
                    .replacingOccurrences(of: #"\\ "#, with: " ", options: .regularExpression)
                let token = "\u{E000}\(replacements.count)\u{E001}"
                replacements.append(body)
                output.replaceSubrange(range, with: token)
            }
        }
        return (output, replacements)
    }

    private static func restoreTextCommands(in input: String, replacements: [String]) -> String {
        var output = input
        for (index, replacement) in replacements.enumerated() {
            output = output.replacingOccurrences(of: "\u{E000}\(index)\u{E001}", with: replacement)
        }
        return output
    }

    private static func replaceFractions(in input: String) -> String {
        var output = input
        while let range = output.range(of: #"\\frac\{([^{}]*)\}\{([^{}]*)\}"#, options: .regularExpression) {
            let match = String(output[range])
            let trimmed = String(match.dropFirst("\\frac{".count).dropLast())
            guard let split = trimmed.range(of: "}{") else { break }
            let numerator = String(trimmed[..<split.lowerBound])
            let denominator = String(trimmed[split.upperBound...])
            output.replaceSubrange(range, with: "\(numerator)/\(denominator)")
        }
        return output
    }

    private static func applyScripts(in input: String) -> String {
        var output = input
        output = replaceScript(in: output, marker: "_", transform: subscriptText)
        output = replaceScript(in: output, marker: "^", transform: superscriptText)
        return output
    }

    private static func replaceScript(
        in input: String,
        marker: Character,
        transform: (String) -> String
    ) -> String {
        var output = ""
        var i = input.startIndex

        while i < input.endIndex {
            guard input[i] == marker else {
                output.append(input[i])
                i = input.index(after: i)
                continue
            }

            let next = input.index(after: i)
            guard next < input.endIndex else {
                output.append(marker)
                i = next
                continue
            }

            if input[next] == "{" {
                var j = input.index(after: next)
                var body = ""
                while j < input.endIndex, input[j] != "}" {
                    body.append(input[j])
                    j = input.index(after: j)
                }
                if j < input.endIndex {
                    output.append(transform(body))
                    i = input.index(after: j)
                } else {
                    output.append(marker)
                    i = next
                }
            } else {
                output.append(transform(String(input[next])))
                i = input.index(after: next)
            }
        }

        return output
    }

    private static func italicizeMathLetters(in input: String) -> String {
        var output = ""
        for scalar in input.unicodeScalars {
            let value = scalar.value
            if value >= 65, value <= 90,
               let italic = UnicodeScalar(0x1D434 + value - 65) {
                output.unicodeScalars.append(italic)
            } else if value >= 97, value <= 122,
                      let italic = UnicodeScalar(0x1D44E + value - 97) {
                output.unicodeScalars.append(italic)
            } else {
                output.unicodeScalars.append(scalar)
            }
        }
        return output
    }

    private static func subscriptText(_ text: String) -> String {
        let map: [Character: String] = [
            "0": "\u{2080}", "1": "\u{2081}", "2": "\u{2082}", "3": "\u{2083}", "4": "\u{2084}",
            "5": "\u{2085}", "6": "\u{2086}", "7": "\u{2087}", "8": "\u{2088}", "9": "\u{2089}",
            "+": "\u{208A}", "-": "\u{208B}", "=": "\u{208C}", "(": "\u{208D}", ")": "\u{208E}",
            "N": "\u{2099}",
            "a": "\u{2090}", "e": "\u{2091}", "h": "\u{2095}", "i": "\u{1D62}", "j": "\u{2C7C}",
            "k": "\u{2096}", "l": "\u{2097}", "m": "\u{2098}", "n": "\u{2099}", "o": "\u{2092}",
            "p": "\u{209A}", "r": "\u{1D63}", "s": "\u{209B}", "t": "\u{209C}", "u": "\u{1D64}",
            "v": "\u{1D65}", "x": "\u{2093}"
        ]
        return text.map { map[$0] ?? String($0) }.joined()
    }

    private static func superscriptText(_ text: String) -> String {
        let map: [Character: String] = [
            "0": "\u{2070}", "1": "\u{00B9}", "2": "\u{00B2}", "3": "\u{00B3}", "4": "\u{2074}",
            "5": "\u{2075}", "6": "\u{2076}", "7": "\u{2077}", "8": "\u{2078}", "9": "\u{2079}",
            "+": "\u{207A}", "-": "\u{207B}", "=": "\u{207C}", "(": "\u{207D}", ")": "\u{207E}",
            "a": "\u{1D43}", "b": "\u{1D47}", "c": "\u{1D9C}", "d": "\u{1D48}", "e": "\u{1D49}",
            "f": "\u{1DA0}", "g": "\u{1D4D}", "h": "\u{02B0}", "i": "\u{2071}", "j": "\u{02B2}",
            "k": "\u{1D4F}", "l": "\u{02E1}", "m": "\u{1D50}", "n": "\u{207F}", "o": "\u{1D52}",
            "p": "\u{1D56}", "r": "\u{02B3}", "s": "\u{02E2}", "t": "\u{1D57}", "u": "\u{1D58}",
            "v": "\u{1D5B}", "w": "\u{02B7}", "x": "\u{02E3}", "y": "\u{02B8}", "z": "\u{1DBB}"
        ]
        return text.map { map[$0] ?? String($0) }.joined()
    }
}

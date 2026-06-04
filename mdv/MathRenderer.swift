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
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(MathMarkdownParser.inlineSegments(from: text).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let s):
                    Text(s)
                        .font(.system(size: bodySize, weight: .regular))
                        .foregroundStyle(theme.text)
                case .math(let expression):
                    MathFormulaView(expression: expression, display: false, theme: theme, scale: scale)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var bodySize: CGFloat {
        theme.baseFontSize * CGFloat(scale)
    }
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
            .fixedSize(horizontal: display, vertical: true)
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

enum MathMarkdownParser {
    static func containsMath(_ text: String) -> Bool {
        text.contains("$$") || text.range(of: #"(?<!\\)\$[^$\n]+(?<!\\)\$"#, options: .regularExpression) != nil
    }

    static func lines(from block: String) -> [MathMarkdownLine] {
        var result: [MathMarkdownLine] = []
        var displayBuffer: [String]? = nil

        for rawLine in block.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if var buffer = displayBuffer {
                if line.hasSuffix("$$") {
                    buffer.append(String(line.dropLast(2)).trimmingCharacters(in: .whitespaces))
                    result.append(.displayMath(buffer.joined(separator: " ").trimmingCharacters(in: .whitespaces)))
                    displayBuffer = nil
                } else {
                    buffer.append(line)
                    displayBuffer = buffer
                }
                continue
            }

            if line.hasPrefix("$$") {
                let afterOpen = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if afterOpen.hasSuffix("$$") {
                    result.append(.displayMath(String(afterOpen.dropLast(2)).trimmingCharacters(in: .whitespaces)))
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
            result.append(.plain("$$ " + displayBuffer.joined(separator: "\n")))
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
                    if let end = text.range(of: "$$", range: text.index(after: next)..<text.endIndex) {
                        flushPlain()
                        result.append(.math(String(text[text.index(after: next)..<end.lowerBound])))
                        i = end.upperBound
                        continue
                    }
                } else if let end = text[i...].dropFirst().firstIndex(of: "$") {
                    flushPlain()
                    result.append(.math(String(text[next..<end])))
                    i = text.index(after: end)
                    continue
                }
            }
            plain.append(text[i])
            i = text.index(after: i)
        }
        flushPlain()
        return result
    }
}

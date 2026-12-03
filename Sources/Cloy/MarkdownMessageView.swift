import AppKit
import SwiftUI

private enum ContentBlock: Identifiable {
    case prose(id: Int, text: String)
    case code(id: Int, language: String, code: String)

    var id: Int {
        switch self {
        case .prose(let id, _), .code(let id, _, _):
            return id
        }
    }
}

/// Renders assistant responses with proper fenced code blocks (preserving indentation,
/// VS Code Dark+ syntax coloring, horizontal scroll, and per-block copy) alongside
/// left-aligned prose, lists, headings, and tables.
struct MarkdownMessageView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Self.parseBlocks(text)) { block in
                switch block {
                case .prose(_, let prose):
                    ProseBlockView(text: prose)
                case .code(_, let language, let code):
                    CodeBlockView(language: language, code: code)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func parseBlocks(_ input: String) -> [ContentBlock] {
        let lines = input.components(separatedBy: "\n")
        var blocks: [ContentBlock] = []
        var proseLines: [String] = []
        var codeLines: [String] = []
        var inCodeBlock = false
        var codeLang = ""
        var nextID = 0

        func flushProse() {
            let joined = proseLines.joined(separator: "\n")
                .trimmingCharacters(in: .newlines)
            if !joined.isEmpty {
                blocks.append(.prose(id: nextID, text: joined))
                nextID += 1
            }
            proseLines.removeAll()
        }

        func flushCode() {
            let joined = codeLines.joined(separator: "\n")
            blocks.append(.code(id: nextID, language: codeLang, code: joined))
            nextID += 1
            codeLines.removeAll()
            codeLang = ""
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCodeBlock {
                    flushCode()
                    inCodeBlock = false
                } else {
                    flushProse()
                    inCodeBlock = true
                    codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
            } else if inCodeBlock {
                codeLines.append(line)
            } else {
                proseLines.append(line)
            }
        }

        if inCodeBlock {
            flushCode()
        } else {
            flushProse()
        }

        return blocks
    }
}

private struct ProseBlockView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, rawLine in
                lineView(rawLine)
            }
        }
        .multilineTextAlignment(.leading)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func lineView(_ rawLine: String) -> some View {
        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

        if trimmed.isEmpty {
            Spacer().frame(height: 2)
        } else if Self.isTableSeparator(trimmed) {
            EmptyView()
        } else if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") {
            tableRowView(trimmed)
        } else if trimmed.hasPrefix("### ") {
            inlineMarkdown(String(trimmed.dropFirst(4)))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if trimmed.hasPrefix("## ") {
            inlineMarkdown(String(trimmed.dropFirst(3)))
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if trimmed.hasPrefix("# ") {
            inlineMarkdown(String(trimmed.dropFirst(2)))
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .top, spacing: 6) {
                Text("•")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 10, alignment: .leading)
                inlineMarkdown(String(trimmed.dropFirst(2)))
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.93))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let (num, rest) = Self.parseNumberedItem(trimmed) {
            HStack(alignment: .top, spacing: 6) {
                Text(num)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(minWidth: 16, alignment: .leading)
                inlineMarkdown(rest)
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.93))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            inlineMarkdown(rawLine)
                .font(.system(size: 12.5))
                .lineSpacing(3)
                .foregroundStyle(.white.opacity(0.93))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tableRowView(_ line: String) -> some View {
        let cells = line
            .split(separator: "|", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        return HStack(alignment: .top, spacing: 8) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                inlineMarkdown(cell)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("|"), line.contains("-") else { return false }
        let allowed = CharacterSet(charactersIn: "|-: ")
        return line.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func parseNumberedItem(_ line: String) -> (String, String)? {
        guard let dotIndex = line.firstIndex(of: ".") else { return nil }
        let prefix = line[..<dotIndex]
        guard !prefix.isEmpty, prefix.allSatisfy(\.isNumber) else { return nil }
        let afterDot = line.index(after: dotIndex)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        let rest = String(line[line.index(after: afterDot)...]).trimmingCharacters(in: .whitespaces)
        return ("\(prefix).", rest)
    }

    private func inlineMarkdown(_ line: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: line,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(line)
    }
}

private struct CodeBlockView: View {
    let language: String
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language.lowercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9.5))
                        Text("Copy")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.06))

            ScrollView(.horizontal, showsIndicators: true) {
                Text(VSCodeHighlighter.highlight(code))
                    .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: true, vertical: true)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(red: 0.118, green: 0.118, blue: 0.118)) // VS Code Dark+ #1E1E1E
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
        )
    }
}

/// Lightweight VS Code Dark+ syntax highlighter using AttributedString.
private enum VSCodeHighlighter {
    private static let defaultColor = Color(red: 0.831, green: 0.831, blue: 0.831) // #D4D4D4
    private static let controlKeywordColor = Color(red: 0.773, green: 0.525, blue: 0.753) // #C586C0
    private static let declKeywordColor = Color(red: 0.337, green: 0.612, blue: 0.839) // #569CD6
    private static let typeBuiltinColor = Color(red: 0.306, green: 0.788, blue: 0.690) // #4EC9B0
    private static let functionColor = Color(red: 0.863, green: 0.863, blue: 0.667) // #DCDCAA
    private static let stringColor = Color(red: 0.808, green: 0.569, blue: 0.471) // #CE9178
    private static let numberColor = Color(red: 0.710, green: 0.808, blue: 0.659) // #B5CEA8
    private static let commentColor = Color(red: 0.416, green: 0.600, blue: 0.333) // #6A9955

    private static let controlKeywords: Set<String> = [
        "return", "if", "elif", "else", "for", "while", "break", "continue",
        "pass", "raise", "try", "except", "finally", "with", "as", "import",
        "from", "yield", "await", "async", "switch", "case", "default", "throw", "catch"
    ]

    private static let declKeywords: Set<String> = [
        "def", "class", "lambda", "in", "not", "and", "or", "is", "global",
        "nonlocal", "del", "True", "False", "None", "self", "cls",
        "func", "let", "var", "const", "function", "struct", "enum", "true", "false", "null", "nil", "this", "new"
    ]

    private static let builtins: Set<String> = [
        "int", "str", "float", "bool", "list", "dict", "set", "tuple", "len",
        "range", "enumerate", "zip", "min", "max", "sum", "abs", "sorted",
        "reversed", "any", "all", "map", "filter", "print", "deque",
        "defaultdict", "Counter", "heapq", "heappush", "heappop", "bisect",
        "inf", "ord", "chr", "isinstance", "type", "String", "Int", "Bool", "Array"
    ]

    static func highlight(_ code: String) -> AttributedString {
        var result = AttributedString(code)
        result.foregroundColor = defaultColor

        let nsCode = code as NSString
        let fullRange = NSRange(location: 0, length: nsCode.length)

        func apply(_ pattern: String, color: Color, options: NSRegularExpression.Options = []) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for match in regex.matches(in: code, range: fullRange) {
                let subRange = match.range(at: match.numberOfRanges > 1 ? 1 : 0)
                if let swiftRange = Range(subRange, in: code),
                   let attrRange = Range(swiftRange, in: result) {
                    result[attrRange].foregroundColor = color
                }
            }
        }

        // Numbers
        apply(#"\b\d+(\.\d+)?\b"#, color: numberColor)

        // Word tokens
        if let wordRegex = try? NSRegularExpression(pattern: #"\b[A-Za-z_][A-Za-z0-9_]*\b"#) {
            for match in wordRegex.matches(in: code, range: fullRange) {
                guard let swiftRange = Range(match.range, in: code),
                      let attrRange = Range(swiftRange, in: result) else { continue }
                let word = String(code[swiftRange])
                if controlKeywords.contains(word) {
                    result[attrRange].foregroundColor = controlKeywordColor
                } else if declKeywords.contains(word) {
                    result[attrRange].foregroundColor = declKeywordColor
                } else if builtins.contains(word) {
                    result[attrRange].foregroundColor = typeBuiltinColor
                }
            }
        }

        // Function definitions (def foo / func foo)
        apply(#"\b(?:def|func|function)\s+([A-Za-z_][A-Za-z0-9_]*)"#, color: functionColor)

        // Function calls foo(
        apply(#"\b([A-Za-z_][A-Za-z0-9_]*)\s*(?=\()"#, color: functionColor)

        // Re-apply keywords so `if(` or `return(` stay keyword-colored
        if let wordRegex = try? NSRegularExpression(pattern: #"\b[A-Za-z_][A-Za-z0-9_]*\b"#) {
            for match in wordRegex.matches(in: code, range: fullRange) {
                guard let swiftRange = Range(match.range, in: code),
                      let attrRange = Range(swiftRange, in: result) else { continue }
                let word = String(code[swiftRange])
                if controlKeywords.contains(word) {
                    result[attrRange].foregroundColor = controlKeywordColor
                } else if declKeywords.contains(word) {
                    result[attrRange].foregroundColor = declKeywordColor
                } else if builtins.contains(word) {
                    result[attrRange].foregroundColor = typeBuiltinColor
                }
            }
        }

        // Strings (single & double quoted)
        apply(#"("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')"#, color: stringColor)

        // Comments (# ... and // ...)
        apply(#"(#.*$|//.*$)"#, color: commentColor, options: .anchorsMatchLines)

        return result
    }
}

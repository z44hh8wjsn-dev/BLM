import SwiftUI

/// Renders assistant text: inline Markdown for prose, and highlighted, copyable blocks for fenced code.
struct MarkdownText: View {
    let source: String
    var foreground: Color = .white.opacity(0.9)

    enum Block: Hashable {
        case prose(String)
        case code(language: String, body: String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Self.parse(source).enumerated()), id: \.offset) { _, block in
                switch block {
                case .prose(let text):
                    Text(Self.inlineMarkdown(text))
                        .font(.system(size: 15))
                        .lineSpacing(5)
                        .foregroundStyle(foreground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                case .code(let language, let body):
                    CodeBlock(language: language, code: body)
                }
            }
        }
    }

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var prose: [String] = []
        var code: [String] = []
        var language = ""
        var inCode = false

        func flushProse() {
            let joined = prose.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.isEmpty { blocks.append(.prose(joined)) }
            prose.removeAll()
        }

        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(language: language, body: code.joined(separator: "\n")))
                    code.removeAll()
                    inCode = false
                } else {
                    flushProse()
                    language = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    inCode = true
                }
            } else if inCode {
                code.append(line)
            } else {
                prose.append(line)
            }
        }
        // An unclosed fence is still rendered as code, which is what happens while streaming.
        if inCode {
            blocks.append(.code(language: language, body: code.joined(separator: "\n")))
        } else {
            flushProse()
        }
        return blocks
    }

    static func inlineMarkdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

struct CodeBlock: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language.lowercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    Haptics.success()
                    withAnimation(.spring(response: 0.3)) { copied = true }
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        withAnimation { copied = false }
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .foregroundStyle(copied ? Color.white : Palette.silver)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white.opacity(0.05))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(CodeHighlighter.highlight(code))
                    .font(.system(size: 13, design: .monospaced))
                    .lineSpacing(3)
                    .padding(12)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }
}

/// Lightweight keyword highlighter for common languages. It is a heuristic, not a full lexer.
enum CodeHighlighter {
    private static let keywords: Set<String> = [
        "func", "let", "var", "if", "else", "for", "while", "return", "import", "class", "struct", "enum",
        "def", "fn", "const", "function", "switch", "case", "default", "try", "catch", "throw", "throws",
        "async", "await", "guard", "in", "self", "true", "false", "nil", "null", "None", "True", "False",
        "public", "private", "static", "new", "from", "yield", "break", "continue", "do", "match", "impl",
        "where", "protocol", "extension", "interface", "type", "export", "lambda", "with", "as", "is"
    ]

    // Strings, comments, identifiers, numbers. Built from a string so it works without regex-literal support.
    private static let tokenPattern: Regex<Substring> = try! Regex(#"\"[^\"\n]*\"|'[^'\n]*'|//[^\n]*|#[^\n]*|\b[A-Za-z_][A-Za-z0-9_]*\b|\b\d+(?:\.\d+)?\b"#)

    static func highlight(_ code: String) -> AttributedString {
        var result = AttributedString()
        var cursor = code.startIndex
        for match in code.matches(of: CodeHighlighter.tokenPattern) {
            if match.range.lowerBound > cursor {
                result += AttributedString(String(code[cursor..<match.range.lowerBound]))
            }
            let token = String(code[match.range])
            var piece = AttributedString(token)
            piece.foregroundColor = color(for: token)
            result += piece
            cursor = match.range.upperBound
        }
        if cursor < code.endIndex {
            result += AttributedString(String(code[cursor...]))
        }
        return result
    }

    private static func color(for token: String) -> Color {
        if token.hasPrefix("\"") || token.hasPrefix("'") { return Color(red: 0.66, green: 0.92, blue: 0.62) }
        if token.hasPrefix("//") || token.hasPrefix("#") { return .white.opacity(0.4) }
        if token.first?.isNumber == true { return Color(red: 1.0, green: 0.72, blue: 0.4) }
        if keywords.contains(token) { return Color(red: 0.55, green: 0.85, blue: 1.0) }
        return .white.opacity(0.88)
    }
}

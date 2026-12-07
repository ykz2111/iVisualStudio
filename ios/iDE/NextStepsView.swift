import SwiftUI

/// In-app rendering of the bundled next-steps research document
/// (`Next-Steps-Research.md`). Follows the same bundled-document pattern as
/// `ArchitectureReviewView`, but parses the markdown and renders it with
/// SwiftUI so it stays themed instead of loading a web view.
struct NextStepsView: View {
    private var documentText: String? {
        guard let url = Bundle.main.url(forResource: "Next-Steps-Research", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text
    }

    var body: some View {
        Group {
            if let documentText {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(NextStepsParser.parse(documentText).enumerated()), id: \.offset) {
                            blockView($0.element)
                        }
                    }
                    .padding(.horizontal, IDETheme.pageGutter)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                PocketEmptyStateCard(
                    title: "Research unavailable",
                    systemImage: "map",
                    description: "The next-steps research document is missing from this app build."
                )
                .padding(IDETheme.pageGutter)
            }
        }
        .background(IDETheme.canvas)
        .navigationTitle("Next steps")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
    }

    @ViewBuilder
    private func blockView(_ block: NextStepsParser.Block) -> some View {
        switch block {
        case let .heading(level, text):
            inline(text)
                .font(.system(
                    size: level == 1 ? 21 : level == 2 ? 16 : 14,
                    weight: .bold,
                    design: .monospaced
                ))
                .foregroundStyle(level <= 2 ? IDETheme.azure : IDETheme.primary)
                .padding(.top, level == 1 ? 6 : 10)

        case let .paragraph(text):
            inline(text)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(IDETheme.primary)
                .lineSpacing(4)

        case let .bullets(items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if item.hasPrefix(NextStepsParser.plainBulletPrefix) {
                            Text("•")
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(IDETheme.azure)
                            inline(String(item.dropFirst(NextStepsParser.plainBulletPrefix.count)))
                        } else {
                            inline(item)
                        }
                    }
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                }
            }

        case let .table(rows):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                    Text(cells.joined(separator: "  ·  "))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(index == 0 ? IDETheme.azure : IDETheme.secondary)
                        .fontWeight(index == 0 ? .semibold : .regular)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(IDETheme.border, lineWidth: 1)
            )

        case let .quote(text):
            inline(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(IDETheme.secondary)
                .lineSpacing(3)
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(IDETheme.azure.opacity(0.6))
                        .frame(width: 2)
                        .padding(.leading, 0)
                }

        case .divider:
            Rectangle()
                .fill(IDETheme.border)
                .frame(height: 1)
                .padding(.vertical, 2)
        }
    }

    private func inline(_ text: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attributed)
        }
        return Text(text)
    }
}

/// Lightweight markdown block parser for the research document: headings,
/// paragraphs, bullet/numbered lists, pipe tables, blockquotes and rules.
/// Inline formatting is left to SwiftUI's `AttributedString` markdown parser.
enum NextStepsParser {
    static let plainBulletPrefix = "PLAIN-BULLET:"

    enum Block: Equatable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bullets([String])
        case table(rows: [[String]])
        case quote(String)
        case divider
    }

    static func parse(_ markdown: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var bullets: [String] = []
        var quote: [String] = []
        var table: [[String]] = []

        func flush() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
            if !bullets.isEmpty {
                blocks.append(.bullets(bullets))
                bullets = []
            }
            if !quote.isEmpty {
                blocks.append(.quote(quote.joined(separator: " ")))
                quote = []
            }
            if !table.isEmpty {
                blocks.append(.table(rows: table))
                table = []
            }
        }

        for rawLine in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)

            if line.isEmpty {
                flush()
                continue
            }

            if line == "---" || line == "***" {
                flush()
                blocks.append(.divider)
                continue
            }

            if line.hasPrefix("###") {
                flush()
                blocks.append(.heading(level: 3, text: trimmedHeading(line, markers: ["### "])))
                continue
            }
            if line.hasPrefix("##") {
                flush()
                blocks.append(.heading(level: 2, text: trimmedHeading(line, markers: ["## "])))
                continue
            }
            if line.hasPrefix("#") {
                flush()
                blocks.append(.heading(level: 1, text: trimmedHeading(line, markers: ["# "])))
                continue
            }

            if line.hasPrefix(">") {
                if !table.isEmpty || !bullets.isEmpty || !paragraph.isEmpty { flush() }
                quote.append(line.dropFirst().trimmingCharacters(in: .whitespaces))
                continue
            }

            if line.hasPrefix("|") {
                if !quote.isEmpty || !bullets.isEmpty || !paragraph.isEmpty { flush() }
                if let cells = tableCells(line) {
                    if isSeparatorRow(cells) { continue }
                    table.append(cells)
                    continue
                }
            }

            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                if !quote.isEmpty || !table.isEmpty || !paragraph.isEmpty { flush() }
                bullets.append(plainBulletPrefix + line.dropFirst(2).trimmingCharacters(in: .whitespaces))
                continue
            }

            if let numbered = numberedItem(line) {
                if !quote.isEmpty || !table.isEmpty || !paragraph.isEmpty { flush() }
                bullets.append(numbered)
                continue
            }

            if !bullets.isEmpty || !table.isEmpty || !quote.isEmpty { flush() }
            paragraph.append(line)
        }

        flush()
        return blocks
    }

    private static func trimmedHeading(_ line: String, markers: [String]) -> String {
        for marker in markers where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
        }
        return line.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespaces))
    }

    private static func tableCells(_ line: String) -> [String]? {
        var parts = line.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else { return nil }
        if parts.first?.isEmpty == true { parts.removeFirst() }
        if parts.last?.isEmpty == true { parts.removeLast() }
        return parts
    }

    private static func isSeparatorRow(_ cells: [String]) -> Bool {
        cells.allSatisfy { cell in
            let trimmed = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":- "))
            return trimmed.isEmpty
        }
    }

    private static func numberedItem(_ line: String) -> String? {
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 2,
              line.dropFirst(digits.count).hasPrefix(". ") else { return nil }
        return line
    }
}

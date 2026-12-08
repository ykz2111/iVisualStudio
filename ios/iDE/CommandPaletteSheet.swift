import SwiftUI

/// Handheld VS Code Command Palette (`⌘⇧P`) and Quick Open (`⌘P`) bottom sheet.
struct CommandPaletteSheet: View {
    struct Command: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let systemImage: String
        let shortcut: String?
        let accent: Color
        let action: () -> Void
    }

    /// Files come from a local mirror. A web workspace has none, so it passes nil
    /// and the palette shows commands only.
    let workspace: Workspace?
    let commands: [Command]
    let onSelectFile: (CodeFile) -> Void
    var initialQuery: String = ""

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var files: [CodeFile] = []

    private var filteredCommands: [Command] {
        guard !query.isEmpty else { return commands }
        return commands.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.subtitle.localizedCaseInsensitiveContains(query)
        }
    }

    private var filteredFiles: [CodeFile] {
        guard !query.isEmpty else { return Array(files.prefix(6)) }
        return files.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.relativePath.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !filteredCommands.isEmpty {
                    Section("Commands") {
                        ForEach(filteredCommands) { cmd in
                            Button {
                                dismiss()
                                cmd.action()
                            } label: {
                                HStack(spacing: 12) {
                                    PocketIconTile(systemImage: cmd.systemImage, color: cmd.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cmd.title)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(IDETheme.primary)
                                        Text(cmd.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(IDETheme.secondary)
                                    }
                                    Spacer()
                                    if let shortcut = cmd.shortcut {
                                        Text(shortcut)
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .foregroundStyle(IDETheme.secondary)
                                    }
                                }
                                .frame(minHeight: IDETheme.minimumHitTarget)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(IDETheme.chassis)
                            .listRowSeparatorTint(IDETheme.border)
                        }
                    }
                }

                if !filteredFiles.isEmpty {
                    Section("Files") {
                        ForEach(filteredFiles) { file in
                            Button {
                                dismiss()
                                onSelectFile(file)
                            } label: {
                                HStack(spacing: 12) {
                                    PocketIconTile(systemImage: "doc.text", color: IDETheme.azure)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(file.name)
                                            .font(.system(size: IDETheme.codeSize, weight: .medium, design: .monospaced))
                                            .foregroundStyle(IDETheme.primary)
                                        Text(file.relativePath)
                                            .font(.caption)
                                            .foregroundStyle(IDETheme.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: IDETheme.minimumHitTarget)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(IDETheme.chassis)
                            .listRowSeparatorTint(IDETheme.border)
                        }
                    }
                }

                if filteredCommands.isEmpty && filteredFiles.isEmpty {
                    PocketEmptyStateCard(
                        title: "No matches",
                        systemImage: "magnifyingglass",
                        description: "No commands or files matched \"\(query)\"."
                    )
                    .listRowBackground(IDETheme.canvas)
                    .listRowSeparator(.hidden)
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .navigationTitle("Command Palette")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .searchable(text: $query, prompt: "Type a command or file name")
        }
        .task {
            if let workspace {
                files = WorkspaceContent.allTextFiles(in: workspace)
            }
            query = initialQuery
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

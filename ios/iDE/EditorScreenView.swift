import SwiftUI
import UniformTypeIdentifiers

enum EditorSaveState {
    case unsaved
    case saving
    case saved
    case failed

    var label: String {
        switch self {
        case .unsaved: return "Unsaved"
        case .saving: return "Saving…"
        case .saved: return "Saved"
        case .failed: return "Save failed"
        }
    }

    var color: Color {
        switch self {
        case .unsaved: return IDETheme.amber
        case .saving: return IDETheme.azure
        case .saved: return IDETheme.emerald
        case .failed: return IDETheme.coral
        }
    }
}

/// Phase 2 editor screen, Phase 3 round trip: fully editable, autosaved with a
/// 0.9 s debounce plus a synchronous flush on disappear, thumb bar, find &
/// replace, and Git / Terminal entry points for connected workspaces.
struct EditorScreenView: View {
    let file: CodeFile
    var initialPosition: (line: Int, column: Int)? = nil
    var onOpenDefinition: ((CodeFile, Int, Int) -> Void)? = nil

    @StateObject private var handle = EditorHandle()
    @State private var text = ""
    @State private var lastSavedText = ""
    @State private var baseDigest = ""
    @State private var loaded = false
    @State private var loadError: String?
    @State private var saveError: String?
    @State private var saveState: EditorSaveState = .saved
    @State private var showFindSheet = false
    @State private var showJumpSheet = false
    @State private var jumpInput = ""
    @State private var exportDocument: EditorExportDocument?
    @State private var showExport = false
    @State private var exportError: String?
    @State private var showGitSheet = false
    @State private var showTerminal = false
    @State private var showLanguageSheet = false
    @State private var showAssist = false
    @State private var showCommandPalette = false
    @State private var showKeyboardSettings = false
    @State private var isKeyboardVisible = false
    @State private var selection: EditorHandle.Selection?
    @StateObject private var language = LanguageClient()
    @State private var saveTask: Task<Void, Never>?
    @State private var liveWorkspace: Workspace?
    @State private var languageTask: Task<Void, Never>?
    /// The Settings stepper sets the base size; Dynamic Type scales it.
    @ScaledMetric(relativeTo: .footnote) private var scaledCodeSize = IDETheme.codeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    private var workspace: Workspace { liveWorkspace ?? file.workspace }

    private var codeSize: CGFloat {
        let base = IDETheme.codeSize
        let factor = base > 0 ? scaledCodeSize / base : 1
        return max(CGFloat(IDESettings.codeSize) * factor, 9)
    }

    var body: some View {
        editor
        .background(IDETheme.editorSurface.ignoresSafeArea())
        .navigationTitle(file.name)
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .toolbar { editorToolbar }
        .sheet(isPresented: $showFindSheet) {
            FindReplaceSheet(handle: handle)
        }
        .sheet(isPresented: $showGitSheet) {
            NavigationStack {
                GitScreen(workspace: workspace) { liveWorkspace = $0 }
            }
        }
        .sheet(isPresented: $showTerminal) {
            TerminalSheet(workspace: file.workspace)
        }
        .sheet(isPresented: $showLanguageSheet) { languageSheet }
        .sheet(isPresented: $showAssist) {
            AssistSheet(selection: selection?.text ?? "") { replacement in
                guard let selection else { return false }
                return handle.replace(selection, with: replacement)
            }
        }
        .sheet(isPresented: Binding(
            get: { language.pendingOverrideCommand != nil },
            set: { if !$0 { language.pendingOverrideCommand = nil } }
        )) {
            LSPOverrideConfirmSheet(command: language.pendingOverrideCommand ?? "") {
                language.pendingOverrideCommand = nil
                Task { await openLanguageSheet(confirmedOverride: true) }
            } onCancel: {
                language.pendingOverrideCommand = nil
            }
        }
        .fileExporter(
            isPresented: $showExport,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: file.name
        ) { result in
            exportDocument = nil
            if case .failure(let error) = result { exportError = error.localizedDescription }
        }
        .onDisappear {
            _ = flushSave()
            languageTask?.cancel()
            Task {
                await language.stop()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isKeyboardVisible {
                handheldModeBar
            } else if !IDESettings.keyboardToolbarEnabled {
                ThumbBar(handle: handle)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            statusStrip
        }
        .sheet(isPresented: $showCommandPalette) {
            CommandPaletteSheet(
                workspace: workspace,
                commands: paletteCommands,
                onSelectFile: { target in
                    guard target.id != file.id, flushSave() else { return }
                    onOpenDefinition?(target, 1, 1)
                }
            )
        }
        .sheet(isPresented: $showKeyboardSettings) {
            NavigationStack {
                KeyboardToolbarSettingsView()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardVisible = false
        }
        .task(id: file.id) {
            if !loaded { load() }
        }
        .onChange(of: text) { _, newValue in
            guard loaded else { return }
            if newValue.utf16.elementsEqual(lastSavedText.utf16) {
                saveTask?.cancel()
                saveState = .saved
                saveError = nil
                removeDraft()
            } else {
                _ = rememberDraft()
                scheduleSave()
            }
            scheduleLanguageUpdate()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshFromDiskIfClean()
            } else {
                _ = flushSave()
            }
        }
        .onChange(of: showGitSheet) { _, presented in
            if !presented { refreshFromDiskIfClean() }
        }
        .alert("Jump to line", isPresented: $showJumpSheet) {
            TextField("Line number", text: $jumpInput)
                .keyboardType(.numberPad)
            Button("Go") {
                if let line = Int(jumpInput) { handle.jump(toLine: line) }
            }
            .disabled(Int(jumpInput).map { $0 < 1 || $0 > handle.lineCount } ?? true)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a line from 1 to \(handle.lineCount).")
        }
        .alert("Couldn't save this file", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("Retry") { _ = flushSave() }
            Button("Discard Draft", role: .destructive) { load(restoreDraft: false) }
            Button("Dismiss", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "Your latest edits are still unsaved.")
        }
        .alert("Couldn't export this file", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("Dismiss", role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "Check the selected Files folder and try again.")
        }
    }

    private var editor: some View {
        Group {
            if let loadError {
                PocketEmptyStateCard(
                    title: "Can't open this file",
                    systemImage: "doc.text.magnifyingglass",
                    description: loadError
                )
                .padding(IDETheme.pageGutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IDETheme.canvas)
            } else if loaded {
                ZStack(alignment: .topLeading) {
                    EditorTextView(
                        text: $text,
                        handle: handle,
                        codeSize: codeSize,
                        wrapLines: verticalSizeClass != .compact,
                        initialPosition: loaded ? initialPosition : nil,
                        onFindRequested: { showFindSheet = true },
                        onSaveRequested: { _ = flushSave() },
                        onOpenKeyboardCustomizer: { showKeyboardSettings = true }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    GutterRulerView(handle: handle)
                        .frame(width: handle.gutterWidth)
                        .allowsHitTesting(false)
                }
                .background(IDETheme.editorSurface)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IDETheme.editorSurface)
            }
        }
    }

    @ToolbarContentBuilder
    private var editorToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showFindSheet = true
            } label: {
                Image(systemName: "text.magnifyingglass")
                    .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
            }
            .accessibilityLabel("Find and replace")
            .keyboardShortcut("f", modifiers: .command)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Command Palette", systemImage: "command") {
                    showCommandPalette = true
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Jump to Line", systemImage: "number") {
                    jumpInput = String(handle.cursorLine)
                    showJumpSheet = true
                }
                .keyboardShortcut("l", modifiers: .command)
                Button("Save", systemImage: "square.and.arrow.down") {
                    _ = flushSave()
                }
                .keyboardShortcut("s", modifiers: .command)
                Button("Export to Files", systemImage: "folder") {
                    exportDocument = EditorExportDocument(text: text)
                    showExport = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
            }
            .accessibilityLabel("Editor actions")
            .disabled(!loaded)
        }
        if file.workspace.isGitHub || file.workspace.isSSH {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if flushSave() {
                        showGitSheet = true
                    }
                } label: {
                    Image(systemName: "arrow.triangle.branch")
                        .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                }
                .accessibilityLabel("Git changes")
            }
        }
        if file.workspace.isSSH {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showTerminal = true
                } label: {
                    Image(systemName: "terminal")
                        .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                }
                .accessibilityLabel("Terminal")
            }
        }
        if file.workspace.isSSH, BetaScope.aiAndLanguageEnabled {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await openLanguageSheet() }
                } label: {
                    Image(systemName: "list.bullet.indent")
                        .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                }
                .accessibilityLabel("Language tools")
            }
        }
        if BetaScope.aiAndLanguageEnabled {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    selection = handle.captureSelection()
                    showAssist = true
                } label: {
                    Image(systemName: "wand.and.stars")
                        .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                }
                .accessibilityLabel("lpBOT assist for the selection")
            }
        }
    }

    private var languageSheet: some View {
        LanguageSheet(
            client: language,
            fileName: file.name,
            onInsert: { completion in
                if let edit = completion.edit {
                    return handle.apply([edit], to: completion.source)
                }
                guard text.utf16.elementsEqual(completion.source.utf16) else { return false }
                handle.insert(completion.insertText)
                return true
            },
            onJump: { handle.jump(toLine: $0) },
            onDefinition: openDefinition,
            onApplyEdits: { handle.apply($0.edits, to: $0.source) },
            line: handle.cursorLine,
            column: handle.cursorColumn
        )
    }

    private func openLanguageSheet(confirmedOverride: Bool = false) async {
        languageTask?.cancel()
        showLanguageSheet = true
        await language.start(workspace: workspace, relativePath: file.relativePath, confirmedOverride: confirmedOverride)
        guard !Task.isCancelled, language.pendingOverrideCommand == nil else { return }
        await language.openDocument(path: file.relativePath, text: text)
    }

    private func scheduleLanguageUpdate() {
        languageTask?.cancel()
        guard case .ready = language.status else { return }
        languageTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(200))
            } catch {
                return
            }
            await language.openDocument(path: file.relativePath, text: text)
        }
    }

    private func openDefinition(_ location: LanguageClient.Location) -> Bool {
        guard let path = language.relativePath(for: location.path) else { return false }
        if path == file.relativePath {
            handle.jump(toLine: location.line, column: location.column)
            return true
        }
        let target = CodeFile(workspace: workspace, relativePath: path)
        guard let onOpenDefinition, (try? target.readText()) != nil, flushSave() else { return false }
        onOpenDefinition(target, location.line, location.column)
        return true
    }

    private var handheldModeBar: some View {
        HStack(spacing: IDETheme.minimumGap) {
            modeBarButton("folder", label: "Files") {
                Haptics.light()
                dismiss()
            }
            modeBarButton("magnifyingglass", label: "Search") {
                Haptics.light()
                showFindSheet = true
            }
            if file.workspace.isGitHub || file.workspace.isSSH {
                modeBarButton("arrow.triangle.branch", label: "Git") {
                    Haptics.light()
                    if flushSave() { showGitSheet = true }
                }
            }
            if file.workspace.isSSH {
                modeBarButton("terminal", label: "Terminal") {
                    Haptics.light()
                    showTerminal = true
                }
            }
            Spacer(minLength: 0)
            Button {
                Haptics.light()
                showCommandPalette = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "command")
                        .font(.system(size: 13, weight: .bold))
                    Text("Palette")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: IDETheme.minimumHitTarget)
                .foregroundStyle(IDETheme.onAccent)
                .background(IDETheme.azure, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Command Palette")
            .accessibilityHint("Opens commands and Quick Open file switcher")
        }
        .padding(.horizontal, IDETheme.pageGutter)
        .frame(height: IDETheme.recommendedHitTarget)
        .frame(maxWidth: .infinity)
        .background(IDETheme.thumbBar)
        .overlay(alignment: .top) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    private func modeBarButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(IDETheme.primary)
                .ideCodingBarButton()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var paletteCommands: [CommandPaletteSheet.Command] {
        var list: [CommandPaletteSheet.Command] = [
            .init(id: "find", title: "Find & Replace", subtitle: "Search or replace in \(file.name)", systemImage: "text.magnifyingglass", shortcut: "⌘F", accent: IDETheme.azure) {
                showFindSheet = true
            },
            .init(id: "jump", title: "Jump to Line", subtitle: "Move caret to a line number", systemImage: "number", shortcut: "⌘L", accent: IDETheme.azure) {
                jumpInput = String(handle.cursorLine)
                showJumpSheet = true
            },
            .init(id: "save", title: "Save File", subtitle: "Flush changes to disk", systemImage: "square.and.arrow.down", shortcut: "⌘S", accent: IDETheme.emerald) {
                _ = flushSave()
            },
            .init(id: "export", title: "Export to Files", subtitle: "Save a copy via Files app", systemImage: "folder", shortcut: nil, accent: IDETheme.secondary) {
                exportDocument = EditorExportDocument(text: text)
                showExport = true
            }
        ]
        if BetaScope.aiAndLanguageEnabled {
            list.insert(.init(id: "assist", title: "lpBOT Assist", subtitle: "Explain or refactor selection", systemImage: "wand.and.stars", shortcut: nil, accent: IDETheme.violet) {
                selection = handle.captureSelection()
                showAssist = true
            }, at: 3)
        }
        if file.workspace.isGitHub || file.workspace.isSSH {
            list.insert(.init(id: "git", title: "Source Control", subtitle: "Review diffs, commit, and push", systemImage: "arrow.triangle.branch", shortcut: nil, accent: IDETheme.emerald) {
                if flushSave() { showGitSheet = true }
            }, at: 2)
        }
        if file.workspace.isSSH {
            list.insert(.init(id: "terminal", title: "Terminal", subtitle: "Run tasks or open remote shell", systemImage: "terminal", shortcut: nil, accent: IDETheme.azure) {
                showTerminal = true
            }, at: 3)
            if BetaScope.aiAndLanguageEnabled {
                list.insert(.init(id: "lsp", title: "Language Server Tools", subtitle: "Completions, hover, and definitions", systemImage: "list.bullet.indent", shortcut: nil, accent: IDETheme.azure) {
                    Task { await openLanguageSheet() }
                }, at: 4)
            }
        }
        return list
    }

    private var statusStrip: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ConnectionPill(state: connectionState)
                .accessibilityAddTraits(.isStaticText)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Text("Ln \(handle.cursorLine) · Col \(handle.cursorColumn)")
                .font(.system(.footnote, design: .monospaced))
                .monospacedDigit()
            Text(saveState.label)
                .font(.footnote.weight(.medium))
                .foregroundStyle(saveState.color)
        }
        .foregroundStyle(IDETheme.secondary)
        .padding(.horizontal, IDETheme.pageGutter)
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IDETheme.chassis)
        .accessibilityElement(children: .combine)
    }

    private var exportContentType: UTType {
        UTType(filenameExtension: URL(fileURLWithPath: file.name).pathExtension) ?? .data
    }

    private func refreshFromDiskIfClean() {
        guard loaded, text.utf16.elementsEqual(lastSavedText.utf16),
              let current = try? file.readText(), !current.utf16.elementsEqual(lastSavedText.utf16) else { return }
        lastSavedText = current
        baseDigest = WorkspaceStorage.digest(current)
        text = current
    }

    private var connectionState: ConnectionStatus.State {
        if let github = file.workspace.github {
            return .unmeasured(host: github.fullName, protocolName: "GITHUB")
        }
        if let ssh = file.workspace.ssh {
            return .unmeasured(host: ssh.label, protocolName: "SSH")
        }
        return .local
    }

    private func load(restoreDraft: Bool = true) {
        do {
            let current = try file.readText()
            let draft = restoreDraft ? readDraft() : nil
            if !restoreDraft { removeDraft() }
            text = draft?.text ?? current
            lastSavedText = current
            baseDigest = draft?.baseDigest ?? WorkspaceStorage.digest(current)
            loadError = nil
            loaded = true
            saveError = nil
            saveState = text.utf16.elementsEqual(current.utf16) ? .saved : .unsaved
            if saveState == .unsaved { scheduleSave() }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveState = .unsaved
        saveTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(0.9))
            } catch {
                return // cancelled; a newer edit rescheduled
            }
            _ = flushSave()
        }
    }

    private func flushSave() -> Bool {
        saveTask?.cancel()
        guard loaded, !text.utf16.elementsEqual(lastSavedText.utf16) else { return true }
        saveState = .saving
        do {
            if WorkspaceStorage.digest(try file.readText()) != baseDigest {
                saveState = .failed
                let recovery = rememberDraft() ? "Your draft was saved separately." : "Your draft is still open in this editor."
                saveError = "This file changed outside the editor. \(recovery) Copy your edits before discarding the draft to reload the current file."
                return false
            }
            try file.writeText(text)
            lastSavedText = text
            baseDigest = WorkspaceStorage.digest(text)
            saveState = .saved
            saveError = nil
            removeDraft()
            return true
        } catch {
            saveState = .failed
            let recovery = rememberDraft() ? "Your draft was saved separately." : "Your draft is still open in this editor."
            saveError = "\(error.localizedDescription) \(recovery)"
            return false
        }
    }

    private struct Draft: Codable {
        let baseDigest: String
        let text: String
    }

    private var draftURL: URL? {
        guard !file.workspace.isSample else { return nil }
        return WorkspaceStorage.root
            .appendingPathComponent("EditorDrafts", isDirectory: true)
            .appendingPathComponent(WorkspaceStorage.digest(file.id) + ".json")
    }

    private func readDraft() -> Draft? {
        guard let draftURL, let data = try? Data(contentsOf: draftURL) else { return nil }
        return try? JSONDecoder().decode(Draft.self, from: data)
    }

    private func rememberDraft() -> Bool {
        guard let draftURL else { return false }
        do {
            try WorkspaceStorage.ensureDirectory(draftURL.deletingLastPathComponent())
            let data = try JSONEncoder().encode(Draft(baseDigest: baseDigest, text: text))
            try data.write(to: draftURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    private func removeDraft() {
        if let draftURL { try? FileManager.default.removeItem(at: draftURL) }
    }
}

private struct EditorExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }

    let bytes: Data

    init(text: String) {
        bytes = Data(text.utf8)
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        bytes = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

private struct LSPOverrideConfirmSheet: View {
    let command: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Run this remote language server command?")
                    .font(.headline)
                Text(command)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(IDETheme.chassis)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("This command comes from Settings › Advanced and will run on the remote host.")
                    .font(.footnote)
                    .foregroundStyle(IDETheme.secondary)
                Spacer()
            }
            .padding(20)
            .background(IDETheme.canvas.ignoresSafeArea())
            .navigationTitle("Confirm LSP Command")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Run", action: onConfirm)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

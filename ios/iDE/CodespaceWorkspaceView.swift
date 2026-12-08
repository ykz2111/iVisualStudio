import SwiftUI
import UIKit

/// The handheld VS Code Codespace window:
/// - Top compact status strip (<= 48pt targets, non-pulsing live latency/state)
/// - Center single-focus canvas (true-black OLED editor or file explorer + container wake-up)
/// - Bottom 35% thumb-arc control block (48pt coding accessory when typing, 6-slot 64pt dock otherwise)
struct CodespaceWorkspaceView: View {
    let initialCodespace: CodespacesClient.Codespace
    let onOpenWebIDE: (String) -> Void

    @AppStorage("ide.codespaces.clientID") private var codespacesClientID = "Ov23litUTLB4dT0LQiBE"

    @State private var codespace: CodespacesClient.Codespace
    @State private var workspace: Workspace?
    @State private var matchingSSHWorkspace: Workspace?
    @State private var devcontainer: CodespaceDevcontainerSummary?

    // Explorer state
    @State private var directoryPath = ""
    @State private var explorerFilter = ""
    @State private var recentFiles: [CodeFile] = []
    @State private var activeFile: CodeFile?
    @State private var pendingChangesCount = 0
    @State private var discoveredPorts: [Int] = []

    // Inline editor state
    @StateObject private var handle = EditorHandle()
    @State private var editorText = ""
    @State private var lastSavedText = ""
    @State private var baseDigest = ""
    @State private var editorLoaded = false
    @State private var editorLoadError: String?
    @State private var saveError: String?
    @State private var saveState: EditorSaveState = .saved
    @State private var saveTask: Task<Void, Never>?
    @State private var selectionForAssist: EditorHandle.Selection?

    // Lifecycle & network resilience state
    @State private var latencyMs: Int?
    @State private var networkBanner: String?
    @State private var lifecycleBusy = false
    @State private var lifecycleError: String?
    @State private var isMirroring = false
    @State private var bootStartedAt: Date?
    @State private var lastAnnouncedState: CodespaceLifecycleState?
    @State private var pollTask: Task<Void, Never>?

    // Inline GitHub Repo OAuth when mirroring without prior `.github` credential
    @State private var needsGitHubRepoSignIn = false
    @State private var repoSignInCode: CodespacesClient.DeviceCode?
    @State private var repoSignInTask: Task<Void, Never>?

    // Sheets
    @State private var showContainerSheet = false
    @State private var showPortsSheet = false
    @State private var showTerminalSheet = false
    @State private var showGitSheet = false
    @State private var showCommandPalette = false
    @State private var showFindSheet = false
    @State private var showJumpSheet = false
    @State private var jumpInput = ""
    @State private var showAssistSheet = false
    @State private var showKeyboardSettings = false
    @State private var isKeyboardVisible = false

    @ScaledMetric(relativeTo: .footnote) private var scaledCodeSize = IDETheme.codeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        initialCodespace: CodespacesClient.Codespace,
        onOpenWebIDE: @escaping (String) -> Void
    ) {
        self.initialCodespace = initialCodespace
        self.onOpenWebIDE = onOpenWebIDE
        _codespace = State(initialValue: initialCodespace)
    }

    private var state: CodespaceLifecycleState { codespace.lifecycleState }

    private var codeSize: CGFloat {
        let base = IDETheme.codeSize
        let factor = base > 0 ? scaledCodeSize / base : 1
        return max(CGFloat(IDESettings.codeSize) * factor, 9)
    }

    private var entries: [WorkspaceEntry] {
        guard let workspace else { return [] }
        let raw = WorkspaceContent.entries(in: workspace, at: directoryPath)
        let query = explorerFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return raw }
        return raw.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            topStatusStrip

            if let networkBanner {
                nonBlockingBanner(
                    icon: "wifi.exclamationmark",
                    message: networkBanner,
                    color: IDETheme.amber,
                    actionTitle: "Retry"
                ) {
                    Task { await refreshCodespace(probeLatency: true) }
                }
            }

            if activeFile != nil && !state.isRunning {
                nonBlockingBanner(
                    icon: state.symbolName,
                    message: "Container \(state.displayLabel.lowercased()) — editing local mirror",
                    color: state.isFailed ? IDETheme.coral : IDETheme.amber,
                    actionTitle: state.isStopped ? "Start" : nil
                ) {
                    Task { await startCodespace() }
                }
            }

            if let activeFile {
                documentBreadcrumbStrip(for: activeFile)
                editorCanvas(for: activeFile)
            } else {
                explorerCanvas
            }
        }
        .background(
            (activeFile != nil ? IDETheme.editorSurface : IDETheme.canvas)
                .ignoresSafeArea()
        )
        .navigationTitle(codespace.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isKeyboardVisible && activeFile != nil {
                if !IDESettings.keyboardToolbarEnabled {
                    ThumbBar(handle: handle)
                }
            } else {
                bottomModeDock
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardVisible = false
        }
        .task {
            resolveWorkspaces()
            refreshPortsSummary()
            if state.isBooting && bootStartedAt == nil {
                bootStartedAt = Date()
            }
            lastAnnouncedState = state
            await refreshCodespace(probeLatency: true)
            await refreshPendingGitCount()
            startPollingLoop()
        }
        .onDisappear {
            _ = flushSave()
            pollTask?.cancel()
            repoSignInTask?.cancel()
            OAuthWebSignIn.cancelCurrent()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshEditorFromDiskIfClean()
                Task { await refreshCodespace(probeLatency: true) }
            } else {
                _ = flushSave()
            }
        }
        .onChange(of: editorText) { _, newValue in
            guard editorLoaded, activeFile != nil else { return }
            if newValue.utf16.elementsEqual(lastSavedText.utf16) {
                saveTask?.cancel()
                saveState = .saved
                saveError = nil
                removeDraft()
            } else {
                _ = rememberDraft()
                scheduleSave()
            }
        }
        .onChange(of: showGitSheet) { _, presented in
            if !presented {
                refreshEditorFromDiskIfClean()
                Task { await refreshPendingGitCount() }
            }
        }
        .onChange(of: showPortsSheet) { _, presented in
            if !presented { refreshPortsSummary() }
        }
        .sheet(isPresented: $showContainerSheet) {
            CodespaceContainerSheet(
                codespace: codespace,
                workspace: workspace,
                devcontainer: devcontainer,
                isBusy: lifecycleBusy,
                isSyncing: isMirroring,
                actionError: lifecycleError,
                onStart: { Task { await startCodespace() } },
                onStop: { Task { await stopCodespace() } },
                onRefresh: { Task { await refreshCodespace(probeLatency: true) } },
                onMirrorOrPull: { Task { await mirrorOrPullRepository() } },
                onOpenWebIDE: { url in onOpenWebIDE(url.absoluteString) }
            )
        }
        .sheet(isPresented: $showPortsSheet) {
            CodespacePortsSheet(
                codespace: codespace,
                devcontainerPorts: devcontainer?.forwardPorts ?? [],
                matchingSSHWorkspace: matchingSSHWorkspace
            )
        }
        .sheet(isPresented: $showTerminalSheet) {
            CodespaceTerminalSheet(
                codespace: codespace,
                workspace: workspace,
                matchingSSHWorkspace: matchingSSHWorkspace,
                devcontainer: devcontainer,
                onOpenWebIDE: { url in onOpenWebIDE(url.absoluteString) }
            )
        }
        .sheet(isPresented: $showGitSheet) {
            if let workspace {
                NavigationStack {
                    GitScreen(workspace: workspace) { updated in
                        self.workspace = updated
                    }
                }
            }
        }
        .sheet(isPresented: $showCommandPalette) {
            if let workspace {
                CommandPaletteSheet(
                    workspace: workspace,
                    commands: paletteCommands,
                    onSelectFile: { target in
                        openFile(target)
                    }
                )
            }
        }
        .sheet(isPresented: $showFindSheet) {
            FindReplaceSheet(handle: handle)
        }
        .sheet(isPresented: $showAssistSheet) {
            AssistSheet(selection: selectionForAssist?.text ?? "") { replacement in
                guard let selectionForAssist else { return false }
                return handle.replace(selectionForAssist, with: replacement)
            }
        }
        .sheet(isPresented: $showKeyboardSettings) {
            NavigationStack {
                KeyboardToolbarSettingsView()
            }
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
            Button("Discard Draft", role: .destructive) {
                if let activeFile { loadFile(activeFile, restoreDraft: false) }
            }
            Button("Dismiss", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "Your latest edits are still unsaved.")
        }
    }

    // MARK: - Top Status Strip

    private var topStatusStrip: some View {
        HStack(spacing: IDETheme.minimumGap) {
            Button {
                Haptics.light()
                _ = flushSave()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(IDETheme.primary)
                    .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to Codespaces")

            Button {
                Haptics.light()
                showContainerSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: state.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(stateColor)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(codespace.repoFullName ?? codespace.title)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(codespace.branchName ?? codespace.name)
                                .lineLimit(1)
                            Text("·")
                                .foregroundStyle(IDETheme.muted)
                            Text(statusReadoutText)
                                .foregroundStyle(stateColor)
                                .monospacedDigit()
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(IDETheme.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: IDETheme.minimumHitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(codespace.repoFullName ?? codespace.title), \(state.displayLabel), \(statusReadoutText)")
            .accessibilityHint("Opens container status, machine specs, and lifecycle controls")

            Button {
                Haptics.light()
                showPortsSheet = true
            } label: {
                HStack(spacing: 4) {
                    if let firstPort = discoveredPorts.first {
                        Text("\(firstPort)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .bold))
                    } else {
                        Image(systemName: "network")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .padding(.horizontal, 10)
                .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                .foregroundStyle(discoveredPorts.isEmpty ? IDETheme.secondary : IDETheme.azure)
                .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(IDETheme.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(discoveredPorts.first.map { "Port \($0) forwarded" } ?? "Forwarded ports")
            .accessibilityHint("Opens forwarded ports and previews")

            Menu {
                Button("Container & Environment", systemImage: "shippingbox") {
                    showContainerSheet = true
                }
                Button("Refresh Status", systemImage: "arrow.clockwise") {
                    Task { await refreshCodespace(probeLatency: true) }
                }
                if state.isStopped || state.isFailed {
                    Button("Start Codespace", systemImage: "play.fill") {
                        Task { await startCodespace() }
                    }
                } else if state.isRunning {
                    Button("Stop Codespace", systemImage: "stop.circle", role: .destructive) {
                        Task { await stopCodespace() }
                    }
                }
                if codespace.ownerAndRepo != nil {
                    Button(workspace == nil ? "Mirror Repo Natively" : "Pull from GitHub", systemImage: "arrow.down.circle") {
                        Task { await mirrorOrPullRepository() }
                    }
                }
                if let url = codespace.editorURL {
                    Button("Open Browser Web IDE", systemImage: "globe") {
                        _ = flushSave()
                        onOpenWebIDE(url.absoluteString)
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(IDETheme.primary)
                    .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Codespace actions")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .frame(minHeight: 48)
        .background(IDETheme.chassis)
        .overlay(alignment: .bottom) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    private var statusReadoutText: String {
        if networkBanner != nil { return "Reconnecting" }
        if state.isRunning, let latencyMs { return "\(latencyMs) ms" }
        return state.displayLabel
    }

    private var stateColor: Color {
        if networkBanner != nil { return IDETheme.amber }
        if state.isRunning { return IDETheme.emerald }
        if state.isTransitioning { return IDETheme.azure }
        if state.isFailed { return IDETheme.coral }
        return IDETheme.amber
    }

    private func nonBlockingBanner(
        icon: String,
        message: String,
        color: Color,
        actionTitle: String?,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: IDETheme.minimumGap) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            Text(message)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(IDETheme.primary)
                .lineLimit(2)
            Spacer(minLength: 4)
            if let actionTitle {
                Button(actionTitle) {
                    Haptics.light()
                    action()
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                .foregroundStyle(color)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.horizontal, IDETheme.pageGutter)
        .padding(.vertical, 4)
        .frame(minHeight: IDETheme.minimumHitTarget)
        .background(color.opacity(0.10))
        .overlay(alignment: .bottom) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    // MARK: - Breadcrumb & Inline Editor

    private func documentBreadcrumbStrip(for file: CodeFile) -> some View {
        let isAccessible = dynamicTypeSize.isAccessibilitySize
        let layout = isAccessible
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: IDETheme.minimumGap))

        return layout {
            HStack(spacing: 6) {
                Button {
                    Haptics.light()
                    closeActiveFileToExplorer()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Files")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                    .foregroundStyle(IDETheme.azure)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show repository files")

                Text(file.name)
                    .font(.system(size: IDETheme.codeSize, weight: .medium, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .lineLimit(1)

                Circle()
                    .fill(saveState.color)
                    .frame(width: 6, height: 6)
                    .accessibilityLabel(saveState.label)
            }

            if !isAccessible { Spacer(minLength: 4) }

            HStack(spacing: 4) {
                Text("Ln \(handle.cursorLine)·\(handle.cursorColumn)")
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(IDETheme.secondary)

                Button {
                    Haptics.light()
                    jumpInput = String(handle.cursorLine)
                    showJumpSheet = true
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IDETheme.secondary)
                        .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Jump to line")

                Menu {
                    Button("Find & Replace", systemImage: "text.magnifyingglass") { showFindSheet = true }
                    Button("Jump to Line", systemImage: "number") {
                        jumpInput = String(handle.cursorLine)
                        showJumpSheet = true
                    }
                    Button("Save File", systemImage: "square.and.arrow.down") { _ = flushSave() }
                    if BetaScope.aiAndLanguageEnabled {
                        Button("lpBOT Assist", systemImage: "wand.and.stars") {
                            selectionForAssist = handle.captureSelection()
                            showAssistSheet = true
                        }
                    }
                    Button("Keyboard Toolbar", systemImage: "keyboard") { showKeyboardSettings = true }
                    Button("Close File", systemImage: "xmark") { closeActiveFileToExplorer() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(IDETheme.primary)
                        .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("File actions")
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: IDETheme.minimumHitTarget)
        .background(IDETheme.chassis)
        .overlay(alignment: .bottom) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    private func editorCanvas(for file: CodeFile) -> some View {
        Group {
            if let editorLoadError {
                PocketEmptyStateCard(
                    title: "Can't open \(file.name)",
                    systemImage: "doc.text.magnifyingglass",
                    description: editorLoadError
                )
                .padding(IDETheme.pageGutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IDETheme.canvas)
            } else if editorLoaded {
                ZStack(alignment: .topLeading) {
                    EditorTextView(
                        text: $editorText,
                        handle: handle,
                        codeSize: codeSize,
                        wrapLines: verticalSizeClass != .compact,
                        onFindRequested: { showFindSheet = true },
                        onSaveRequested: { _ = flushSave() },
                        onOpenKeyboardCustomizer: { showKeyboardSettings = true }
                    )
                    .id(file.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    GutterRulerView(handle: handle)
                        .frame(width: handle.gutterWidth)
                        .allowsHitTesting(false)
                }
                .background(IDETheme.editorSurface)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Loading \(file.relativePath)…")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(IDETheme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IDETheme.editorSurface)
            }
        }
    }

    // MARK: - Explorer & Container Wake-Up Canvas

    private var explorerCanvas: some View {
        List {
            if !state.isRunning || workspace == nil {
                Section {
                    containerStatusCard
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(IDETheme.canvas)
                        .listRowSeparator(.hidden)
                }
            }

            if !recentFiles.isEmpty && workspace != nil {
                Section("Recent Files") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: IDETheme.minimumGap) {
                            ForEach(recentFiles) { recent in
                                Button {
                                    Haptics.light()
                                    openFile(recent)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(IDETheme.azure)
                                        Text(recent.name)
                                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                                            .foregroundStyle(IDETheme.primary)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: IDETheme.minimumHitTarget)
                                    .background(IDETheme.elevated, in: Capsule())
                                    .overlay(Capsule().stroke(IDETheme.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(IDETheme.canvas)
                    .listRowSeparator(.hidden)
                }
            }

            if let workspace {
                Section {
                    if !directoryPath.isEmpty {
                        Button {
                            Haptics.light()
                            let parent = URL(fileURLWithPath: directoryPath).deletingLastPathComponent().path
                            directoryPath = (parent == "." || parent == "/") ? "" : parent
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.up.left")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(IDETheme.azure)
                                Text(".. / \(directoryPath)")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(IDETheme.secondary)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .frame(minHeight: IDETheme.minimumHitTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(IDETheme.chassis)
                        .listRowSeparatorTint(IDETheme.border)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13))
                            .foregroundStyle(IDETheme.muted)
                        TextField("Filter \(directoryPath.isEmpty ? "repository" : directoryPath)…", text: $explorerFilter)
                            .font(.system(size: 13, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .foregroundStyle(IDETheme.primary)
                        if !explorerFilter.isEmpty {
                            Button {
                                explorerFilter = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(IDETheme.muted)
                                    .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear filter")
                        }
                    }
                    .frame(minHeight: IDETheme.minimumHitTarget)
                    .listRowBackground(IDETheme.chassis)
                    .listRowSeparatorTint(IDETheme.border)

                    if entries.isEmpty {
                        PocketEmptyStateCard(
                            title: explorerFilter.isEmpty ? "No files here" : "No matches",
                            systemImage: "folder",
                            description: explorerFilter.isEmpty
                                ? "This directory is empty in the local mirror."
                                : "No files matched \"\(explorerFilter)\"."
                        )
                        .listRowBackground(IDETheme.canvas)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(entries) { entry in
                            Button {
                                Haptics.light()
                                if entry.isDirectory {
                                    directoryPath = entry.relativePath
                                    explorerFilter = ""
                                } else {
                                    openFile(entry.file)
                                }
                            } label: {
                                explorerRow(entry)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(IDETheme.chassis)
                            .listRowSeparatorTint(IDETheme.border)
                        }
                    }
                } header: {
                    HStack {
                        Text(directoryPath.isEmpty ? "Repository Mirror" : directoryPath)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                        Spacer()
                        Text(workspace.github?.branch ?? "")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IDETheme.azure)
                    }
                    .textCase(nil)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas)
    }

    private var containerStatusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                PocketIconTile(systemImage: state.symbolName, color: stateColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.displayLabel)
                        .font(.headline)
                        .foregroundStyle(IDETheme.primary)
                    if let machine = codespace.machineSummary {
                        Text(machine)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                    }
                }
                Spacer()
                if state.isBooting, let bootStartedAt {
                    Text(bootStartedAt, style: .timer)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(IDETheme.azure)
                }
            }

            if state.isBooting {
                VStack(alignment: .leading, spacing: 6) {
                    milestoneLine("Container requested", complete: true)
                    milestoneLine("Booting remote devcontainer", complete: false, active: true)
                    milestoneLine("Local mirror ready for offline/instant edits", complete: workspace != nil)
                }
            } else if let git = codespace.gitSummary {
                Text("Container git: \(git)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
            }

            if let lifecycleError {
                Text(lifecycleError)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IDETheme.coral)
            }

            if workspace == nil {
                if let repo = codespace.ownerAndRepo {
                    if needsGitHubRepoSignIn, let repoSignInCode {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("One-time code copied: \(repoSignInCode.userCode)")
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IDETheme.azure)
                            Text("Approve GitHub access in the browser sheet to mirror \(repo.owner)/\(repo.repo) into the native editor.")
                                .font(.caption)
                                .foregroundStyle(IDETheme.secondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    HStack(spacing: IDETheme.minimumGap) {
                        Button {
                            Haptics.medium()
                            if let repoSignInTask {
                                repoSignInTask.cancel()
                                OAuthWebSignIn.cancelCurrent()
                            } else {
                                Task { await mirrorOrPullRepository() }
                            }
                        } label: {
                            Text(
                                repoSignInTask != nil
                                    ? "Cancel sign-in"
                                    : (isMirroring
                                        ? "Mirroring…"
                                        : (OAuthSessionStore.hasCredential(for: .github) ? "Mirror Repo Natively" : "Sign In & Mirror Repo"))
                            )
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: IDETheme.recommendedHitTarget)
                            .background(
                                repoSignInTask == nil ? IDETheme.azure : IDETheme.elevated,
                                in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(repoSignInTask == nil ? IDETheme.onAccent : IDETheme.primary)
                        .disabled(isMirroring)

                        if let url = codespace.editorURL {
                            Button {
                                Haptics.light()
                                onOpenWebIDE(url.absoluteString)
                            } label: {
                                Text("Web IDE")
                                    .font(.system(size: 14, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .frame(height: IDETheme.recommendedHitTarget)
                                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                            .stroke(IDETheme.borderStrong, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(IDETheme.primary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .pocketCard(radius: IDETheme.groupRadius)
    }

    private func milestoneLine(_ text: String, complete: Bool, active: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: complete ? "checkmark.circle.fill" : (active ? "arrow.right.circle.fill" : "circle"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(complete ? IDETheme.emerald : (active ? IDETheme.azure : IDETheme.muted))
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(complete || active ? IDETheme.primary : IDETheme.secondary)
        }
    }

    private func explorerRow(_ entry: WorkspaceEntry) -> some View {
        HStack(spacing: 12) {
            PocketIconTile(
                systemImage: entry.isDirectory ? "folder.fill" : "doc.text",
                color: entry.isDirectory ? IDETheme.azure : fileAccent(for: entry.name)
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: IDETheme.codeSize, weight: entry.isDirectory ? .medium : .regular, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .lineLimit(1)
                if !entry.isDirectory {
                    Text(entry.relativePath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(IDETheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: entry.isDirectory ? "chevron.right" : "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IDETheme.muted)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func fileAccent(for name: String) -> Color {
        switch name.lowercased().split(separator: ".").last {
        case "swift": return IDETheme.coral
        case "md", "txt": return IDETheme.secondary
        case "json", "yaml", "yml", "toml": return IDETheme.amber
        default: return IDETheme.azure
        }
    }

    // MARK: - Bottom 6-Slot Handheld Mode Dock

    private var bottomModeDock: some View {
        HStack(spacing: IDETheme.minimumGap) {
            dockSlot(
                icon: activeFile == nil ? "doc.text" : "folder",
                label: "Files",
                isActive: activeFile == nil,
                badge: nil
            ) {
                Haptics.light()
                if activeFile != nil {
                    closeActiveFileToExplorer()
                } else if let firstRecent = recentFiles.first {
                    openFile(firstRecent)
                } else if workspace != nil {
                    showCommandPalette = true
                }
            }

            dockSlot(
                icon: "arrow.triangle.branch",
                label: "Git",
                isActive: showGitSheet,
                badge: pendingChangesCount > 0 ? pendingChangesCount : nil
            ) {
                Haptics.light()
                if workspace != nil {
                    if flushSave() { showGitSheet = true }
                } else {
                    Task { await mirrorOrPullRepository() }
                }
            }

            dockSlot(
                icon: "network",
                label: "Ports",
                isActive: showPortsSheet,
                badge: discoveredPorts.isEmpty ? nil : discoveredPorts.count
            ) {
                Haptics.light()
                showPortsSheet = true
            }

            dockSlot(
                icon: "terminal",
                label: "Shell",
                isActive: showTerminalSheet,
                badge: nil
            ) {
                Haptics.light()
                showTerminalSheet = true
            }

            dockSlot(
                icon: "shippingbox",
                label: "Box",
                isActive: showContainerSheet,
                badge: nil
            ) {
                Haptics.light()
                showContainerSheet = true
            }

            primaryEmeraldSlot
        }
        .padding(.horizontal, 12)
        .frame(height: 64)
        .frame(maxWidth: .infinity)
        .background(IDETheme.thumbBar)
        .overlay(alignment: .top) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    private func dockSlot(
        icon: String,
        label: String,
        isActive: Bool,
        badge: Int?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 2) {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                    Text(label)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .frame(height: IDETheme.recommendedHitTarget)
                .foregroundStyle(isActive ? IDETheme.azure : IDETheme.primary)
                .background(
                    isActive ? IDETheme.azure.opacity(0.12) : IDETheme.elevated,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(alignment: .top) {
                    if isActive {
                        Rectangle()
                            .fill(IDETheme.azure)
                            .frame(height: 1.5)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isActive ? IDETheme.azure.opacity(0.45) : IDETheme.border, lineWidth: 1)
                )

                if let badge {
                    Text("\(min(badge, 99))")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .foregroundStyle(IDETheme.onAccent)
                        .background(IDETheme.azure, in: Capsule())
                        .offset(x: -4, y: 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge != nil ? "\(label), \(badge!) items" : label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var primaryEmeraldSlot: some View {
        let title: String
        let icon: String
        let hint: String
        if state.isStopped || state.isFailed {
            title = "Start"
            icon = "play.fill"
            hint = "Starts this Codespace container"
        } else if workspace == nil {
            title = isMirroring ? "Sync" : "Mirror"
            icon = "arrow.down.doc.fill"
            hint = "Clones this repository natively for local editing"
        } else {
            title = "Palette"
            icon = "command"
            hint = "Opens Command Palette and Quick Open"
        }

        return Button {
            Haptics.medium()
            if state.isStopped || state.isFailed {
                Task { await startCodespace() }
            } else if workspace == nil {
                Task { await mirrorOrPullRepository() }
            } else {
                showCommandPalette = true
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 72, minHeight: IDETheme.recommendedHitTarget)
            .foregroundStyle(IDETheme.onAccent)
            .background(IDETheme.emerald, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    private func runAfterPaletteDismiss(_ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            work()
        }
    }

    private var paletteCommands: [CommandPaletteSheet.Command] {
        var list: [CommandPaletteSheet.Command] = [
            .init(id: "container", title: "Container & Environment", subtitle: "Start, stop, machine specs, Web IDE", systemImage: "shippingbox", shortcut: nil, accent: IDETheme.azure) {
                runAfterPaletteDismiss { showContainerSheet = true }
            },
            .init(id: "ports", title: "Forwarded Ports", subtitle: "Open port previews and copy URLs", systemImage: "network", shortcut: nil, accent: IDETheme.azure) {
                runAfterPaletteDismiss { showPortsSheet = true }
            },
            .init(id: "shell", title: "Shell & Tasks", subtitle: "Inspect tasks and open remote terminal", systemImage: "terminal", shortcut: nil, accent: IDETheme.emerald) {
                runAfterPaletteDismiss { showTerminalSheet = true }
            },
            .init(id: "git", title: "Source Control", subtitle: "Review diffs, commit, and push", systemImage: "arrow.triangle.branch", shortcut: nil, accent: IDETheme.emerald) {
                if flushSave() {
                    runAfterPaletteDismiss { showGitSheet = true }
                }
            },
            .init(id: "pull", title: "Pull Latest from GitHub", subtitle: "Sync branch changes into local mirror", systemImage: "arrow.down.circle", shortcut: nil, accent: IDETheme.azure) {
                Task { await mirrorOrPullRepository() }
            }
        ]

        if activeFile != nil {
            list.insert(.init(id: "find", title: "Find & Replace", subtitle: "Search in current file", systemImage: "text.magnifyingglass", shortcut: "⌘F", accent: IDETheme.azure) {
                runAfterPaletteDismiss { showFindSheet = true }
            }, at: 0)
            list.insert(.init(id: "jump", title: "Jump to Line", subtitle: "Move caret to a line number", systemImage: "number", shortcut: "⌘L", accent: IDETheme.azure) {
                jumpInput = String(handle.cursorLine)
                runAfterPaletteDismiss { showJumpSheet = true }
            }, at: 1)
            list.insert(.init(id: "save", title: "Save File", subtitle: "Flush edits to disk", systemImage: "square.and.arrow.down", shortcut: "⌘S", accent: IDETheme.emerald) {
                _ = flushSave()
            }, at: 2)
        }

        if let url = codespace.editorURL {
            list.append(.init(id: "webide", title: "Open Browser Web IDE", subtitle: "Launch full VS Code Web in WebKit", systemImage: "globe", shortcut: nil, accent: IDETheme.secondary) {
                _ = flushSave()
                runAfterPaletteDismiss { onOpenWebIDE(url.absoluteString) }
            })
        }
        return list
    }

    // MARK: - Actions & Workspace Sync

    private func resolveWorkspaces() {
        let library = WorkspaceLibrary.load()
        let all = library.workspaces()

        if let target = codespace.ownerAndRepo {
            let branch = codespace.branchName
            let exact = all.first { ws in
                guard let gh = ws.github, !library.isArchived(id: ws.id) else { return false }
                return gh.owner.caseInsensitiveCompare(target.owner) == .orderedSame
                    && gh.repo.caseInsensitiveCompare(target.repo) == .orderedSame
                    && (branch == nil || gh.branch == branch)
                    && ws.rootURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
            }
            let repoMatch = all.first { ws in
                guard let gh = ws.github, !library.isArchived(id: ws.id) else { return false }
                return gh.owner.caseInsensitiveCompare(target.owner) == .orderedSame
                    && gh.repo.caseInsensitiveCompare(target.repo) == .orderedSame
                    && ws.rootURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
            }
            workspace = exact ?? repoMatch

            matchingSSHWorkspace = all.first { ws in
                guard ws.isSSH, !library.isArchived(id: ws.id) else { return false }
                return ws.name.localizedCaseInsensitiveContains(target.repo)
                    || (ws.ssh?.remotePath.localizedCaseInsensitiveContains(target.repo) == true)
            }
        }

        if let workspace {
            devcontainer = CodespaceDevcontainerSummary.load(from: workspace)
        } else {
            devcontainer = nil
        }
    }

    private func refreshPortsSummary() {
        let devPorts = Set(devcontainer?.forwardPorts ?? [])
        let pinned = Set(CodespacePinnedPortsStore.ports(forCodespaceName: codespace.name))
        discoveredPorts = Array(devPorts.union(pinned)).sorted()
    }

    private func startPollingLoop() {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                let intervalSeconds: Int = codespace.lifecycleState.isTransitioning ? 3 : 20
                do {
                    try await Task.sleep(for: .seconds(intervalSeconds))
                } catch {
                    return
                }
                if Task.isCancelled { return }
                await refreshCodespace(probeLatency: true)
            }
        }
    }

    private func refreshCodespace(probeLatency: Bool) async {
        guard OAuthSessionStore.hasCredential(for: .codespaces) else { return }
        do {
            let token = try await OAuthSessionStore.shared.token(for: .codespaces)
            let started = Date()
            let updated = try await CodespacesClient().get(name: codespace.name, token: token)
            let elapsed = max(Int(Date().timeIntervalSince(started) * 1000), 1)
            applyCodespaceUpdate(updated, measuredLatency: probeLatency ? elapsed : latencyMs)
            if networkBanner != nil {
                networkBanner = nil
                UIAccessibility.post(notification: .announcement, argument: "Connection restored")
            }
        } catch is CancellationError {
            return
        } catch {
            networkBanner = error.localizedDescription
        }
    }

    private func applyCodespaceUpdate(_ updated: CodespacesClient.Codespace, measuredLatency: Int?) {
        let previous = codespace.lifecycleState
        let next = updated.lifecycleState

        if reduceMotion {
            codespace = updated
        } else {
            withAnimation(.easeInOut(duration: 0.14)) {
                codespace = updated
            }
        }

        if let measuredLatency {
            latencyMs = measuredLatency
        }

        if next.isBooting && bootStartedAt == nil {
            bootStartedAt = Date()
        } else if !next.isBooting {
            bootStartedAt = nil
        }

        if previous != next && lastAnnouncedState != next {
            lastAnnouncedState = next
            UIAccessibility.post(notification: .announcement, argument: next.announcement)
            if next.isRunning {
                Haptics.success()
            } else if next.isFailed {
                Haptics.error()
            }
        }
    }

    private func startCodespace() async {
        guard !lifecycleBusy else { return }
        lifecycleBusy = true
        lifecycleError = nil
        bootStartedAt = Date()
        defer { lifecycleBusy = false }
        do {
            let token = try await OAuthSessionStore.shared.token(for: .codespaces)
            let updated = try await CodespacesClient().start(name: codespace.name, token: token)
            applyCodespaceUpdate(updated, measuredLatency: latencyMs)
            startPollingLoop()
        } catch {
            lifecycleError = error.localizedDescription
            networkBanner = error.localizedDescription
            Haptics.error()
        }
    }

    private func stopCodespace() async {
        guard !lifecycleBusy else { return }
        lifecycleBusy = true
        lifecycleError = nil
        defer { lifecycleBusy = false }
        do {
            let token = try await OAuthSessionStore.shared.token(for: .codespaces)
            let updated = try await CodespacesClient().stop(name: codespace.name, token: token)
            applyCodespaceUpdate(updated, measuredLatency: nil)
            startPollingLoop()
        } catch {
            lifecycleError = error.localizedDescription
            networkBanner = error.localizedDescription
            Haptics.error()
        }
    }

    private func mirrorOrPullRepository() async {
        guard !isMirroring, let target = codespace.ownerAndRepo else { return }
        if !OAuthSessionStore.hasCredential(for: .github) {
            signInGitHubRepoThenMirror()
            return
        }

        isMirroring = true
        lifecycleError = nil
        defer { isMirroring = false }

        do {
            if let existing = workspace, let binding = existing.github {
                let (updatedBinding, conflicts) = try await WorkspaceSync.shared.pullGitHub(binding: binding)
                var nextWorkspace = existing
                nextWorkspace.github = updatedBinding
                var library = WorkspaceLibrary.load()
                library.storeGithub(id: existing.id, name: existing.name, binding: updatedBinding)
                library.save()
                workspace = nextWorkspace
                devcontainer = CodespaceDevcontainerSummary.load(from: nextWorkspace)
                refreshPortsSummary()
                await refreshPendingGitCount()
                if !conflicts.isEmpty {
                    networkBanner = "Pulled with local edits preserved on \(conflicts.count) file(s)."
                }
                UIAccessibility.post(notification: .announcement, argument: "Repository mirror updated")
                Haptics.success()
            } else {
                let branch = codespace.branchName ?? ""
                let (binding, name) = try await WorkspaceSync.shared.cloneGitHub(
                    owner: target.owner,
                    repo: target.repo,
                    branch: branch
                )
                let id = "github:\(target.owner)/\(target.repo)@\(binding.branch)"
                var library = WorkspaceLibrary.load()
                library.restoreRemote(id: id)
                library.storeGithub(id: id, name: name, binding: binding)
                library.save()
                let created = Workspace(
                    id: id,
                    name: name,
                    rootURL: WorkspaceStorage.workspaceDirectory(for: id),
                    github: binding
                )
                workspace = created
                devcontainer = CodespaceDevcontainerSummary.load(from: created)
                refreshPortsSummary()
                await refreshPendingGitCount()
                UIAccessibility.post(notification: .announcement, argument: "Repository mirrored locally")
                Haptics.success()
            }
        } catch {
            lifecycleError = error.localizedDescription
            networkBanner = error.localizedDescription
            Haptics.error()
        }
    }

    private func signInGitHubRepoThenMirror() {
        guard repoSignInTask == nil else { return }
        let clientID = codespacesClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            lifecycleError = "Configure GitHub OAuth Client ID in Connections."
            return
        }
        needsGitHubRepoSignIn = true
        repoSignInTask = Task {
            defer {
                repoSignInTask = nil
                repoSignInCode = nil
                needsGitHubRepoSignIn = false
            }
            let client = CodespacesClient()
            do {
                let code = try await client.beginSignIn(clientID: clientID, scope: CodespacesClient.gitScope)
                try Task.checkCancellation()
                repoSignInCode = code
                UIPasteboard.general.string = code.userCode
                Task { try? await OAuthWebSignIn.open(code.verificationUri) }
                let credential = try await client.accessToken(clientID: clientID, code: code)
                OAuthWebSignIn.cancelCurrent()
                try await OAuthSessionStore.shared.save(credential, for: .github)
                await mirrorOrPullRepository()
            } catch is CancellationError {
                return
            } catch {
                lifecycleError = error.localizedDescription
                Haptics.error()
            }
        }
    }

    private func refreshPendingGitCount() async {
        guard let binding = workspace?.github else {
            pendingChangesCount = 0
            return
        }
        let changes = (try? await WorkspaceSync.shared.changes(binding: binding)) ?? []
        pendingChangesCount = changes.count
    }

    // MARK: - Inline File Open / Save / Drafts

    private func openFile(_ file: CodeFile) {
        guard flushSave() else { return }
        recentFiles.removeAll { $0.id == file.id }
        recentFiles.insert(file, at: 0)
        if recentFiles.count > 6 {
            recentFiles.removeLast(recentFiles.count - 6)
        }
        activeFile = file
        loadFile(file, restoreDraft: true)
    }

    private func closeActiveFileToExplorer() {
        guard flushSave() else { return }
        activeFile = nil
        editorLoaded = false
        editorLoadError = nil
        Task { await refreshPendingGitCount() }
    }

    private func loadFile(_ file: CodeFile, restoreDraft: Bool) {
        editorLoaded = false
        editorLoadError = nil
        do {
            let current = try file.readText()
            let draft = restoreDraft ? readDraft(for: file) : nil
            if !restoreDraft { removeDraft(for: file) }
            editorText = draft?.text ?? current
            lastSavedText = current
            baseDigest = draft?.baseDigest ?? WorkspaceStorage.digest(current)
            editorLoaded = true
            saveError = nil
            saveState = editorText.utf16.elementsEqual(current.utf16) ? .saved : .unsaved
            if saveState == .unsaved { scheduleSave() }
        } catch {
            editorLoadError = error.localizedDescription
        }
    }

    private func refreshEditorFromDiskIfClean() {
        guard let activeFile, editorLoaded,
              editorText.utf16.elementsEqual(lastSavedText.utf16),
              let current = try? activeFile.readText(),
              !current.utf16.elementsEqual(lastSavedText.utf16) else { return }
        lastSavedText = current
        baseDigest = WorkspaceStorage.digest(current)
        editorText = current
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveState = .unsaved
        saveTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(0.9))
            } catch {
                return
            }
            _ = flushSave()
        }
    }

    @discardableResult
    private func flushSave() -> Bool {
        saveTask?.cancel()
        guard let file = activeFile, editorLoaded,
              !editorText.utf16.elementsEqual(lastSavedText.utf16) else { return true }
        saveState = .saving
        do {
            if WorkspaceStorage.digest(try file.readText()) != baseDigest {
                saveState = .failed
                let recovery = rememberDraft(for: file)
                    ? "Your draft was saved separately."
                    : "Your draft is still open in this editor."
                saveError = "This file changed outside the editor. \(recovery)"
                return false
            }
            try file.writeText(editorText)
            lastSavedText = editorText
            baseDigest = WorkspaceStorage.digest(editorText)
            saveState = .saved
            saveError = nil
            removeDraft(for: file)
            Task { await refreshPendingGitCount() }
            return true
        } catch {
            saveState = .failed
            let recovery = rememberDraft(for: file)
                ? "Your draft was saved separately."
                : "Your draft is still open in this editor."
            saveError = "\(error.localizedDescription) \(recovery)"
            return false
        }
    }

    private struct Draft: Codable {
        let baseDigest: String
        let text: String
    }

    private func draftURL(for file: CodeFile) -> URL? {
        guard !file.workspace.isSample else { return nil }
        return WorkspaceStorage.root
            .appendingPathComponent("EditorDrafts", isDirectory: true)
            .appendingPathComponent(WorkspaceStorage.digest(file.id) + ".json")
    }

    private func readDraft(for file: CodeFile) -> Draft? {
        guard let url = draftURL(for: file), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Draft.self, from: data)
    }

    @discardableResult
    private func rememberDraft(for file: CodeFile? = nil) -> Bool {
        guard let target = file ?? activeFile, let url = draftURL(for: target) else { return false }
        do {
            try WorkspaceStorage.ensureDirectory(url.deletingLastPathComponent())
            let data = try JSONEncoder().encode(Draft(baseDigest: baseDigest, text: editorText))
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    private func removeDraft(for file: CodeFile? = nil) {
        guard let target = file ?? activeFile, let url = draftURL(for: target) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

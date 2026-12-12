import ActivityKit
import SwiftUI
import SwiftTerm
import UIKit

/// S8 · An interactive remote shell and separately cancellable remote tasks.
struct TerminalSheet: View {
    let workspace: Workspace

    private enum Mode: Hashable { case tasks, shell }

    @Environment(\.dismiss) private var dismiss
    @State private var output: [String] = []
    @State private var command = ""
    @State private var isRunning = false
    @State private var exitNote: String?
    @State private var tasks: [RemoteTask] = []
    @State private var runTask: Task<Void, Never>?
    @State private var mode: Mode = .tasks
    @State private var runStartedAt: Date?
    @State private var showKeyboardSettings = false
    @StateObject private var shell = RemoteTerminalSession()

    private var remoteDirectory: String? {
        workspace.ssh?.remotePath
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if remoteDirectory == nil {
                    PocketEmptyStateCard(
                        title: "No remote session",
                        systemImage: "terminal",
                        description: "The terminal needs an SSH workspace. Open one from Connections, then come back."
                    )
                    .padding(IDETheme.pageGutter)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IDETheme.canvas)
                } else {
                    Picker("Terminal mode", selection: $mode) {
                        Text("Tasks").tag(Mode.tasks)
                        Text("Shell").tag(Mode.shell)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, IDETheme.pageGutter)
                    .padding(.vertical, IDETheme.minimumGap)
                    .background(IDETheme.canvas)
                    if mode == .shell {
                        terminal
                    } else {
                        transcript
                        accessoryRow
                        inputRow
                    }
                }
            }
            .background(IDETheme.editorSurface)
            .navigationTitle("Terminal")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if mode == .tasks {
                        Button("Clear") {
                            output.removeAll()
                            exitNote = nil
                            Haptics.light()
                        }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
        .task { await loadTasks() }
        }
        .sheet(isPresented: $showKeyboardSettings) {
            NavigationStack {
                KeyboardToolbarSettingsView()
            }
        }
        .onDisappear {
            runTask?.cancel()
            shell.disconnect()
        }
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Pieces

    private var terminal: some View {
        VStack(spacing: 0) {
            RemoteTerminalView(
                session: shell,
                onOpenKeyboardCustomizer: { showKeyboardSettings = true }
            )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if let message = shell.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(IDETheme.secondary)
                }
                Spacer()
                if shell.isConnected {
                    Button("Interrupt") { shell.interrupt() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                    Button("Disconnect", role: .destructive) { shell.disconnect() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                } else {
                    Button(shell.isConnecting ? "Connecting…" : "Connect shell") {
                        shell.connect(workspace)
                    }
                    .frame(minHeight: IDETheme.minimumHitTarget)
                    .disabled(shell.isConnecting || isRunning)
                }
            }
            .padding(.horizontal, IDETheme.pageGutter)
        }
        .onDisappear { shell.disconnect() }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(output.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(ansiColor(for: line))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                    if let exitNote {
                        Text(exitNote)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(exitNote.hasPrefix("exit 0") ? IDETheme.emerald : IDETheme.coral)
                            .padding(.top, 6)
                            .id("exit-note")
                    }
                }
                .padding(12)
            }
            .onChange(of: output.count) { _, _ in
                if let last = output.indices.last {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IDETheme.editorSurface)
    }

    private var accessoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: IDETheme.minimumGap) {
                if !tasks.isEmpty {
                    Menu {
                        ForEach(tasks) { task in
                            Button(task.name) { runTaskNow(task) }
                        }
                    } label: {
                        Label("TASKS", systemImage: "list.bullet.rectangle")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 12)
                            .frame(height: IDETheme.recommendedHitTarget)
                            .background(IDETheme.thumbBar, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .foregroundStyle(IDETheme.primary)
                }
                if isRunning {
                    Button {
                        runTask?.cancel()
                        Haptics.medium()
                    } label: {
                        Text("STOP")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 14)
                            .frame(height: IDETheme.recommendedHitTarget)
                            .background(IDETheme.coral.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IDETheme.coral)
                }
                if let runStartedAt {
                    Text(runStartedAt, style: .timer)
                        .font(.system(.footnote, design: .monospaced))
                        .accessibilityLabel("Task duration")
                }
            }
            .padding(.horizontal, IDETheme.pageGutter)
        }
        .frame(height: IDETheme.recommendedHitTarget + 8)
        .background(IDETheme.chassis)
        .overlay(alignment: .top) { Rectangle().fill(IDETheme.elevated).frame(height: 1) }
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            Text("$")
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(IDETheme.emerald)
            TextField("command", text: $command)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.go)
                .onSubmit { run(command) }
            Button {
                run(command)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 24))
                    .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
            }
            .buttonStyle(.plain)
            .foregroundStyle(command.isEmpty || isRunning ? IDETheme.muted : IDETheme.emerald)
            .disabled(command.isEmpty || isRunning)
        }
        .padding(.horizontal, IDETheme.pageGutter)
        .padding(.vertical, 6)
        .background(IDETheme.chassis)
    }

    // MARK: Actions

    private func run(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isRunning else { return }
        command = ""
        append("$ " + text, color: IDETheme.secondary)

        let directory = remoteDirectory ?? ""
        // Base64 the command so the user's quoting survives the shell intact.
        let encoded = Data(text.utf8).base64EncodedString()
        let wrapped = "cd \(WorkspaceSync.quote(directory)) 2>/dev/null || exit 9; " +
            "__ide_cmd=$(printf %s \(WorkspaceSync.quote(encoded)) | base64 -d); " +
            "sh -c \"$__ide_cmd\""

        isRunning = true
        let startedAt = Date()
        runStartedAt = startedAt
        exitNote = nil
        runTask = Task {
            let activity = startTaskActivity(startedAt: startedAt)
            let finalStatus: TaskLiveActivityAttributes.Status
            do {
                if let binding = workspace.ssh {
                    try await WorkspaceSync.shared.ensureSSHSession(workspaceID: workspace.id, binding: binding)
                }
                let result = try await WorkspaceSync.shared.sshRun(workspaceID: workspace.id, command: wrapped) { chunk, isError in
                    append(chunk, color: isError ? IDETheme.coral : IDETheme.primary)
                }
                try Task.checkCancellation()
                exitNote = "exit \(result.exitStatus)"
                finalStatus = result.succeeded ? .succeeded : .failed
            } catch {
                if Task.isCancelled {
                    exitNote = "Cancelled"
                    finalStatus = .cancelled
                } else {
                    append(error.localizedDescription, color: IDETheme.coral)
                    exitNote = "failed"
                    finalStatus = .failed
                }
            }
            finish()
            if let activity {
                await activity.end(
                    .init(state: .init(status: finalStatus), staleDate: nil),
                    dismissalPolicy: .after(.now.addingTimeInterval(60))
                )
            }
        }
    }

    private func startTaskActivity(startedAt: Date) -> Activity<TaskLiveActivityAttributes>? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        return try? Activity.request(
            attributes: TaskLiveActivityAttributes(startedAt: startedAt),
            content: .init(state: .init(status: .running), staleDate: nil),
            pushType: nil
        )
    }

    private func finish() {
        isRunning = false
        runStartedAt = nil
        runTask = nil
    }

    private func append(_ chunk: String, color: SwiftUI.Color) {
        // Split on newlines so the transcript scrolls and selects line by line.
        let lines = chunk.components(separatedBy: "\n")
        for line in lines {
            if line.isEmpty { continue }
            output.append(line)
        }
        if output.count > 800 { output.removeFirst(output.count - 800) }
        _ = color
    }

    private func ansiColor(for line: String) -> SwiftUI.Color {
        if line.hasPrefix("$ ") { return IDETheme.secondary }
        if line.contains("error") || line.contains("Error") || line.contains("FAIL") { return IDETheme.coral }
        if line.contains("warning") || line.contains("WARN") { return IDETheme.amber }
        if line.contains("PASS") || line.contains("✔") || line.contains("passed") { return IDETheme.emerald }
        return IDETheme.primary
    }

    private func loadTasks() async {
        guard let directory = remoteDirectory, let binding = workspace.ssh else { return }
        do {
            try await WorkspaceSync.shared.ensureSSHSession(workspaceID: workspace.id, binding: binding)
            let result = try await WorkspaceSync.shared.sshRun(
                workspaceID: workspace.id,
                command: "cd \(WorkspaceSync.quote(directory)) && (cat .ide/tasks.json 2>/dev/null || cat .vscode/tasks.json 2>/dev/null)"
            ) { _, _ in }
            tasks = RemoteTask.parse(result.stdout)
        } catch {
            tasks = []
            if output.isEmpty {
                append(error.localizedDescription, color: IDETheme.coral)
            }
        }
    }

    private func runTaskNow(_ task: RemoteTask) {
        run(task.command)
    }
}

@MainActor
private final class RemoteTerminalSession: ObservableObject, @preconcurrency TerminalViewDelegate, KeyboardInputTarget {
    @Published private(set) var isConnected = false
    @Published private(set) var isConnecting = false
    @Published private(set) var message: String?

    let accessoryController = KeyboardAccessoryController(context: .terminal)
    weak var view: TerminalView?
    private var columns = 80
    private var rows = 24
    private var generation = UUID()
    private var stream: SSHConnection.StreamHandle?
    private var sessionTask: Task<Void, Never>?
    private var outputTask: Task<Void, Never>?
    private var input: AsyncStream<Data>.Continuation?
    private var resizeTask: Task<Void, Never>?

    init() {
        accessoryController.target = self
    }

    func connect(_ workspace: Workspace) {
        guard let binding = workspace.ssh, !isConnecting, !isConnected else { return }
        isConnecting = true
        message = nil
        let current = generation
        sessionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let handle = try await WorkspaceSync.shared.openSSHShell(
                    workspaceID: workspace.id, binding: binding, columns: columns, rows: rows
                ) { [weak self] bytes, _ in
                    guard let self, generation == current else { return }
                    view?.feed(byteArray: Array(bytes)[...])
                }
                guard generation == current, !Task.isCancelled else {
                    await handle.close()
                    return
                }
                stream = handle
                let (commands, continuation) = AsyncStream<Data>.makeStream()
                input = continuation
                outputTask = Task { [weak self] in
                    do {
                        for await bytes in commands {
                            try Task.checkCancellation()
                            try await handle.writeBytes(bytes)
                        }
                    } catch where !Task.isCancelled {
                        guard let self, generation == current else { return }
                        disconnect()
                        message = error.localizedDescription
                    } catch {}
                }
                enqueue(Data("cd -- \(WorkspaceSync.quote(binding.remotePath))\r".utf8))
                isConnected = true
                isConnecting = false
                scheduleResize()
                await handle.waitUntilClosed()
                guard generation == current else { return }
                disconnect()
                message = "Shell closed"
            } catch {
                guard generation == current else { return }
                disconnect()
                message = error.localizedDescription
            }
        }
    }

    func disconnect() {
        generation = UUID()
        sessionTask?.cancel()
        outputTask?.cancel()
        resizeTask?.cancel()
        input?.finish()
        if let stream { Task { await stream.close() } }
        stream = nil
        sessionTask = nil
        outputTask = nil
        resizeTask = nil
        input = nil
        isConnecting = false
        isConnected = false
        message = nil
    }

    func interrupt() { enqueue(Data([3])) }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard newCols > 0, newRows > 0 else { return }
        columns = newCols
        rows = newRows
        scheduleResize()
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) { enqueue(Data(data)) }

    private func enqueue(_ bytes: Data) { input?.yield(bytes) }

    private func scheduleResize() {
        guard let stream else { return }
        resizeTask?.cancel()
        resizeTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(50))
                guard let self else { return }
                try await stream.resize(columns: columns, rows: rows)
            } catch {}
        }
    }

    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}

    func handleAccessoryAction(_ action: KeyboardAccessoryAction, modifiers: KeyboardModifierState) {
        if case .dismissKeyboard = action {
            _ = view?.resignFirstResponder()
            return
        }
        if let bytes = KeyboardANSIMapper.bytes(for: action, modifiers: modifiers) {
            enqueue(bytes)
        }
    }

    func handleModifiedTypedText(_ text: String, modifiers: KeyboardModifierState) -> Bool {
        guard let bytes = KeyboardANSIMapper.bytes(forTypedText: text, modifiers: modifiers) else {
            return false
        }
        enqueue(bytes)
        return true
    }
}

private final class AccessoryTerminalView: TerminalView {
    weak var accessoryController: KeyboardAccessoryController?

    override func insertText(_ text: String) {
        if let accessoryController, accessoryController.interceptTypedText(text) {
            return
        }
        super.insertText(text)
    }
}

private struct RemoteTerminalView: UIViewRepresentable {
    let session: RemoteTerminalSession
    var onOpenKeyboardCustomizer: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> AccessoryTerminalView {
        let terminal = AccessoryTerminalView(frame: .zero, font: UIFont.monospacedSystemFont(ofSize: 13, weight: .regular))
        terminal.linkReporting = .none
        terminal.terminalDelegate = session
        terminal.accessibilityLabel = "Interactive SSH terminal"
        terminal.accessoryController = session.accessoryController
        session.accessoryController.onOpenCustomizer = onOpenKeyboardCustomizer
        if IDESettings.keyboardToolbarEnabled {
            terminal.inputAccessoryView = KeyboardAccessoryInputView(controller: session.accessoryController)
        }
        session.view = terminal
        return terminal
    }

    func updateUIView(_ terminal: AccessoryTerminalView, context: Context) {
        session.accessoryController.onOpenCustomizer = onOpenKeyboardCustomizer
        let wantsToolbar = IDESettings.keyboardToolbarEnabled
        if wantsToolbar && !(terminal.inputAccessoryView is KeyboardAccessoryInputView) {
            terminal.inputAccessoryView = KeyboardAccessoryInputView(controller: session.accessoryController)
            terminal.reloadInputViews()
        } else if !wantsToolbar && terminal.inputAccessoryView is KeyboardAccessoryInputView {
            terminal.inputAccessoryView = nil
            terminal.reloadInputViews()
        }
        let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        let traits = UITraitCollection(userInterfaceStyle: style)
        let background = UIColor(IDETheme.editorSurface).resolvedColor(with: traits)
        let ink = UIColor(IDETheme.primary).resolvedColor(with: traits)
        if terminal.nativeBackgroundColor != background { terminal.nativeBackgroundColor = background }
        if terminal.nativeForegroundColor != ink { terminal.nativeForegroundColor = ink }
    }
}

/// A named command from `.ide/tasks.json` or VS Code's `.vscode/tasks.json`.
struct RemoteTask: Identifiable, Hashable {
    let id: String
    let name: String
    let command: String

    /// Tolerant of VS Code's JSON-with-comments and of the two shapes it allows
    /// (`{"label", "command": "npm test"}` and `{"command": "npm", "args": [...]}`).
    static func parse(_ text: String) -> [RemoteTask] {
        guard let data = stripComments(text).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["tasks"] as? [[String: Any]] else { return [] }

        return list.compactMap { entry in
            let name = (entry["label"] as? String) ?? (entry["name"] as? String) ?? (entry["command"] as? String)
            guard let name else { return nil }
            var command = (entry["command"] as? String) ?? ""
            if let args = entry["args"] as? [String], !args.isEmpty {
                command += " " + args.map { WorkspaceSync.quote($0) }.joined(separator: " ")
            }
            guard !command.isEmpty else { return nil }
            return RemoteTask(id: name, name: name, command: command)
        }
    }

    /// VS Code allows // and /* */ comments plus trailing commas.
    private static func stripComments(_ text: String) -> String {
        var result = ""
        var inString = false
        var escaped = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            if inString {
                result.append(character)
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inString = false }
                index = text.index(after: index)
                continue
            }
            if character == "\"" {
                inString = true
                result.append(character)
                index = text.index(after: index)
                continue
            }
            if character == "/", text.index(after: index) < text.endIndex {
                let next = text[text.index(after: index)]
                if next == "/" {
                    while index < text.endIndex && text[index] != "\n" {
                        index = text.index(after: index)
                    }
                    continue
                }
                if next == "*" {
                    var cursor = text.index(index, offsetBy: 2)
                    while cursor < text.endIndex {
                        if text[cursor] == "*", text.index(after: cursor) < text.endIndex, text[text.index(after: cursor)] == "/" {
                            cursor = text.index(cursor, offsetBy: 2)
                            break
                        }
                        cursor = text.index(after: cursor)
                    }
                    index = cursor
                    continue
                }
            }
            result.append(character)
            index = text.index(after: index)
        }
        return result
    }
}

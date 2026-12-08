import Foundation
import SwiftUI

/// A language server client over the existing SSH session.
@MainActor
final class LanguageClient: ObservableObject {
    enum Status: Equatable {
        case stopped
        case starting
        case ready(String)
        case failed(String)
    }

    struct Diagnostic: Identifiable, Hashable {
        enum Severity: Int, Hashable {
            case error = 1
            case warning = 2
            case information = 3
            case hint = 4
        }

        let id = UUID()
        let message: String
        let severity: Severity
        let line: Int
        let path: String

        var color: Color {
            switch severity {
            case .error: return IDETheme.coral
            case .warning: return IDETheme.amber
            case .information, .hint: return IDETheme.muted
            }
        }
    }

    struct Completion: Identifiable, Hashable {
        let id = UUID()
        let label: String
        let detail: String
        let insertText: String
        let edit: TextEdit?
        let source: String
    }

    struct Position: Hashable {
        let line: Int
        let character: Int

        init?(json: Any?) {
            guard let json = json as? [String: Any],
                  let line = json["line"] as? Int, line >= 0, line < Int.max,
                  let character = json["character"] as? Int, character >= 0, character < Int.max else { return nil }
            self.line = line
            self.character = character
        }

        static func json(line: Int, character: Int) -> [String: Int] {
            ["line": line, "character": character]
        }
    }

    struct Location: Hashable {
        let path: String
        let line: Int
        let column: Int
    }

    struct TextEdit: Hashable {
        let start: Position
        let end: Position
        let newText: String

        init?(json: Any) {
            guard let json = json as? [String: Any],
                  let range = json["range"] as? [String: Any],
                  let start = Position(json: range["start"]),
                  let end = Position(json: range["end"]),
                  let newText = json["newText"] as? String else { return nil }
            self.start = start
            self.end = end
            self.newText = newText
        }
    }

    struct CodeAction: Identifiable, Hashable {
        let id = UUID()
        let title: String
        let source: String
        let edits: [TextEdit]
    }

    @Published private(set) var status: Status = .stopped
    @Published private(set) var diagnostics: [Diagnostic] = []
    @Published var pendingOverrideCommand: String?
    @Published private(set) var documentVersion = 0

    private var stream: SSHConnection.StreamHandle?
    private var buffer = Data()
    private var nextID = 1
    private var pending: [Int: (Result<Any, Error>) -> Void] = [:]
    private var openPath: String?
    private var openText = ""
    private var rootPath = ""
    private var workspaceID = ""
    private var streamID = UUID()
    private var streamMonitor: Task<Void, Never>?
    private var sendTail: Task<Void, Error>?
    private var rawDiagnostics: [[String: Any]] = []
    private var capabilities: [String: Any] = [:]
    private var syncKind = 1

    var supportsHover: Bool { supports("hoverProvider") }
    var supportsDefinition: Bool { supports("definitionProvider") }
    var supportsCodeActions: Bool { supports("codeActionProvider") }

    static let commandKey = "ide.lsp.command"

    // MARK: Lifecycle

    func start(workspace: Workspace, relativePath: String, confirmedOverride: Bool = false) async {
        // Beta scope: no language server is started, even when a command is saved.
        guard BetaScope.aiAndLanguageEnabled else { status = .stopped; return }
        guard let ssh = workspace.ssh else {
            status = .failed("The language server needs an SSH workspace in v1.")
            return
        }
        let languageID = LanguageClient.languageID(for: relativePath)
        let command = LanguageClient.command(for: languageID)
        guard let command else {
            status = .failed("No remote language server is configured for .\(URL(fileURLWithPath: relativePath).pathExtension). Set one in Settings.")
            return
        }
        if case .starting = status { return }
        if case .ready(let activeCommand) = status,
           workspaceID == workspace.id, activeCommand == command { return }
        if stream != nil { await stop() }

        let remoteCommand = "cd \(WorkspaceSync.quote(ssh.remotePath)) && \(command)"
        if !confirmedOverride, Self.isOverrideActive() {
            pendingOverrideCommand = remoteCommand
            return
        }
        pendingOverrideCommand = nil

        status = .starting
        workspaceID = workspace.id
        let startingID = UUID()
        streamID = startingID
        do {
            try await WorkspaceSync.shared.ensureSSHSession(workspaceID: workspace.id, binding: ssh)
            guard streamID == startingID else { return }
            let directory = try await WorkspaceSync.shared.sshRun(
                workspaceID: workspace.id,
                command: "cd \(WorkspaceSync.quote(ssh.remotePath)) && pwd -P"
            ) { _, _ in }
            guard streamID == startingID else { return }
            let absolutePath = directory.stdout.trimmingCharacters(in: .newlines)
            guard directory.succeeded, absolutePath.hasPrefix("/"), !absolutePath.contains("\n") else {
                throw LanguageClientError.server("The SSH workspace directory could not be resolved.")
            }
            rootPath = absolutePath
            let handle = try await WorkspaceSync.shared.sshByteStream(
                workspaceID: workspace.id,
                binding: ssh,
                command: "cd \(WorkspaceSync.quote(rootPath)) && \(command)"
            ) { [weak self] chunk, isError in
                guard self?.streamID == startingID else { return }
                self?.ingest(chunk, isError: isError)
            }
            guard streamID == startingID else {
                await handle.close()
                return
            }
            stream = handle
            streamMonitor = Task { [weak self] in
                await handle.waitUntilClosed()
                guard !Task.isCancelled, self?.streamID == startingID else { return }
                await self?.stop()
                self?.status = .failed("The remote language server closed its connection.")
            }
            let documentCapabilities: [String: Any] = [
                "completion": ["completionItem": ["snippetSupport": false]],
                "publishDiagnostics": ["relatedInformation": false, "versionSupport": true],
                "hover": ["contentFormat": ["plaintext", "markdown"]],
                "codeAction": ["codeActionLiteralSupport": ["codeActionKind": ["valueSet": ["quickfix"]]]]
            ]
            let clientCapabilities: [String: Any] = [
                "general": ["positionEncodings": ["utf-16"]],
                "textDocument": documentCapabilities,
                "workspace": ["workspaceEdit": ["documentChanges": true]]
            ]
            let initialized = try await request("initialize", params: [
                "processId": NSNull(),
                "rootUri": Self.uri(rootPath),
                "capabilities": clientCapabilities
            ] as [String: Any])
            guard streamID == startingID else { return }
            capabilities = (initialized as? [String: Any])?["capabilities"] as? [String: Any] ?? [:]
            if let encoding = capabilities["positionEncoding"] as? String, encoding != "utf-16" {
                throw LanguageClientError.server("The language server did not accept UTF-16 document positions.")
            }
            let sync = capabilities["textDocumentSync"]
            syncKind = sync as? Int ?? (sync as? [String: Any])?["change"] as? Int ?? 1
            try await notify("initialized", params: [:])
            guard streamID == startingID else { return }
            status = .ready(command)
        } catch {
            guard streamID == startingID else { return }
            await stop()
            status = .failed(error.localizedDescription)
        }
    }

    func stop() async {
        let stream = self.stream
        streamID = UUID()
        self.stream = nil
        streamMonitor?.cancel()
        streamMonitor = nil
        sendTail?.cancel()
        sendTail = nil
        status = .stopped
        diagnostics = []
        rawDiagnostics = []
        openPath = nil
        openText = ""
        rootPath = ""
        documentVersion = 0
        capabilities = [:]
        buffer.removeAll()
        pending.values.forEach { $0(.failure(LanguageClientError.stopped)) }
        pending.removeAll()
        await stream?.close()
    }

    // MARK: Document sync

    func openDocument(path: String, text: String) async {
        guard stream != nil, case .ready = status else { return }
        if openPath == path {
            guard !openText.utf16.elementsEqual(text.utf16), syncKind != 0 else { return }
            var change: [String: Any] = ["text": text]
            if syncKind == 2 {
                let oldLines = EditorLineRanges(openText as NSString).ranges
                change["range"] = [
                    "start": Position.json(line: 0, character: 0),
                    "end": Position.json(line: oldLines.count - 1, character: oldLines[oldLines.count - 1].length)
                ]
            }
            let version = documentVersion + 1
            openText = text
            diagnostics = []
            rawDiagnostics = []
            documentVersion = version
            try? await notify("textDocument/didChange", params: [
                "textDocument": ["uri": Self.uri(absolute(path)), "version": version],
                "contentChanges": [change]
            ])
            return
        }
        if openPath != nil { await closeDocument() }
        openPath = path
        openText = text
        documentVersion = 1
        try? await notify("textDocument/didOpen", params: [
            "textDocument": [
                "uri": Self.uri(absolute(path)),
                "languageId": Self.languageID(for: path),
                "version": 1,
                "text": text
            ]
        ])
    }

    func closeDocument() async {
        guard let openPath, stream != nil else { return }
        self.openPath = nil
        openText = ""
        documentVersion = 0
        diagnostics = []
        rawDiagnostics = []
        try? await notify("textDocument/didClose", params: [
            "textDocument": ["uri": Self.uri(absolute(openPath))]
        ])
    }

    // MARK: Requests

    func completions(line: Int, character: Int) async throws -> [Completion] {
        guard supports("completionProvider"), openPath != nil else { return [] }
        let source = openText
        let result = try await requestAtPosition("textDocument/completion", line: line, character: character)

        let items: [Any]
        if let dictionary = result as? [String: Any], let list = dictionary["items"] as? [Any] {
            items = list
        } else if let list = result as? [Any] {
            items = list
        } else {
            items = []
        }

        return items.compactMap { raw in
            guard let item = raw as? [String: Any], let label = item["label"] as? String else { return nil }
            guard item["insertTextFormat"] as? Int != 2 else { return nil }
            let edit = item["textEdit"].flatMap(TextEdit.init(json:))
            if edit == nil, item["textEdit"] != nil { return nil }
            let insert = item["insertText"] as? String ?? label
            let detail = (item["detail"] as? String) ?? (item["kind"].map { Self.completionKind($0) } ?? "")
            return Completion(label: label, detail: detail, insertText: insert, edit: edit, source: source)
        }
    }

    func definition(line: Int, character: Int) async throws -> [Location] {
        let result = try await requestAtPosition("textDocument/definition", line: line, character: character)
        let locations: [[String: Any]]
        if let list = result as? [Any] {
            locations = list.compactMap { $0 as? [String: Any] }
        } else if let location = result as? [String: Any] {
            locations = [location]
        } else {
            locations = []
        }
        return locations.compactMap { location in
            guard let uri = (location["uri"] ?? location["targetUri"]) as? String,
                  let range = (location["range"] ?? location["targetSelectionRange"]) as? [String: Any],
                  let start = Position(json: range["start"]),
                  let path = Self.path(fromURI: uri) else { return nil }
            return Location(path: path, line: start.line + 1, column: start.character + 1)
        }
    }

    func hover(line: Int, character: Int) async throws -> String? {
        let response = try await requestAtPosition("textDocument/hover", line: line, character: character)
        func contents(_ value: Any) -> String? {
            if let value = value as? String { return value }
            if let value = value as? [String: Any] { return value["value"] as? String }
            if let list = value as? [Any] { return list.compactMap(contents).joined(separator: "\n\n") }
            return nil
        }
        guard let value = (response as? [String: Any])?["contents"] else { return nil }
        return contents(value)
    }

    func codeActions(line: Int, character: Int) async throws -> [CodeAction] {
        guard let path = openPath else { return [] }
        let uri = Self.uri(absolute(path))
        let source = openText
        let version = documentVersion
        let session = streamID
        let caret = Position.json(line: line, character: character)
        let diagnosticsOnLine = rawDiagnostics.filter { entry in
            guard let range = entry["range"] as? [String: Any],
                  let start = Position(json: range["start"]), let end = Position(json: range["end"]) else { return false }
            return start.line <= line && line <= end.line
        }
        let range = diagnosticsOnLine.first?["range"] ?? ["start": caret, "end": caret]
        let result = try await request("textDocument/codeAction", params: [
            "textDocument": ["uri": uri],
            "range": range,
            "context": ["diagnostics": diagnosticsOnLine, "only": ["quickfix"]]
        ])
        guard streamID == session, documentVersion == version, openPath == path else { return [] }
        return (result as? [[String: Any]] ?? []).compactMap { action in
            guard let title = action["title"] as? String, action["disabled"] == nil,
                  action["command"] == nil,
                  let edit = action["edit"] as? [String: Any] else { return nil }
            let rawEdits: [Any]
            if let changes = edit["changes"] as? [String: [Any]], changes.count == 1,
               edit["documentChanges"] == nil, let changesHere = changes[uri] {
                rawEdits = changesHere
            } else if let changes = edit["documentChanges"] as? [[String: Any]], changes.count == 1,
                      edit["changes"] == nil, let change = changes.first,
                      let document = change["textDocument"] as? [String: Any],
                      document["uri"] as? String == uri,
                      document["version"] is NSNull || document["version"] as? Int == version,
                      let changesHere = change["edits"] as? [Any] {
                rawEdits = changesHere
            } else {
                return nil
            }
            let edits = rawEdits.compactMap(TextEdit.init(json:))
            guard !edits.isEmpty, edits.count == rawEdits.count else { return nil }
            return CodeAction(title: title, source: source, edits: edits)
        }
    }

    private func requestAtPosition(_ method: String, line: Int, character: Int) async throws -> Any {
        guard let openPath else { throw LanguageClientError.stopped }
        let version = documentVersion
        let session = streamID
        let result = try await request(method, params: [
            "textDocument": ["uri": Self.uri(absolute(openPath))],
            "position": Position.json(line: line, character: character)
        ])
        guard streamID == session, documentVersion == version, self.openPath == openPath else {
            throw LanguageClientError.server("The file changed while the server was working. Try again.")
        }
        return result
    }

    private func supports(_ capability: String) -> Bool {
        capabilities[capability] as? Bool == true || capabilities[capability] is [String: Any]
    }

    // MARK: JSON-RPC

    private func request(_ method: String, params: Any) async throws -> Any {
        guard let stream else { throw LanguageClientError.stopped }
        let id = nextID
        nextID += 1

        let payload = try Self.encode(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let result: Any = try await withCheckedThrowingContinuation { continuation in
            pending[id] = { continuation.resume(with: $0) }
            let write = enqueue(payload, to: stream)
            Task { [weak self] in
                do {
                    try await write.value
                } catch {
                    self?.pending.removeValue(forKey: id)?(.failure(error))
                }
            }
            // Watchdog: a server that dies mid-request must not hang the sheet.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(25))
                guard let resume = self?.pending.removeValue(forKey: id) else { return }
                resume(.failure(LanguageClientError.server("The language server did not answer within 25 seconds.")))
            }
        }
        return result
    }

    private func notify(_ method: String, params: Any) async throws {
        guard let stream else { throw LanguageClientError.stopped }
        let payload = try Self.encode(["jsonrpc": "2.0", "method": method, "params": params])
        try await enqueue(payload, to: stream).value
    }

    private func enqueue(_ payload: Data, to stream: SSHConnection.StreamHandle) -> Task<Void, Error> {
        let previous = sendTail
        let write = Task {
            if let previous { try await previous.value }
            try Task.checkCancellation()
            try await stream.writeBytes(payload)
        }
        sendTail = write
        return write
    }

    private func ingest(_ chunk: Data, isError: Bool) {
        guard !isError else { return }
        guard buffer.count + chunk.count <= 8 * 1024 * 1024 else {
            let failedID = streamID
            Task {
                guard streamID == failedID else { return }
                await stop()
                status = .failed("The language server sent an oversized message.")
            }
            return
        }
        buffer.append(chunk)
        while let message = Self.nextMessage(from: &buffer) {
            handle(message)
        }
    }

    private func handle(_ data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

        if object["method"] == nil, let id = object["id"] as? Int, let resume = pending.removeValue(forKey: id) {
            if let error = object["error"] as? [String: Any] {
                resume(.failure(LanguageClientError.server(error["message"] as? String ?? "The language server rejected the request.")))
            } else {
                resume(.success(object["result"] ?? NSNull()))
            }
            return
        }

        guard let method = object["method"] as? String else { return }
        if method == "textDocument/publishDiagnostics",
           let openPath,
           let params = object["params"] as? [String: Any],
           let uri = params["uri"] as? String,
           let path = Self.path(fromURI: uri),
           path == absolute(openPath),
           params["version"].map({ ($0 as? Int) == documentVersion }) ?? true {
            let rawDiagnostics = params["diagnostics"] as? [[String: Any]] ?? []
            self.rawDiagnostics = rawDiagnostics
            diagnostics = rawDiagnostics.compactMap { entry in
                guard let message = entry["message"] as? String,
                      let range = entry["range"] as? [String: Any],
                      let start = Position(json: range["start"]) else { return nil }
                let severity = Diagnostic.Severity(rawValue: entry["severity"] as? Int ?? 3) ?? .information
                return Diagnostic(
                    message: message,
                    severity: severity,
                    line: start.line + 1,
                    path: path
                )
            }
        }

        // Server commands are not allowed to mutate the workspace. Explicit
        // editor actions apply only validated edits after the user's tap.
        if let id = object["id"], (id is Int || id is String), let stream {
            var response: [String: Any] = ["jsonrpc": "2.0", "id": id]
            switch method {
            case "workspace/configuration":
                let params = object["params"] as? [String: Any]
                let count = (params?["items"] as? [Any])?.count ?? 0
                response["result"] = Array(repeating: NSNull(), count: count)
            case "workspace/applyEdit":
                response["result"] = ["applied": false, "failureReason": "Apply the proposed edit in the editor."]
            default:
                response["error"] = ["code": -32601, "message": "Client method not supported."]
            }
            if let reply = try? Self.encode(response) {
                _ = enqueue(reply, to: stream)
            }
        }
    }

    private func absolute(_ relative: String) -> String {
        rootPath.hasSuffix("/") ? rootPath + relative : rootPath + "/" + relative
    }

    func relativePath(for absolutePath: String) -> String? {
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard absolutePath.hasPrefix(prefix) else { return nil }
        let path = String(absolutePath.dropFirst(prefix.count))
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
              !path.contains("\0") else { return nil }
        return path
    }

    // MARK: Static helpers

    static func languageID(for path: String) -> String {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "swift": return "swift"
        case "ts", "tsx": return "typescript"
        case "js", "jsx", "mjs", "cjs": return "javascript"
        case "py": return "python"
        case "rs": return "rust"
        case "go": return "go"
        case "c", "h": return "c"
        case "cpp", "cc", "hpp", "mm": return "cpp"
        case "kt": return "kotlin"
        case "rb": return "ruby"
        case "java": return "java"
        default: return "plaintext"
        }
    }

    static func isOverrideActive() -> Bool {
        !(UserDefaults.standard.string(forKey: commandKey) ?? "")
            .trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func command(for languageID: String) -> String? {
        let override = UserDefaults.standard.string(forKey: commandKey) ?? ""
        if !override.trimmingCharacters(in: .whitespaces).isEmpty { return override }

        switch languageID {
        case "swift": return "sourcekit-lsp"
        case "typescript", "javascript": return "typescript-language-server --stdio"
        case "python": return "pyright-langserver --stdio"
        case "rust": return "rust-analyzer"
        case "go": return "gopls serve"
        case "kotlin": return "kotlin-language-server"
        case "ruby": return "solargraph stdio"
        default: return nil
        }
    }

    private static func completionKind(_ raw: Any) -> String {
        switch raw as? Int ?? 0 {
        case 2, 3: return "function"
        case 4: return "field"
        case 5: return "variable"
        case 6: return "class"
        case 7: return "interface"
        case 8: return "module"
        case 9: return "property"
        case 13: return "enum"
        case 14: return "keyword"
        case 15: return "snippet"
        default: return ""
        }
    }

    static func uri(_ path: String) -> String {
        "file://" + path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "#?%")))!
    }

    static func path(fromURI uri: String) -> String? {
        guard uri.hasPrefix("file:///") else { return nil }
        return String(uri.dropFirst("file://".count)).removingPercentEncoding
    }

    private static func encode(_ object: [String: Any]) throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: object)
        var framed = Data("Content-Length: \(data.count)\r\n\r\n".utf8)
        framed.append(data)
        return framed
    }

    /// Pulls one `Content-Length` framed message out of the buffer.
    private static func nextMessage(from buffer: inout Data) -> Data? {
        let headerEnd = Data("\r\n\r\n".utf8)
        guard let range = buffer.range(of: headerEnd) else { return nil }
        let header = String(data: buffer[buffer.startIndex..<range.lowerBound], encoding: .utf8) ?? ""
        var length = 0
        for line in header.components(separatedBy: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0].lowercased() == "content-length" {
                length = Int(parts[1]) ?? 0
            }
        }
        guard length > 0 else {
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            return nil
        }
        let bodyStart = range.upperBound
        guard buffer.distance(from: bodyStart, to: buffer.endIndex) >= length else { return nil }
        let bodyEnd = buffer.index(bodyStart, offsetBy: length)
        let body = Data(buffer[bodyStart..<bodyEnd])
        buffer.removeSubrange(buffer.startIndex..<bodyEnd)
        return body
    }
}

enum LanguageClientError: LocalizedError {
    case stopped
    case server(String)

    var errorDescription: String? {
        switch self {
        case .stopped:
            return "The language server is not running."
        case .server(let message):
            return message
        }
    }
}

/// S11 · Diagnostics and completions, in one sheet. No popover over the caret:
/// it would occlude the line being edited (design plan §5).
struct LanguageSheet: View {
    @ObservedObject var client: LanguageClient
    let fileName: String
    let onInsert: (LanguageClient.Completion) -> Bool
    let onJump: (Int) -> Void
    let onDefinition: (LanguageClient.Location) -> Bool
    let onApplyEdits: (LanguageClient.CodeAction) -> Bool
    let line: Int
    let column: Int

    @Environment(\.dismiss) private var dismiss
    @State private var completions: [LanguageClient.Completion] = []
    @State private var isLoading = false
    @State private var error: String?
    @State private var definitions: [LanguageClient.Location] = []
    @State private var hoverText: String?
    @State private var actions: [LanguageClient.CodeAction] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 7, height: 7)
                        Text(statusText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                            .lineLimit(2)
                    }
                    .listRowBackground(IDETheme.chassis)
                }

                if client.documentVersion > 0 {
                    symbolSection
                }

                if !completions.isEmpty {
                    Section {
                        ForEach(completions) { completion in
                            Button {
                                finishEdit(onInsert(completion))
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "text.insert")
                                        .font(.system(size: 13))
                                        .foregroundStyle(IDETheme.cyan)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(completion.label)
                                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                                            .foregroundStyle(IDETheme.primary)
                                        if !completion.detail.isEmpty {
                                            Text(completion.detail)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(IDETheme.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                }
                                .frame(minHeight: IDETheme.recommendedHitTarget)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(IDETheme.chassis)
                        }
                    } header: {
                        eyebrow("COMPLETIONS · \(completions.count)")
                    }
                }

                if client.diagnostics.isEmpty {
                    Section {
                        Text("No diagnostics reported for this file.")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                            .listRowBackground(IDETheme.chassis)
                    } header: {
                        eyebrow("DIAGNOSTICS")
                    }
                } else {
                    Section {
                        ForEach(client.diagnostics) { diagnostic in
                            Button {
                                onJump(diagnostic.line)
                                Haptics.light()
                                dismiss()
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Rectangle()
                                        .fill(diagnostic.color)
                                        .frame(width: 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(diagnostic.message)
                                            .font(.system(size: 13, design: .monospaced))
                                            .foregroundStyle(IDETheme.primary)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text("line \(diagnostic.line)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(IDETheme.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: IDETheme.recommendedHitTarget)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(IDETheme.chassis)
                        }
                    } header: {
                        eyebrow("DIAGNOSTICS · \(client.diagnostics.count)")
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.coral)
                            .listRowBackground(IDETheme.chassis)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .navigationTitle(fileName)
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .task(id: client.documentVersion) {
                completions = []
                definitions = []
                hoverText = nil
                actions = []
                guard client.documentVersion > 0 else { return }
                await load()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .tracking(0.7)
            .foregroundStyle(IDETheme.secondary)
            .textCase(nil)
    }

    private var statusText: String {
        switch client.status {
        case .stopped: return "SERVER STOPPED"
        case .starting: return "STARTING REMOTE LANGUAGE SERVER…"
        case .ready(let command): return "READY · \(command)"
        case .failed(let message): return message
        }
    }

    private var statusColor: Color {
        switch client.status {
        case .stopped: return IDETheme.muted
        case .starting: return IDETheme.azure
        case .ready: return IDETheme.emerald
        case .failed: return IDETheme.coral
        }
    }

    private var symbolSection: some View {
        Section {
            if client.supportsHover {
                Button("Show Symbol Info", systemImage: "info.circle") {
                    Task {
                        await perform {
                            hoverText = try await client.hover(line: requestLine, character: requestColumn)
                            if hoverText?.isEmpty != false { hoverText = "No information for this symbol." }
                        }
                    }
                }
                if let hoverText {
                    Text(hoverText)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            if client.supportsDefinition {
                Button("Go to Definition", systemImage: "arrow.turn.down.right") {
                    Task {
                        await perform {
                            definitions = try await client.definition(line: requestLine, character: requestColumn)
                                .filter { client.relativePath(for: $0.path) != nil }
                            if definitions.isEmpty {
                                error = "No definition was found in this workspace."
                            } else if definitions.count == 1, let definition = definitions.first {
                                revealDefinition(definition)
                            }
                        }
                    }
                }
                ForEach(Array(definitions.enumerated()), id: \.offset) { _, definition in
                    Button {
                        revealDefinition(definition)
                    } label: {
                        Text("\(client.relativePath(for: definition.path) ?? definition.path):\(definition.line)")
                            .font(.system(.footnote, design: .monospaced))
                    }
                }
            }
            if client.supportsCodeActions {
                Button("Find Quick Fixes", systemImage: "lightbulb") {
                    Task {
                        await perform {
                            actions = try await client.codeActions(line: requestLine, character: requestColumn)
                            if actions.isEmpty { error = "No in-file quick fixes are available at this line." }
                        }
                    }
                }
                ForEach(actions) { action in
                    Button(action.title, systemImage: "checkmark") {
                        finishEdit(onApplyEdits(action))
                    }
                }
            }
            if isLoading {
                ProgressView()
                    .accessibilityLabel("Waiting for the language server")
            }
        }
        .listRowBackground(IDETheme.chassis)
    }

    private var requestLine: Int { max(line - 1, 0) }
    private var requestColumn: Int { max(column - 1, 0) }

    private func revealDefinition(_ location: LanguageClient.Location) {
        if onDefinition(location) {
            Haptics.light()
            dismiss()
        } else {
            error = "This definition could not be opened from the workspace mirror."
        }
    }

    private func finishEdit(_ applied: Bool) {
        if applied {
            Haptics.light()
            dismiss()
        } else {
            error = "The edit no longer matches the file. Refresh the language results and try again."
        }
    }

    private func load() async {
        await perform {
            completions = try await client.completions(line: requestLine, character: requestColumn)
        }
    }

    private func perform(_ operation: () async throws -> Void) async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            try await operation()
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

/// S12 · lpBOT. Selection-scoped explanation and editing with explicit apply.
struct AssistSheet: View {
    private enum Action: String, CaseIterable {
        case explain = "Explain"
        case refactor = "Refactor"
        case generate = "Generate"

        var instruction: String {
            switch self {
            case .explain: return "Explain the selected code in at most four sentences."
            case .refactor: return "Refactor only the selected code. Return only the replacement code, with its indentation and without Markdown fences."
            case .generate: return "Generate code for the selected comment. Return only code to replace the comment, with its indentation and without Markdown fences."
            }
        }
    }

    let selection: String
    let onApply: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @AppStorage("ide.assist.endpoint") private var endpoint = ""
    @AppStorage("ide.assist.model") private var model = ""

    @State private var action: Action = .explain
    @State private var instruction = ""
    @State private var proposal = ""
    @State private var isThinking = false
    @State private var error: String?

    private var configured: Bool { !endpoint.isEmpty && !model.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: IDETheme.minimumGap * 2) {
                    Text(selection.isEmpty ? "Select some code first." : selection)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(IDETheme.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(IDETheme.chassis, in: RoundedRectangle(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(IDETheme.elevated, lineWidth: 1)
                        }

                    Picker("Assist action", selection: $action) {
                        ForEach(Action.allCases, id: \.self) { action in
                            Text(action.rawValue).tag(action)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(isThinking)
                    .onChange(of: action) { _, _ in
                        proposal = ""
                        error = nil
                    }

                    TextField("Additional instructions", text: $instruction, axis: .vertical)
                        .font(.system(size: 14, design: .monospaced))
                        .lineLimit(1...3)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(IDETheme.chassis, in: RoundedRectangle(cornerRadius: 10))
                        .disabled(isThinking)

                    if !proposal.isEmpty {
                        Text(proposal)
                            .font(.system(.body, design: action == .explain ? .default : .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(alignment: .leading) {
                                Rectangle().fill(IDETheme.violet).frame(width: 2)
                            }
                    }

                    if let error {
                        Text(error)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.coral)
                    }

                    if !configured {
                        Text("Set a model endpoint and model name in Settings. The assistant only ever sees the selection.")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IDETheme.muted)
                    }
                }
                .padding(IDETheme.pageGutter)
            }
            .background(IDETheme.canvas)
            .navigationTitle("lpBOT")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: IDETheme.minimumGap) {
                    Button {
                        Task { await ask() }
                    } label: {
                        Text(isThinking ? "Thinking…" : "Ask")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: IDETheme.recommendedHitTarget)
                            .background(
                                proposal.isEmpty && canAsk ? IDETheme.emerald : IDETheme.elevated,
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .overlay {
                                if !proposal.isEmpty {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(IDETheme.secondary.opacity(0.18), lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(proposal.isEmpty && canAsk ? IDETheme.onAccent : IDETheme.primary)
                    .disabled(!canAsk)

                    if action != .explain {
                        Button {
                            if onApply(proposal) {
                                Haptics.success()
                                dismiss()
                            } else {
                                error = "The file changed after this selection was captured. Select the code again."
                            }
                        } label: {
                            Text("Apply")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 96, height: IDETheme.recommendedHitTarget)
                                .background(
                                    proposal.isEmpty ? IDETheme.elevated : IDETheme.emerald,
                                    in: RoundedRectangle(cornerRadius: 10)
                                )
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(proposal.isEmpty ? IDETheme.muted : IDETheme.onAccent)
                        .disabled(proposal.isEmpty || isThinking)
                    }
                }
                .padding(.horizontal, IDETheme.pageGutter)
                .padding(.vertical, 8)
                .background(IDETheme.canvas)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var canAsk: Bool {
        configured && !isThinking && !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// OpenAI-compatible chat completions, because every host and every local
    /// runner speaks it. The selection is the only thing sent.
    private func ask() async {
        // Beta scope: no selection leaves the device for a model endpoint.
        guard BetaScope.aiAndLanguageEnabled else {
            error = "lpBOT is not part of this beta."
            return
        }
        isThinking = true
        error = nil
        proposal = ""
        defer { isThinking = false }
        do {
            var base = endpoint.trimmingCharacters(in: .whitespaces)
            if !base.hasSuffix("/chat/completions") {
                if base.hasSuffix("/v1") { base += "/chat/completions" }
                else if base.hasSuffix("/") { base += "chat/completions" }
                else { base += "/v1/chat/completions" }
            }
            guard let components = URLComponents(string: base),
                  components.scheme?.lowercased() == "https",
                  components.host?.isEmpty == false,
                  components.user == nil,
                  components.password == nil,
                  components.query == nil,
                  components.fragment == nil,
                  components.path.hasSuffix("/chat/completions"),
                  let url = components.url else {
                throw LanguageClientError.server("Use an HTTPS model endpoint ending in /chat/completions without embedded credentials.")
            }

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let key = KeychainStore.read(KeychainStore.assistKeyAccount), !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            request.timeoutInterval = 90
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "model": model,
                "messages": [
                    ["role": "system", "content": action.instruction],
                    ["role": "user", "content": "Selection:\n\(selection)\n\n\(instruction)"]
                ],
                "temperature": 0.2
            ])

            let session = URLSession(configuration: .ephemeral)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw LanguageClientError.server("The model endpoint returned an error.")
            }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw LanguageClientError.server("The model reply could not be read.")
            }
            let message = (object["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
            guard let content = message?["content"] as? String else {
                throw LanguageClientError.server("The model returned no text.")
            }
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, action == .explain || !trimmed.hasPrefix("```") else {
                throw LanguageClientError.server("The endpoint did not return plain replacement code.")
            }
            proposal = action == .explain ? trimmed : content
            Haptics.success()
        } catch let failure {
            self.error = failure.localizedDescription
            Haptics.error()
        }
    }
}

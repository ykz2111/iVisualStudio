import Crypto
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import os

/// A live SSH session. swift-nio-ssh provides the transport; this type exposes
/// command execution, persistent streams, interactive shells, and host identity.
final class SSHConnection: @unchecked Sendable {
    struct CommandResult: Sendable {
        let exitStatus: Int
        let stdout: String
        let stderr: String

        var succeeded: Bool { exitStatus == 0 }
        var combined: String { stderr.isEmpty ? stdout : (stdout.isEmpty ? stderr : stdout + "\n" + stderr) }
    }

    enum Auth: Sendable {
        case password(String)
        /// Unencrypted OpenSSH ed25519 private key.
        case privateKey(String)
    }

    let host: String
    let port: Int
    let username: String
    let fingerprint: String
    let migratedLegacyFingerprint: Bool

    private let group: MultiThreadedEventLoopGroup
    private let channel: Channel

    private init(
        host: String,
        port: Int,
        username: String,
        fingerprint: String,
        migratedLegacyFingerprint: Bool,
        group: MultiThreadedEventLoopGroup,
        channel: Channel
    ) {
        self.host = host
        self.port = port
        self.username = username
        self.fingerprint = fingerprint
        self.migratedLegacyFingerprint = migratedLegacyFingerprint
        self.group = group
        self.channel = channel
    }

    // MARK: Lifecycle

    var isActive: Bool { channel.isActive }

    // The local forward shares this event loop so TCP and SSH writability can
    // gate each other without buffering across concurrency domains.
    var forwardingChannel: Channel { channel }

    /// Opens and authenticates a session. An unpinned or changed host key is
    /// reported to the caller for verification before authentication continues.
    static func open(
        host: String,
        port: Int,
        username: String,
        auth: Auth,
        knownFingerprint: String?
    ) async throws -> SSHConnection {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let validator = HostKeyValidator(expected: knownFingerprint)
        let userAuth = UserAuthDelegate(username: username, auth: auth)
        let connectionErrors = ConnectionErrorHandler()

        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let ssh = NIOSSHHandler(
                        role: .client(.init(userAuthDelegate: userAuth, serverAuthDelegate: validator)),
                        allocator: channel.allocator,
                        inboundChildChannelInitializer: nil
                    )
                    try channel.pipeline.syncOperations.addHandler(ssh)
                    try channel.pipeline.syncOperations.addHandler(connectionErrors)
                }
            }
            .channelOption(ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET), SO_REUSEADDR), value: 1)
            .channelOption(ChannelOptions.socket(IPPROTO_TCP, TCP_NODELAY), value: 1)

        let channel: Channel
        do {
            channel = try await bootstrap.connect(host: host, port: port).get()
        } catch {
            try? await group.shutdownGracefully()
            throw SSHError.wrap(error, host: host)
        }

        do {
            // Opening a session channel waits for user authentication. The
            // fingerprint is read on the same loop that ran host validation.
            let timeout = channel.eventLoop.scheduleTask(in: .seconds(20)) {
                connectionErrors.record(SSHError.transport("The SSH authentication probe timed out."))
                channel.close(promise: nil)
            }
            defer { timeout.cancel() }
            let probe = try await runCommand(on: channel, command: "true", stdin: nil) { _, _ in }
            guard probe.succeeded else {
                throw SSHError.commandFailed(probe.combined)
            }
            let fingerprint = try await channel.eventLoop.submit {
                guard let fingerprint = validator.acceptedFingerprint else {
                    throw SSHError.transport("SSH authentication completed without a verified host key.")
                }
                return fingerprint
            }.get()
            return SSHConnection(
                host: host,
                port: port,
                username: username,
                fingerprint: fingerprint,
                migratedLegacyFingerprint: validator.usedLegacyPin,
                group: group,
                channel: channel
            )
        } catch {
            let connectionError = try? await channel.eventLoop.submit { () -> Error? in
                if let rejection = validator.rejection { return rejection }
                return connectionErrors.failure
            }.get()
            try? await channel.close().get()
            try? await group.shutdownGracefully()
            try Task.checkCancellation()
            throw SSHError.wrap(connectionError ?? error, host: host)
        }
    }

    func close() async {
        try? await channel.close().get()
        try? await group.shutdownGracefully()
    }

    // MARK: Commands

    func run(_ command: String, stdin: String? = nil) async throws -> CommandResult {
        try await Self.runCommand(on: channel, command: command, stdin: stdin) { _, _ in }
    }

    /// Runs `command` through the remote shell and reports output as it arrives.
    /// `onChunk` runs on the main actor so views can append directly.
    func runStreaming(
        _ command: String,
        stdin: String? = nil,
        onChunk: @MainActor @escaping (_ chunk: String, _ isStdErr: Bool) -> Void
    ) async throws -> CommandResult {
        let output = AsyncStream<OutputChunk>.makeStream()
        let delivery = Task { @MainActor in
            var stdout = UTF8Chunks()
            var stderr = UTF8Chunks()
            for await chunk in output.stream {
                let text = chunk.isStdErr ? stderr.decode(chunk.bytes) : stdout.decode(chunk.bytes)
                if !text.isEmpty { onChunk(text, chunk.isStdErr) }
            }
            let finalOutput = stdout.finish()
            let finalError = stderr.finish()
            if !finalOutput.isEmpty { onChunk(finalOutput, false) }
            if !finalError.isEmpty { onChunk(finalError, true) }
        }
        do {
            let result = try await Self.runCommand(on: channel, command: command, stdin: stdin) { bytes, isStdErr in
                output.continuation.yield(OutputChunk(bytes: bytes, isStdErr: isStdErr))
            }
            output.continuation.finish()
            await delivery.value
            return result
        } catch {
            output.continuation.finish()
            await delivery.value
            throw error
        }
    }

    private static func runCommand(
        on parent: Channel,
        command: String,
        stdin: String?,
        onChunk: @escaping @Sendable (Data, Bool) -> Void
    ) async throws -> CommandResult {
        let result = parent.eventLoop.makePromise(of: CommandResult.self)
        let child: Channel
        do {
            child = try await openChild(on: parent) { childChannel in
                childChannel.eventLoop.makeCompletedFuture {
                    try childChannel.pipeline.syncOperations.addHandler(
                        ExecHandler(command: command, stdin: stdin, promise: result, onChunk: onChunk)
                    )
                }
            }
        } catch {
            result.fail(error)
            throw error
        }
        return try await withTaskCancellationHandler {
            let outcome = try await result.futureResult.get()
            try Task.checkCancellation()
            return outcome
        } onCancel: {
            result.fail(CancellationError())
            child.close(promise: nil)
        }
    }

    private static func openChild(
        on parent: Channel,
        initializer: @escaping @Sendable (Channel) -> EventLoopFuture<Void>
    ) async throws -> Channel {
        try Task.checkCancellation()
        let child = parent.eventLoop.makePromise(of: Channel.self)
        let open = parent.eventLoop.makePromise(of: Channel.self)
        child.futureResult.cascade(to: open)
        parent.eventLoop.submit {
            let handler = try parent.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
            handler.createChannel(child) { channel, _ in initializer(channel) }
        }.whenFailure { child.fail($0) }
        return try await withTaskCancellationHandler {
            let channel = try await open.futureResult.get()
            try Task.checkCancellation()
            return channel
        } onCancel: {
            open.fail(CancellationError())
            child.futureResult.whenSuccess { $0.close(promise: nil) }
        }
    }

    /// One cheap round trip, for the connection pill.
    func latencyProbe() async throws -> Int {
        let started = Date()
        let result = try await run("true")
        guard result.succeeded else { throw SSHError.commandFailed(result.combined) }
        return max(Int(Date().timeIntervalSince(started) * 1000), 1)
    }

    /// Opens a long-lived `exec` channel that keeps stdin open, which is how a
    /// language server is spoken to. Output contains the original SSH bytes.
    func openStream(
        _ command: String,
        onBytes: @MainActor @escaping (Data, Bool) -> Void
    ) async throws -> StreamHandle {
        try await openStream(request: .exec(command), onBytes: onBytes)
    }

    /// Opens a persistent shell after the server acknowledges both PTY
    /// allocation and shell startup. Bytes preserve terminal control sequences.
    func openShell(
        columns: Int,
        rows: Int,
        onBytes: @MainActor @escaping (Data, Bool) -> Void
    ) async throws -> StreamHandle {
        try Self.validateTerminalSize(columns: columns, rows: rows)
        return try await openStream(request: .shell(columns: columns, rows: rows), onBytes: onBytes)
    }

    private func openStream(
        request: StreamHandler.Request,
        onBytes: @MainActor @escaping (Data, Bool) -> Void
    ) async throws -> StreamHandle {
        let output = AsyncStream<OutputChunk>.makeStream()
        let ready = channel.eventLoop.makePromise(of: Void.self)
        let delivery = Task { @MainActor in
            for await chunk in output.stream {
                onBytes(chunk.bytes, chunk.isStdErr)
            }
        }
        do {
            let child = try await Self.openChild(on: channel) { childChannel in
                childChannel.eventLoop.makeCompletedFuture {
                    try childChannel.pipeline.syncOperations.addHandler(
                        StreamHandler(request: request, ready: ready, output: output.continuation)
                    )
                }
            }
            do {
                try await withTaskCancellationHandler {
                    try await ready.futureResult.get()
                    try Task.checkCancellation()
                } onCancel: {
                    ready.fail(CancellationError())
                    child.close(promise: nil)
                }
            } catch {
                try? await child.close().get()
                throw error
            }
            return StreamHandle(channel: child, delivery: delivery)
        } catch {
            ready.fail(error)
            output.continuation.finish()
            delivery.cancel()
            throw error
        }
    }

    final class StreamHandle: @unchecked Sendable {
        private let channel: Channel
        private let delivery: Task<Void, Never>

        fileprivate init(channel: Channel, delivery: Task<Void, Never>) {
            self.channel = channel
            self.delivery = delivery
        }

        func writeBytes(_ bytes: Data) async throws {
            var buffer = channel.allocator.buffer(capacity: bytes.count)
            buffer.writeBytes(bytes)
            try await channel.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(buffer))).get()
        }

        func resize(columns: Int, rows: Int) async throws {
            try SSHConnection.validateTerminalSize(columns: columns, rows: rows)
            let resize = SSHChannelRequestEvent.WindowChangeRequest(
                terminalCharacterWidth: columns,
                terminalRowHeight: rows,
                terminalPixelWidth: 0,
                terminalPixelHeight: 0
            )
            try await channel.triggerUserOutboundEvent(resize).get()
        }

        func waitUntilClosed() async {
            _ = try? await channel.closeFuture.get()
            await delivery.value
        }

        func close() async {
            try? await channel.close().get()
            await delivery.value
        }
    }

    private static func validateTerminalSize(columns: Int, rows: Int) throws {
        guard columns > 0, rows > 0, UInt32(exactly: columns) != nil, UInt32(exactly: rows) != nil else {
            throw SSHError.transport("The terminal dimensions must be positive.")
        }
    }

    private struct OutputChunk: Sendable {
        let bytes: Data
        let isStdErr: Bool
    }

    private struct UTF8Chunks {
        private var pending = Data()

        mutating func decode(_ bytes: Data) -> String {
            pending.append(bytes)
            // A packet boundary can fall inside the last UTF-8 scalar.
            // Withhold only an incomplete suffix and replace malformed bytes
            // in the prefix so arbitrary process output cannot grow this buffer.
            var trailing = 0
            for byte in pending.suffix(4).reversed() {
                trailing += 1
                if byte & 0xC0 == 0x80 { continue }
                let expected: Int
                switch byte {
                case 0xC2...0xDF: expected = 2
                case 0xE0...0xEF: expected = 3
                case 0xF0...0xF4: expected = 4
                default: expected = 1
                }
                if trailing < expected {
                    let text = String(decoding: pending.dropLast(trailing), as: UTF8.self)
                    pending = Data(pending.suffix(trailing))
                    return text
                }
                break
            }
            return finish()
        }

        mutating func finish() -> String {
            let text = String(decoding: pending, as: UTF8.self)
            pending.removeAll(keepingCapacity: true)
            return text
        }
    }

    private final class StreamHandler: ChannelInboundHandler, @unchecked Sendable {
        typealias InboundIn = SSHChannelData

        enum Request: Sendable {
            case exec(String)
            case shell(columns: Int, rows: Int)
        }

        private enum State: Equatable {
            case waitingForPTY
            case waitingForProcess
            case running
        }

        private let request: Request
        private let ready: EventLoopPromise<Void>
        private let output: AsyncStream<OutputChunk>.Continuation
        private var state: State = .waitingForProcess

        init(request: Request, ready: EventLoopPromise<Void>, output: AsyncStream<OutputChunk>.Continuation) {
            self.request = request
            self.ready = ready
            self.output = output
        }

        func channelActive(context: ChannelHandlerContext) {
            switch request {
            case .exec(let command):
                send(SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), context: context)
            case .shell(let columns, let rows):
                state = .waitingForPTY
                let pty = SSHChannelRequestEvent.PseudoTerminalRequest(
                    wantReply: true,
                    term: "xterm-256color",
                    terminalCharacterWidth: columns,
                    terminalRowHeight: rows,
                    terminalPixelWidth: 0,
                    terminalPixelHeight: 0,
                    terminalModes: .init([.VINTR: 3, .ISIG: 1])
                )
                send(pty, context: context)
            }
            context.fireChannelActive()
        }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            let channelData = unwrapInboundIn(data)
            guard case .byteBuffer(let buffer) = channelData.data, buffer.readableBytes > 0 else { return }
            output.yield(OutputChunk(bytes: Data(buffer.readableBytesView), isStdErr: channelData.type == .stdErr))
        }

        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            if event is ChannelSuccessEvent {
                switch state {
                case .waitingForPTY:
                    state = .waitingForProcess
                    send(SSHChannelRequestEvent.ShellRequest(wantReply: true), context: context)
                case .waitingForProcess:
                    state = .running
                    ready.succeed(())
                case .running:
                    break
                }
            } else if event is ChannelFailureEvent, state != .running {
                let message = state == .waitingForPTY
                    ? "The SSH server declined to allocate a terminal."
                    : "The SSH server declined to start the process."
                errorCaught(context: context, error: SSHError.transport(message))
            }
            context.fireUserInboundEventTriggered(event)
        }

        func channelInactive(context: ChannelHandlerContext) {
            ready.fail(SSHError.transport("The SSH channel closed before the process was ready."))
            output.finish()
            context.fireChannelInactive()
        }

        func errorCaught(context: ChannelHandlerContext, error: Error) {
            ready.fail(error)
            output.finish()
            context.close(promise: nil)
        }

        private func send(_ event: any Sendable, context: ChannelHandlerContext) {
            context.triggerUserOutboundEvent(event).whenFailure { [ready, channel = context.channel] error in
                ready.fail(error)
                channel.close(promise: nil)
            }
        }
    }

    // MARK: Delegates

    private final class ConnectionErrorHandler: ChannelInboundHandler, @unchecked Sendable {
        typealias InboundIn = ByteBuffer

        private(set) var failure: Error?

        func record(_ error: Error) {
            if failure == nil { failure = error }
        }

        func errorCaught(context: ChannelHandlerContext, error: Error) {
            // NIOSSH reports fatal handshake and protocol errors to the
            // pipeline and leaves closing the parent channel to the caller.
            record(error)
            context.close(promise: nil)
        }
    }

    private final class ExecHandler: ChannelDuplexHandler, @unchecked Sendable {
        typealias InboundIn = SSHChannelData
        typealias InboundOut = ByteBuffer
        typealias OutboundIn = ByteBuffer
        typealias OutboundOut = SSHChannelData

        private let command: String
        private let stdin: String?
        private let onChunk: @Sendable (Data, Bool) -> Void
        private let promise: EventLoopPromise<CommandResult>
        private var stdout = Data()
        private var stderr = Data()
        private var exitStatus: Int?
        private var accepted = false
        private var finished = false

        init(
            command: String,
            stdin: String?,
            promise: EventLoopPromise<CommandResult>,
            onChunk: @escaping @Sendable (Data, Bool) -> Void
        ) {
            self.command = command
            self.stdin = stdin
            self.promise = promise
            self.onChunk = onChunk
        }

        func handlerAdded(context: ChannelHandlerContext) {
            context.channel.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).whenFailure { _ in }
        }

        func channelActive(context: ChannelHandlerContext) {
            let request = SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true)
            context.triggerUserOutboundEvent(request).whenFailure { [channel = context.channel] error in
                self.finish(error: error)
                channel.close(promise: nil)
            }
            context.fireChannelActive()
        }

        private func writeInput(context: ChannelHandlerContext) {
            guard let stdin else { return }
            if !stdin.isEmpty {
                var buffer = context.channel.allocator.buffer(capacity: stdin.utf8.count)
                buffer.writeString(stdin)
                context.writeAndFlush(
                    self.wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(buffer))),
                    promise: nil
                )
            }
            // Closing the child channel's output sends SSH_MSG_CHANNEL_EOF
            // while keeping stdout, stderr, and exit status available.
            let eof = context.eventLoop.makePromise(of: Void.self)
            context.close(mode: .output, promise: eof)
            eof.futureResult.whenFailure { [channel = context.channel] error in
                self.finish(error: error)
                channel.close(promise: nil)
            }
        }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            let channelData = self.unwrapInboundIn(data)
            guard case .byteBuffer(let buffer) = channelData.data, buffer.readableBytes > 0 else { return }
            let bytes = Data(buffer.readableBytesView)
            let isError = channelData.type == .stdErr
            if isError { stderr.append(bytes) } else { stdout.append(bytes) }
            onChunk(bytes, isError)
        }

        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            if let status = event as? SSHChannelRequestEvent.ExitStatus {
                exitStatus = status.exitStatus
            } else if event is ChannelSuccessEvent, !accepted {
                accepted = true
                writeInput(context: context)
            } else if event is ChannelFailureEvent, !accepted {
                errorCaught(context: context, error: SSHError.transport("The SSH server declined to run the command."))
            }
            context.fireUserInboundEventTriggered(event)
        }

        func channelInactive(context: ChannelHandlerContext) {
            finish(error: nil)
            context.fireChannelInactive()
        }

        func errorCaught(context: ChannelHandlerContext, error: Error) {
            finish(error: error)
            context.close(promise: nil)
        }

        private func finish(error: Error?) {
            guard !finished else { return }
            finished = true
            if let error {
                promise.fail(error)
            } else if let exitStatus {
                promise.succeed(CommandResult(
                    exitStatus: exitStatus,
                    stdout: String(decoding: stdout, as: UTF8.self),
                    stderr: String(decoding: stderr, as: UTF8.self)
                ))
            } else {
                promise.fail(SSHError.transport("The SSH command ended without an exit status."))
            }
        }
    }

    private final class UserAuthDelegate: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
        private let username: String
        private let auth: Auth

        init(username: String, auth: Auth) {
            self.username = username
            self.auth = auth
        }

        func nextAuthenticationType(
            availableMethods: NIOSSHAvailableUserAuthenticationMethods,
            nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
        ) {
            switch auth {
            case .password(let password):
                guard availableMethods.contains(.password) else {
                    nextChallengePromise.succeed(nil)
                    return
                }
                nextChallengePromise.succeed(
                    NIOSSHUserAuthenticationOffer(
                        username: username,
                        serviceName: "",
                        offer: .password(.init(password: password))
                    )
                )

            case .privateKey(let pem):
                guard availableMethods.contains(.publicKey),
                      let key = OpenSSHKey.privateKey(from: pem) else {
                    nextChallengePromise.succeed(nil)
                    return
                }
                nextChallengePromise.succeed(
                    NIOSSHUserAuthenticationOffer(
                        username: username,
                        serviceName: "",
                        offer: .privateKey(.init(privateKey: key))
                    )
                )
            }
        }
    }

    private final class HostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
        private static let logger = Logger(subsystem: "groovelabz.iVisualStudio", category: "SSH")
        private let expected: String?
        private(set) var observed: String?
        private(set) var usedLegacyPin = false
        private(set) var acceptedFingerprint: String?
        private(set) var rejection: SSHError?

        init(expected: String?) {
            self.expected = expected
        }

        func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
            let publicKeyParts = String(openSSHPublicKey: hostKey).split(separator: " ")
            guard publicKeyParts.count >= 2,
                  let keyBlob = Data(base64Encoded: String(publicKeyParts[1])) else {
                reject(.transport("The SSH server presented an unreadable host key."), promise: validationCompletePromise)
                return
            }

            let digest = Data(SHA256.hash(data: keyBlob)).base64EncodedString()
                .trimmingCharacters(in: CharacterSet(charactersIn: "="))
            let fingerprint = "SHA256:\(digest)"
            let legacyFingerprint = "SHA256:\(publicKeyParts[1])"
            observed = fingerprint

            guard let expected else {
                reject(.untrustedHostKey(observed: fingerprint), promise: validationCompletePromise)
                return
            }
            if expected != fingerprint {
                guard expected == legacyFingerprint else {
                    reject(.hostKeyChanged(expected: expected, observed: fingerprint), promise: validationCompletePromise)
                    return
                }
                usedLegacyPin = true
                Self.logger.notice("Migrated legacy SSH host key pin to \(fingerprint, privacy: .public)")
            }

            acceptedFingerprint = fingerprint
            validationCompletePromise.succeed(())
        }

        private func reject(_ error: SSHError, promise: EventLoopPromise<Void>) {
            rejection = error
            promise.fail(error)
        }
    }
}

extension SSHConnection: SSHTransport {
    func run(_ command: String) async throws -> CommandResult {
        try await run(command, stdin: nil)
    }
}

enum SSHError: LocalizedError {
    case commandFailed(String)
    case workspaceAlreadyExists
    case untrustedHostKey(observed: String)
    case hostKeyChanged(expected: String, observed: String)
    case sharedCredential(host: String)
    case invalidPrivateKey
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .commandFailed(let output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "The remote command failed." : trimmed
        case .workspaceAlreadyExists:
            return "This SSH workspace already has local data. Open it from Workspaces to avoid overwriting local edits."
        case .untrustedHostKey(let observed):
            return "This host key has not been verified. Compare \(observed) with the server operator, then trust it in Connections."
        case .hostKeyChanged(let expected, let observed):
            return "The SSH host key changed. Saved \(expected), now \(observed). Reconnect in Connections to verify and trust the new key."
        case .sharedCredential(let host):
            return "A saved SSH credential was used with a different trusted host. Confirm that you want to share it with \(host)."
        case .invalidPrivateKey:
            return "That private key could not be read. Use an unencrypted OpenSSH ed25519 key, or generate one in the app."
        case .transport(let message):
            return message
        }
    }

    static func wrap(_ error: Error, host: String) -> Error {
        if let error = error as? SSHError { return error }
        return SSHError.transport("SSH to \(host) failed. \(error.localizedDescription)")
    }
}

/// Unencrypted OpenSSH ed25519 key support: read an existing key, or generate one
/// on device so the user can paste the public half into `authorized_keys`.
enum OpenSSHKey {
    static func privateKey(from pem: String) -> NIOSSHPrivateKey? {
        guard let seed = seed(from: pem),
              let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: seed) else { return nil }
        return NIOSSHPrivateKey(ed25519Key: key)
    }

    static func seed(from pem: String) -> Data? {
        let body = pem
            .components(separatedBy: .newlines)
            .filter { !$0.isEmpty && !$0.hasPrefix("-----") }
            .joined()
        guard let data = Data(base64Encoded: body) else { return nil }

        guard let magic = "openssh-key-v1".data(using: .utf8),
              data.count > magic.count,
              data.prefix(magic.count) == magic else { return nil }

        var reader = Reader(data: data.dropFirst(magic.count + 1))
        guard let cipher = reader.string(), let kdf = reader.string(),
              cipher == "none", kdf == "none",
              reader.uint32() != nil,
              reader.lengthPrefixed() != nil,                 // public key blob
              let privateBlock = reader.lengthPrefixed() else { return nil }

        var inner = Reader(data: privateBlock)
        guard inner.uint32() != nil, inner.uint32() != nil,
              let type = inner.string(), type == "ssh-ed25519",
              inner.lengthPrefixed() != nil,                  // public key
              let privateBytes = inner.lengthPrefixed(),
              privateBytes.count >= 64 else { return nil }
        // The ed25519 private blob is the 32-byte seed followed by the public key.
        return Data(privateBytes.prefix(32))
    }

    static func generate(comment: String = "ide@ios") -> (privateKey: String, publicKey: String) {
        let key = Curve25519.Signing.PrivateKey()
        let privateKey = NIOSSHPrivateKey(ed25519Key: key)
        let publicLine = String(openSSHPublicKey: privateKey.publicKey) + " " + comment

        var publicBlob = Data()
        publicBlob.append(lengthPrefixed(Data("ssh-ed25519".utf8)))
        publicBlob.append(lengthPrefixed(key.publicKey.rawRepresentation))

        var privateBlob = Data()
        privateBlob.append(uint32(1))
        privateBlob.append(uint32(1))
        privateBlob.append(lengthPrefixed(Data("ssh-ed25519".utf8)))
        privateBlob.append(lengthPrefixed(key.publicKey.rawRepresentation))
        privateBlob.append(lengthPrefixed(key.rawRepresentation + key.publicKey.rawRepresentation))
        privateBlob.append(lengthPrefixed(Data()))

        var envelope = Data("openssh-key-v1".utf8)
        envelope.append(0)
        envelope.append(lengthPrefixed(Data("none".utf8)))
        envelope.append(lengthPrefixed(Data("none".utf8)))
        envelope.append(lengthPrefixed(Data()))
        envelope.append(uint32(1))
        envelope.append(lengthPrefixed(publicBlob))
        envelope.append(lengthPrefixed(privateBlob))

        let base64 = envelope.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        let pem = "-----BEGIN OPENSSH PRIVATE KEY-----\n\(base64)\n-----END OPENSSH PRIVATE KEY-----\n"
        return (pem, publicLine)
    }

    private static func lengthPrefixed(_ data: Data) -> Data {
        var out = uint32(UInt32(data.count))
        out.append(data)
        return out
    }

    private static func uint32(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private struct Reader {
        private let data: Data
        private var offset = 0

        init(data: Data.SubSequence) {
            self.data = Data(data)
        }

        mutating func uint32() -> UInt32? {
            guard offset + 4 <= data.count else { return nil }
            var value: UInt32 = 0
            for index in 0..<4 {
                value = (value << 8) | UInt32(data[offset + index])
            }
            offset += 4
            return value
        }

        mutating func string() -> String? {
            guard let body = lengthPrefixed() else { return nil }
            return String(data: body, encoding: .utf8)
        }

        mutating func lengthPrefixed() -> Data? {
            guard let length = uint32(), offset + Int(length) <= data.count else { return nil }
            let start = offset
            offset += Int(length)
            return data[start..<(start + Int(length))]
        }
    }
}

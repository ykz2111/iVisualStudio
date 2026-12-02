import Foundation
import NIOCore
import NIOPosix
import NIOSSH

/// A temporary listener on this device. Both sides of each connection use the
/// authenticated SSH session's event loop so each side can pause the other's
/// reads when its own output is backed up.
final class SSHLocalForward: @unchecked Sendable {
    let url: URL

    private let listener: Channel
    private let connections: Connections

    private init(url: URL, listener: Channel, connections: Connections) {
        self.url = url
        self.listener = listener
        self.connections = connections
    }

    static func start(
        session: SSHConnection,
        remotePort: Int,
        onFailure: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> SSHLocalForward {
        guard remotePort > 0, UInt16(exactly: remotePort) != nil else {
            throw SSHError.transport("The remote port must be between 1 and 65535.")
        }
        let parent = session.forwardingChannel
        let connections = Connections(parent: parent, remotePort: remotePort, onFailure: onFailure)
        let listener = try await ServerBootstrap(group: parent.eventLoop)
            .serverChannelOption(ChannelOptions.backlog, value: Connections.limit)
            .childChannelOption(ChannelOptions.allowRemoteHalfClosure, value: true)
            .childChannelInitializer { connections.open(client: $0) }
            .bind(host: "127.0.0.1", port: 0).get()

        guard let port = listener.localAddress?.port,
              let url = URL(string: "http://127.0.0.1:\(port)") else {
            try? await listener.close().get()
            throw SSHError.transport("The loopback preview could not read its local port.")
        }
        let forward = SSHLocalForward(url: url, listener: listener, connections: connections)
        parent.closeFuture.whenComplete { [weak forward] _ in forward?.stop() }
        if Task.isCancelled || !parent.isActive {
            forward.stop()
            try Task.checkCancellation()
            throw SSHError.transport("The SSH session closed before the preview was ready.")
        }
        return forward
    }

    func stop() {
        Self.stop(listener: listener, connections: connections)
    }

    func waitUntilClosed() async {
        _ = try? await listener.closeFuture.get()
    }

    deinit {
        Self.stop(listener: listener, connections: connections)
    }

    private static func stop(listener: Channel, connections: Connections) {
        listener.eventLoop.execute {
            connections.closeAll()
            listener.close(promise: nil)
        }
    }

    /// The listener and its accepted TCP sockets are bound to the SSH parent
    /// channel's event loop by ServerBootstrap.
    private final class Connections: @unchecked Sendable {
        static let limit: Int32 = 8

        private let parent: Channel
        private let remotePort: Int
        private let onFailure: @MainActor @Sendable (String) -> Void
        private var clients: [ObjectIdentifier: Channel] = [:]
        private var stopped = false

        init(parent: Channel, remotePort: Int, onFailure: @escaping @MainActor @Sendable (String) -> Void) {
            self.parent = parent
            self.remotePort = remotePort
            self.onFailure = onFailure
        }

        func open(client: Channel) -> EventLoopFuture<Void> {
            client.eventLoop.preconditionInEventLoop()
            guard !stopped, clients.count < Int(Self.limit), let origin = client.remoteAddress else {
                return client.eventLoop.makeFailedFuture(ChannelError.ioOnClosedChannel)
            }
            do {
                let handler = try parent.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                let link = RelayLink()
                try client.pipeline.syncOperations.addHandler(
                    RelayHandler<ByteBuffer>(side: .client, link: link) { $0 }
                )
                let id = ObjectIdentifier(client)
                clients[id] = client
                client.closeFuture.whenComplete { [weak self] _ in self?.clients[id] = nil }

                let destination = SSHChannelType.DirectTCPIP(
                    targetHost: "127.0.0.1",
                    targetPort: remotePort,
                    originatorAddress: origin
                )
                let opened = client.eventLoop.makePromise(of: Channel.self)
                handler.createChannel(opened, channelType: .directTCPIP(destination)) { remote, _ in
                    remote.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).flatMap {
                        remote.eventLoop.makeCompletedFuture {
                            try remote.pipeline.syncOperations.addHandler(
                                RelayHandler<SSHChannelData>(side: .host, link: link) { packet in
                                    guard packet.type == .channel, case .byteBuffer(let bytes) = packet.data else {
                                        return nil
                                    }
                                    return bytes
                                }
                            )
                        }
                    }
                }
                let ready = client.eventLoop.makePromise(of: Void.self)
                let timeout = client.eventLoop.scheduleTask(in: .seconds(10)) {
                    ready.fail(SSHError.transport("The SSH server did not respond to the port-forward request."))
                    link.close()
                }
                opened.futureResult.whenComplete { outcome in
                    timeout.cancel()
                    ready.completeWith(outcome.map { _ in () })
                }
                ready.futureResult.whenFailure { [weak self] error in
                    self?.report(error)
                    link.close()
                }
                return ready.futureResult
            } catch {
                report(error)
                return client.eventLoop.makeFailedFuture(error)
            }
        }

        func closeAll() {
            guard !stopped else { return }
            stopped = true
            let openClients = Array(clients.values)
            clients.removeAll()
            for client in openClients { client.close(promise: nil) }
        }

        private func report(_ error: Error) {
            guard !stopped else { return }
            Task { @MainActor [onFailure] in
                onFailure("SSH preview could not reach the service. \(error.localizedDescription)")
            }
        }
    }

    private final class RelayLink: @unchecked Sendable {
        enum Side: Hashable {
            case client
            case host

            var other: Side { self == .client ? .host : .client }
        }

        // The channel contexts and the link are accessed only on their common
        // event loop. Holding contexts lets deferred reads resume upstream.
        private var contexts: [Side: ChannelHandlerContext] = [:]
        private var waiting: Set<Side> = []
        private var lastWrites: [Side: EventLoopFuture<Void>] = [:]
        private var flushedOutput: Set<Side> = []
        private var closed = false

        func attach(_ context: ChannelHandlerContext, side: Side) {
            if closed {
                context.close(promise: nil)
            } else {
                contexts[side] = context
            }
        }

        func detach(_ side: Side) {
            contexts[side] = nil
            close()
        }

        func write(_ bytes: ByteBuffer, from side: Side) {
            guard let channel = contexts[side.other]?.channel else { return }
            let written = channel.eventLoop.makePromise(of: Void.self)
            lastWrites[side] = written.futureResult
            switch side {
            case .client:
                channel.write(SSHChannelData(type: .channel, data: .byteBuffer(bytes)), promise: written)
            case .host:
                channel.write(IOData.byteBuffer(bytes), promise: written)
            }
        }

        func flush(from side: Side) {
            contexts[side.other]?.channel.flush()
        }

        func read(_ side: Side) {
            if let other = contexts[side.other]?.channel, other.isActive, other.isWritable {
                waiting.remove(side)
                contexts[side]?.read()
            } else {
                waiting.insert(side)
            }
        }

        func writable(_ side: Side) {
            if waiting.contains(side.other) { read(side.other) }
        }

        func endInput(_ side: Side) {
            guard let other = contexts[side.other]?.channel else {
                close()
                return
            }
            other.flush()
            let written = lastWrites.removeValue(forKey: side) ?? other.eventLoop.makeSucceededFuture(())
            written.flatMap {
                other.close(mode: .output)
            }.whenComplete { result in
                if case .failure = result {
                    self.close()
                    return
                }
                self.flushedOutput.insert(side.other)
                if self.flushedOutput.count == 2 { self.close() }
            }
        }

        func close() {
            guard !closed else { return }
            closed = true
            let channels = contexts.values.map(\.channel)
            for channel in channels { channel.close(promise: nil) }
        }
    }

    private final class RelayHandler<Packet>: ChannelDuplexHandler {
        typealias InboundIn = Packet
        typealias OutboundIn = Never
        typealias OutboundOut = Never

        private let side: RelayLink.Side
        private let link: RelayLink
        private let decode: (Packet) -> ByteBuffer?

        init(side: RelayLink.Side, link: RelayLink, decode: @escaping (Packet) -> ByteBuffer?) {
            self.side = side
            self.link = link
            self.decode = decode
        }

        func handlerAdded(context: ChannelHandlerContext) {
            link.attach(context, side: side)
        }

        func handlerRemoved(context: ChannelHandlerContext) {
            link.detach(side)
        }

        func channelActive(context: ChannelHandlerContext) {
            link.writable(side)
            context.fireChannelActive()
        }

        func channelInactive(context: ChannelHandlerContext) {
            link.close()
            context.fireChannelInactive()
        }

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            if let bytes = decode(unwrapInboundIn(data)) {
                link.write(bytes, from: side)
            } else {
                link.close()
            }
        }

        func channelReadComplete(context: ChannelHandlerContext) {
            link.flush(from: side)
            context.fireChannelReadComplete()
        }

        func channelWritabilityChanged(context: ChannelHandlerContext) {
            link.writable(side)
            context.fireChannelWritabilityChanged()
        }

        func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
            if let event = event as? ChannelEvent, case .inputClosed = event {
                link.endInput(side)
            }
            context.fireUserInboundEventTriggered(event)
        }

        func read(context: ChannelHandlerContext) {
            link.read(side)
        }

        func errorCaught(context: ChannelHandlerContext, error: Error) {
            link.close()
        }
    }
}

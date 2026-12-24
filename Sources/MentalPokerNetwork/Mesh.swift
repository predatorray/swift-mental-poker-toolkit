import Foundation

/// Lets the players of a match agree on one list of messages without a server.
///
/// The devices elect a leader, which puts the messages of all players in order (with the Raft
/// algorithm). If the leader goes away, another device takes over. A game that changes its state only
/// by the messages from ``events`` has the same state on every device.
///
/// ```swift
/// let transport = GameKitTransport(match: match)
/// let mesh = Mesh<Move>(transport: transport, playerCount: transport.playerCount)
/// await mesh.start()
/// for await event in mesh.events {
///     if case .message(let message) = event { game.apply(message.content, by: message.sender) }
/// }
/// ```
///
/// The leader cannot forge or change messages, because they are signed, and cannot read private ones.
/// Raft does expect the devices to run the real app, though: a modified one could stop the match, and
/// as the leader hold messages back or show different players a different order.
public actor Mesh<Content: Codable & Sendable> {
    private enum Packet: Codable {
        /// `isReply` keeps two devices from greeting each other forever.
        case hello(version: Int, Credentials, isReply: Bool)
        case raft(RaftMessage<SignedMessage>)
        /// Asks the leader to put a message in the log.
        case propose(SignedMessage)
    }

    private struct Link {
        var assembler = Framing.Assembler()
        var credentials: Credentials?
        var isConnected = true
    }

    private struct Pending {
        let sequence: Int
        let recipient: PeerID?
        let body: Data
        let continuation: CheckedContinuation<Void, any Error>
        var signed: SignedMessage?
    }

    /// Where the pending messages were last sent to.
    private struct Attempt: Equatable {
        let leader: PeerID
        let term: Int
    }

    private static var version: Int { 1 }

    /// The local player.
    public nonisolated let localPlayer: PeerID
    /// What happens in the match. Can be read once.
    public nonisolated let events: AsyncStream<MeshEvent<Content>>

    private let transport: any Transport
    private let playerCount: Int
    private let configuration: MeshConfiguration
    private let identity = Identity()
    private let eventContinuation: AsyncStream<MeshEvent<Content>>.Continuation
    private let startTime = ContinuousClock.now
    private var tasks: [Task<Void, Never>] = []
    private var isClosed = false

    private var links: [String: Link] = [:]
    private var helloDue = Duration.zero
    /// Both are set as soon as all players are known.
    private var table: Table?
    private var node: RaftNode<SignedMessage>?
    private var reportedLeader: PeerID?

    private var pending: [Pending] = []
    private var sentCount = 0
    private var lastAttempt: Attempt?
    private var retryDue = Duration.zero
    /// The sequence number that the next message of each player must have.
    private var nextSequence: [PeerID: Int] = [:]

    /// - Parameter playerCount: The number of players of the match, including the local one. The match
    ///   starts when all of them are connected.
    public init(transport: any Transport, playerCount: Int, configuration: MeshConfiguration = MeshConfiguration()) {
        precondition(playerCount >= 1)
        self.transport = transport
        self.playerCount = playerCount
        self.configuration = configuration
        localPlayer = identity.credentials.id
        (events, eventContinuation) = AsyncStream.makeStream()
    }

    deinit {
        for task in tasks { task.cancel() }
    }

    // MARK: API

    /// Starts to connect. The mesh works until ``close()``.
    public func start() {
        guard tasks.isEmpty, !isClosed else { return }
        let transportEvents = transport.events
        tasks.append(Task { [weak self] in
            for await event in transportEvents { await self?.handle(event) }
        })
        let interval = configuration.heartbeatInterval / 8
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: interval)
            }
        })
        completeTable()
    }

    /// Sends a message to everybody, and returns when it has its place in the log.
    ///
    /// Messages of one player keep their order. If the leader fails, the message is sent to the next
    /// one, so this can take as long as the match stands still. Cancelling the task does not take the
    /// message back.
    public func send(_ content: Content) async throws {
        try await enqueue(try JSONEncoder().encode(content), to: nil)
    }

    /// Sends a message that only one player can read. It takes its place in the log like any other,
    /// and everybody can see that it was sent.
    public func send(_ content: Content, to player: PeerID) async throws {
        guard let table else { throw MeshError.unknownPlayer }
        let body = try table.seal(try JSONEncoder().encode(content), from: localPlayer, to: player)
        try await enqueue(body, to: player)
    }

    /// The transport's name of a player, for example to look up the `GKPlayer`.
    public func transportName(of player: PeerID) -> String? {
        links.first { $0.value.credentials?.id == player }?.key
    }

    /// Leaves the match. Messages that were not accepted yet fail with ``MeshError/closed``.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        for task in tasks { task.cancel() }
        transport.close()
        let waiting = pending
        pending = []
        for message in waiting { message.continuation.resume(throwing: MeshError.closed) }
        eventContinuation.finish()
    }

    // MARK: Players

    private var now: Duration { startTime.duration(to: .now) }

    private func handle(_ event: TransportEvent) {
        guard !isClosed else { return }
        switch event {
        case .connected(let name): connected(name)
        case .disconnected(let name): disconnected(name)
        case .failed(let error): eventContinuation.yield(.failed(error))
        case .received(let data, let name):
            // GameKit can deliver the first message before it reports the player
            if links[name]?.isConnected != true { connected(name) }
            guard links[name]?.isConnected == true, let message = links[name]?.assembler.add(data),
                  let packet = try? JSONDecoder().decode(Packet.self, from: message) else { return }
            handle(packet, from: name)
        }
        pump()
    }

    private func connected(_ name: String) {
        guard links[name]?.isConnected != true else { return }
        // Only links of players at the table are kept after a disconnect, and those are out now
        if links[name] != nil, configuration.quorum == .remainingPlayers { return }
        links[name, default: Link()].isConnected = true
        if let id = links[name]?.credentials?.id {
            eventContinuation.yield(.playerReconnected(id))
        } else {
            sendHello(to: name, isReply: false)
        }
    }

    private func disconnected(_ name: String) {
        guard let link = links[name], link.isConnected else { return }
        guard node != nil, let id = link.credentials?.id else {
            links[name] = nil
            return
        }
        links[name]!.isConnected = false
        links[name]!.assembler = Framing.Assembler()
        if configuration.quorum == .remainingPlayers { node!.remove(id, now) }
        eventContinuation.yield(.playerDisconnected(id))
    }

    private func sendHello(to name: String, isReply: Bool) {
        send(.hello(version: Self.version, identity.credentials, isReply: isReply), to: name)
    }

    private func handle(_ packet: Packet, from name: String) {
        switch packet {
        case .hello(let version, let credentials, let isReply):
            guard version == Self.version, credentials.isValid else { return }
            let id = credentials.id
            // The first keys of a player are final, and no two players can have the same
            let isKnown = links[name]?.credentials == credentials
            let isTaken = id == localPlayer || transportName(of: id) != nil
            if !isKnown {
                guard table == nil, links[name]?.credentials == nil, !isTaken else { return }
                links[name]?.credentials = credentials
            }
            if !isReply { sendHello(to: name, isReply: true) }
            completeTable()

        case .raft(let message):
            guard let id = links[name]?.credentials?.id else { return }
            node?.receive(message, from: id, now)

        case .propose(let message):
            // Leave out what would not be delivered anyway
            guard let table, node?.role == .leader, message.sender == links[name]?.credentials?.id,
                  message.sequence >= nextSequence[message.sender, default: 0],
                  table.isAuthentic(message) else { return }
            _ = node?.propose(message, now)
        }
    }

    private func completeTable() {
        let others = links.values.compactMap(\.credentials)
        guard table == nil, others.count == playerCount - 1 else { return }
        let table = Table(others + [identity.credentials])
        self.table = table
        node = RaftNode(
            id: localPlayer, peers: Set(table.players), electionTimeout: configuration.electionTimeout,
            heartbeatInterval: configuration.heartbeatInterval, now: now)
        eventContinuation.yield(.ready(players: table.players))
    }

    private func tick() {
        guard !isClosed else { return }
        if now >= helloDue {
            helloDue = now + .seconds(1)
            // The other device may not have listened yet when we said hello
            for (name, link) in links where link.isConnected && link.credentials == nil {
                sendHello(to: name, isReply: false)
            }
        }
        node?.tick(now)
        pump()
    }

    // MARK: Messages

    private func enqueue(_ body: Data, to recipient: PeerID?) async throws {
        guard !isClosed else { throw MeshError.closed }
        try await withCheckedThrowingContinuation { continuation in
            pending.append(Pending(
                sequence: sentCount, recipient: recipient, body: body, continuation: continuation))
            sentCount += 1
            pump()
        }
    }

    /// Does what follows from the last input: sends messages, delivers what was agreed on.
    private func pump() {
        while !isClosed, node != nil {
            sendPending()
            let output = node!.drain()
            if output.isEmpty { break }
            for (player, message) in output.messages { send(.raft(message), to: player) }
            for (index, message) in output.committed { deliver(message, at: index) }
        }
        if let node, node.leader != reportedLeader {
            reportedLeader = node.leader
            eventContinuation.yield(.leaderChanged(node.leader))
        }
    }

    /// Hands messages to the leader: new ones at once, and all of them again if the leader changed or
    /// did not get them into the log for a while.
    private func sendPending() {
        guard let table, let node, let leader = node.leader, !pending.isEmpty else { return }
        let attempt = Attempt(leader: leader, term: node.term)
        // What is in our own log stays there as long as we are the leader
        let sendAll = attempt != lastAttempt || (leader != localPlayer && now >= retryDue)
        if sendAll {
            lastAttempt = attempt
            retryDue = now + configuration.electionTimeout.upperBound
        }
        for i in pending.indices where sendAll || pending[i].signed == nil {
            if pending[i].signed == nil {
                let message = SignedMessage(
                    sender: localPlayer, sequence: pending[i].sequence, recipient: pending[i].recipient,
                    body: pending[i].body)
                // Signing with a key of our own does not fail
                pending[i].signed = try? table.sign(message, with: identity)
            }
            guard let message = pending[i].signed else { continue }
            if leader == localPlayer {
                _ = self.node?.propose(message, now)
            } else {
                send(.propose(message), to: leader)
            }
        }
    }

    /// Every device makes the same decisions here, because they depend on nothing but the log.
    private func deliver(_ message: SignedMessage, at index: Int) {
        guard let table, message.sequence == nextSequence[message.sender, default: 0],
              table.isAuthentic(message) else { return } // sent twice, out of order, or forged
        nextSequence[message.sender] = message.sequence + 1

        if message.recipient == nil || message.recipient == localPlayer {
            let isPrivate = message.recipient != nil
            if let body = isPrivate ? try? table.open(message, with: identity) : message.body,
               let content = try? JSONDecoder().decode(Content.self, from: body) {
                eventContinuation.yield(.message(MeshMessage(
                    index: index, sender: message.sender, isPrivate: isPrivate, content: content)))
            } else {
                eventContinuation.yield(.unreadableMessage(from: message.sender))
            }
        }
        if message.sender == localPlayer, pending.first?.sequence == message.sequence {
            pending.removeFirst().continuation.resume()
        }
    }

    private func send(_ packet: Packet, to player: PeerID) {
        guard let name = transportName(of: player) else { return }
        send(packet, to: name)
    }

    private func send(_ packet: Packet, to name: String) {
        guard links[name]?.isConnected == true, let data = try? JSONEncoder().encode(packet) else { return }
        for piece in Framing.split(data, maximumSize: transport.maximumMessageSize) {
            // What does not arrive is sent again later: by Raft, or because it stays in `pending`
            do { try transport.send(piece, to: name) } catch { return }
        }
    }
}

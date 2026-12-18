import CryptoKit
import LocalAuthentication
import Network
import SwiftUI

@MainActor
final class AgentSession: ObservableObject {
    struct Pending {
        let connection: NWConnection
        let review: AgentRequest.Review
        let challenge: Data
    }

    @Published private(set) var pending: Pending?
    @Published private(set) var pairing: String?
    @Published private(set) var starting = false
    @Published var message: String?
    private var key: SymmetricKey?
    private var listener: NWListener?
    private var client: NWConnection?
    private var authentication: LAContext?
    private weak var store: Store?

    private static var address: String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return nil }
        defer { freeifaddrs(first) }
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = item.pointee
            guard String(cString: interface.ifa_name) == "en0", let addr = interface.ifa_addr,
                  addr.pointee.sa_family == AF_INET else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: buffer)
            }
        }
        return nil
    }

    func start(_ store: Store) async {
        guard !starting, listener == nil, !store.readOnly else { return }
        message = nil
        starting = true
        let context = LAContext()
        authentication = context
        do {
            guard try await context.evaluatePolicy(.deviceOwnerAuthentication,
                localizedReason: "Allow a paired assistant to read your shifts and request changes."),
                authentication === context else { throw DataError.invalid }
            guard let address = Self.address else {
                stop()
                message = "Connect to Wi-Fi to start a session."
                return
            }
            self.store = store
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .wifi
            let server = try NWListener(using: parameters, on: 48732)
            listener = server
            server.stateUpdateHandler = { [weak self, weak server] state in
                Task { @MainActor in
                    guard let self, let server, self.listener === server else { return }
                    switch state {
                    case .ready:
                        let secret = SymmetricKey(size: .bits256)
                        self.key = secret
                        self.pairing = address + " " + secret.withUnsafeBytes { Data($0).base64EncodedString() }
                        self.starting = false
                    case .failed, .waiting:
                        self.stop()
                        self.message = "Check Wi-Fi and local network access, then try again."
                    default: break
                    }
                }
            }
            server.newConnectionHandler = { [weak self, weak server] connection in
                Task { @MainActor in
                    guard let self, let server, self.listener === server, self.client == nil,
                          self.key != nil, UIApplication.shared.applicationState == .active else {
                        connection.cancel()
                        return
                    }
                    self.accept(connection)
                }
            }
            server.start(queue: .main)
        } catch {
            guard authentication === context else { return }
            stop()
            message = error.localizedDescription
        }
    }

    func stop() {
        authentication?.invalidate()
        authentication = nil
        listener?.cancel()
        listener = nil
        client?.cancel()
        client = nil
        pending = nil
        pairing = nil
        key = nil
        starting = false
    }

    private func close(_ connection: NWConnection) {
        connection.cancel()
        guard client === connection else { return }
        client = nil
        pending = nil
    }

    private func accept(_ connection: NWConnection) {
        client = connection
        let challenge = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .failed, .cancelled:
                Task { @MainActor in
                    if let connection { self?.close(connection) }
                }
            default: break
            }
        }
        connection.start(queue: .main)
        connection.send(content: challenge, completion: .idempotent)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak connection] in
            guard let self, let connection, self.pending == nil else { return }
            self.close(connection)
        }
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] header, _, _, _ in
            guard let header, header.count == 4 else { connection.cancel(); return }
            let count = header.reduce(0) { $0 * 256 + Int($1) }
            guard (28...8192).contains(count) else { connection.cancel(); return }
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, _ in
                Task { @MainActor in
                    guard let self, self.client === connection else { return }
                    self.handle(connection, data, challenge)
                }
            }
        }
    }

    private func handle(_ connection: NWConnection, _ data: Data?, _ challenge: Data) {
        guard let key, let data, let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key, authenticating: challenge + [0]),
              let store, !store.readOnly, UIApplication.shared.applicationState == .active else {
            close(connection)
            return
        }
        // Bind the reply to this request as well as the server's connection challenge.
        let context = challenge + data.prefix(12)
        do {
            let request = try JSONDecoder().decode(AgentRequest.self, from: plain)
            switch try request.prepare(store.archive) {
            case .reply(let data): send(data, connection, context)
            case .review(let review):
                pending = Pending(connection: connection, review: review, challenge: context)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
                    Task { @MainActor in self?.close(connection) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self, weak connection] in
                    guard let self, let connection, self.pending?.connection === connection else { return }
                    self.decide(connection, approve: false)
                }
            }
        } catch {
            send(Data(#"{"error":"Invalid request, conflicting shift or unavailable clock action."}"#.utf8), connection, context)
        }
    }

    func decide(_ connection: NWConnection, approve: Bool) {
        guard let pending, pending.connection === connection else { return }
        self.pending = nil
        var response = Data(#"{"error":"Declined or expired. No change saved."}"#.utf8)
        if approve, let store, !store.readOnly, UIApplication.shared.applicationState == .active,
           let value = try? pending.review.approved(current: store.archive), store.commit(value) {
            response = pending.review.result
        }
        send(response, connection, pending.challenge)
    }

    private func send(_ data: Data, _ connection: NWConnection, _ challenge: Data) {
        guard let key, let box = try? AES.GCM.seal(data, using: key, authenticating: challenge + [1]),
              let payload = box.combined else { close(connection); return }
        connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.close(connection) }
        })
    }
}

struct AgentSessionView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase
    @StateObject private var session = AgentSession()
    @State private var showSecret = false

    var body: some View {
        Form {
            if let pairing = session.pairing {
                if let pending = session.pending {
                    Section("Review assistant request") {
                        Text(verbatim: pending.review.summary).monospacedDigit()
                        Text("This request expires after 45 seconds.").font(.caption)
                        Button("Decline", role: .destructive) { session.decide(pending.connection, approve: false) }
                        Button("Approve and save") { session.decide(pending.connection, approve: true) }
                    }
                } else {
                    Section("Connected to Wi-Fi") {
                        Text("Run the ShiftFree client’s pair command on your computer and enter the entire code there. Keep this screen open.")
                        Text("Keep the code out of chat. Anyone with it on this network can read your schedule and request changes.").font(.caption)
                        DisclosureGroup("Session code", isExpanded: $showSecret) {
                            Text(verbatim: pairing).font(.body.monospaced()).textSelection(.enabled)
                        }
                    }
                }
                Button("End session", role: .destructive) { session.stop() }
            } else {
                Text("Allow live access to job names, shift times, breaks and clock status over Wi-Fi. Review every change here before saving. Leaving this screen or backgrounding ShiftFree ends access.")
                Button("Start authenticated session") {
                    Task { await session.start(store) }
                }.disabled(session.starting || store.readOnly)
                if session.starting { ProgressView() }
            }
            if let message = session.message { Text(verbatim: message) }
        }
        .navigationTitle("Live assistants")
        .onChange(of: session.pending != nil) { _, _ in showSecret = false }
        .onDisappear { session.stop() }
        .onChange(of: phase) { _, state in
            if state != .active { showSecret = false }
            if state == .background { session.stop() }
        }
    }
}

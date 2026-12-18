import Foundation
import Network
import Observation
import FFmpegFreeUICore

/// UDP listener compatible with the Windows build's remote-call protocol.
/// It binds to 127.0.0.1 only, so other machines on the LAN cannot inject
/// FFmpeg commands without an explicit future opt-in.
@MainActor
@Observable
final class RemoteControlServer {
    private(set) var isRunning = false
    private(set) var boundPort: Int?
    private(set) var lastError: String?
    private(set) var lastRequestText: String?
    private(set) var lastReplyText: String?

    @ObservationIgnored var onRequest: ((RemoteRequest, @escaping (String) -> Void) -> Void)?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connections: [ObjectIdentifier: NWConnection] = [:]
    @ObservationIgnored private var generation = 0

    func start(port: Int) {
        guard (1...65535).contains(port), let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            lastError = "端口无效：\(port)"
            isRunning = false
            return
        }
        stop()
        generation += 1
        let currentGeneration = generation
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host("127.0.0.1"), port: nwPort)

        do {
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == currentGeneration else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.boundPort = port
                        self.lastError = nil
                    case .failed(let error):
                        self.isRunning = false
                        self.boundPort = nil
                        self.lastError = "监听启动失败：\(error.localizedDescription)"
                        self.listener?.cancel()
                        self.listener = nil
                    case .cancelled:
                        self.isRunning = false
                        self.boundPort = nil
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor [weak self] in
                    self?.accept(connection)
                }
            }
            listener.start(queue: .main)
        } catch {
            listener = nil
            isRunning = false
            boundPort = nil
            lastError = "监听启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        generation += 1
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        for connection in connections.values {
            connection.cancel()
        }
        connections.removeAll()
        isRunning = false
        boundPort = nil
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connections[key] = connection
        connection.start(queue: .main)
        receiveLoop(on: connection)
    }

    private func receiveLoop(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let data, !data.isEmpty {
                    let text = String(decoding: data, as: UTF8.self)
                    self.handle(text: text, on: connection)
                }
                if error != nil {
                    self.connections.removeValue(forKey: ObjectIdentifier(connection))
                    connection.cancel()
                } else {
                    self.receiveLoop(on: connection)
                }
            }
        }
    }

    private func handle(text: String, on connection: NWConnection) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        lastRequestText = cleaned
        do {
            let request = try RemoteCommandParser.parse(cleaned)
            guard let handler = onRequest else {
                send("ERROR: handler unavailable", on: connection)
                return
            }
            handler(request) { [weak self] reply in
                self?.lastReplyText = reply
                self?.send(reply, on: connection)
            }
        } catch {
            let reply = "ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
            lastReplyText = reply
            send(reply, on: connection)
        }
    }

    private func send(_ text: String, on connection: NWConnection) {
        let payload = Data((text + "\n").utf8)
        connection.send(content: payload, completion: .contentProcessed { _ in })
    }
}

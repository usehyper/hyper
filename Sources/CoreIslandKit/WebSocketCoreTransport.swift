import Foundation

public actor WebSocketCoreTransport: CoreEventTransport {
    private let endpoint: URL
    private let decoder: JSONDecoder
    private var task: URLSessionWebSocketTask?

    public init(endpoint: URL) {
        self.endpoint = endpoint
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    public func events() async -> AsyncStream<CoreEvent> {
        AsyncStream { continuation in
            Task { await self.receive(into: continuation) }
        }
    }

    private func receive(into continuation: AsyncStream<CoreEvent>.Continuation) async {
        let socket = URLSession.shared.webSocketTask(with: endpoint)
        task = socket
        socket.resume()

        while !Task.isCancelled {
            do {
                let message = try await socket.receive()
                let data: Data
                switch message {
                case .data(let payload): data = payload
                case .string(let payload): data = Data(payload.utf8)
                @unknown default: continue
                }
                continuation.yield(try decoder.decode(CoreEvent.self, from: data))
            } catch {
                continuation.finish()
                break
            }
        }

        socket.cancel(with: .goingAway, reason: nil)
        task = nil
    }
}

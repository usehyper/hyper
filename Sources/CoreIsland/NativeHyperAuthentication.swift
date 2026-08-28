import AppKit
import AuthenticationServices
import CryptoKit
import Foundation

struct NativeHyperSession: Equatable, Sendable {
    let accessToken: String
    let userEntityID: String
    let deviceEntityID: String
    let email: String
    let fullName: String?
}

private struct NativeTokenResponse: Decodable {
    struct User: Decodable {
        let email: String
        let fullName: String?

        private enum CodingKeys: String, CodingKey {
            case email
            case fullName = "full_name"
        }
    }

    let token: String
    let entityID: String
    let deviceEntityID: String
    let user: User

    private enum CodingKeys: String, CodingKey {
        case token, user
        case entityID = "entity_id"
        case deviceEntityID = "device_entity_id"
    }
}

private final class WeakAuthenticationOwner: @unchecked Sendable {
    weak var value: NativeHyperAuthentication?

    init(_ value: NativeHyperAuthentication) {
        self.value = value
    }
}

enum NativeHyperAuthenticationError: LocalizedError {
    case invalidAuthorizationURL
    case invalidCallback
    case stateMismatch
    case exchangeRejected(String)

    var errorDescription: String? {
        switch self {
        case .invalidAuthorizationURL:
            "Core could not create the usehyper.ai sign-in URL."
        case .invalidCallback:
            "usehyper.ai returned an invalid sign-in response."
        case .stateMismatch:
            "Core rejected a sign-in response that did not match this Mac."
        case .exchangeRejected(let message):
            message
        }
    }
}

@MainActor
final class NativeHyperAuthentication: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let webBaseURL: URL
    private let apiBaseURL: URL
    private var webSession: ASWebAuthenticationSession?
    private lazy var presentationWindow: NSWindow = {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }()

    init(
        webBaseURL: URL = URL(string: "https://usehyper.ai")!,
        apiBaseURL: URL = URL(string: "https://api.usehyper.ai")!
    ) {
        self.webBaseURL = webBaseURL
        self.apiBaseURL = apiBaseURL
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.mainWindow ?? presentationWindow
    }

    func authenticate(
        deviceEntityID: String,
        createAccount: Bool,
        completion: @escaping @MainActor (Result<NativeHyperSession, Error>) -> Void
    ) {
        let verifier = Self.randomURLSafe(bytes: 32)
        let challenge = Self.sha256URLSafe(verifier)
        let state = Self.randomURLSafe(bytes: 24)
        var components = URLComponents(
            url: webBaseURL.appending(path: "native/auth"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: "core-macos"),
            URLQueryItem(name: "redirect_uri", value: "hypercore://auth/callback"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "device_entity_id", value: deviceEntityID),
            URLQueryItem(name: "device_name", value: Host.current().localizedName ?? "Mac"),
            URLQueryItem(name: "intent", value: createAccount ? "signup" : "login"),
        ]
        guard let authorizationURL = components?.url else {
            completion(.failure(NativeHyperAuthenticationError.invalidAuthorizationURL))
            return
        }

        let callback = Self.makeAuthenticationCallback(
            owner: self,
            expectedState: state,
            verifier: verifier,
            deviceEntityID: deviceEntityID,
            completion: completion
        )
        let session = ASWebAuthenticationSession(
            url: authorizationURL,
            callbackURLScheme: "hypercore",
            completionHandler: callback
        )
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        webSession = session
        if !session.start() {
            webSession = nil
            completion(.failure(NativeHyperAuthenticationError.invalidAuthorizationURL))
        }
    }

    private nonisolated static func makeAuthenticationCallback(
        owner: NativeHyperAuthentication,
        expectedState: String,
        verifier: String,
        deviceEntityID: String,
        completion: @escaping @MainActor (Result<NativeHyperSession, Error>) -> Void
    ) -> (URL?, Error?) -> Void {
        let ownerBox = WeakAuthenticationOwner(owner)
        return { callbackURL, error in
            Task { @MainActor in
                guard let owner = ownerBox.value else { return }
                owner.webSession = nil
                if let error { return completion(.failure(error)) }
                guard
                    let callbackURL,
                    let callback = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
                    callback.scheme == "hypercore",
                    callback.host == "auth",
                    callback.path == "/callback",
                    let code = callback.queryItems?.first(where: { $0.name == "code" })?.value,
                    let returnedState = callback.queryItems?.first(where: { $0.name == "state" })?.value
                else {
                    return completion(.failure(NativeHyperAuthenticationError.invalidCallback))
                }
                guard returnedState == expectedState else {
                    return completion(.failure(NativeHyperAuthenticationError.stateMismatch))
                }
                do {
                    let token = try await owner.exchange(
                        code: code,
                        verifier: verifier,
                        deviceEntityID: deviceEntityID
                    )
                    completion(.success(token))
                } catch {
                    completion(.failure(error))
                }
            }
        }
    }

    private func exchange(
        code: String,
        verifier: String,
        deviceEntityID: String
    ) async throws -> NativeHyperSession {
        var request = URLRequest(url: apiBaseURL.appending(path: "api/auth/native/exchange"))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_id": "core-macos",
            "redirect_uri": "hypercore://auth/callback",
            "code": code,
            "code_verifier": verifier,
            "device_entity_id": deviceEntityID,
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NativeHyperAuthenticationError.invalidCallback
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let message = body?["error"] as? String ?? "usehyper.ai rejected this sign-in."
            throw NativeHyperAuthenticationError.exchangeRejected(message)
        }
        let payload = try JSONDecoder().decode(NativeTokenResponse.self, from: data)
        return NativeHyperSession(
            accessToken: payload.token,
            userEntityID: payload.entityID,
            deviceEntityID: payload.deviceEntityID,
            email: payload.user.email,
            fullName: payload.user.fullName
        )
    }

    private static func randomURLSafe(bytes: Int) -> String {
        var values = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, values.count, &values)
        return Data(values).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func sha256URLSafe(_ value: String) -> String {
        Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

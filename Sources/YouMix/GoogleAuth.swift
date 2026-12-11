import AppKit
import CryptoKit
import Network
import Observation

/// Optional Google sign-in (read-only YouTube scope) so YouMix can list your own playlists and liked videos.
/// Desktop OAuth flow: the browser signs you in, Google redirects to a one-shot listener on 127.0.0.1,
/// and the code is exchanged with PKCE. Only the refresh token is stored (Keychain).
@Observable final class GoogleAuth {
    static let shared = GoogleAuth()
    static let scope = "https://www.googleapis.com/auth/youtube.readonly"

    var accountName: String?
    var signingIn = false
    var lastError: String?
    private(set) var isSignedIn = KeychainStore.get(.refreshToken) != nil

    @ObservationIgnored private var accessToken: String?
    @ObservationIgnored private var expiry = Date.distantPast
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var waiting: [(String?) -> Void] = []
    @ObservationIgnored private var refreshing = false

    var hasClient: Bool { KeychainStore.get(.clientID) != nil }

    // MARK: sign in

    func signIn() {
        guard let clientID = KeychainStore.get(.clientID) else { lastError = "Add the OAuth client ID first."; return }
        lastError = nil
        signingIn = true
        let verifier = Self.randomURLSafe(48)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = Self.randomURLSafe(16)

        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        guard let l = try? NWListener(using: params) else { fail("Couldn’t open a local port for sign-in."); return }
        listener?.cancel()
        listener = l
        l.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            if case .ready = st, let port = l.port?.rawValue {
                let redirect = "http://127.0.0.1:\(port)"
                var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
                c.queryItems = [
                    .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
                    .init(name: "response_type", value: "code"), .init(name: "scope", value: Self.scope),
                    .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
                    .init(name: "state", value: state), .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent"),
                ]
                DispatchQueue.main.async { NSWorkspace.shared.open(c.url!) }
                l.newConnectionHandler = { [weak self] conn in self?.handle(conn, state: state, verifier: verifier, redirect: redirect) }
            } else if case .failed(let e) = st {
                DispatchQueue.main.async { self.fail("Sign-in listener failed: \(e.localizedDescription)") }
            }
        }
        l.start(queue: .main)
    }

    private func handle(_ conn: NWConnection, state: String, verifier: String, redirect: String) {
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let items = URLComponents(string: "http://127.0.0.1\(target)")?.queryItems ?? []
            let value = { (n: String) in items.first { $0.name == n }?.value }
            guard value("code") != nil || value("error") != nil else {
                conn.send(content: Self.http("Not found", status: "404 Not Found"), completion: .contentProcessed { _ in conn.cancel() })
                return   // e.g. the browser asking for /favicon.ico; keep waiting
            }
            let ok = value("state") == state && value("code") != nil
            let page = ok ? "Signed in. You can close this tab and return to YouMix." : "Sign-in was cancelled or failed. Return to YouMix and try again."
            conn.send(content: Self.http(page), completion: .contentProcessed { _ in conn.cancel() })
            self.listener?.cancel(); self.listener = nil
            if ok, let code = value("code") {
                self.exchange(code: code, verifier: verifier, redirect: redirect)
            } else {
                self.fail(value("error").map { "Google: \($0)" } ?? "Sign-in failed (state mismatch).")
            }
        }
    }

    private func exchange(code: String, verifier: String, redirect: String) {
        tokenRequest(["code": code, "code_verifier": verifier, "redirect_uri": redirect, "grant_type": "authorization_code"]) { [weak self] json, err in
            guard let self else { return }
            guard let json, let access = json["access_token"] as? String else { self.fail(err ?? "Token exchange failed."); return }
            if let refresh = json["refresh_token"] as? String { KeychainStore.set(.refreshToken, refresh) }
            self.accessToken = access
            self.expiry = Date().addingTimeInterval((json["expires_in"] as? Double ?? 3600) - 60)
            self.isSignedIn = KeychainStore.get(.refreshToken) != nil
            self.signingIn = false
            self.refreshAccount()
        }
    }

    func signOut() {
        if let t = KeychainStore.get(.refreshToken) {
            var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            r.httpMethod = "POST"
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            r.httpBody = Self.form(["token": t])
            URLSession.shared.dataTask(with: r).resume()
        }
        KeychainStore.set(.refreshToken, nil)
        accessToken = nil; expiry = .distantPast
        isSignedIn = false; accountName = nil
        Engine.shared.search.myPlaylists = []
    }

    /// Loads the channel name and playlists after sign-in or at launch.
    func refreshAccount() {
        guard isSignedIn else { return }
        Engine.shared.search.refreshMyPlaylists()
    }

    // MARK: tokens

    /// A valid access token, refreshing it if needed; nil when not signed in (callers fall back to the API key).
    func validToken(_ done: @escaping (String?) -> Void) {
        guard isSignedIn else { done(nil); return }
        if let t = accessToken, Date() < expiry { done(t); return }
        waiting.append(done)
        guard !refreshing, let refresh = KeychainStore.get(.refreshToken) else { return }
        refreshing = true
        tokenRequest(["refresh_token": refresh, "grant_type": "refresh_token"]) { [weak self] json, err in
            guard let self else { return }
            self.refreshing = false
            if let json, let access = json["access_token"] as? String {
                self.accessToken = access
                self.expiry = Date().addingTimeInterval((json["expires_in"] as? Double ?? 3600) - 60)
            } else {
                self.lastError = err ?? "Couldn’t refresh Google sign-in."
                if (json?["error"] as? String) == "invalid_grant" { self.signOut() }   // revoked or expired: sign in again
            }
            let token = self.accessToken.flatMap { Date() < self.expiry ? $0 : nil }
            let pending = self.waiting; self.waiting.removeAll()
            pending.forEach { $0(token) }
        }
    }

    private func tokenRequest(_ fields: [String: String], _ done: @escaping ([String: Any]?, String?) -> Void) {
        guard let id = KeychainStore.get(.clientID) else { done(nil, "No OAuth client ID."); return }
        var f = fields
        f["client_id"] = id
        if let secret = KeychainStore.get(.clientSecret) { f["client_secret"] = secret }
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Self.form(f)
        URLSession.shared.dataTask(with: r) { data, _, err in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let msg = (json?["error_description"] as? String) ?? (json?["error"] as? String) ?? err?.localizedDescription
            DispatchQueue.main.async { done(json, json?["access_token"] != nil ? nil : msg) }
        }.resume()
    }

    private func fail(_ msg: String) {
        lastError = msg
        signingIn = false
        listener?.cancel(); listener = nil
    }

    // MARK: helpers

    private static func http(_ body: String, status: String = "200 OK") -> Data {
        let html = "<!doctype html><meta charset=utf-8><title>YouMix</title><body style=\"font:16px -apple-system;background:#0B0C0F;color:#F2F3F5;display:grid;place-items:center;height:90vh\"><p>\(body)</p>"
        return Data("HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)".utf8)
    }

    private static func form(_ f: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        return Data(f.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").utf8)
    }

    private static func randomURLSafe(_ bytes: Int) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &b)
        return Data(b).base64URL
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

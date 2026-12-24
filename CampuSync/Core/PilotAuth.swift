import Foundation
import Security

@MainActor
final class PilotAuth {
    private var session: Session?
    private var refreshTask: Task<String, Error>?
    private var generation = UUID()

    init() {
        // Earlier builds saved a pending email link here. Nothing reads it now.
        try? Keychain.remove(suffix: ".pkce")
        if let bytes = try? Keychain.read() {
            session = try? JSONDecoder().decode(Session.self, from: bytes)
            if session == nil { try? Keychain.remove() }
        }
    }

    var hasSession: Bool { session != nil }
    var accountEmail: String? { session?.email }

    var isAlumniAccount: Bool {
        session.map { Self.isAlumniAddress($0.email) } ?? false
    }

    /// The address decides the route. `alumni.usc.edu` is an alum's address too.
    static func isAlumniAddress(_ email: String) -> Bool { !email.hasSuffix("@usc.edu") }

    static func normalizedEmail(_ raw: String) -> String? {
        let email = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Match the single-mailbox syntax accepted by the signup service.
        let pattern = #"^[-a-z0-9_+']+(\.[-a-z0-9_+']+)*@[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?(\.[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?)+$"#
        guard email.utf8.count <= 254,
              let at = email.firstIndex(of: "@"), email[..<at].utf8.count <= 64,
              email.range(of: pattern, options: .regularExpression) == email.startIndex..<email.endIndex else { return nil }
        return email
    }

    // The email carries only a code. University mail scanners open every link in a message, and
    // Supabase's link and code share one token, so a link let the scanner use up both on arrival.
    func requestCode(email raw: String) async throws {
        guard let email = Self.normalizedEmail(raw) else { throw ClubFailure("Enter a valid email address.") }
        _ = try await request(path: "otp", query: [:], body: ["email": email])
    }

    func verifyCode(email raw: String, code: String) async throws {
        guard let email = Self.normalizedEmail(raw), code.count == 6,
              code.utf8.allSatisfy({ (48...57).contains($0) }) else { throw ClubFailure("Enter the six-digit code from your sign-in email.") }
        let attempt = beginSessionChange()
        let reply = try await request(path: "verify", query: [:], body: ["type": "email", "email": email, "token": code])
        try persist(reply, for: attempt, expectedEmail: email)
    }

    /// Why a code did not sign someone in, and so whether the digits they typed can still be right.
    enum CodeProblem { case wrongCode, tooManyAttempts, unreachable, other(String) }

    static func codeProblem(_ error: Error) -> CodeProblem {
        guard let response = error as? AuthResponseError else {
            return error is ClubFailure ? .other(error.localizedDescription) : .unreachable
        }
        if response.status == 429 { return .tooManyAttempts }
        if response.code == "otp_expired" { return .wrongCode }
        return response.status >= 500 ? .unreachable : .other(response.localizedDescription)
    }

    func accessToken() async throws -> String {
        guard let session else { throw ClubFailure("Sign in to continue.") }
        guard session.expiresAt.timeIntervalSinceNow < 60 else { return session.accessToken }
        if let refreshTask { return try await refreshTask.value }

        let attempt = generation
        let task = Task {
            defer { if generation == attempt { refreshTask = nil } }
            do {
                let reply = try await request(path: "token", query: ["grant_type": "refresh_token"],
                                              body: ["refresh_token": session.refreshToken])
                return try persist(reply, for: attempt, expectedEmail: session.email).accessToken
            } catch let failure as AuthResponseError where failure.sessionHasEnded {
                if generation == attempt {
                    try? Keychain.remove(suffix: Self.passSuffix)
                    try Keychain.remove()
                    self.session = nil
                }
                throw ClubFailure("Your session has ended. Sign in again to continue.")
            }
        }
        refreshTask = task
        return try await task.value
    }

    func signOut() async throws {
        // Rotating refresh tokens are single-use. Finish any pending rotation before revocation.
        let token = try? await accessToken()
        _ = beginSessionChange()
        try Keychain.remove(suffix: Self.passSuffix)
        try Keychain.remove()
        session = nil
        if let token {
            // Device sign-out is immediate, including offline. Revoke this session on the server when reachable.
            _ = try? await request(path: "logout", query: ["scope": "local"], bearer: token)
        }
    }

    private func beginSessionChange() -> UUID {
        generation = UUID()
        refreshTask?.cancel()
        refreshTask = nil
        return generation
    }

    @discardableResult
    private func persist(_ reply: Data, for attempt: UUID, expectedEmail: String) throws -> Session {
        guard generation == attempt else { throw CancellationError() }
        let response = try JSONDecoder().decode(TokenResponse.self, from: reply)
        guard !response.access_token.isEmpty, !response.refresh_token.isEmpty, response.expires_in > 0 else {
            throw ClubFailure("The sign-in service returned an incomplete session. Try again.")
        }
        guard let email = Self.normalizedEmail(response.user.email), email == expectedEmail,
              response.user.email_confirmed_at != nil, response.user.app_metadata.provider == "email" else {
            throw ClubFailure("Verify the same email address you used to sign in.")
        }
        let updated = Session(accessToken: response.access_token, refreshToken: response.refresh_token,
                              expiresAt: Date().addingTimeInterval(response.expires_in), email: email)
        try Keychain.save(JSONEncoder().encode(updated))
        session = updated
        // Another account's pass is already unreadable here. Don't leave it on the device either.
        if savedPass() == nil { removePass() }
        return updated
    }

    // The pass is a reusable credential. It shares the session's protection (this device only, while
    // unlocked) and lifetime, and is only readable by the account that saved it.
    private static let passSuffix = ".member-pass"
    private struct SavedPass: Codable { let email: String; let pass: MemberPass }

    func savedPass() -> MemberPass? {
        guard let session, let bytes = try? Keychain.read(suffix: Self.passSuffix),
              let saved = try? JSONDecoder().decode(SavedPass.self, from: bytes), saved.email == session.email else { return nil }
        return saved.pass
    }

    func save(_ pass: MemberPass) {
        guard let session, let bytes = try? JSONEncoder().encode(SavedPass(email: session.email, pass: pass)) else { return }
        try? Keychain.save(bytes, suffix: Self.passSuffix)
    }

    func removePass() { try? Keychain.remove(suffix: Self.passSuffix) }

    private func request(path: String, query: [String: String], body: [String: String]? = nil,
                         bearer: String? = nil) async throws -> Data {
        let url = PilotConfiguration.url.appending(path: "auth/v1").appending(path: path)
            .appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue(PilotConfiguration.key, forHTTPHeaderField: "apikey")
        if let bearer { request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            let details = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw AuthResponseError(status: http.statusCode, code: details?.error_code ?? details?.error)
        }
        return data
    }

    private struct Session: Codable {
        let accessToken: String
        let refreshToken: String
        let expiresAt: Date
        let email: String

        // Retain the existing Keychain format across the alumni rollout.
        enum CodingKeys: String, CodingKey {
            case accessToken, refreshToken, expiresAt
            case email = "uscEmail"
        }
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String
        let expires_in: TimeInterval
        let user: AuthUser

        struct AuthUser: Decodable {
            let email: String
            let email_confirmed_at: String?
            let app_metadata: Provider
            struct Provider: Decodable { let provider: String }
        }
    }

    private struct ErrorBody: Decodable {
        var error_code: String?
        var error: String?
    }

    private struct AuthResponseError: LocalizedError {
        let status: Int
        let code: String?

        var sessionHasEnded: Bool {
            ["refresh_token_not_found", "refresh_token_already_used", "session_not_found",
             "session_expired", "user_not_found", "user_banned", "invalid_grant"].contains(code ?? "")
        }

        var errorDescription: String? {
            if code == "email_address_not_authorized" { return "The pilot’s email service cannot deliver to this address yet. Contact your club organizer." }
            if status == 429 { return "Too many sign-in attempts. Try again in a moment." }
            if status >= 500 { return "The sign-in service is temporarily unavailable. Try again shortly." }
            return "CampuSync couldn’t verify your sign-in. Try signing in again."
        }
    }

    private enum Keychain {
        static func query(suffix: String) -> [String: Any] {
            [kSecClass as String: kSecClassGenericPassword,
             kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "CampuSync") + ".session",
             kSecAttrAccount as String: (PilotConfiguration.url.host() ?? "pilot") + suffix]
        }

        static func read(suffix: String = "") throws -> Data? {
            var lookup = query(suffix: suffix)
            lookup[kSecReturnData as String] = true
            lookup[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(lookup as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            try check(status)
            return result as? Data
        }

        static func save(_ bytes: Data, suffix: String = "") throws {
            let query = query(suffix: suffix)
            let attributes: [String: Any] = [kSecValueData as String: bytes,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                let item = query.merging(attributes) { _, new in new }
                try check(SecItemAdd(item as CFDictionary, nil))
            } else {
                try check(status)
            }
        }

        static func remove(suffix: String = "") throws {
            let status = SecItemDelete(query(suffix: suffix) as CFDictionary)
            if status != errSecItemNotFound { try check(status) }
        }

        static func check(_ status: OSStatus) throws {
            guard status == errSecSuccess else { throw ClubFailure("Unlock your device to access the saved sign-in.") }
        }
    }
}

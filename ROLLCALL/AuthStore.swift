import Foundation
import Security

enum KeychainHelper {
    private static let service = "com.moviebuff.auth"
    /// App Group keychain shared with the Share Extension so it can authenticate
    /// API calls without the user leaving the host app. iOS-only: macOS app-group
    /// keychain access requires a team-prefixed group instead.
    private static let sharedAccessGroup = "group.JJ.Movie-Buff"

    private static func baseQuery(for key: String, shared: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        #if os(iOS)
        if shared {
            query[kSecAttrAccessGroup as String] = sharedAccessGroup
        }
        #endif
        return query
    }

    static func save(_ value: String, for key: String) {
        delete(key: key)
        guard let data = value.data(using: .utf8) else { return }
        var query = baseQuery(for: key, shared: true)
        query[kSecValueData as String] = data
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(key: String) -> String? {
        if let value = read(key: key, shared: true) {
            return value
        }
        // Migrate items saved before keychain sharing: re-save into the shared
        // group so the Share Extension can see them from now on.
        if let legacy = read(key: key, shared: false) {
            save(legacy, for: key)
            return legacy
        }
        return nil
    }

    private static func read(key: String, shared: Bool) -> String? {
        var query = baseQuery(for: key, shared: shared)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        SecItemCopyMatching(query as CFDictionary, &result)
        guard let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(key: String) {
        SecItemDelete(baseQuery(for: key, shared: true) as CFDictionary)
        SecItemDelete(baseQuery(for: key, shared: false) as CFDictionary)
    }
}

@Observable
@MainActor
final class AuthStore {
    private(set) var user: User?
    private(set) var token: String?
    private(set) var isGuest = false
    var isLoading = false
    var errorMessage: String?

    private let authService: AuthService
    private let tokenKey = "auth_token"
    private let guestKey = "auth_guest_mode"
    /// Last successfully fetched `User`, persisted so an offline launch can
    /// restore the session without a network round-trip.
    private static let cachedUserKey = "auth_cached_user"

    var isAuthenticated: Bool { token != nil || isGuest }
    var isSignedIn: Bool { token != nil }
    /// Signed-in AND actively subscribed. Free users and guests both return false.
    var isPremium: Bool { user?.isPremium == true }

    init(authService: AuthService? = nil) {
        self.authService = authService ?? AuthService()
    }

    func restore() async {
        if let saved = KeychainHelper.read(key: tokenKey) {
            self.token = saved
            await APIClient.shared.setAuthToken(saved)
            do {
                let fetched = try await authService.me()
                self.user = fetched
                Self.cacheUser(fetched)
                #if os(iOS)
                await PushCoordinator.shared.handleLogin()
                #endif
            } catch {
                // Only an explicit rejection of the token ends the session.
                // Transient failures (offline, server cold start, 5xx) keep the
                // user signed in with the last known profile.
                if Self.isAuthRejection(error) {
                    await signOutLocal()
                } else if let cached = Self.cachedUser() {
                    self.user = cached
                    #if os(iOS)
                    await PushCoordinator.shared.handleLogin()
                    #endif
                } else {
                    // No cached profile to show: fall back to the signed-out UI
                    // for this launch, but keep the keychain token so the next
                    // launch (with connectivity) restores the session.
                    self.token = nil
                    await APIClient.shared.setAuthToken(nil)
                }
            }
            return
        }
        if KeychainHelper.read(key: guestKey) != nil {
            self.isGuest = true
        }
    }

    /// True when the server explicitly rejected our credentials (401/403) —
    /// the only failures that should destroy the stored session.
    private static func isAuthRejection(_ error: Error) -> Bool {
        if let api = error as? APIError, case .server(let status, _) = api {
            return status == 401 || status == 403
        }
        return false
    }

    /// Where the last known profile lives for offline launches. It holds the
    /// user's email, so it's an encrypted file that stays out of backups —
    /// not UserDefaults, which lands in backups as a plain plist.
    private static var cachedUserURL: URL? {
        guard let directory = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }
        return directory.appendingPathComponent("cached-user.json")
    }

    private static func cacheUser(_ user: User?) {
        // Earlier builds kept this in UserDefaults; make sure that copy is gone.
        UserDefaults.standard.removeObject(forKey: cachedUserKey)
        guard var url = cachedUserURL else { return }
        guard let user, let data = try? JSONEncoder().encode(user) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        do {
            // Readable after the first unlock so a background launch can restore.
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func cachedUser() -> User? {
        if let url = cachedUserURL, let data = try? Data(contentsOf: url),
           let user = try? JSONDecoder().decode(User.self, from: data) {
            return user
        }
        // One-time move of the copy an earlier build left in UserDefaults.
        guard let legacy = UserDefaults.standard.data(forKey: cachedUserKey),
              let user = try? JSONDecoder().decode(User.self, from: legacy) else { return nil }
        cacheUser(user)
        return user
    }

    /// Removes what the signed-out account left on the device outside the app's
    /// own screens: the premiere widget, Spotlight entries for the watchlist,
    /// and personal history kept in UserDefaults.
    private static func clearPersonalDeviceData() {
        PremiereWidgetBridge.clear()
        SpotlightIndexer.clear()
        for key in ["recentMovieSearches", RecentlyViewed.defaultsKey, "likedReelGenres",
                    "dismissedCommunityWelcomes", "dismissedCommunityNudges"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    func continueAsGuest() {
        isGuest = true
        errorMessage = nil
        KeychainHelper.save("1", for: guestKey)
    }

    func exitGuestMode() {
        isGuest = false
        KeychainHelper.delete(key: guestKey)
    }

    func login(identifier: String, password: String) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let response = try await authService.login(identifier: identifier, password: password)
            await apply(response)
        } catch {
            errorMessage = UserError.friendly(error)
        }
    }

    func register(email: String, password: String, displayName: String, name: String?, interests: [String]?, referralCode: String? = nil) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let response = try await authService.register(email: email, password: password, displayName: displayName, name: name, interests: interests, referralCode: referralCode)
            await apply(response)
        } catch {
            errorMessage = UserError.friendly(error)
        }
    }

    func logout() async {
        do { try await authService.logout() } catch {}
        await signOutLocal()
    }

    /// Permanently deletes the account on the server, then clears local session.
    func deleteAccount() async throws {
        try await authService.deleteAccount()
        await signOutLocal()
    }

    /// Re-fetches the current user from the server. Used after a subscription
    /// purchase to pick up the new `isPremium` state.
    func refreshUser() async {
        guard token != nil else { return }
        do {
            let fetched = try await authService.me()
            self.user = fetched
            Self.cacheUser(fetched)
        } catch {
            // Silent — we'll just keep the last known state.
        }
    }

    func updateProfile(
        email: String?,
        displayName: String?,
        currentPassword: String?,
        newPassword: String?
    ) async throws {
        let request = UpdateProfileRequest(
            email: email,
            displayName: displayName,
            currentPassword: currentPassword,
            newPassword: newPassword
        )
        let updated = try await authService.updateProfile(request)
        self.user = updated
        Self.cacheUser(updated)
    }

    func forgotPassword(email: String) async throws {
        try await authService.forgotPassword(email: email)
    }

    func resetPassword(email: String, code: String, newPassword: String) async throws {
        try await authService.resetPassword(email: email, code: code, newPassword: newPassword)
    }

    private func apply(_ response: AuthResponse) async {
        self.token = response.token
        self.user = response.user
        Self.cacheUser(response.user)
        self.isGuest = false
        KeychainHelper.delete(key: guestKey)
        KeychainHelper.save(response.token, for: tokenKey)
        await APIClient.shared.setAuthToken(response.token)
        #if os(iOS)
        await PushCoordinator.shared.handleLogin()
        #endif
    }

    private func signOutLocal() async {
        #if os(iOS)
        // Deregister BEFORE clearing the bearer token so the DELETE succeeds.
        await PushCoordinator.shared.handleLogout()
        #endif
        self.token = nil
        self.user = nil
        self.isGuest = false
        Self.cacheUser(nil)
        Self.clearPersonalDeviceData()
        KeychainHelper.delete(key: tokenKey)
        KeychainHelper.delete(key: guestKey)
        await APIClient.shared.setAuthToken(nil)
    }
}

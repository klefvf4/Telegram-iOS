import Foundation

/// Central coordinator for Double Bottom authentication, visibility filtering, and metadata leak prevention.
public final class DoubleBottomSessionManager {
    public typealias PrimaryPasscodeVerifier = (String) -> Bool

    public static let shared: DoubleBottomSessionManager = {
        #if canImport(Security)
        let storage: DoubleBottomStorage = KeychainDoubleBottomStorage()
        #else
        let storage: DoubleBottomStorage = InMemoryDoubleBottomStorage()
        #endif
        return DoubleBottomSessionManager(storage: storage)
    }()

    private let lock = NSLock()
    private let storage: DoubleBottomStorage
    private let hasher: DoubleBottomPasscodeHasher
    private var primaryPasscodeVerifier: PrimaryPasscodeVerifier?

    private var config: DoubleBottomConfig
    private var mode: DoubleBottomMode
    private var observers: [UUID: (DoubleBottomMode) -> Void] = [:]

    public init(
        storage: DoubleBottomStorage,
        hasher: DoubleBottomPasscodeHasher = PBKDF2PasscodeHasher(),
        primaryPasscodeVerifier: PrimaryPasscodeVerifier? = nil,
        initialMode: DoubleBottomMode = .locked
    ) {
        self.storage = storage
        self.hasher = hasher
        self.primaryPasscodeVerifier = primaryPasscodeVerifier
        self.config = (try? storage.load()) ?? .empty
        self.mode = initialMode
    }

    /// Registers an optional callback used to reject Double Bottom passcodes that collide with the primary passcode.
    public func setPrimaryPasscodeVerifier(_ verifier: PrimaryPasscodeVerifier?) {
        self.lock.lock()
        self.primaryPasscodeVerifier = verifier
        self.lock.unlock()
    }

    // MARK: - State & Observers

    public var currentMode: DoubleBottomMode {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.mode
    }

    public var currentConfig: DoubleBottomConfig {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.config
    }

    @discardableResult
    public func addObserver(_ observer: @escaping (DoubleBottomMode) -> Void) -> UUID {
        let id = UUID()
        self.lock.lock()
        self.observers[id] = observer
        let snapshot = self.mode
        self.lock.unlock()

        observer(snapshot)
        return id
    }

    public func removeObserver(_ id: UUID) {
        self.lock.lock()
        self.observers.removeValue(forKey: id)
        self.lock.unlock()
    }

    private func setMode(_ newMode: DoubleBottomMode) {
        self.lock.lock()
        let changed = self.mode != newMode
        self.mode = newMode
        let currentObservers = changed ? Array(self.observers.values) : []
        self.lock.unlock()

        for observer in currentObservers {
            observer(newMode)
        }
    }

    // MARK: - Configuration Management

    public func setEnabled(_ enabled: Bool) throws {
        self.lock.lock()
        var updated = self.config
        updated.isEnabled = enabled
        try self.storage.save(updated)
        self.config = updated
        self.lock.unlock()
    }

    public func setBiometricsPolicy(_ policy: DoubleBottomBiometricsPolicy) throws {
        self.lock.lock()
        var updated = self.config
        updated.biometricsPolicy = policy
        try self.storage.save(updated)
        self.config = updated
        self.lock.unlock()
    }

    @discardableResult
    public func addProfile(
        name: String,
        passcode: String,
        filterMode: DoubleBottomFilterMode = .allowList,
        allowedAccountIds: Set<Int64> = [],
        allowedChatIdsByAccount: [Int64: Set<Int64>] = [:],
        hiddenAccountIds: Set<Int64> = [],
        hiddenChatIdsByAccount: [Int64: Set<Int64>] = [:]
    ) throws -> DoubleBottomProfile {
        guard !passcode.isEmpty else {
            throw DoubleBottomError.emptyPasscode
        }

        self.lock.lock()
        let primaryVerifier = self.primaryPasscodeVerifier
        let existingProfiles = self.config.profiles
        self.lock.unlock()

        if primaryVerifier?(passcode) == true {
            throw DoubleBottomError.matchesPrimaryPasscode
        }

        for profile in existingProfiles {
            if self.hasher.verify(passcode: passcode, salt: profile.salt, expectedHash: profile.passcodeHash) {
                throw DoubleBottomError.duplicatePasscode
            }
        }

        let salt = self.hasher.generateSalt(length: 16)
        let hash = self.hasher.hash(passcode: passcode, salt: salt)
        let profile = DoubleBottomProfile(
            name: name,
            passcodeHash: hash,
            salt: salt,
            filterMode: filterMode,
            allowedAccountIds: allowedAccountIds,
            allowedChatIdsByAccount: allowedChatIdsByAccount,
            hiddenAccountIds: hiddenAccountIds,
            hiddenChatIdsByAccount: hiddenChatIdsByAccount
        )

        self.lock.lock()
        // Re-check under lock in case of concurrent modifications.
        if self.config.profiles.contains(where: {
            self.hasher.verify(passcode: passcode, salt: $0.salt, expectedHash: $0.passcodeHash)
        }) {
            self.lock.unlock()
            throw DoubleBottomError.duplicatePasscode
        }
        var updated = self.config
        updated.profiles.append(profile)
        updated.isEnabled = true
        do {
            try self.storage.save(updated)
        } catch {
            self.lock.unlock()
            throw error
        }
        self.config = updated
        self.lock.unlock()

        return profile
    }

    @discardableResult
    public func updateProfile(
        id: UUID,
        name: String? = nil,
        filterMode: DoubleBottomFilterMode? = nil,
        allowedAccountIds: Set<Int64>? = nil,
        allowedChatIdsByAccount: [Int64: Set<Int64>]? = nil,
        hiddenAccountIds: Set<Int64>? = nil,
        hiddenChatIdsByAccount: [Int64: Set<Int64>]? = nil
    ) throws -> DoubleBottomProfile {
        self.lock.lock()
        guard let index = self.config.profiles.firstIndex(where: { $0.id == id }) else {
            self.lock.unlock()
            throw DoubleBottomError.profileNotFound(id)
        }

        var updated = self.config
        var profile = updated.profiles[index]
        if let name {
            profile.name = name
        }
        if let filterMode {
            profile.filterMode = filterMode
        }
        if let allowedAccountIds {
            profile.allowedAccountIds = allowedAccountIds
        }
        if let allowedChatIdsByAccount {
            profile.allowedChatIdsByAccount = allowedChatIdsByAccount
        }
        if let hiddenAccountIds {
            profile.hiddenAccountIds = hiddenAccountIds
        }
        if let hiddenChatIdsByAccount {
            profile.hiddenChatIdsByAccount = hiddenChatIdsByAccount
        }
        updated.profiles[index] = profile

        do {
            try self.storage.save(updated)
        } catch {
            self.lock.unlock()
            throw error
        }
        self.config = updated

        let shouldUpdateActiveProfile: Bool
        if case let .restricted(activeProfile) = self.mode, activeProfile.id == id {
            self.mode = .restricted(profile)
            shouldUpdateActiveProfile = true
        } else {
            shouldUpdateActiveProfile = false
        }
        let currentObservers = shouldUpdateActiveProfile ? Array(self.observers.values) : []
        self.lock.unlock()

        for observer in currentObservers {
            observer(.restricted(profile))
        }
        return profile
    }

    @discardableResult
    public func setProfilePasscode(id: UUID, newPasscode: String) throws -> DoubleBottomProfile {
        guard !newPasscode.isEmpty else {
            throw DoubleBottomError.emptyPasscode
        }

        self.lock.lock()
        let primaryVerifier = self.primaryPasscodeVerifier
        let existingProfiles = self.config.profiles
        self.lock.unlock()

        if primaryVerifier?(newPasscode) == true {
            throw DoubleBottomError.matchesPrimaryPasscode
        }

        for profile in existingProfiles where profile.id != id {
            if self.hasher.verify(passcode: newPasscode, salt: profile.salt, expectedHash: profile.passcodeHash) {
                throw DoubleBottomError.duplicatePasscode
            }
        }

        let salt = self.hasher.generateSalt(length: 16)
        let hash = self.hasher.hash(passcode: newPasscode, salt: salt)

        self.lock.lock()
        guard let index = self.config.profiles.firstIndex(where: { $0.id == id }) else {
            self.lock.unlock()
            throw DoubleBottomError.profileNotFound(id)
        }
        if self.config.profiles.contains(where: {
            $0.id != id && self.hasher.verify(passcode: newPasscode, salt: $0.salt, expectedHash: $0.passcodeHash)
        }) {
            self.lock.unlock()
            throw DoubleBottomError.duplicatePasscode
        }

        var updated = self.config
        var profile = updated.profiles[index]
        profile.salt = salt
        profile.passcodeHash = hash
        updated.profiles[index] = profile

        do {
            try self.storage.save(updated)
        } catch {
            self.lock.unlock()
            throw error
        }
        self.config = updated

        let shouldUpdateActiveProfile: Bool
        if case let .restricted(activeProfile) = self.mode, activeProfile.id == id {
            self.mode = .restricted(profile)
            shouldUpdateActiveProfile = true
        } else {
            shouldUpdateActiveProfile = false
        }
        let currentObservers = shouldUpdateActiveProfile ? Array(self.observers.values) : []
        self.lock.unlock()

        for observer in currentObservers {
            observer(.restricted(profile))
        }
        return profile
    }

    public func removeProfile(id: UUID) throws {
        self.lock.lock()
        guard let index = self.config.profiles.firstIndex(where: { $0.id == id }) else {
            self.lock.unlock()
            throw DoubleBottomError.profileNotFound(id)
        }

        var updated = self.config
        updated.profiles.remove(at: index)
        if updated.profiles.isEmpty {
            updated.isEnabled = false
        }
        if case let .openRestrictedProfile(biometricProfileId) = updated.biometricsPolicy,
           biometricProfileId == id {
            updated.biometricsPolicy = .disableWhenConfigured
        }

        do {
            try self.storage.save(updated)
        } catch {
            self.lock.unlock()
            throw error
        }
        self.config = updated

        let wasActiveRestricted: Bool
        if case let .restricted(activeProfile) = self.mode, activeProfile.id == id {
            self.mode = .locked
            wasActiveRestricted = true
        } else {
            wasActiveRestricted = false
        }
        let currentObservers = wasActiveRestricted ? Array(self.observers.values) : []
        self.lock.unlock()

        for observer in currentObservers {
            observer(.locked)
        }
    }

    // MARK: - Authentication & Lifecycle

    /// Checks whether the entered passcode matches any configured Double Bottom profile.
    public func matchRestrictedProfile(passcode: String) -> DoubleBottomProfile? {
        guard !passcode.isEmpty else {
            return nil
        }

        self.lock.lock()
        let isEnabled = self.config.isEnabled
        let profiles = self.config.profiles
        self.lock.unlock()

        guard isEnabled else {
            return nil
        }

        for profile in profiles {
            if self.hasher.verify(passcode: passcode, salt: profile.salt, expectedHash: profile.passcodeHash) {
                return profile
            }
        }
        return nil
    }

    public func activateFullAccess() {
        self.setMode(.fullAccess)
    }

    public func activateProfile(_ profile: DoubleBottomProfile) {
        self.setMode(.restricted(profile))
    }

    public func handleAppLocked() {
        self.setMode(.locked)
    }

    /// Evaluates biometric unlock according to the configured policy.
    /// Returns `nil` when biometrics are blocked and manual passcode entry is required.
    public func handleBiometricUnlock() -> DoubleBottomMode? {
        self.lock.lock()
        let isEnabled = self.config.isEnabled
        let profiles = self.config.profiles
        let policy = self.config.biometricsPolicy
        self.lock.unlock()

        guard isEnabled, !profiles.isEmpty else {
            self.setMode(.fullAccess)
            return .fullAccess
        }

        switch policy {
        case .disableWhenConfigured:
            return nil
        case let .openRestrictedProfile(profileId):
            guard let profile = profiles.first(where: { $0.id == profileId }) else {
                return nil
            }
            let targetMode = DoubleBottomMode.restricted(profile)
            self.setMode(targetMode)
            return targetMode
        case .openFullAccess:
            self.setMode(.fullAccess)
            return .fullAccess
        }
    }

    // MARK: - Visibility & Leak Prevention

    public func isAccountVisible(_ accountId: Int64) -> Bool {
        switch self.currentMode {
        case .locked:
            return false
        case .fullAccess:
            return true
        case let .restricted(profile):
            switch profile.filterMode {
            case .allowList:
                return profile.allowedAccountIds.contains(accountId)
            case .hideList:
                return !profile.hiddenAccountIds.contains(accountId)
            }
        }
    }

    public func filterAccounts<T>(_ accounts: [T], id: (T) -> Int64) -> [T] {
        switch self.currentMode {
        case .locked:
            return []
        case .fullAccess:
            return accounts
        case let .restricted(profile):
            switch profile.filterMode {
            case .allowList:
                return accounts.filter { profile.allowedAccountIds.contains(id($0)) }
            case .hideList:
                return accounts.filter { !profile.hiddenAccountIds.contains(id($0)) }
            }
        }
    }

    public func resolvePrimaryAccountId(currentPrimaryId: Int64?, availableAccountIds: [Int64]) -> Int64? {
        if let currentPrimaryId,
           availableAccountIds.contains(currentPrimaryId),
           self.isAccountVisible(currentPrimaryId) {
            return currentPrimaryId
        }
        return availableAccountIds.first(where: { self.isAccountVisible($0) })
    }

    public func isChatVisible(accountId: Int64, peerId: Int64) -> Bool {
        switch self.currentMode {
        case .locked:
            return false
        case .fullAccess:
            return true
        case let .restricted(profile):
            switch profile.filterMode {
            case .allowList:
                guard profile.allowedAccountIds.contains(accountId) else {
                    return false
                }
                return profile.allowedChatIdsByAccount[accountId]?.contains(peerId) == true
            case .hideList:
                guard !profile.hiddenAccountIds.contains(accountId) else {
                    return false
                }
                return !(profile.hiddenChatIdsByAccount[accountId]?.contains(peerId) ?? false)
            }
        }
    }

    public func filterChats<T>(_ chats: [T], accountId: Int64, peerId: (T) -> Int64) -> [T] {
        switch self.currentMode {
        case .locked:
            return []
        case .fullAccess:
            return chats
        case let .restricted(profile):
            switch profile.filterMode {
            case .allowList:
                guard profile.allowedAccountIds.contains(accountId),
                      let allowedPeers = profile.allowedChatIdsByAccount[accountId] else {
                    return []
                }
                return chats.filter { allowedPeers.contains(peerId($0)) }
            case .hideList:
                guard !profile.hiddenAccountIds.contains(accountId) else {
                    return []
                }
                let hiddenPeers = profile.hiddenChatIdsByAccount[accountId] ?? []
                return chats.filter { !hiddenPeers.contains(peerId($0)) }
            }
        }
    }

    /// Double Bottom settings are only visible when unlocked with the primary passcode.
    public var shouldExposeSettingsEntry: Bool {
        self.currentMode == .fullAccess
    }

    /// Prevent Spotlight/Widgets from indexing hidden accounts or chats when Double Bottom is active.
    public var shouldAllowSpotlightAndWidgets: Bool {
        self.lock.lock()
        let activeConfig = self.config.isEnabled && !self.config.profiles.isEmpty
        let current = self.mode
        self.lock.unlock()

        return current == .fullAccess && !activeConfig
    }

    public func shouldRevealNotificationContent(accountId: Int64, peerId: Int64) -> Bool {
        self.isChatVisible(accountId: accountId, peerId: peerId)
    }
}

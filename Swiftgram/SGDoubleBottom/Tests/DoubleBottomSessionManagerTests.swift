import XCTest
@testable import SGDoubleBottom

final class DoubleBottomSessionManagerTests: XCTestCase {
    private let account1: Int64 = 1001
    private let account2: Int64 = 1002
    private let account3: Int64 = 1003

    private let chatA: Int64 = 50001
    private let chatB: Int64 = 50002
    private let chatC: Int64 = 50003
    private let chatD: Int64 = 50004

    private func makeManager(
        storage: InMemoryDoubleBottomStorage = InMemoryDoubleBottomStorage(),
        primaryCode: String = "1111"
    ) -> DoubleBottomSessionManager {
        let hasher = PBKDF2PasscodeHasher(iterations: 500, keyLength: 32)
        return DoubleBottomSessionManager(
            storage: storage,
            hasher: hasher,
            primaryPasscodeVerifier: { $0 == primaryCode },
            initialMode: .locked
        )
    }

    func testCoreScenario1111FullAccessVs1112Restricted() throws {
        let manager = makeManager(primaryCode: "1111")

        let profile = try manager.addProfile(
            name: "WorkOnly",
            passcode: "1112",
            allowedAccountIds: [account2],
            allowedChatIdsByAccount: [account2: [chatB, chatD]]
        )

        // While locked, nothing is visible.
        XCTAssertEqual(manager.currentMode, .locked)
        XCTAssertFalse(manager.isAccountVisible(account1))
        XCTAssertFalse(manager.isAccountVisible(account2))
        XCTAssertFalse(manager.isChatVisible(accountId: account2, peerId: chatB))
        XCTAssertFalse(manager.shouldExposeSettingsEntry)

        // Primary code 1111 -> full access (all accounts and chats visible).
        XCTAssertNil(manager.matchRestrictedProfile(passcode: "1111"))
        manager.activateFullAccess()
        XCTAssertEqual(manager.currentMode, .fullAccess)
        XCTAssertTrue(manager.shouldExposeSettingsEntry)
        XCTAssertEqual(manager.filterAccounts([account1, account2, account3], id: { $0 }), [account1, account2, account3])
        XCTAssertTrue(manager.isChatVisible(accountId: account1, peerId: chatA))
        XCTAssertTrue(manager.isChatVisible(accountId: account2, peerId: chatC))

        // Lock app -> resets mode to .locked.
        manager.handleAppLocked()
        XCTAssertEqual(manager.currentMode, .locked)
        XCTAssertFalse(manager.isAccountVisible(account1))

        // Restricted code 1112 -> only account2 and chats B, D are visible.
        let matched = manager.matchRestrictedProfile(passcode: "1112")
        XCTAssertEqual(matched?.id, profile.id)
        manager.activateProfile(profile)

        XCTAssertEqual(manager.currentMode, .restricted(profile))
        XCTAssertFalse(manager.shouldExposeSettingsEntry)
        XCTAssertEqual(manager.filterAccounts([account1, account2, account3], id: { $0 }), [account2])
        XCTAssertFalse(manager.isChatVisible(accountId: account1, peerId: chatA))
        XCTAssertFalse(manager.isChatVisible(accountId: account2, peerId: chatA))
        XCTAssertTrue(manager.isChatVisible(accountId: account2, peerId: chatB))
        XCTAssertFalse(manager.isChatVisible(accountId: account2, peerId: chatC))
        XCTAssertTrue(manager.isChatVisible(accountId: account2, peerId: chatD))
        XCTAssertEqual(
            manager.filterChats([chatA, chatB, chatC, chatD], accountId: account2, peerId: { $0 }),
            [chatB, chatD]
        )

        // Wrong code does not match any profile.
        XCTAssertNil(manager.matchRestrictedProfile(passcode: "9999"))
    }

    func testResolvePrimaryAccountFallbackWhenCurrentHidden() throws {
        let manager = makeManager()
        let profile = try manager.addProfile(
            name: "SecondAccount",
            passcode: "1112",
            allowedAccountIds: [account2, account3],
            allowedChatIdsByAccount: [:]
        )
        manager.activateProfile(profile)

        // Current primary account1 is hidden -> falls back to first visible account (account2).
        XCTAssertEqual(
            manager.resolvePrimaryAccountId(
                currentPrimaryId: account1,
                availableAccountIds: [account1, account2, account3]
            ),
            account2
        )

        // Current primary account3 is visible -> preserved.
        XCTAssertEqual(
            manager.resolvePrimaryAccountId(
                currentPrimaryId: account3,
                availableAccountIds: [account1, account2, account3]
            ),
            account3
        )
    }

    func testChatHiddenIfAccountHiddenEvenIfInChatMap() throws {
        let manager = makeManager()
        let profile = try manager.addProfile(
            name: "Strict",
            passcode: "1112",
            allowedAccountIds: [account2],
            allowedChatIdsByAccount: [
                account1: [chatA],
                account2: [chatB]
            ]
        )
        manager.activateProfile(profile)

        XCTAssertFalse(manager.isChatVisible(accountId: account1, peerId: chatA))
        XCTAssertTrue(manager.isChatVisible(accountId: account2, peerId: chatB))
        XCTAssertFalse(manager.shouldRevealNotificationContent(accountId: account1, peerId: chatA))
        XCTAssertTrue(manager.shouldRevealNotificationContent(accountId: account2, peerId: chatB))
    }

    func testBiometricsPolicies() throws {
        let manager = makeManager()
        let profile = try manager.addProfile(
            name: "BiometricRestricted",
            passcode: "1112",
            allowedAccountIds: [account2],
            allowedChatIdsByAccount: [account2: [chatB]]
        )

        // Default: .disableWhenConfigured -> returns nil (requires manual passcode).
        XCTAssertNil(manager.handleBiometricUnlock())
        XCTAssertEqual(manager.currentMode, .locked)

        // .openRestrictedProfile -> unlocks directly into restricted profile.
        try manager.setBiometricsPolicy(.openRestrictedProfile(profile.id))
        XCTAssertEqual(manager.handleBiometricUnlock(), .restricted(profile))
        XCTAssertEqual(manager.currentMode, .restricted(profile))

        // .openFullAccess -> unlocks into full access.
        manager.handleAppLocked()
        try manager.setBiometricsPolicy(.openFullAccess)
        XCTAssertEqual(manager.handleBiometricUnlock(), .fullAccess)
        XCTAssertEqual(manager.currentMode, .fullAccess)
    }

    func testSpotlightAndWidgetsDisabledWhenDoubleBottomActive() throws {
        let manager = makeManager()
        manager.activateFullAccess()
        XCTAssertTrue(manager.shouldAllowSpotlightAndWidgets)

        _ = try manager.addProfile(
            name: "Hidden",
            passcode: "1112",
            allowedAccountIds: [account1],
            allowedChatIdsByAccount: [:]
        )
        XCTAssertFalse(manager.shouldAllowSpotlightAndWidgets)

        try manager.setEnabled(false)
        XCTAssertTrue(manager.shouldAllowSpotlightAndWidgets)
    }

    func testValidationErrors() throws {
        let manager = makeManager(primaryCode: "1111")

        XCTAssertThrowsError(
            try manager.addProfile(name: "Empty", passcode: "", allowedAccountIds: [], allowedChatIdsByAccount: [:])
        ) { error in
            XCTAssertEqual(error as? DoubleBottomError, .emptyPasscode)
        }

        XCTAssertThrowsError(
            try manager.addProfile(name: "Primary", passcode: "1111", allowedAccountIds: [], allowedChatIdsByAccount: [:])
        ) { error in
            XCTAssertEqual(error as? DoubleBottomError, .matchesPrimaryPasscode)
        }

        _ = try manager.addProfile(name: "First", passcode: "1112", allowedAccountIds: [], allowedChatIdsByAccount: [:])

        XCTAssertThrowsError(
            try manager.addProfile(name: "Duplicate", passcode: "1112", allowedAccountIds: [], allowedChatIdsByAccount: [:])
        ) { error in
            XCTAssertEqual(error as? DoubleBottomError, .duplicatePasscode)
        }

        XCTAssertThrowsError(
            try manager.removeProfile(id: UUID())
        ) { error in
            guard case .profileNotFound = error as? DoubleBottomError else {
                return XCTFail("Expected profileNotFound, got \(error)")
            }
        }
    }

    func testPersistenceRoundTripAndProfileUpdates() throws {
        let storage = InMemoryDoubleBottomStorage()
        let manager1 = makeManager(storage: storage)

        let profile = try manager1.addProfile(
            name: "Initial",
            passcode: "1112",
            allowedAccountIds: [account1],
            allowedChatIdsByAccount: [account1: [chatA]]
        )
        _ = try manager1.updateProfile(
            id: profile.id,
            name: "Updated",
            allowedAccountIds: [account1, account2],
            allowedChatIdsByAccount: [account1: [chatA], account2: [chatC]]
        )

        // Recreate manager from same storage to verify JSON persistence.
        let manager2 = makeManager(storage: storage)
        let matched = manager2.matchRestrictedProfile(passcode: "1112")
        XCTAssertEqual(matched?.name, "Updated")
        XCTAssertEqual(matched?.allowedAccountIds, [account1, account2])
        XCTAssertEqual(matched?.allowedChatIdsByAccount[account2], [chatC])

        // Removing active restricted profile forces lock.
        if let matched {
            manager2.activateProfile(matched)
            XCTAssertEqual(manager2.currentMode, .restricted(matched))
            try manager2.removeProfile(id: matched.id)
            XCTAssertEqual(manager2.currentMode, .locked)
            XCTAssertFalse(manager2.currentConfig.isEnabled)
        }
    }

    func testObserversReceiveTransitionsAndStopAfterRemoval() throws {
        let manager = makeManager()
        var recorded: [DoubleBottomMode] = []

        let token = manager.addObserver { mode in
            recorded.append(mode)
        }

        let profile = try manager.addProfile(
            name: "Alt",
            passcode: "1112",
            allowedAccountIds: [account1],
            allowedChatIdsByAccount: [:]
        )

        manager.activateFullAccess()
        manager.activateProfile(profile)
        manager.handleAppLocked()

        manager.removeObserver(token)
        manager.activateFullAccess()

        XCTAssertEqual(recorded, [.locked, .fullAccess, .restricted(profile), .locked])
    }

    func testHideListModeHidesSelectedAccountsAndChats() throws {
        let storage = InMemoryDoubleBottomStorage()
        let manager = makeManager(storage: storage, primaryCode: "1111")

        let profile = try manager.addProfile(
            name: "HideList",
            passcode: "1112",
            filterMode: .hideList,
            hiddenAccountIds: [account1],
            hiddenChatIdsByAccount: [account2: [chatA, chatC]]
        )

        // 1111 -> full access shows all accounts and chats.
        manager.activateFullAccess()
        XCTAssertEqual(manager.filterAccounts([account1, account2, account3], id: { $0 }), [account1, account2, account3])
        XCTAssertTrue(manager.isChatVisible(accountId: account1, peerId: chatA))
        XCTAssertTrue(manager.isChatVisible(accountId: account2, peerId: chatA))

        // 1112 -> hide-list hides account1, and hides chatA/chatC in account2 while keeping chatB/chatD and account3.
        let matched = manager.matchRestrictedProfile(passcode: "1112")
        XCTAssertEqual(matched?.id, profile.id)
        manager.activateProfile(profile)

        XCTAssertEqual(manager.filterAccounts([account1, account2, account3], id: { $0 }), [account2, account3])
        XCTAssertEqual(
            manager.resolvePrimaryAccountId(currentPrimaryId: account1, availableAccountIds: [account1, account2, account3]),
            account2
        )
        XCTAssertFalse(manager.isChatVisible(accountId: account1, peerId: chatB))
        XCTAssertFalse(manager.isChatVisible(accountId: account2, peerId: chatA))
        XCTAssertTrue(manager.isChatVisible(accountId: account2, peerId: chatB))
        XCTAssertFalse(manager.isChatVisible(accountId: account2, peerId: chatC))
        XCTAssertTrue(manager.isChatVisible(accountId: account2, peerId: chatD))
        XCTAssertEqual(
            manager.filterChats([chatA, chatB, chatC, chatD], accountId: account2, peerId: { $0 }),
            [chatB, chatD]
        )

        // Update decoy passcode to 1113 and verify persistence.
        _ = try manager.setProfilePasscode(id: profile.id, newPasscode: "1113")
        XCTAssertNil(manager.matchRestrictedProfile(passcode: "1112"))
        XCTAssertEqual(manager.matchRestrictedProfile(passcode: "1113")?.id, profile.id)
    }
}

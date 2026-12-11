//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import SwiftUI
import Testing

struct RootFlowCoordinatorTests {
    private let navigationRootCoordinator = NavigationRootCoordinator()
    private let userSessionManagerCallbacks = PassthroughSubject<UserSessionManagerCallback, Never>()
    private let targetContext = Target.Context.mock
    private let userIndicatorController = UserIndicatorControllerMock()
    private let callManagerActions = PassthroughSubject<ElementCallManagerAction, Never>()
    private let sessionVerificationActions = PassthroughSubject<SessionVerificationManagerAction, Never>()
    private let roomID = "1"
    private let inviteRoomID = "someAwesomeRoomId1"
    
    private var authenticationStartScreenCoordinator: AuthenticationStartScreenCoordinator? {
        let stackCoordinator = navigationRootCoordinator.rootCoordinator as? NavigationStackCoordinator
        return stackCoordinator?.rootCoordinator as? AuthenticationStartScreenCoordinator
    }
    
    private var chatsSplitCoordinator: NavigationSplitCoordinator? {
        let tabCoordinator = navigationRootCoordinator.rootCoordinator as? NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>
        return tabCoordinator?.tabCoordinators.first as? NavigationSplitCoordinator
    }
    
    private var sessionVerificationScreenCoordinator: SessionVerificationScreenCoordinator? {
        let stackCoordinator = navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator
        return stackCoordinator?.rootCoordinator as? SessionVerificationScreenCoordinator
    }
    
    private var remoteLogoutScreenCoordinator: RemoteLogoutScreenCoordinator? {
        let fullScreenCoverCoordinator = navigationRootCoordinator.fullScreenCoverCoordinator as? NavigationRootCoordinator
        return fullScreenCoverCoordinator?.rootCoordinator as? RemoteLogoutScreenCoordinator
    }
    
    private var userSessionManager: UserSessionManagerMock!
    private var sessionsSubject: CurrentValueSubject<[UserSessionProtocol], Never>!
    private var roomJoinedMemberIDs: [String] = []
    private var elementCallManager: ElementCallManagerMock!
    private var rootFlowCoordinator: RootFlowCoordinator!
    
    // MARK: Pending routes
    
    @Test("A route received before the user session flow starts is opened once it does")
    mutating func pendingRoute() async throws {
        setupCoordinator()
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("A pending invite only waits for its room to sync once the user session flow starts")
    mutating func pendingInvite() throws {
        setupCoordinator()
        let clientProxy = try #require(userSessionManager.session(for: "@alice:matrix.org")?.clientProxy as? ClientProxyMock)
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: inviteRoomID, via: []), userID: "@alice:matrix.org", awaitsRoom: true, animated: false)
        #expect(clientProxy.roomsToAwait.isEmpty)
        
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        #expect(clientProxy.roomsToAwait == [inviteRoomID])
    }
    
    // MARK: Routes for another account
    
    @Test("A route for another signed-in account switches to that account, then opens there")
    mutating func routeForOtherAccount() async throws {
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        
        #expect(userSessionManager.selectAccountUserIDAnimatedReceivedArguments?.userID == "@bob:matrix.org")
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("A share suggested for another signed-in account switches to that account, then opens its room")
    mutating func shareForOtherAccount() async throws {
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: roomID, userID: "@bob:matrix.org", text: "Hello")),
                                           userID: "@bob:matrix.org",
                                           awaitsRoom: false,
                                           animated: false)
        
        #expect(userSessionManager.selectAccountUserIDAnimatedReceivedArguments?.userID == "@bob:matrix.org")
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        #expect(navigationRootCoordinator.sheetCoordinator == nil)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("A route for another account waits for its room on that account")
    mutating func inviteForOtherAccount() throws {
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceClientProxy = try #require(userSessionManager.session(for: "@alice:matrix.org")?.clientProxy as? ClientProxyMock)
        let bobClientProxy = try #require(userSessionManager.session(for: "@bob:matrix.org")?.clientProxy as? ClientProxyMock)
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: inviteRoomID, via: []), userID: "@bob:matrix.org", awaitsRoom: true, animated: false)
        
        #expect(bobClientProxy.roomsToAwait == [inviteRoomID])
        #expect(aliceClientProxy.roomsToAwait.isEmpty)
    }
    
    @Test("A route for another account switches to that account beneath a verification in progress, without opening there")
    mutating func otherAccountRouteDuringVerification() async throws {
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        sessionVerificationActions.send(.mockDevice)
        let verificationScreen = try #require(sessionVerificationScreenCoordinator)
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        
        #expect(userSessionManager.selectAccountUserIDAnimatedReceivedArguments?.userID == "@bob:matrix.org")
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        #expect(sessionVerificationScreenCoordinator === verificationScreen)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFailure(splitCoordinator.observe(\.detailRootCoordinatorID), timeout: .seconds(1)) { $0 != nil }
        try await deferred.fulfill()
    }
    
    @Test("A route for an account that's still restoring switches to it once it restores")
    mutating func routeForRestoringAccount() async throws {
        // Given Alice's flow is shown, with Bob still restoring.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"], restoringUserIDs: ["@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        // When a route for Bob is received.
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        
        // Then Alice's flow stays while waiting for him.
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
        #expect(navigationRootCoordinator.rootCoordinator === aliceRootCoordinator)
        
        // When Bob restores.
        simulateRestoredSession(userID: "@bob:matrix.org")
        
        // Then Bob is selected and his flow opens the route.
        #expect(userSessionManager.activeSession?.clientProxy.userID == "@bob:matrix.org")
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("A route for an account that isn't signed in is ignored")
    mutating func routeForUnknownAccount() {
        // Given Alice's flow is shown.
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        // When a route for Carol, who isn't signed in, is received.
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@carol:matrix.org", awaitsRoom: false, animated: false)
        
        // Then it's ignored, leaving Alice's flow in place.
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
        #expect(navigationRootCoordinator.rootCoordinator === aliceRootCoordinator)
    }
    
    @Test("A share suggested for an account that isn't signed in asks which room to share to instead")
    mutating func shareForUnknownAccount() throws {
        // Given Alice's flow is shown.
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        #expect(navigationRootCoordinator.sheetCoordinator == nil)
        
        // When a share suggested for Carol, who isn't signed in, is received.
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: roomID, userID: "@carol:matrix.org", text: "Hello")),
                                           userID: "@carol:matrix.org",
                                           awaitsRoom: false,
                                           animated: false)
        
        // Then the share sheet shows on Alice's account, as the suggested room can't be used.
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
        #expect(navigationRootCoordinator.rootCoordinator === aliceRootCoordinator)
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
    }
    
    // MARK: Permalinks
    
    @Test("A permalink switches to the user session that joined its room, then opens it there")
    mutating func permalinkForInactiveUserSession() async throws {
        // Given Alice's flow is shown, with only Bob having joined the room.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"], joinedUserIDs: ["@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        // When a permalink to the room is opened.
        let deferred = deferFulfillment(userSessionManagerCallbacks) { $0 == .didSelectAccount(userID: "@bob:matrix.org", animated: false) }
        let permalinkAppRoute: AppRoute = .room(roomID: roomID, via: [])
        rootFlowCoordinator.handleAppRoute(permalinkAppRoute, animated: false)
        try await deferred.fulfill()
        
        // Then Bob's flow is shown, opening the room.
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let roomDeferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await roomDeferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("Launching with a permalink shows nothing until the user session that joined its room restores, then opens it there")
    mutating func launchWithPermalink() async throws {
        // Given the app is launching, with only Bob having joined the room and Bob still restoring.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"], restoringUserIDs: ["@bob:matrix.org"], joinedUserIDs: ["@bob:matrix.org"])
        let permalinkAppRoute: AppRoute = .room(roomID: roomID, via: [])
        rootFlowCoordinator.handleAppRoute(permalinkAppRoute, animated: false)
        
        // When Alice restores, then nothing is shown while waiting for Bob.
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        
        // When Bob restores.
        let deferred = deferFulfillment(userSessionManagerCallbacks) { $0 == .didSelectAccount(userID: "@bob:matrix.org", animated: false) }
        simulateRestoredSession(userID: "@bob:matrix.org")
        try await deferred.fulfill()
        
        // Then Bob's flow is shown, opening the room.
        #expect(userSessionManager.activeSession?.clientProxy.userID == "@bob:matrix.org")
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let roomDeferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await roomDeferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    // MARK: Routes while a flow is shown
    
    @Test("A route that needs a session is ignored when not signed in")
    mutating func routeDuringAuthentication() async throws {
        setupCoordinator()
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        #expect(targetContext.statePublisher.value.authenticationHomeserver == nil)
        
        rootFlowCoordinator.handleAppRoute(.authentication, animated: false)
        #expect(navigationRootCoordinator.rootCoordinator is NavigationStackCoordinator)
        #expect(targetContext.statePublisher.value.authenticationHomeserver == .undiscovered)
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), animated: false)
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFailure(splitCoordinator.observe(\.detailRootCoordinatorID), timeout: .seconds(1)) { $0 != nil }
        try await deferred.fulfill()
    }
    
    // MARK: Session restoration
    
    @Test("Restoring the active account's session shows its flow")
    mutating func activeSessionRestoration() {
        setupCoordinator()
        
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
    }
    
    @Test("Restoring an account that isn't active shows nothing")
    mutating func inactiveSessionRestoration() {
        setupCoordinator()
        
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@bob:matrix.org"))
        
        #expect(navigationRootCoordinator.rootCoordinator == nil)
    }
    
    @Test("A failed restore at launch shows a toast and waits for the other accounts to restore")
    mutating func failedRestoration() {
        // Given an account that's still restoring.
        setupCoordinator(userIDs: ["@bob:matrix.org"], restoringUserIDs: ["@bob:matrix.org"])
        
        // When another account fails to restore.
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: .failedRestoringSession))
        
        // Then the failure is shown without leaving the launch screen.
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == "Failed logging in")
        #expect(navigationRootCoordinator.rootCoordinator == nil)
    }
    
    @Test("Authentication is shown once every account has failed to restore at launch")
    mutating func lastFailedRestoration() {
        // Given no accounts left to restore.
        setupCoordinator(userIDs: [])
        
        // When the last account fails to restore.
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: .failedRestoringSession))
        
        // Then authentication is shown along with the failure.
        #expect(navigationRootCoordinator.rootCoordinator is NavigationStackCoordinator)
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == "Failed logging in")
    }
    
    @Test("Launching with a route for another account waits for that account to restore, then shows it with the route")
    mutating func launchWithRouteForAnotherAccount() async throws {
        // Given a route for Bob received at launch.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"], restoringUserIDs: ["@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        
        // When Alice, the active account, restores first.
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        
        // Then her flow isn't shown.
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        
        // When Bob restores.
        simulateRestoredSession(userID: "@bob:matrix.org")
        
        // Then Bob is selected and his flow opens the route.
        #expect(userSessionManager.activeSession?.clientProxy.userID == "@bob:matrix.org")
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("A route at launch for an account that isn't signed in doesn't hold up the active account's flow")
    mutating func launchWithRouteForUnknownAccount() {
        // Given a route at launch for Carol, who isn't signed in.
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@carol:matrix.org", awaitsRoom: false, animated: false)
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        
        // When Alice, the active account, restores.
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        
        // Then her flow is shown without switching accounts.
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
    }
    
    @Test("A share at launch suggested for an account that isn't signed in asks which room to share to instead")
    mutating func launchShareForUnknownAccount() throws {
        // Given a share at launch suggested for Carol, who isn't signed in.
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: roomID, userID: "@carol:matrix.org", text: "Hello")),
                                           userID: "@carol:matrix.org",
                                           awaitsRoom: false,
                                           animated: false)
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        
        // When Alice, the active account, restores.
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        
        // Then her flow is shown with the share sheet above it, as the suggested room can't be used.
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
    }
    
    @Test("Launch falls back to the active account when the pending route's account fails to restore")
    mutating func launchWithRouteForFailedRestoration() {
        // Given a route for Bob at launch, with Alice restored.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"], restoringUserIDs: ["@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        
        // When Bob fails to restore.
        userSessionManager.userIDs = ["@alice:matrix.org"]
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@bob:matrix.org", error: .failedRestoringSession))
        
        // Then Alice's flow is shown.
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
    }
    
    // MARK: Account removal
    
    @Test("Removing the shown account switches to the next account's flow")
    mutating func shownAccountRemoval() async throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        let bob = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: "@bob:matrix.org"))))
        userSessionManager.activeSession = bob
        userSessionManager.sessionsPublisher = .init([bob])
        let deferred = deferFulfillment(rootFlowCoordinator.actionsPublisher) { action in
            guard case .closeSecondaryWindows = action else { return false }
            return true
        }
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: nil))
        try await deferred.fulfill()
        
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        #expect(remoteLogoutScreenCoordinator == nil)
    }
    
    @Test("The server logging out the shown account tells the user, while waiting for another account to restore")
    mutating func shownAccountRemoteLogoutWhileRestoring() {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        userSessionManager.activeSession = nil
        userSessionManager.userIDs = ["@bob:matrix.org"]
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: .remoteLogout(.init(userProfile: .mockAlice, unreadCount: 0, mediaProvider: MediaProviderMock(.init())))))
        
        #expect(navigationRootCoordinator.rootCoordinator === aliceRootCoordinator)
        #expect(remoteLogoutScreenCoordinator != nil)
    }
    
    @Test("The server logging out an account that isn't shown tells the user, leaving the shown account in place")
    mutating func backgroundAccountRemoteLogout() {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let rootCoordinator = navigationRootCoordinator.rootCoordinator
        
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@bob:matrix.org", error: .remoteLogout(.init(userProfile: .mockBob, unreadCount: 0, mediaProvider: MediaProviderMock(.init())))))
        
        #expect(navigationRootCoordinator.rootCoordinator === rootCoordinator)
        #expect(remoteLogoutScreenCoordinator != nil)
    }
    
    // MARK: Authentication
    
    @Test("Starting authentication from a user session flow closes its secondary windows")
    mutating func authenticationFromUserSession() async throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        
        let deferred = deferFulfillment(rootFlowCoordinator.actionsPublisher) { action in
            guard case .closeSecondaryWindows = action else { return false }
            return true
        }
        rootFlowCoordinator.handleAppRoute(.authentication, animated: false)
        try await deferred.fulfill()
        
        #expect(navigationRootCoordinator.rootCoordinator is NavigationStackCoordinator)
    }
    
    // MARK: Account provisioning links
    
    @Test("A provisioning link adds an account when one already exists", arguments: [nil, "mxid:@carol:matrix.org", "carol@example.com"])
    mutating func provisioningLinkForNewAccount(loginHint: String?) {
        // Given a flow showing Alice's session, with a session for Bob also available.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        
        // When a provisioning link is received that doesn't match either account.
        rootFlowCoordinator.handleAppRoute(.mockProvisioningLink(loginHint: loginHint), animated: false)
        
        // Then the authentication flow is shown to add an account.
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
        #expect(authenticationStartScreenCoordinator != nil)
    }
    
    @Test("Launching with a provisioning link adds an account once the active account restores")
    mutating func launchWithProvisioningLinkForNewAccount() {
        // Given a flow with a provisioning link for Carol and a session for Alice.
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.mockProvisioningLink(loginHint: "mxid:@carol:matrix.org"), animated: false)
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        
        // When Alice restores.
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        
        // Then the authentication flow is shown to add an account.
        #expect(authenticationStartScreenCoordinator != nil)
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
    }
    
    @Test("A provisioning link for the shown account leaves it in place")
    mutating func provisioningLinkForShownAccount() {
        // Given a flow showing Alice's session, with a session for Bob also available.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        #expect(aliceRootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        
        // When a provisioning link for Alice is received.
        rootFlowCoordinator.handleAppRoute(.mockProvisioningLink(loginHint: "mxid:@alice:matrix.org"), animated: false)
        
        // Then Alice's session is still shown.
        #expect(!userSessionManager.selectAccountUserIDAnimatedCalled)
        #expect(navigationRootCoordinator.rootCoordinator === aliceRootCoordinator)
    }
    
    @Test("A provisioning link for another existing account switches to it", arguments: ["mxid:@bob:matrix.org", "@bob:matrix.org"])
    mutating func provisioningLinkForOtherAccount(loginHint: String) {
        // Given a flow showing Alice's session, with a session for Bob also available.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        #expect(aliceRootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        
        // When a provisioning link for Bob is received.
        rootFlowCoordinator.handleAppRoute(.mockProvisioningLink(loginHint: loginHint), animated: false)
        
        // Then Bob's session is shown.
        #expect(userSessionManager.activeSession?.clientProxy.userID == "@bob:matrix.org")
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
    }
    
    @Test("Launching with a provisioning link for another existing account shows that account once it restores")
    mutating func launchWithProvisioningLinkForOtherAccount() {
        // Given a flow with a provisioning link for Bob, a session for Alice and Bob's session still restoring.
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"], restoringUserIDs: ["@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.mockProvisioningLink(loginHint: "mxid:@bob:matrix.org"), animated: false)
        
        // When Alice restores.
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        
        // Then Alice's session isn't shown.
        #expect(navigationRootCoordinator.rootCoordinator == nil)
        
        // When Bob restores.
        simulateRestoredSession(userID: "@bob:matrix.org")
        
        // Then Bob's session is shown.
        #expect(userSessionManager.activeSession?.clientProxy.userID == "@bob:matrix.org")
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
    }
    
    // MARK: Account selection
    
    @Test("Selecting an account during authentication leaves it in place")
    mutating func accountSelectionDuringAuthentication() {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.authentication, animated: false)
        let authenticationRootCoordinator = navigationRootCoordinator.rootCoordinator
        #expect(authenticationRootCoordinator is NavigationStackCoordinator)
        
        userSessionManagerCallbacks.send(.didSelectAccount(userID: "@alice:matrix.org", animated: false))
        
        #expect(navigationRootCoordinator.rootCoordinator === authenticationRootCoordinator)
    }
    
    // MARK: Calls
    
    @Test("The call route asks for the call as the route's account, when it's signed in")
    mutating func callRoute() {
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        
        rootFlowCoordinator.handleAppRoute(.call(roomID: roomID, isVoiceCall: false, answeredFromCallKit: true), userID: "@carol:matrix.org", awaitsRoom: false, animated: false)
        #expect(!elementCallManager.requestCallUserIDRoomIDIsVoiceCallAnsweredFromCallKitCalled)
        
        rootFlowCoordinator.handleAppRoute(.call(roomID: roomID, isVoiceCall: false, answeredFromCallKit: true), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        #expect(elementCallManager.requestCallUserIDRoomIDIsVoiceCallAnsweredFromCallKitReceivedArguments?.userID == "@bob:matrix.org")
    }
    
    @Test("Another account's call shows above the shown account's screens, with its own session")
    mutating func callForAnotherAccount() async throws {
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let bobCallService = try #require(userSessionManager.session(for: "@bob:matrix.org")?.elementCallService as? ElementCallServiceMock)
        
        await waitForConfirmation { confirmation in
            bobCallService.setupCallSessionRoomIDRoomDisplayNameIsVideoKindClosure = { _, _, _, _ in confirmation() }
            callManagerActions.send(.mockWebCall(userID: "@bob:matrix.org", roomID: roomID))
        }
        
        #expect(navigationRootCoordinator.overlayCoordinator is CallScreenCoordinator)
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
    }
    
    @Test("A call stays on screen when the shown account changes")
    mutating func callDuringAccountChange() throws {
        setupCoordinator(userIDs: ["@alice:matrix.org", "@bob:matrix.org"])
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        callManagerActions.send(.mockWebCall(userID: "@bob:matrix.org", roomID: roomID))
        let callScreen = try #require(navigationRootCoordinator.overlayCoordinator as? CallScreenCoordinator)
        
        userSessionManager.activeSession = userSessionManager.session(for: "@bob:matrix.org")
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: nil))
        
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        #expect(navigationRootCoordinator.overlayCoordinator === callScreen)
    }
    
    @Test("Presenting another call replaces the call screen, whose call hangs up")
    mutating func replaceCall() throws {
        setupCoordinator()
        let aliceCallService = try #require(userSessionManager.session(for: "@alice:matrix.org")?.elementCallService as? ElementCallServiceMock)
        callManagerActions.send(.mockWebCall(userID: "@alice:matrix.org", roomID: "1"))
        let firstCallScreen = try #require(navigationRootCoordinator.overlayCoordinator as? CallScreenCoordinator)
        
        callManagerActions.send(.mockWebCall(userID: "@alice:matrix.org", roomID: "2"))
        
        let secondCallScreen = try #require(navigationRootCoordinator.overlayCoordinator as? CallScreenCoordinator)
        #expect(secondCallScreen !== firstCallScreen)
        #expect(aliceCallService.tearDownCallSessionRoomIDReceivedInvocations.contains("1"))
    }
    
    @Test("Dismissing the call, or minimising it without picture in picture, takes its screen off the overlay", arguments: [false, true])
    mutating func callScreenRemoval(isMinimizing: Bool) {
        setupCoordinator()
        callManagerActions.send(.mockWebCall(userID: "@alice:matrix.org", roomID: roomID))
        #expect(navigationRootCoordinator.overlayCoordinator is CallScreenCoordinator)
        
        callManagerActions.send(.callScreen(isMinimizing ? .minimize : .dismiss))
        
        #expect(navigationRootCoordinator.overlayCoordinator == nil)
    }
    
    @Test("A room covered by a full screen call doesn't count as displayed")
    mutating func roomScreenBehindCall() async throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect(rootFlowCoordinator.isDisplayingRoomScreen(withRoomID: roomID))
        
        callManagerActions.send(.mockWebCall(userID: "@alice:matrix.org", roomID: roomID))
        #expect(!rootFlowCoordinator.isDisplayingRoomScreen(withRoomID: roomID))
        
        callManagerActions.send(.callScreen(.dismiss))
        #expect(rootFlowCoordinator.isDisplayingRoomScreen(withRoomID: roomID))
    }
    
    @Test("A route handed to the shown account's screens minimises a full screen call")
    mutating func routeDuringCall() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceCallService = try #require(userSessionManager.session(for: "@alice:matrix.org")?.elementCallService as? ElementCallServiceMock)
        callManagerActions.send(.mockWebCall(userID: "@alice:matrix.org", roomID: roomID))
        
        rootFlowCoordinator.handleAppRoute(.search, userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        #expect(!aliceCallService.minimizeCallCalled)
        
        rootFlowCoordinator.handleAppRoute(.search, userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        #expect(aliceCallService.minimizeCallCalled)
    }
    
    // MARK: Sharing
    
    @Test("Sharing without a room asks which room to share to, above the shown account's screens")
    mutating func shareWithoutRoom() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
        #expect(chatsSplitCoordinator?.sheetCoordinator == nil)
    }
    
    @Test("Sharing while Settings is open closes Settings and shows the share sheet")
    mutating func shareWhileSettingsOpen() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.settings, animated: false)
        let tabCoordinator = try #require(navigationRootCoordinator.rootCoordinator as? NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
        #expect((tabCoordinator.sheetCoordinator as? NavigationStackCoordinator)?.rootCoordinator is SettingsScreenCoordinator)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        #expect(tabCoordinator.sheetCoordinator == nil)
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
    }
    
    @Test("Sharing with a room open closes the room and shows the share sheet")
    mutating func shareWithRoomOpen() async throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        #expect(splitCoordinator.detailCoordinator == nil)
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
    }
    
    @Test("The share sheet stays open as long as there are accounts to select rooms from")
    mutating func selectAccountWithShareSheet() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        let shareSheet = try #require(navigationRootCoordinator.sheetCoordinator)
        
        userSessionManagerCallbacks.send(.didSelectAccount(userID: "@alice:matrix.org", animated: false))
        
        #expect(navigationRootCoordinator.sheetCoordinator === shareSheet)
    }
    
    @Test("The share sheet closes once there are no accounts left")
    mutating func removeAccountWithShareSheet() {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        #expect(navigationRootCoordinator.sheetCoordinator != nil)
        
        userSessionManager.activeSession = nil
        userSessionManager.userIDs = []
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: nil))
        
        #expect(navigationRootCoordinator.sheetCoordinator == nil)
        #expect(navigationRootCoordinator.rootCoordinator is NavigationStackCoordinator)
    }
    
    @Test("A route handed to the shown account's screens closes the share sheet")
    mutating func routeClosesShareSheet() async throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        #expect(navigationRootCoordinator.sheetCoordinator != nil)
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        #expect(navigationRootCoordinator.sheetCoordinator == nil)
        
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferredRoom = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferredRoom.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("Sharing again beneath a remote logout replaces the share sheet")
    mutating func shareAgainBeneathRemoteLogout() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        let shareSheet = try #require(navigationRootCoordinator.sheetCoordinator)
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@bob:matrix.org", error: .remoteLogout(.init(userProfile: .mockBob, unreadCount: 0, mediaProvider: MediaProviderMock(.init())))))
        #expect(remoteLogoutScreenCoordinator != nil)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "More text")), animated: false)
        
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator !== shareSheet)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
    }
    
    // MARK: Session verification
    
    @Test("A route is dropped while a verification is in progress")
    mutating func routeDuringVerification() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        sessionVerificationActions.send(.mockDevice)
        let verificationScreen = try #require(sessionVerificationScreenCoordinator)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        #expect(sessionVerificationScreenCoordinator === verificationScreen)
    }
    
    @Test("Routes are handled again once the verification sheet is gone")
    mutating func routeAfterVerification() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        sessionVerificationActions.send(.mockDevice)
        #expect(sessionVerificationScreenCoordinator != nil)
        
        // Finishing the verification dismisses its sheet.
        navigationRootCoordinator.setSheetCoordinator(nil)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
    }
    
    @Test("Removing the account being verified closes its verification")
    mutating func removeVerifyingAccount() {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let rootCoordinator = navigationRootCoordinator.rootCoordinator
        sessionVerificationActions.send(.mockDevice)
        #expect(sessionVerificationScreenCoordinator != nil)
        
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@bob:matrix.org", error: nil))
        
        #expect(navigationRootCoordinator.sheetCoordinator == nil)
        #expect(navigationRootCoordinator.rootCoordinator === rootCoordinator)
    }
    
    @Test("Removing the shown account keeps another account's verification open")
    mutating func removeShownAccountDuringVerification() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        sessionVerificationActions.send(.mockDevice)
        let verificationScreen = try #require(sessionVerificationScreenCoordinator)
        
        let bob = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: "@bob:matrix.org"))))
        userSessionManager.activeSession = bob
        userSessionManager.sessionsPublisher = .init([bob])
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: nil))
        
        #expect(sessionVerificationScreenCoordinator === verificationScreen)
    }
    
    @Test("A route is dropped while a verification is in progress beneath a remote logout")
    mutating func routeDuringVerificationBeneathRemoteLogout() throws {
        setupCoordinator()
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        sessionVerificationActions.send(.mockDevice)
        let verificationScreen = try #require(sessionVerificationScreenCoordinator)
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@charlie:matrix.org", error: .remoteLogout(.init(userProfile: .mockCharlie, unreadCount: 0, mediaProvider: MediaProviderMock(.init())))))
        #expect(remoteLogoutScreenCoordinator != nil)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        #expect(sessionVerificationScreenCoordinator === verificationScreen)
    }
    
    // MARK: - Helpers
    
    /// Builds the coordinator with the given accounts signed in, most recently selected first.
    ///
    /// Every account has a live session unless it's still restoring. The first account is the active one,
    /// though it has no active session while it's restoring.
    private mutating func setupCoordinator(userIDs: [String] = ["@alice:matrix.org"], restoringUserIDs: [String] = [], joinedUserIDs: [String] = []) {
        roomJoinedMemberIDs = joinedUserIDs
        let sessions = userIDs.filter { !restoringUserIDs.contains($0) }.map { makeUserSession(userID: $0) }
        let sessionsByUserID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.clientProxy.userID, $0) })
        sessionsSubject = .init(sessions)
        
        let userSessionManager = UserSessionManagerMock(.init(sessions: sessions,
                                                              callbacksPublisher: userSessionManagerCallbacks.eraseToAnyPublisher()))
        userSessionManager.userIDs = userIDs
        userSessionManager.sessionsPublisher = sessionsSubject.asCurrentValuePublisher()
        userSessionManager.activeSession = userIDs.first.flatMap { sessionsByUserID[$0] }
        userSessionManager.sessionForClosure = { userID in sessionsByUserID[userID] }
        // Selecting an account switches the active session and tells the root about it, like the real manager does.
        userSessionManager.selectAccountUserIDAnimatedClosure = { [weak userSessionManager, userSessionManagerCallbacks] userID, animated in
            guard let userSessionManager, userID != userSessionManager.activeSession?.clientProxy.userID else { return }
            userSessionManager.activeSession = userSessionManager.session(for: userID)
            userSessionManagerCallbacks.send(.didSelectAccount(userID: userID, animated: animated))
        }
        self.userSessionManager = userSessionManager
        
        elementCallManager = ElementCallManagerMock(.init(actionsPublisher: callManagerActions.eraseToAnyPublisher()))
        let appMediator = AppMediatorMock(.init())
        (appMediator.windowManager as? WindowManagerMock)?.mainWindow = UIWindow()
        let appSettings = AppSettings.volatile()
        appSettings.multiAccountEnabled = true
        
        rootFlowCoordinator = RootFlowCoordinator(navigationRootCoordinator: navigationRootCoordinator,
                                                  userSessionManager: userSessionManager,
                                                  elementCallManager: elementCallManager,
                                                  sessionVerificationManager: SessionVerificationManagerMock(.init(actionsPublisher: sessionVerificationActions.eraseToAnyPublisher())),
                                                  appLockService: AppLockServiceMock(),
                                                  bugReportService: BugReportServiceMock(.init()),
                                                  appMediator: appMediator,
                                                  appSettings: appSettings,
                                                  appHooks: AppHooks(),
                                                  analyticsService: AnalyticsServiceMock(.init()),
                                                  userIndicatorController: userIndicatorController,
                                                  targetContext: targetContext)
    }
    
    private func makeUserSession(userID: String) -> UserSessionProtocol {
        let overrides = ClientProxyMockConfiguration.Overrides()
        overrides.joinedRoomIDs = roomJoinedMemberIDs.contains(userID) ? [roomID] : []
        let clientProxy = ClientProxyMock(.init(userID: userID,
                                                deviceID: "\(userID)-device-id",
                                                roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded([RoomSummary].mockRooms + .mockInvites))),
                                                overrides: overrides))
        clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.invited())
        return UserSessionMock(.init(clientProxy: clientProxy))
    }
    
    /// Gives a restoring account a live session, then reports it restored like the manager does.
    private func simulateRestoredSession(userID: String) {
        let userSession = makeUserSession(userID: userID)
        let sessionFor = userSessionManager.sessionForClosure
        userSessionManager.sessionForClosure = { $0 == userID ? userSession : sessionFor?($0) }
        if userSessionManager.userIDs.first == userID {
            userSessionManager.activeSession = userSession
        }
        
        sessionsSubject.send(sessionsSubject.value + [userSession])
        userSessionManagerCallbacks.send(.didRestoreSession(userID: userID))
    }
}

private extension AppRoute {
    /// A provisioning link for matrix.org with the given login hint.
    static func mockProvisioningLink(loginHint: String?) -> Self {
        .accountProvisioningLink(.init(accountProvider: "matrix.org", loginHint: loginHint))
    }
}

private extension ElementCallManagerAction {
    /// A request to present a web call screen for the given account and room.
    static func mockWebCall(userID: String, roomID: String) -> Self {
        .callScreen(.present(userID: userID, kind: .webView(.mock(roomID: roomID))))
    }
}

private extension SessionVerificationManagerAction {
    /// A verification request to Bob from his other device.
    static var mockDevice: Self {
        let bobClientProxy = ClientProxyMock(.init(userID: "@bob:matrix.org", deviceID: "bob-device-id"))
        bobClientProxy.sessionVerificationController = SessionVerificationControllerProxyMock.configureMock()
        let details = SessionVerificationRequestDetails(senderProfile: UserProfile(userID: "@bob:matrix.org"),
                                                        flowID: "flow-id",
                                                        deviceID: "device-id",
                                                        deviceDisplayName: nil,
                                                        firstSeenDate: .now)
        return .receivedRequest(.init(userSession: UserSessionMock(.init(clientProxy: bobClientProxy)),
                                      kind: .fromOwnDevice(details)))
    }
}

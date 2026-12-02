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
    private let userSessionManager: UserSessionManagerMock
    private let userSessionManagerCallbacks = PassthroughSubject<UserSessionManagerCallback, Never>()
    private let targetContext = Target.Context.mock
    private let userIndicatorController = UserIndicatorControllerMock()
    private let clientProxy: ClientProxyMock
    private let elementCallManager: ElementCallManagerMock
    private let callManagerActions = PassthroughSubject<ElementCallManagerAction, Never>()
    private let sessionVerificationActions = PassthroughSubject<SessionVerificationManagerAction, Never>()
    private let roomID = "1"
    private let inviteRoomID = "someAwesomeRoomId1"
    
    private let rootFlowCoordinator: RootFlowCoordinator
    
    init() {
        clientProxy = ClientProxyMock(.init(userID: "@alice:matrix.org",
                                            deviceID: "alice-device-id",
                                            roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded([RoomSummary].mockRooms + .mockInvites)))))
        clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.invited())
        
        let userSession = UserSessionMock(.init(clientProxy: clientProxy))
        userSessionManager = UserSessionManagerMock(.init(sessions: [userSession],
                                                          callbacksPublisher: userSessionManagerCallbacks.eraseToAnyPublisher()))
        userSessionManager.sessionForClosure = { userID in userID == "@alice:matrix.org" ? userSession : nil }
        
        elementCallManager = ElementCallManagerMock(.init(actionsPublisher: callManagerActions.eraseToAnyPublisher()))
        let appMediator = AppMediatorMock(.init())
        (appMediator.windowManager as? WindowManagerMock)?.mainWindow = UIWindow()
        
        rootFlowCoordinator = RootFlowCoordinator(navigationRootCoordinator: navigationRootCoordinator,
                                                  userSessionManager: userSessionManager,
                                                  elementCallManager: elementCallManager,
                                                  sessionVerificationManager: SessionVerificationManagerMock(.init(actionsPublisher: sessionVerificationActions.eraseToAnyPublisher())),
                                                  appLockService: AppLockServiceMock(),
                                                  bugReportService: BugReportServiceMock(.init()),
                                                  appMediator: appMediator,
                                                  appSettings: .volatile(),
                                                  appHooks: AppHooks(),
                                                  analyticsService: AnalyticsServiceMock(.init()),
                                                  userIndicatorController: userIndicatorController,
                                                  targetContext: targetContext)
    }
    
    // MARK: Pending routes
    
    @Test("A route received before the user session flow starts is opened once it does")
    func pendingRoute() async throws {
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("A pending invite only waits for its room to sync once the user session flow starts")
    func pendingInvite() {
        rootFlowCoordinator.handleAppRoute(.room(roomID: inviteRoomID, via: []), userID: "@alice:matrix.org", awaitsRoom: true, animated: false)
        #expect(clientProxy.roomsToAwait.isEmpty)
        
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        #expect(clientProxy.roomsToAwait == [inviteRoomID])
    }
    
    // MARK: Routes for another account
    
    @Test("A route for another signed-in account switches to that account, then opens there")
    func routeForOtherAccount() async throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        _ = addBob()
        switchAccountsOnSelection()
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        
        #expect(userSessionManager.selectAccountUserIDReceivedUserID == "@bob:matrix.org")
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect((splitCoordinator.detailCoordinator as? NavigationStackCoordinator)?.rootCoordinator is RoomScreenCoordinator)
    }
    
    @Test("A route for another account waits for its room on that account")
    func inviteForOtherAccount() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        _ = addBob()
        switchAccountsOnSelection()
        let bobClientProxy = try #require(userSessionManager.session(for: "@bob:matrix.org")?.clientProxy as? ClientProxyMock)
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: inviteRoomID, via: []), userID: "@bob:matrix.org", awaitsRoom: true, animated: false)
        
        #expect(bobClientProxy.roomsToAwait == [inviteRoomID])
        #expect(clientProxy.roomsToAwait.isEmpty)
    }
    
    @Test("A route for an account whose session isn't live is dropped")
    func routeForAccountNotLive() async throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let rootCoordinator = navigationRootCoordinator.rootCoordinator
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        
        #expect(userSessionManager.selectAccountUserIDCallsCount == 0)
        #expect(navigationRootCoordinator.rootCoordinator === rootCoordinator)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFailure(splitCoordinator.observe(\.detailRootCoordinatorID), timeout: .seconds(1)) { $0 != nil }
        try await deferred.fulfill()
    }
    
    @Test("A route for another account is dropped while a verification is in progress")
    func otherAccountRouteDuringVerification() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        _ = addBob()
        sessionVerificationActions.send(.mockDevice)
        let verificationScreen = try #require(sessionVerificationScreenCoordinator)
        
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        
        #expect(userSessionManager.selectAccountUserIDCallsCount == 0)
        #expect(sessionVerificationScreenCoordinator === verificationScreen)
    }
    
    // MARK: Routes while a flow is shown
    
    @Test("A route that needs a session is ignored when not signed in")
    func routeDuringAuthentication() async throws {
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
    func activeSessionRestoration() {
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@alice:matrix.org"))
        
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
    }
    
    @Test("Restoring an account that isn't active shows nothing")
    func inactiveSessionRestoration() {
        userSessionManagerCallbacks.send(.didRestoreSession(userID: "@bob:matrix.org"))
        
        #expect(navigationRootCoordinator.rootCoordinator == nil)
    }
    
    @Test("A failed restore at launch shows a toast and waits for the other accounts to restore")
    func failedRestoration() {
        // Given an account that's still restoring.
        userSessionManager.activeSession = nil
        userSessionManager.userIDs = ["@bob:matrix.org"]
        
        // When another account fails to restore.
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: .failedRestoringSession))
        
        // Then the failure is shown without leaving the launch screen.
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == "Failed logging in")
        #expect(navigationRootCoordinator.rootCoordinator == nil)
    }
    
    @Test("Authentication is shown once every account has failed to restore at launch")
    func lastFailedRestoration() {
        // Given no accounts left to restore.
        userSessionManager.activeSession = nil
        userSessionManager.userIDs = []
        
        // When the last account fails to restore.
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: .failedRestoringSession))
        
        // Then authentication is shown along with the failure.
        #expect(navigationRootCoordinator.rootCoordinator is NavigationStackCoordinator)
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == "Failed logging in")
    }
    
    // MARK: Account removal
    
    @Test("Removing the shown account switches to the next account's flow")
    func shownAccountRemoval() async throws {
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
    func shownAccountRemoteLogoutWhileRestoring() {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        
        userSessionManager.activeSession = nil
        userSessionManager.userIDs = ["@bob:matrix.org"]
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: .remoteLogout(.init(userProfile: .mockAlice, unreadCount: 0, mediaProvider: MediaProviderMock(.init())))))
        
        #expect(navigationRootCoordinator.rootCoordinator === aliceRootCoordinator)
        #expect(remoteLogoutScreenCoordinator != nil)
    }
    
    @Test("The server logging out an account that isn't shown tells the user, leaving the shown account in place")
    func backgroundAccountRemoteLogout() {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let rootCoordinator = navigationRootCoordinator.rootCoordinator
        
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@bob:matrix.org", error: .remoteLogout(.init(userProfile: .mockBob, unreadCount: 0, mediaProvider: MediaProviderMock(.init())))))
        
        #expect(navigationRootCoordinator.rootCoordinator === rootCoordinator)
        #expect(remoteLogoutScreenCoordinator != nil)
    }
    
    // MARK: Authentication
    
    @Test("Starting authentication from a user session flow closes its secondary windows")
    func authenticationFromUserSession() async throws {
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
    
    // MARK: Account selection
    
    @Test("Selecting an account during authentication leaves it in place")
    func accountSelectionDuringAuthentication() {
        rootFlowCoordinator.handleAppRoute(.authentication, animated: false)
        let authenticationRootCoordinator = navigationRootCoordinator.rootCoordinator
        #expect(authenticationRootCoordinator is NavigationStackCoordinator)
        
        userSessionManagerCallbacks.send(.didSelectAccount(userID: "@alice:matrix.org"))
        
        #expect(navigationRootCoordinator.rootCoordinator === authenticationRootCoordinator)
    }
    
    // MARK: Calls
    
    @Test("The call route asks for the call as the route's account, when it's signed in")
    func callRoute() {
        userSessionManager.userIDs = ["@alice:matrix.org", "@bob:matrix.org"]
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        
        rootFlowCoordinator.handleAppRoute(.call(roomID: roomID, isVoiceCall: false, answeredFromCallKit: true), userID: "@carol:matrix.org", awaitsRoom: false, animated: false)
        #expect(!elementCallManager.requestCallUserIDRoomIDIsVoiceCallAnsweredFromCallKitCalled)
        
        rootFlowCoordinator.handleAppRoute(.call(roomID: roomID, isVoiceCall: false, answeredFromCallKit: true), userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        #expect(elementCallManager.requestCallUserIDRoomIDIsVoiceCallAnsweredFromCallKitReceivedArguments?.userID == "@bob:matrix.org")
    }
    
    @Test("Another account's call shows above the shown account's screens, with its own session")
    func callForAnotherAccount() async {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let bobCallService = addBob()
        
        await waitForConfirmation { confirmation in
            bobCallService.setupCallSessionRoomIDRoomDisplayNameIsVideoKindClosure = { _, _, _, _ in confirmation() }
            presentWebCall(userID: "@bob:matrix.org", roomID: roomID)
        }
        
        #expect(navigationRootCoordinator.overlayCoordinator is CallScreenCoordinator)
        #expect(navigationRootCoordinator.rootCoordinator is NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>)
    }
    
    @Test("A call stays on screen when the shown account changes")
    func callDuringAccountChange() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceRootCoordinator = navigationRootCoordinator.rootCoordinator
        _ = addBob()
        presentWebCall(userID: "@bob:matrix.org", roomID: roomID)
        let callScreen = try #require(navigationRootCoordinator.overlayCoordinator as? CallScreenCoordinator)
        
        userSessionManager.activeSession = userSessionManager.session(for: "@bob:matrix.org")
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@alice:matrix.org", error: nil))
        
        #expect(navigationRootCoordinator.rootCoordinator !== aliceRootCoordinator)
        #expect(navigationRootCoordinator.overlayCoordinator === callScreen)
    }
    
    @Test("Presenting another call replaces the call screen, whose call hangs up")
    func replaceCall() throws {
        let aliceCallService = try #require(userSessionManager.session(for: "@alice:matrix.org")?.elementCallService as? ElementCallServiceMock)
        presentWebCall(userID: "@alice:matrix.org", roomID: "1")
        let firstCallScreen = try #require(navigationRootCoordinator.overlayCoordinator as? CallScreenCoordinator)
        
        presentWebCall(userID: "@alice:matrix.org", roomID: "2")
        
        let secondCallScreen = try #require(navigationRootCoordinator.overlayCoordinator as? CallScreenCoordinator)
        #expect(secondCallScreen !== firstCallScreen)
        #expect(aliceCallService.tearDownCallSessionRoomIDReceivedInvocations.contains("1"))
    }
    
    @Test("Dismissing the call, or minimising it without picture in picture, takes its screen off the overlay", arguments: [false, true])
    func callScreenRemoval(isMinimizing: Bool) {
        presentWebCall(userID: "@alice:matrix.org", roomID: roomID)
        #expect(navigationRootCoordinator.overlayCoordinator is CallScreenCoordinator)
        
        callManagerActions.send(.callScreen(isMinimizing ? .minimize : .dismiss))
        
        #expect(navigationRootCoordinator.overlayCoordinator == nil)
    }
    
    @Test("A room covered by a full screen call doesn't count as displayed")
    func roomScreenBehindCall() async throws {
        rootFlowCoordinator.handleAppRoute(.room(roomID: roomID, via: []), userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let splitCoordinator = try #require(chatsSplitCoordinator)
        let deferred = deferFulfillment(splitCoordinator.observe(\.detailRootCoordinatorID)) { $0 != nil }
        try await deferred.fulfill()
        #expect(rootFlowCoordinator.isDisplayingRoomScreen(withRoomID: roomID))
        
        presentWebCall(userID: "@alice:matrix.org", roomID: roomID)
        #expect(!rootFlowCoordinator.isDisplayingRoomScreen(withRoomID: roomID))
        
        callManagerActions.send(.callScreen(.dismiss))
        #expect(rootFlowCoordinator.isDisplayingRoomScreen(withRoomID: roomID))
    }
    
    @Test("A route handed to the shown account's screens minimises a full screen call")
    func routeDuringCall() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let aliceCallService = try #require(userSessionManager.session(for: "@alice:matrix.org")?.elementCallService as? ElementCallServiceMock)
        presentWebCall(userID: "@alice:matrix.org", roomID: roomID)
        
        rootFlowCoordinator.handleAppRoute(.search, userID: "@bob:matrix.org", awaitsRoom: false, animated: false)
        #expect(!aliceCallService.minimizeCallCalled)
        
        rootFlowCoordinator.handleAppRoute(.search, userID: "@alice:matrix.org", awaitsRoom: false, animated: false)
        #expect(aliceCallService.minimizeCallCalled)
    }
    
    // MARK: Sharing
    
    @Test("Sharing without a room asks which room to share to, above the shown account's screens")
    func shareWithoutRoom() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        let stackCoordinator = try #require(navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator)
        #expect(stackCoordinator.rootCoordinator is RoomSelectionScreenCoordinator)
        #expect(chatsSplitCoordinator?.sheetCoordinator == nil)
    }
    
    @Test("Sharing while Settings is open closes Settings and shows the share sheet")
    func shareWhileSettingsOpen() throws {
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
    func shareWithRoomOpen() async throws {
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
    func selectAccountWithShareSheet() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        let shareSheet = try #require(navigationRootCoordinator.sheetCoordinator)
        
        userSessionManagerCallbacks.send(.didSelectAccount(userID: "@alice:matrix.org"))
        
        #expect(navigationRootCoordinator.sheetCoordinator === shareSheet)
    }
    
    @Test("The share sheet closes once there are no accounts left")
    func removeAccountWithShareSheet() {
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
    func routeClosesShareSheet() async throws {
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
    func shareAgainBeneathRemoteLogout() throws {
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
    func routeDuringVerification() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        sessionVerificationActions.send(.mockDevice)
        let verificationScreen = try #require(sessionVerificationScreenCoordinator)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        #expect(sessionVerificationScreenCoordinator === verificationScreen)
    }
    
    @Test("Routes are handled again once the verification sheet is gone")
    func routeAfterVerification() throws {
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
    func removeVerifyingAccount() {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        let rootCoordinator = navigationRootCoordinator.rootCoordinator
        sessionVerificationActions.send(.mockDevice)
        #expect(sessionVerificationScreenCoordinator != nil)
        
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@bob:matrix.org", error: nil))
        
        #expect(navigationRootCoordinator.sheetCoordinator == nil)
        #expect(navigationRootCoordinator.rootCoordinator === rootCoordinator)
    }
    
    @Test("Removing the shown account keeps another account's verification open")
    func removeShownAccountDuringVerification() throws {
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
    func routeDuringVerificationBeneathRemoteLogout() throws {
        rootFlowCoordinator.handleAppRoute(.roomList, animated: false)
        sessionVerificationActions.send(.mockDevice)
        let verificationScreen = try #require(sessionVerificationScreenCoordinator)
        userSessionManagerCallbacks.send(.didRemoveAccount(userID: "@charlie:matrix.org", error: .remoteLogout(.init(userProfile: .mockCharlie, unreadCount: 0, mediaProvider: MediaProviderMock(.init())))))
        #expect(remoteLogoutScreenCoordinator != nil)
        
        rootFlowCoordinator.handleAppRoute(.share(.text(roomID: nil, text: "Important text")), animated: false)
        
        #expect(sessionVerificationScreenCoordinator === verificationScreen)
    }
    
    // MARK: - Helpers
    
    /// Signs Bob in alongside Alice, with the same rooms, returning his call service.
    private func addBob() -> ElementCallServiceMock {
        let bobClientProxy = ClientProxyMock(.init(userID: "@bob:matrix.org",
                                                   deviceID: "bob-device-id",
                                                   roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded([RoomSummary].mockRooms + .mockInvites)))))
        bobClientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.invited())
        let bobCallService = ElementCallServiceMock(.init(userID: "@bob:matrix.org"))
        let bob = UserSessionMock(.init(clientProxy: bobClientProxy, elementCallService: bobCallService))
        let alice = userSessionManager.session(for: "@alice:matrix.org")
        userSessionManager.sessionForClosure = { userID in
            switch userID {
            case "@alice:matrix.org": alice
            case "@bob:matrix.org": bob
            default: nil
            }
        }
        return bobCallService
    }
    
    /// Makes selecting an account switch the active session and tell the root about it, like the real manager does.
    private func switchAccountsOnSelection() {
        userSessionManager.selectAccountUserIDClosure = { [userSessionManager, userSessionManagerCallbacks] userID in
            guard userID != userSessionManager.activeSession?.clientProxy.userID else { return }
            userSessionManager.activeSession = userSessionManager.session(for: userID)
            userSessionManagerCallbacks.send(.didSelectAccount(userID: userID))
        }
    }
    
    private func presentWebCall(userID: String, roomID: String) {
        callManagerActions.send(.callScreen(.present(userID: userID, kind: .webView(.mock(roomID: roomID)))))
    }
    
    /// The remote logout screen shown in the root's fullscreen cover, if any.
    private var remoteLogoutScreenCoordinator: RemoteLogoutScreenCoordinator? {
        let fullScreenCoverCoordinator = navigationRootCoordinator.fullScreenCoverCoordinator as? NavigationRootCoordinator
        return fullScreenCoverCoordinator?.rootCoordinator as? RemoteLogoutScreenCoordinator
    }
    
    /// The session verification screen shown in the root's sheet, if any.
    private var sessionVerificationScreenCoordinator: SessionVerificationScreenCoordinator? {
        let stackCoordinator = navigationRootCoordinator.sheetCoordinator as? NavigationStackCoordinator
        return stackCoordinator?.rootCoordinator as? SessionVerificationScreenCoordinator
    }
    
    private var chatsSplitCoordinator: NavigationSplitCoordinator? {
        let tabCoordinator = navigationRootCoordinator.rootCoordinator as? NavigationTabCoordinator<UserSessionFlowCoordinator.HomeTab>
        return tabCoordinator?.tabCoordinators.first as? NavigationSplitCoordinator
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

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Testing

final class JoinRoomScreenViewModelTests {
    private enum TestMode {
        case joined
        case knocked
        case knockRestricted(canJoinRoom: Bool)
        case invited
        case banned
        case alreadyJoined
        case joinedOnServer
        case spaceJoinedOnServer
        case unknown
    }
    
    var viewModel: JoinRoomScreenViewModelProtocol!
    
    var clientProxy: ClientProxyMock!
    
    /// Backs the client's static room summary provider so tests can push membership changes.
    var roomListSubject: CurrentValueSubject<[RoomSummary], Never>!
    
    var context: JoinRoomScreenViewModelType.Context {
        viewModel.context
    }
    
    private let userSettings = UserSettings.mock()
    private let spaceRoomListProxy = SpaceRoomListProxyMock(.init(spaceServiceRoom: .mock(id: "1", isSpace: true)))
    
    isolated deinit {
        viewModel = nil
        clientProxy = nil
        roomListSubject = nil
    }
    
    @Test("Joining a joinable room advances the screen")
    func join() async throws {
        #expect(userSettings.account.seenInvites.isEmpty, "There shouldn't be any seen invites before running the tests.")
        
        setupViewModel()
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == .joinable }.fulfill()
        
        #expect(userSettings.account.seenInvites.isEmpty, "Only an invited room should register the room ID as a seen invite.")
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .joined(.roomID("1")) }
        context.send(viewAction: .join)
        try await deferred.fulfill()
    }
    
    @Test("Accepting an invite joins the room and forgets the seen invite")
    func acceptInvite() async throws {
        #expect(userSettings.account.seenInvites.isEmpty, "There shouldn't be any seen invites before running the tests.")
        
        setupViewModel(mode: .invited)
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == .invited(isDM: false) }.fulfill()
        
        #expect(userSettings.account.seenInvites == ["1"], "The invited room's ID should be registered as a seen invite.")
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .joined(.roomID("1")) }
        context.send(viewAction: .acceptInvite)
        try await deferred.fulfill()
        
        #expect(userSettings.account.seenInvites.isEmpty, "The after accepting an invite the invite should be forgotten in case the user leaves.")
    }
    
    @Test("Declining an invite dismisses the screen and forgets the seen invite")
    func declineInvite() async throws {
        #expect(userSettings.account.seenInvites.isEmpty, "There shouldn't be any seen invites before running the tests.")
        
        setupViewModel(mode: .invited)
        
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == .invited(isDM: false) }.fulfill()
        #expect(userSettings.account.seenInvites == ["1"], "The invited room's ID should be registered as a seen invite.")
        
        context.send(viewAction: .declineInvite)
        
        #expect(viewModel.context.alertInfo?.id == .declineInvite)
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .dismiss }
        context.alertInfo?.secondaryButton?.action?()
        try await deferred.fulfill()
        
        #expect(userSettings.account.seenInvites.isEmpty, "The after declining an invite the invite should be forgotten in case another invite is received.")
    }
    
    @Test("A knocked room shows the knocked mode without registering a seen invite")
    func knockedState() async throws {
        #expect(userSettings.account.seenInvites.isEmpty, "There shouldn't be any seen invites before running the tests.")
        setupViewModel(mode: .knocked)
        
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == .knocked }.fulfill()
        
        #expect(userSettings.account.seenInvites.isEmpty, "Only an invited room should register the room ID as a seen invite.")
    }
    
    @Test("A knock restricted room is joinable only when the user meets the join rules",
          arguments: [(true, JoinRoomScreenMode.joinable), (false, .knockable)])
    func knockRestrictedMode(canJoinRoom: Bool, expectedMode: JoinRoomScreenMode) async throws {
        setupViewModel(mode: .knockRestricted(canJoinRoom: canJoinRoom))
        
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == expectedMode }.fulfill()
    }
    
    @Test("Cancelling a knock dismisses the screen")
    func cancelKnock() async throws {
        setupViewModel(mode: .knocked)
        
        try await deferFulfillment(viewModel.context.$viewState) { state in
            state.mode == .knocked
        }.fulfill()
        
        context.send(viewAction: .cancelKnock)
        #expect(viewModel.context.alertInfo?.id == .cancelKnock)
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            action == .dismiss
        }
        context.alertInfo?.secondaryButton?.action?()
        try await deferred.fulfill()
    }
    
    @Test("A room that is already joined locally advances the screen")
    func alreadyJoined() async throws {
        setupViewModel(mode: .alreadyJoined)
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .joined(.roomID("1")) }
        try await deferred.fulfill()
    }
    
    @Test("An invite accepted on another device keeps loading until the join syncs, then advances the screen")
    func joinedOnServer() async throws {
        setupViewModel(mode: .joinedOnServer)
        
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(500)) { $0 == .joined(.roomID("1")) }
        try await deferredFailure.fulfill()
        #expect(context.viewState.mode == .loading)
        
        // Simulate the join arriving through the room list.
        clientProxy.roomForIdentifierClosure = { .joined(JoinedRoomProxyMock(.init(id: $0))) }
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .joined(.roomID("1")) }
        roomListSubject.send([.mock(id: "1", name: "Test")])
        try await deferred.fulfill()
    }
    
    @Test("An invite that syncs after opening the screen can be accepted")
    func inviteSyncsWhileUnknown() async throws {
        setupViewModel(mode: .unknown)
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == .inviteRequired }.fulfill()
        
        // Simulate the invite arriving through the room list.
        clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.invited())
        clientProxy.roomForIdentifierClosure = { _ in .invited(InvitedRoomProxyMock(.init())) }
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.mode == .invited(isDM: false) }
        roomListSubject.send([.mock(id: "1", name: "Test", isJoined: false)])
        try await deferred.fulfill()
    }
    
    @Test("A joined room that syncs after opening the screen advances the screen")
    func joinSyncsWhileUnknown() async throws {
        setupViewModel(mode: .unknown)
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == .inviteRequired }.fulfill()
        
        // Simulate the join arriving through the room list.
        clientProxy.roomForIdentifierClosure = { .joined(JoinedRoomProxyMock(.init(id: $0))) }
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .joined(.roomID("1")) }
        roomListSubject.send([.mock(id: "1", name: "Test")])
        try await deferred.fulfill()
    }
    
    @Test("A space joined on another device advances the screen without waiting for the sync")
    func spaceJoinedOnServer() async throws {
        setupViewModel(mode: .spaceJoinedOnServer)
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .joined(.space(self.spaceRoomListProxy)) }
        try await deferred.fulfill()
    }
    
    @Test("A server side join while invited advances the screen")
    func membershipChangeWhileInvited() async throws {
        setupViewModel(mode: .invited)
        try await deferFulfillment(viewModel.context.$viewState) { $0.mode == .invited(isDM: false) }.fulfill()
        
        // Simulate the server-side join arriving through the room list.
        clientProxy.roomForIdentifierClosure = { .joined(JoinedRoomProxyMock(.init(id: $0))) }
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .joined(.roomID("1")) }
        roomListSubject.send([.mock(id: "1", name: "Test")])
        try await deferred.fulfill()
    }
    
    @Test("Declining and blocking without room reporting ignores the user and dismisses the screen")
    func declineAndBlockInviteLegacy() async throws {
        setupViewModel(mode: .invited)
        clientProxy.underlyingIsReportRoomSupported = false
        
        try await deferFulfillment(viewModel.context.$viewState) { $0.roomDetails != nil }.fulfill()
        
        context.send(viewAction: .declineInviteAndBlock(userID: "@test:matrix.org"))
        
        try await deferFulfillment(viewModel.context.$viewState) { $0.bindings.alertInfo != nil }.fulfill()
        #expect(viewModel.context.alertInfo?.id == .declineInviteAndBlock)
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            action == .dismiss
        }
        
        await waitForConfirmation("Wait for the user to be ignored") { confirm in
            clientProxy.ignoreUserClosure = { userID in
                defer { confirm() }
                #expect(userID == "@test:matrix.org")
                return .success(())
            }
            context.alertInfo?.secondaryButton?.action?()
        }
        
        try await deferred.fulfill()
    }
    
    @Test("Declining and blocking with room reporting presents the decline and block screen")
    func declineAndBlockInvite() async throws {
        setupViewModel(mode: .invited)
        try await deferFulfillment(viewModel.context.$viewState) { $0.roomDetails != nil }.fulfill()
        let deferredAction = deferFulfillment(viewModel.actionsPublisher) { $0 == .presentDeclineAndBlock(userID: "@test:matrix.org") }
        context.send(viewAction: .declineInviteAndBlock(userID: "@test:matrix.org"))
        try await deferredAction.fulfill()
    }
    
    @Test("Forgetting a banned room dismisses the screen")
    func forgetRoom() async throws {
        setupViewModel(mode: .banned)
        
        try await deferFulfillment(viewModel.context.$viewState) { $0.roomDetails != nil }.fulfill()
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            action == .dismiss
        }
        context.send(viewAction: .forget)
        try await deferred.fulfill()
    }
    
    // MARK: - Helpers
    
    private func setupViewModel(throwing: Bool = false, mode: TestMode = .joined) {
        clientProxy = ClientProxyMock(.init())
        
        roomListSubject = .init([])
        let summaryProvider = RoomSummaryProviderMock(.init())
        summaryProvider.roomListPublisher = roomListSubject.asCurrentValuePublisher()
        clientProxy.staticRoomSummaryProvider = summaryProvider
        
        clientProxy.joinRoomViaReturnValue = throwing ? .failure(.sdkError(ClientProxyMockError.generic)) : .success(())
        clientProxy.joinRoomAliasReturnValue = clientProxy.joinRoomViaReturnValue
        
        switch mode {
        case .knocked:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.knocked)
            
            clientProxy.roomForIdentifierClosure = { _ in
                let roomProxy = KnockedRoomProxyMock(.init())
                // to test the cancel knock function
                roomProxy.cancelKnockReturnValue = .success(())
                return .knocked(roomProxy)
            }
        case .knockRestricted(let canJoinRoom):
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.knockableRestricted)
            clientProxy.canJoinRoomWithReturnValue = canJoinRoom
        case .joined:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.joinable)
        case .invited:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.invited())
            clientProxy.roomForIdentifierClosure = { _ in
                let roomProxy = InvitedRoomProxyMock(.init())
                roomProxy.rejectInvitationReturnValue = .success(())
                return .invited(roomProxy)
            }
        case .banned:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.banned)
            clientProxy.roomForIdentifierClosure = { _ in
                let roomProxy = BannedRoomProxyMock(.init())
                roomProxy.forgetRoomReturnValue = .success(())
                return .banned(roomProxy)
            }
        case .alreadyJoined:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.joinable)
            clientProxy.roomForIdentifierClosure = { roomID in
                .joined(JoinedRoomProxyMock(.init(id: roomID)))
            }
        case .joinedOnServer:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock(.init(membership: .joined, joinRule: .invite)))
            // The SDK only reports the server's membership for rooms it already knows about.
            clientProxy.roomForIdentifierClosure = { _ in .invited(InvitedRoomProxyMock(.init())) }
        case .spaceJoinedOnServer:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock(.init(roomType: .space, membership: .joined, joinRule: .invite)))
            clientProxy.roomForIdentifierClosure = { _ in .invited(InvitedRoomProxyMock(.init(isSpace: true))) }
            clientProxy.spaceService = SpaceServiceProxyMock(.init(spaceRoomLists: ["1": spaceRoomListProxy]))
        case .unknown:
            clientProxy.roomPreviewForIdentifierViaReturnValue = .success(RoomPreviewProxyMock.inviteRequired)
            clientProxy.roomForIdentifierClosure = { _ in nil }
        }
        
        viewModel = JoinRoomScreenViewModel(source: .generic(roomID: "1", via: []),
                                            userSession: UserSessionMock(.init(clientProxy: clientProxy, userSettings: userSettings)),
                                            userIndicatorController: UserIndicatorControllerMock())
    }
}

@MainActor
extension JoinRoomScreenViewModelAction: @MainActor @retroactive Equatable {
    /// A close enough approximation for tests.
    public static func == (lhs: JoinRoomScreenViewModelAction, rhs: JoinRoomScreenViewModelAction) -> Bool {
        switch (lhs, rhs) {
        case (.joined(.roomID(let lhsRoomID)), .joined(.roomID(let rhsRoomID))):
            lhsRoomID == rhsRoomID
        case (.joined(.space(let lhsSpace)), .joined(.space(let rhsSpace))):
            lhsSpace.id == rhsSpace.id
        case (.dismiss, .dismiss):
            true
        case (.presentDeclineAndBlock(let lhsUserID), .presentDeclineAndBlock(let rhsUserID)):
            lhsUserID == rhsUserID
        default:
            false
        }
    }
}

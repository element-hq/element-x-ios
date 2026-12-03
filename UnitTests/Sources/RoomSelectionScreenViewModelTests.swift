//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import Testing

struct RoomSelectionScreenViewModelTests {
    private let alice = TestAccount(userID: "@alice:matrix.org")
    private let bob = TestAccount(userID: "@bob:matrix.org")
    private let sessionsSubject = CurrentValueSubject<[UserSessionProtocol], Never>([])
    private let reachabilitySubject = CurrentValueSubject<NetworkMonitorReachability, Never>(.reachable)
    private var userIndicatorController: UserIndicatorControllerMock!
    private var viewModel: RoomSelectionScreenViewModelProtocol!
    private var context: RoomSelectionScreenViewModelType.Context {
        viewModel.context
    }
    
    @Test("Upgraded rooms aren't listed")
    mutating func upgradedRooms() {
        setupViewModel()
        
        #expect(!context.viewState.rooms.isEmpty)
        #expect(!context.viewState.rooms.contains { $0.id == "7" }, "Upgraded rooms shouldn't be shown")
    }
    
    @Test("Searching for something no room matches shows the no results state")
    mutating func noResults() async throws {
        setupViewModel()
        #expect(!context.viewState.showsNoResults)
        
        let deferred = deferFulfillment(context.$viewState) { $0.showsNoResults }
        context.searchQuery = "Nothing matches this"
        try await deferred.fulfill()
        #expect(context.viewState.isSearching)
        #expect(context.viewState.rooms.isEmpty)
    }
    
    @Test("Up to five rooms can be picked, kept in the order they were tapped, and removing a room never picks it again")
    mutating func roomSelectionLimit() {
        setupViewModel()
        #expect(context.viewState.selectedRooms.isEmpty)
        
        for roomID in ["3", "1", "2", "4", "5", "6"] {
            context.send(viewAction: .toggleRoom(roomID: roomID))
        }
        #expect(context.viewState.selectedRooms.map(\.id) == ["3", "1", "2", "4", "5"])
        #expect(context.viewState.isAtRoomSelectionLimit)
        
        context.send(viewAction: .toggleRoom(roomID: "1"))
        #expect(context.viewState.selectedRooms.map(\.id) == ["3", "2", "4", "5"])
        #expect(!context.viewState.isAtRoomSelectionLimit)
        
        context.send(viewAction: .removeRoom(roomID: "3"))
        context.send(viewAction: .removeRoom(roomID: "3"))
        #expect(context.viewState.selectedRooms.map(\.id) == ["2", "4", "5"])
    }
    
    @Test("A picked room stays picked while a search hides it")
    mutating func pickedRoomWhileSearching() async throws {
        setupViewModel()
        context.send(viewAction: .toggleRoom(roomID: "1"))
        
        let deferred = deferFulfillment(context.$viewState) { $0.showsNoResults }
        context.searchQuery = "Nothing matches this"
        try await deferred.fulfill()
        #expect(context.viewState.selectedRooms.map(\.id) == ["1"])
        
        context.send(viewAction: .toggleRoom(roomID: "1"))
        #expect(context.viewState.selectedRooms.isEmpty)
    }
    
    @Test("Choosing another account lists its chats, forgets the picked chats and keeps the search")
    mutating func selectAccount() {
        let bob = TestAccount(userID: "@bob:matrix.org", roomsState: .loaded([.mock(id: "b1", name: "Foundation for Bob")]))
        setupViewModel(accounts: [alice, bob])
        #expect(context.viewState.showsAccountSwitcher)
        
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.searchQuery = "Foundation"
        #expect(!context.viewState.showsAccountSwitcher, "The account switcher shouldn't show while searching.")
        context.isAccountSwitcherExpanded = true
        
        context.send(viewAction: .selectAccount(userID: bob.userID))
        
        #expect(context.viewState.selectedAccount.userID == bob.userID)
        #expect(context.viewState.otherAccounts.map(\.userID) == [alice.userID])
        #expect(context.viewState.rooms.map(\.id) == ["b1"])
        #expect(context.viewState.selectedRooms.isEmpty)
        #expect(context.searchQuery == "Foundation")
        #expect(!context.isAccountSwitcherExpanded)
        #expect(alice.roomSummaryProvider.setFilterReceivedFilter == .all(filters: []))
        #expect(bob.roomSummaryProvider.setFilterReceivedFilter == .search(query: "Foundation"))
    }
    
    @Test("The accounts are republished without losing the chosen account, the picked chats, the switcher or the search")
    mutating func republishedAccounts() {
        setupViewModel(accounts: [alice, bob])
        context.send(viewAction: .selectAccount(userID: bob.userID))
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.isAccountSwitcherExpanded = true
        context.searchQuery = "Foundation"
        let setFilterCallsCount = bob.roomSummaryProvider.setFilterCallsCount
        
        sessionsSubject.send([alice.userSession, bob.userSession])
        
        #expect(context.viewState.selectedAccount.userID == bob.userID)
        #expect(context.viewState.otherAccounts.map(\.userID) == [alice.userID])
        #expect(context.viewState.selectedRooms.map(\.id) == ["1"])
        #expect(context.isAccountSwitcherExpanded)
        #expect(context.searchQuery == "Foundation")
        #expect(bob.roomSummaryProvider.setFilterCallsCount == setFilterCallsCount)
    }
    
    @Test("The active account takes over when the chosen account's session goes away")
    mutating func chosenAccountGoesAway() {
        let carol = TestAccount(userID: "@carol:matrix.org")
        setupViewModel(accounts: [alice, bob, carol])
        context.send(viewAction: .selectAccount(userID: carol.userID))
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.isAccountSwitcherExpanded = true
        #expect(context.viewState.selectedAccount.userID == carol.userID)
        #expect(context.viewState.selectedRooms.map(\.id) == ["1"])
        
        sessionsSubject.send([bob.userSession, alice.userSession])
        
        #expect(context.viewState.selectedAccount.userID == bob.userID, "The sessions come most recently active first.")
        #expect(context.viewState.otherAccounts.map(\.userID) == [alice.userID])
        #expect(context.viewState.selectedRooms.isEmpty)
        #expect(!context.isAccountSwitcherExpanded)
        #expect(!context.viewState.hasRoomListError)
        
        sessionsSubject.send([])
        
        #expect(context.viewState.hasRoomListError, "There are no chats to list without any account left.")
    }
    
    @Test("Chats that never loaded while offline show the error state, an account with no chats doesn't")
    mutating func offlineError() {
        let bob = TestAccount(userID: "@bob:matrix.org", roomsState: .loading)
        let carol = TestAccount(userID: "@carol:matrix.org", roomsState: .loaded([]))
        setupViewModel(accounts: [alice, bob, carol])
        
        context.send(viewAction: .selectAccount(userID: bob.userID))
        #expect(!context.viewState.hasRoomListError, "Chats still loading while online aren't an error.")
        
        reachabilitySubject.send(.unreachable)
        #expect(context.viewState.hasRoomListError)
        
        reachabilitySubject.send(.reachable)
        #expect(!context.viewState.hasRoomListError)
        
        reachabilitySubject.send(.unreachable)
        context.send(viewAction: .selectAccount(userID: carol.userID))
        #expect(!context.viewState.hasRoomListError, "A loaded list without any chats isn't an error.")
        #expect(context.viewState.rooms.isEmpty)
    }
    
    @Test("Text shared to one room opens that room with the text in its composer")
    mutating func textToOneRoom() async throws {
        setupViewModel()
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { [alice] action in
            guard case .openRoomWithPayload(roomID: "1", userID: alice.userID) = action else { return false }
            return true
        }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .confirm)
        try await deferred.fulfill()
        
        #expect(try !alice.timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsCalled)
    }
    
    @Test("Text shared to several rooms is sent to each of them, then the account's chats show saying how many got it")
    mutating func textToSeveralRooms() async throws {
        setupViewModel()
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { [alice] action in
            guard case .openRoomList(userID: alice.userID) = action else { return false }
            return true
        }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .toggleRoom(roomID: "2"))
        context.send(viewAction: .confirm)
        try await deferred.fulfill()
        
        #expect(try alice.timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
        #expect(try alice.timeline("2").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
        #expect(shownIndicatorTitles == [L10n.commonLoading, L10n.screenRoomSelectSentToast(2)])
        #expect(userIndicatorController.retractIndicatorWithIdCallsCount == 1)
    }
    
    @Test("Text is sent with the chosen account, then that account's chats show")
    mutating func textWithChosenAccount() async throws {
        setupViewModel(accounts: [alice, bob])
        context.send(viewAction: .selectAccount(userID: bob.userID))
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { [bob] action in
            guard case .openRoomList(userID: bob.userID) = action else { return false }
            return true
        }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .toggleRoom(roomID: "2"))
        context.send(viewAction: .confirm)
        try await deferred.fulfill()
        
        #expect(try bob.timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
        #expect(try bob.timeline("2").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
        #expect(try !alice.timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsCalled)
        #expect(try !alice.timeline("2").sendMessageHtmlInReplyToEventIDIntentionalMentionsCalled)
    }
    
    @Test("Text that no room got shows an error and keeps the share sheet open")
    mutating func textToNoRoom() async throws {
        setupViewModel()
        
        let (retracted, continuation) = AsyncStream<Void>.makeStream()
        userIndicatorController.retractIndicatorWithIdClosure = { _ in continuation.yield() }
        let deferredRetract = deferFulfillment(retracted) { _ in true }
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(100), message: "The share sheet should stay open.") { _ in true }
        
        context.send(viewAction: .toggleRoom(roomID: "3"))
        context.send(viewAction: .toggleRoom(roomID: "4"))
        context.send(viewAction: .confirm)
        try await deferredRetract.fulfill()
        try await deferredFailure.fulfill()
        
        #expect(shownIndicatorTitles == [L10n.commonLoading, L10n.errorUnknown])
        #expect(context.viewState.selectedRooms.map(\.id) == ["3", "4"])
    }
    
    @Test("Text that only some of the rooms got shows the account's chats, then an error")
    mutating func textToSomeRooms() async throws {
        setupViewModel()
        
        let deferred = deferFulfillment(shownIndicatorTitlesOnOpeningRoomList(of: alice.userID)) { _ in true }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .toggleRoom(roomID: "3"))
        context.send(viewAction: .confirm)
        let titlesOnOpeningRoomList = try await deferred.fulfill()
        
        #expect(try alice.timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
        #expect(titlesOnOpeningRoomList == [L10n.commonLoading])
        #expect(shownIndicatorTitles == [L10n.commonLoading, L10n.errorUnknown])
    }
    
    @Test("The sent toast is shown after the share sheet finishes, so an account switch can't clear it")
    mutating func sentToastAfterFinishing() async throws {
        setupViewModel(accounts: [alice, bob])
        context.send(viewAction: .selectAccount(userID: bob.userID))
        
        let deferred = deferFulfillment(shownIndicatorTitlesOnOpeningRoomList(of: bob.userID)) { _ in true }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .toggleRoom(roomID: "2"))
        context.send(viewAction: .confirm)
        let titlesOnOpeningRoomList = try await deferred.fulfill()
        
        #expect(titlesOnOpeningRoomList == [L10n.commonLoading])
        #expect(shownIndicatorTitles == [L10n.commonLoading, L10n.screenRoomSelectSentToast(2)])
    }
    
    @Test("Media is previewed for the picked rooms' timelines, then the account's chats show saying how many got it")
    mutating func mediaToSeveralRooms() async throws {
        setupViewModel(sharing: mediaPayload)
        let preview = try await confirmMedia(toRoomIDs: ["1", "2"])
        #expect(try areTimelines(preview.mediaSenders, ofRoomIDs: ["1", "2"], of: alice))
        #expect(shownIndicatorTitles.isEmpty)
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { [alice] action in
            guard case .openRoomList(userID: alice.userID) = action else { return false }
            return true
        }
        preview.continuation.yield(2)
        try await deferred.fulfill()
        
        #expect(shownIndicatorTitles == [L10n.screenRoomSelectSentToast(2)])
    }
    
    @Test("Media is previewed with the chosen account")
    mutating func mediaWithChosenAccount() async throws {
        setupViewModel(sharing: mediaPayload, accounts: [alice, bob])
        context.send(viewAction: .selectAccount(userID: bob.userID))
        
        let preview = try await confirmMedia(toRoomIDs: ["1", "2"])
        
        #expect(try areTimelines(preview.mediaSenders, ofRoomIDs: ["1", "2"], of: bob))
        #expect((preview.userSession as AnyObject) === bob.userSession)
    }
    
    @Test("Sharing with another account finishes in that account")
    mutating func finishInChosenAccount() async throws {
        setupViewModel(accounts: [alice, bob])
        context.send(viewAction: .selectAccount(userID: bob.userID))
        let deferredText = deferFulfillment(viewModel.actionsPublisher) { [bob] action in
            guard case .openRoomWithPayload(roomID: "1", userID: bob.userID) = action else { return false }
            return true
        }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .confirm)
        try await deferredText.fulfill()
        
        setupViewModel(sharing: mediaPayload, accounts: [alice, bob])
        context.send(viewAction: .selectAccount(userID: bob.userID))
        let previewForOneRoom = try await confirmMedia(toRoomIDs: ["1"])
        let deferredMediaForOneRoom = deferFulfillment(viewModel.actionsPublisher) { [bob] action in
            guard case .openRoom(roomID: "1", userID: bob.userID) = action else { return false }
            return true
        }
        previewForOneRoom.continuation.yield(1)
        try await deferredMediaForOneRoom.fulfill()
        
        setupViewModel(sharing: mediaPayload, accounts: [alice, bob])
        context.send(viewAction: .selectAccount(userID: bob.userID))
        let previewForSeveralRooms = try await confirmMedia(toRoomIDs: ["1", "2"])
        let deferredMediaForSeveralRooms = deferFulfillment(viewModel.actionsPublisher) { [bob] action in
            guard case .openRoomList(userID: bob.userID) = action else { return false }
            return true
        }
        previewForSeveralRooms.continuation.yield(2)
        try await deferredMediaForSeveralRooms.fulfill()
    }
    
    @Test("Media sent to the only picked room opens that room")
    mutating func mediaToOneRoom() async throws {
        setupViewModel(sharing: mediaPayload)
        let preview = try await confirmMedia(toRoomIDs: ["1"])
        #expect(try areTimelines(preview.mediaSenders, ofRoomIDs: ["1"], of: alice))
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { [alice] action in
            guard case .openRoom(roomID: "1", userID: alice.userID) = action else { return false }
            return true
        }
        preview.continuation.yield(1)
        try await deferred.fulfill()
        
        #expect(shownIndicatorTitles.isEmpty)
    }
    
    @Test("Media that only some of the rooms got shows the account's chats, leaving the error to the preview")
    mutating func mediaToSomeRooms() async throws {
        setupViewModel(sharing: mediaPayload)
        let preview = try await confirmMedia(toRoomIDs: ["1", "2"])
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { [alice] action in
            guard case .openRoomList(userID: alice.userID) = action else { return false }
            return true
        }
        preview.continuation.yield(1)
        try await deferred.fulfill()
        
        #expect(shownIndicatorTitles.isEmpty)
    }
    
    @Test("Media that no room got keeps the share sheet open, leaving the error to the preview")
    mutating func mediaToNoRoom() async throws {
        setupViewModel(sharing: mediaPayload)
        let preview = try await confirmMedia(toRoomIDs: ["1", "2"])
        
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(100), message: "The share sheet should stay open.") { _ in true }
        preview.continuation.yield(0)
        try await deferredFailure.fulfill()
        
        #expect(shownIndicatorTitles.isEmpty)
        #expect(context.viewState.selectedRooms.map(\.id) == ["1", "2"])
    }
    
    @Test("Media for a picked room that can't be found isn't previewed and keeps the share sheet open with an error")
    mutating func mediaToMissingRoom() async throws {
        setupViewModel(sharing: mediaPayload)
        
        let (submitted, continuation) = AsyncStream<Void>.makeStream()
        userIndicatorController.submitIndicatorDelayClosure = { _, _ in continuation.yield() }
        let deferredToast = deferFulfillment(submitted) { _ in true }
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(100), message: "The media shouldn't be previewed.") { _ in true }
        
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .toggleRoom(roomID: "3"))
        context.send(viewAction: .confirm)
        try await deferredToast.fulfill()
        try await deferredFailure.fulfill()
        
        #expect(shownIndicatorTitles == [L10n.errorUnknown])
        #expect(context.viewState.selectedRooms.map(\.id) == ["1", "3"])
    }
    
    // MARK: - Helpers
    
    private let mediaURL = URL(filePath: "/shared/file.pdf")
    
    private var mediaPayload: ShareExtensionPayload {
        .mediaFiles(roomID: nil, mediaFiles: [.init(url: mediaURL, suggestedName: nil)])
    }
    
    private var shownIndicatorTitles: [String] {
        userIndicatorController.submitIndicatorDelayReceivedInvocations.map(\.indicator.title)
    }
    
    /// Publishes the titles of the indicators already shown whenever the share sheet shows the account's chats.
    private func shownIndicatorTitlesOnOpeningRoomList(of userID: String) -> AnyPublisher<[String], Never> {
        let userIndicatorController: UserIndicatorControllerMock = userIndicatorController
        return viewModel.actionsPublisher
            .compactMap { action in
                guard case .openRoomList(userID: userID) = action else { return nil }
                return userIndicatorController.submitIndicatorDelayReceivedInvocations.map(\.indicator.title)
            }
            .eraseToAnyPublisher()
    }
    
    /// Sets up the share sheet on the first of the signed in accounts, only Alice's when none are given.
    private mutating func setupViewModel(sharing payload: ShareExtensionPayload = .text(roomID: nil, text: "Hello"), accounts: [TestAccount]? = nil) {
        let accounts = accounts ?? [alice]
        sessionsSubject.send(accounts.map(\.userSession))
        
        userIndicatorController = UserIndicatorControllerMock()
        let networkMonitor = NetworkMonitorMock(.init(reachabilityPublisher: reachabilitySubject.asCurrentValuePublisher()))
        viewModel = RoomSelectionScreenViewModel(payload: payload,
                                                 userSession: accounts[0].userSession,
                                                 sessionsPublisher: sessionsSubject.asCurrentValuePublisher(),
                                                 appMediator: AppMediatorMock(.init(networkMonitor: networkMonitor)),
                                                 userIndicatorController: userIndicatorController)
    }
    
    /// Shares the media with the given rooms, returning the preview it asks for.
    private func confirmMedia(toRoomIDs roomIDs: [String]) async throws -> MediaPreview {
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .presentMediaUploadPreview = action else { return false }
            return true
        }
        for roomID in roomIDs {
            context.send(viewAction: .toggleRoom(roomID: roomID))
        }
        context.send(viewAction: .confirm)
        
        guard case let .presentMediaUploadPreview(mediaURLs, mediaSenders, userSession, continuation) = try await deferred.fulfill() else {
            throw UnexpectedActionError()
        }
        #expect(mediaURLs == [mediaURL])
        return MediaPreview(mediaSenders: mediaSenders, userSession: userSession, continuation: continuation)
    }
    
    /// Whether the senders are the given rooms' timelines in the account, in the same order.
    private func areTimelines(_ mediaSenders: [MediaSenderProtocol], ofRoomIDs roomIDs: [String], of account: TestAccount) throws -> Bool {
        let timelines = try roomIDs.map(account.timeline)
        return mediaSenders.count == timelines.count && zip(mediaSenders, timelines).allSatisfy { ($0 as AnyObject) === $1 }
    }
    
    /// The media preview the share sheet asks for.
    private struct MediaPreview {
        /// The senders the preview sends the media with.
        let mediaSenders: [MediaSenderProtocol]
        /// The account the media is previewed with.
        let userSession: UserSessionProtocol
        /// The continuation the preview yields how many rooms got the media on.
        let continuation: AsyncStream<Int>.Continuation
    }
    
    private struct UnexpectedActionError: Error { }
}

/// A signed in account with its own chats to share to.
private struct TestAccount {
    let userSession: UserSessionMock
    let roomSummaryProvider: RoomSummaryProviderMock
    /// The rooms that can be shared to, sharing to any other room fails.
    let joinedRooms: [String: JoinedRoomProxyMock]
    
    var userID: String {
        userSession.clientProxy.userID
    }
    
    init(userID: String, roomsState: RoomSummaryProviderMockConfigurationState = .loaded(.mockRooms)) {
        let joinedRooms = ["1": JoinedRoomProxyMock(.init(id: "1")),
                           "2": JoinedRoomProxyMock(.init(id: "2"))]
        let clientProxy = ClientProxyMock(.init(userID: userID))
        clientProxy.roomForIdentifierClosure = { identifier in
            joinedRooms[identifier].map { .joined($0) }
        }
        roomSummaryProvider = RoomSummaryProviderMock(.init(state: roomsState))
        clientProxy.alternateRoomSummaryProvider = roomSummaryProvider
        
        userSession = UserSessionMock(.init(clientProxy: clientProxy))
        self.joinedRooms = joinedRooms
    }
    
    func timeline(_ roomID: String) throws -> TimelineProxyMock {
        try #require(joinedRooms[roomID]?.timeline as? TimelineProxyMock)
    }
}

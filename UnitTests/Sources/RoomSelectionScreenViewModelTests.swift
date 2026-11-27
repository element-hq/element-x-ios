//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct RoomSelectionScreenViewModelTests {
    /// The rooms that can be shared to, sharing to any other room fails.
    private let joinedRooms = ["1": JoinedRoomProxyMock(.init(id: "1")),
                               "2": JoinedRoomProxyMock(.init(id: "2"))]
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
    
    @Test("Text shared to one room opens that room with the text in its composer")
    mutating func textToOneRoom() async throws {
        setupViewModel()
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .openRoomWithPayload(roomID: "1") = action else { return false }
            return true
        }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .confirm)
        try await deferred.fulfill()
        
        #expect(try !timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsCalled)
    }
    
    @Test("Text shared to several rooms is sent to each of them, then the share sheet closes saying how many got it")
    mutating func textToSeveralRooms() async throws {
        setupViewModel()
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .dismiss = action else { return false }
            return true
        }
        context.send(viewAction: .toggleRoom(roomID: "1"))
        context.send(viewAction: .toggleRoom(roomID: "2"))
        context.send(viewAction: .confirm)
        try await deferred.fulfill()
        
        #expect(try timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
        #expect(try timeline("2").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
        #expect(shownIndicatorTitles == [L10n.commonLoading, L10n.screenRoomSelectSentToast(2)])
        #expect(userIndicatorController.retractIndicatorWithIdCallsCount == 1)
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
    
    @Test("Media is previewed for the picked rooms' timelines, then the share sheet closes saying how many got it")
    mutating func mediaToSeveralRooms() async throws {
        setupViewModel(sharing: mediaPayload)
        let mediaSenders = try await confirmMedia(toRoomIDs: ["1", "2"])
        #expect(try areTimelines(mediaSenders, ofRoomIDs: ["1", "2"]))
        #expect(shownIndicatorTitles.isEmpty)
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .dismiss = action else { return false }
            return true
        }
        viewModel.finishSharingMedia(sentRoomCount: 2)
        try await deferred.fulfill()
        
        #expect(shownIndicatorTitles == [L10n.screenRoomSelectSentToast(2)])
    }
    
    @Test("Media sent to the only picked room opens that room")
    mutating func mediaToOneRoom() async throws {
        setupViewModel(sharing: mediaPayload)
        let mediaSenders = try await confirmMedia(toRoomIDs: ["1"])
        #expect(try areTimelines(mediaSenders, ofRoomIDs: ["1"]))
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .openRoom(roomID: "1") = action else { return false }
            return true
        }
        viewModel.finishSharingMedia(sentRoomCount: 1)
        try await deferred.fulfill()
        
        #expect(shownIndicatorTitles.isEmpty)
    }
    
    @Test("Media that only some of the rooms got closes the share sheet, leaving the error to the preview")
    mutating func mediaToSomeRooms() async throws {
        setupViewModel(sharing: mediaPayload)
        _ = try await confirmMedia(toRoomIDs: ["1", "2"])
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .dismiss = action else { return false }
            return true
        }
        viewModel.finishSharingMedia(sentRoomCount: 1)
        try await deferred.fulfill()
        
        #expect(shownIndicatorTitles.isEmpty)
    }
    
    @Test("Media that no room got keeps the share sheet open, leaving the error to the preview")
    mutating func mediaToNoRoom() async throws {
        setupViewModel(sharing: mediaPayload)
        _ = try await confirmMedia(toRoomIDs: ["1", "2"])
        
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(100), message: "The share sheet should stay open.") { _ in true }
        viewModel.finishSharingMedia(sentRoomCount: 0)
        try await deferredFailure.fulfill()
        
        #expect(shownIndicatorTitles.isEmpty)
        #expect(context.viewState.selectedRooms.map(\.id) == ["1", "2"])
    }
    
    @Test("Media for a room that can't be found goes to the others, then the share sheet closes with an error")
    mutating func mediaToMissingRoom() async throws {
        setupViewModel(sharing: mediaPayload)
        let mediaSenders = try await confirmMedia(toRoomIDs: ["3", "1"])
        #expect(try areTimelines(mediaSenders, ofRoomIDs: ["1"]))
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .dismiss = action else { return false }
            return true
        }
        viewModel.finishSharingMedia(sentRoomCount: 1)
        try await deferred.fulfill()
        
        #expect(shownIndicatorTitles == [L10n.errorUnknown])
    }
    
    @Test("Media for rooms that can't be found isn't previewed and keeps the share sheet open with an error")
    mutating func mediaToMissingRooms() async throws {
        setupViewModel(sharing: mediaPayload)
        
        let (submitted, continuation) = AsyncStream<Void>.makeStream()
        userIndicatorController.submitIndicatorDelayClosure = { _, _ in continuation.yield() }
        let deferredToast = deferFulfillment(submitted) { _ in true }
        let deferredFailure = deferFailure(viewModel.actionsPublisher, timeout: .milliseconds(100), message: "The media shouldn't be previewed.") { _ in true }
        
        context.send(viewAction: .toggleRoom(roomID: "3"))
        context.send(viewAction: .toggleRoom(roomID: "4"))
        context.send(viewAction: .confirm)
        try await deferredToast.fulfill()
        try await deferredFailure.fulfill()
        
        #expect(shownIndicatorTitles == [L10n.errorUnknown])
        #expect(context.viewState.selectedRooms.map(\.id) == ["3", "4"])
    }
    
    // MARK: - Helpers
    
    private let mediaURL = URL(filePath: "/shared/file.pdf")
    
    private var mediaPayload: ShareExtensionPayload {
        .mediaFiles(roomID: nil, mediaFiles: [.init(url: mediaURL, suggestedName: nil)])
    }
    
    private var shownIndicatorTitles: [String] {
        userIndicatorController.submitIndicatorDelayReceivedInvocations.map(\.indicator.title)
    }
    
    private mutating func setupViewModel(sharing payload: ShareExtensionPayload = .text(roomID: nil, text: "Hello")) {
        let joinedRooms = joinedRooms
        let clientProxy = ClientProxyMock(.init())
        clientProxy.roomForIdentifierClosure = { identifier in
            joinedRooms[identifier].map { .joined($0) }
        }
        
        userIndicatorController = UserIndicatorControllerMock()
        viewModel = RoomSelectionScreenViewModel(payload: payload,
                                                 userSession: UserSessionMock(.init(clientProxy: clientProxy)),
                                                 roomSummaryProvider: RoomSummaryProviderMock(.init(state: .loaded(.mockRooms))),
                                                 userIndicatorController: userIndicatorController)
    }
    
    /// Shares the media with the given rooms, returning the senders the preview sends the media with.
    private func confirmMedia(toRoomIDs roomIDs: [String]) async throws -> [MediaSenderProtocol] {
        let deferred = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .presentMediaUploadPreview = action else { return false }
            return true
        }
        for roomID in roomIDs {
            context.send(viewAction: .toggleRoom(roomID: roomID))
        }
        context.send(viewAction: .confirm)
        
        guard case let .presentMediaUploadPreview(mediaURLs, mediaSenders) = try await deferred.fulfill() else {
            throw UnexpectedActionError()
        }
        #expect(mediaURLs == [mediaURL])
        return mediaSenders
    }
    
    /// Whether the senders are the given rooms' timelines, in the same order.
    private func areTimelines(_ mediaSenders: [MediaSenderProtocol], ofRoomIDs roomIDs: [String]) throws -> Bool {
        let timelines = try roomIDs.map(timeline)
        return mediaSenders.count == timelines.count && zip(mediaSenders, timelines).allSatisfy { ($0 as AnyObject) === $1 }
    }
    
    private func timeline(_ roomID: String) throws -> TimelineProxyMock {
        try #require(joinedRooms[roomID]?.timeline as? TimelineProxyMock)
    }
    
    private struct UnexpectedActionError: Error { }
}

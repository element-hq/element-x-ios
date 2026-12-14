//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import MatrixRustSDK
import Testing

@MainActor
final class TimelineViewModelTests {
    var cancellables = Set<AnyCancellable>()
    
    init() async throws {
        cancellables.removeAll()
    }
    
    // MARK: - Message Grouping
    
    @Test
    func messageGrouping() {
        // Given 3 messages from Bob.
        let items = [
            TextRoomTimelineItem(text: "Message 1",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 2",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 3",
                                 sender: "bob")
        ]
        
        // When showing them in a timeline.
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        // Then the messages should be grouped together.
        #expect(viewModel.state.timelineState.itemViewStates[0].groupStyle == .first, "Nothing should prevent the first message from being grouped.")
        #expect(viewModel.state.timelineState.itemViewStates[1].groupStyle == .middle, "Nothing should prevent the middle message from being grouped.")
        #expect(viewModel.state.timelineState.itemViewStates[2].groupStyle == .last, "Nothing should prevent the last message from being grouped.")
    }
    
    @Test
    func messageGroupingMultipleSenders() {
        // Given some interleaved messages from Bob and Alice.
        let items = [
            TextRoomTimelineItem(text: "Message 1",
                                 sender: "alice"),
            TextRoomTimelineItem(text: "Message 2",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 3",
                                 sender: "alice"),
            TextRoomTimelineItem(text: "Message 4",
                                 sender: "alice"),
            TextRoomTimelineItem(text: "Message 5",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 6",
                                 sender: "bob")
        ]
        
        // When showing them in a timeline.
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        // Then the messages should be grouped by sender.
        #expect(viewModel.state.timelineState.itemViewStates[0].groupStyle == .single, "A message should not be grouped when the sender changes.")
        #expect(viewModel.state.timelineState.itemViewStates[1].groupStyle == .single, "A message should not be grouped when the sender changes.")
        #expect(viewModel.state.timelineState.itemViewStates[2].groupStyle == .first, "A group should start with a new sender if there are more messages from that sender.")
        #expect(viewModel.state.timelineState.itemViewStates[3].groupStyle == .last, "A group should be ended when the sender changes in the next message.")
        #expect(viewModel.state.timelineState.itemViewStates[4].groupStyle == .first, "A group should start with a new sender if there are more messages from that sender.")
        #expect(viewModel.state.timelineState.itemViewStates[5].groupStyle == .last, "A group should be ended when the sender changes in the next message.")
    }
    
    @Test
    func messageGroupingWithLeadingReactions() {
        // Given 3 messages from Bob where the first message has a reaction.
        let items = [
            TextRoomTimelineItem(text: "Message 1",
                                 sender: "bob",
                                 addReactions: true),
            TextRoomTimelineItem(text: "Message 2",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 3",
                                 sender: "bob")
        ]
        
        // When showing them in a timeline.
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        // Then the first message should not be grouped but the other two should.
        #expect(viewModel.state.timelineState.itemViewStates[0].groupStyle == .single, "When the first message has reactions it should not be grouped.")
        #expect(viewModel.state.timelineState.itemViewStates[1].groupStyle == .first, "A new group should be made when the preceding message has reactions.")
        #expect(viewModel.state.timelineState.itemViewStates[2].groupStyle == .last, "Nothing should prevent the last message from being grouped.")
    }
    
    @Test
    func messageGroupingWithInnerReactions() {
        // Given 3 messages from Bob where the middle message has a reaction.
        let items = [
            TextRoomTimelineItem(text: "Message 1",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 2",
                                 sender: "bob",
                                 addReactions: true),
            TextRoomTimelineItem(text: "Message 3",
                                 sender: "bob")
        ]
        
        // When showing them in a timeline.
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        // Then the first and second messages should be grouped and the last one should not.
        #expect(viewModel.state.timelineState.itemViewStates[0].groupStyle == .first, "Nothing should prevent the first message from being grouped.")
        #expect(viewModel.state.timelineState.itemViewStates[1].groupStyle == .last, "When the message has reactions, the group should end here.")
        #expect(viewModel.state.timelineState.itemViewStates[2].groupStyle == .single, "The last message should not be grouped when the preceding message has reactions.")
    }
    
    @Test
    func messageGroupingWithTrailingReactions() {
        // Given 3 messages from Bob where the last message has a reaction.
        let items = [
            TextRoomTimelineItem(text: "Message 1",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 2",
                                 sender: "bob"),
            TextRoomTimelineItem(text: "Message 3",
                                 sender: "bob",
                                 addReactions: true)
        ]
        
        // When showing them in a timeline.
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        // Then the messages should be grouped together.
        #expect(viewModel.state.timelineState.itemViewStates[0].groupStyle == .first, "Nothing should prevent the first message from being grouped.")
        #expect(viewModel.state.timelineState.itemViewStates[1].groupStyle == .middle, "Nothing should prevent the second message from being grouped.")
        #expect(viewModel.state.timelineState.itemViewStates[2].groupStyle == .last, "Reactions on the last message should not prevent it from being grouped.")
    }
    
    // MARK: - Focussing
    
    @Test
    func focusItem() async throws {
        // Given a room with 3 items loaded in a live timeline.
        let items = [TextRoomTimelineItem(eventID: "t1"),
                     TextRoomTimelineItem(eventID: "t2"),
                     TextRoomTimelineItem(eventID: "t3")]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        
        let viewModel = makeViewModel(timelineController: timelineController)
        #expect(timelineController.focusOnEventTimelineSizeCallsCount == 0)
        #expect(viewModel.context.viewState.timelineState.isLive)
        #expect(viewModel.context.viewState.timelineState.focussedEvent == nil)
        
        // When focussing on an item that isn't loaded.
        let deferred = deferFulfillment(viewModel.context.$viewState) { !$0.timelineState.isLive }
        await viewModel.focusOnEvent(eventID: "t4")
        try await deferred.fulfill()
        
        // Then a new timeline should be loaded and the room focussed on that event.
        #expect(timelineController.focusOnEventTimelineSizeCallsCount == 1)
        #expect(!viewModel.context.viewState.timelineState.isLive)
        #expect(viewModel.context.viewState.timelineState.focussedEvent == .init(eventID: "t4", appearance: .immediate))
    }
    
    @Test
    func focusLoadedItem() async throws {
        // Given a room with 3 items loaded in a live timeline.
        let items = [TextRoomTimelineItem(eventID: "t1"),
                     TextRoomTimelineItem(eventID: "t2"),
                     TextRoomTimelineItem(eventID: "t3")]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        
        let viewModel = makeViewModel(timelineController: timelineController)
        #expect(timelineController.focusOnEventTimelineSizeCallsCount == 0)
        #expect(viewModel.context.viewState.timelineState.isLive)
        #expect(viewModel.context.viewState.timelineState.focussedEvent == nil)
        
        // When focussing on a loaded item.
        let deferred = deferFailure(viewModel.context.$viewState, timeout: .milliseconds(300)) { !$0.timelineState.isLive }
        await viewModel.focusOnEvent(eventID: "t1")
        try await deferred.fulfill()
        
        // Then the timeline should remain live and the item should be focussed.
        #expect(timelineController.focusOnEventTimelineSizeCallsCount == 0)
        #expect(viewModel.context.viewState.timelineState.isLive)
        #expect(viewModel.context.viewState.timelineState.focussedEvent == .init(eventID: "t1", appearance: .animated))
    }
    
    @Test
    func focusLive() async throws {
        // Given a room with a non-live timeline focussed on a particular event.
        let items = [TextRoomTimelineItem(eventID: "t1"),
                     TextRoomTimelineItem(eventID: "t2"),
                     TextRoomTimelineItem(eventID: "t3")]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        
        let viewModel = makeViewModel(timelineController: timelineController)
        
        var deferred = deferFulfillment(viewModel.context.$viewState) { !$0.timelineState.isLive }
        await viewModel.focusOnEvent(eventID: "t4")
        try await deferred.fulfill()
        
        #expect(timelineController.focusLiveCallsCount == 0)
        #expect(!viewModel.context.viewState.timelineState.isLive)
        #expect(viewModel.context.viewState.timelineState.focussedEvent == .init(eventID: "t4", appearance: .immediate))
        
        // When switching back to a live timeline.
        deferred = deferFulfillment(viewModel.context.$viewState) { $0.timelineState.isLive }
        viewModel.context.send(viewAction: .focusLive)
        try await deferred.fulfill()
        
        // Then the timeline should switch back to being live and the event focus should be removed.
        #expect(timelineController.focusLiveCallsCount == 1)
        #expect(viewModel.context.viewState.timelineState.isLive)
        #expect(viewModel.context.viewState.timelineState.focussedEvent == nil)
    }
    
    @Test
    func initialFocusViewState() {
        let timelineController = TimelineControllerMock(.init())
        
        let viewModel = makeViewModel(focussedEventID: "t10", timelineController: timelineController)
        #expect(viewModel.context.viewState.timelineState.focussedEvent == .init(eventID: "t10", appearance: .immediate))
    }
    
    // MARK: - Read Receipts
    
    @Test
    func sendReadReceipt() async throws {
        // Given a room with only text items in the timeline
        let items = [TextRoomTimelineItem(eventID: "t1"),
                     TextRoomTimelineItem(eventID: "t2"),
                     TextRoomTimelineItem(eventID: "t3")]
        let (viewModel, _, timelineProxy, _) = readReceiptsConfiguration(with: items)
        
        // When sending a read receipt for the last item.
        try viewModel.context.send(viewAction: .sendReadReceiptIfNeeded(#require(items.last?.id)))
        try await Task.sleep(for: .milliseconds(100))
        
        // Then the receipt should be sent.
        #expect(timelineProxy.sendReadReceiptForTypeCalled == true)
        let arguments = timelineProxy.sendReadReceiptForTypeReceivedArguments
        #expect(arguments?.eventID == "t3")
        #expect(arguments?.type == .read)
    }
    
    @Test
    func sendReadReceiptWithoutEvents() async throws {
        // Given a room with only virtual items.
        let items = [SeparatorRoomTimelineItem(uniqueID: .init("v1")),
                     SeparatorRoomTimelineItem(uniqueID: .init("v2")),
                     SeparatorRoomTimelineItem(uniqueID: .init("v3"))]
        let (viewModel, _, timelineProxy, _) = readReceiptsConfiguration(with: items)
        
        // When sending a read receipt for the last item.
        try viewModel.context.send(viewAction: .sendReadReceiptIfNeeded(#require(items.last?.id)))
        try await Task.sleep(for: .milliseconds(100))
        
        // Then nothing should be sent.
        #expect(timelineProxy.sendReadReceiptForTypeCalled == false)
    }
    
    @Test
    func sendReadReceiptVirtualLast() async throws {
        // Given a room where the last event is a virtual item.
        let items: [RoomTimelineItemProtocol] = [TextRoomTimelineItem(eventID: "t1"),
                                                 TextRoomTimelineItem(eventID: "t2"),
                                                 SeparatorRoomTimelineItem(uniqueID: .init("v3"))]
        let (viewModel, _, _, _) = readReceiptsConfiguration(with: items)
        
        // When sending a read receipt for the last item.
        try viewModel.context.send(viewAction: .sendReadReceiptIfNeeded(#require(items.last?.id)))
        try await Task.sleep(for: .milliseconds(100))
    }
    
    // swiftlint:disable:next large_tuple
    private func readReceiptsConfiguration(with items: [RoomTimelineItemProtocol]) -> (TimelineViewModel,
                                                                                       JoinedRoomProxyMock,
                                                                                       TimelineProxyMock,
                                                                                       TimelineControllerMock) {
        let timelineProxy = TimelineProxyMock()
        timelineProxy.sendReadReceiptForTypeReturnValue = .success(())
        
        let roomProxy = JoinedRoomProxyMock(.init(name: ""))
        roomProxy.timeline = timelineProxy
        
        let timelineController = TimelineControllerMock(.init(roomProxy: roomProxy, timelineItems: items))
        
        let viewModel = TimelineViewModel(roomProxy: roomProxy,
                                          timelineController: timelineController,
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        return (viewModel, roomProxy, timelineProxy, timelineController)
    }
    
    @Test
    func showReadReceipts() async throws {
        let receipts: [ReadReceipt] = [.init(userID: "@alice:matrix.org", formattedTimestamp: "12:00"),
                                       .init(userID: "@charlie:matrix.org", formattedTimestamp: "11:00")]
        // Given 3 messages from Bob where the middle message has a reaction.
        let message = TextRoomTimelineItem(text: "Test",
                                           sender: "bob",
                                           addReadReceipts: receipts)
        let id = message.id
        
        // When showing them in a timeline.
        let timelineController = TimelineControllerMock(.init(timelineItems: [message]))
        let viewModel = TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "", members: [RoomMemberProxyMock.mockAlice, RoomMemberProxyMock.mockCharlie])),
                                          timelineController: timelineController,
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { value in
            value.bindings.readReceiptsSummaryInfo?.orderedReceipts == receipts
        }
        
        viewModel.context.send(viewAction: .displayReadReceipts(itemID: id))
        try await deferred.fulfill()
    }
    
    @Test
    func showManageUserAsAdmin() async throws {
        let viewModel = TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "",
                                                                               members: [RoomMemberProxyMock.mockAdmin,
                                                                                         RoomMemberProxyMock.mockAlice],
                                                                               ownUserID: RoomMemberProxyMock.mockAdmin.userID)),
                                          timelineController: TimelineControllerMock(.init()),
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        
        var deferred = deferFulfillment(viewModel.context.$viewState) { value in
            value.canCurrentUserKick && value.canCurrentUserBan
        }
        
        try await deferred.fulfill()
        
        deferred = deferFulfillment(viewModel.context.$viewState) { value in
            value.bindings.manageMemberViewModel != nil
        }
        
        viewModel.context.send(viewAction: .tappedOnSenderDetails(sender: .init(with: RoomMemberProxyMock.mockAlice)))
        try await deferred.fulfill()
        
        #expect(viewModel.context.manageMemberViewModel?.id == RoomMemberProxyMock.mockAlice.userID)
        #expect(viewModel.context.manageMemberViewModel?.state.permissions.canBan == true)
        #expect(viewModel.context.manageMemberViewModel?.state.permissions.canKick == true)
        #expect(viewModel.context.manageMemberViewModel?.state.isKickDisabled == false)
        #expect(viewModel.context.manageMemberViewModel?.state.isBanUnbanDisabled == false)
    }
    
    @Test
    func showDetailsForAnAdmin() async throws {
        let viewModel = TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "",
                                                                               members: [RoomMemberProxyMock.mockAdmin,
                                                                                         RoomMemberProxyMock.mockAlice],
                                                                               ownUserID: RoomMemberProxyMock.mockAlice.userID)),
                                          timelineController: TimelineControllerMock(.init()),
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        
        var deferredState = deferFulfillment(viewModel.context.$viewState) { value in
            !value.canCurrentUserKick && !value.canCurrentUserBan
        }
        
        try await deferredState.fulfill()
        
        deferredState = deferFulfillment(viewModel.context.$viewState) { value in
            value.bindings.manageMemberViewModel != nil
        }
        
        viewModel.context.send(viewAction: .tappedOnSenderDetails(sender: .init(with: RoomMemberProxyMock.mockAdmin)))
        try await deferredState.fulfill()
        
        #expect(viewModel.context.manageMemberViewModel?.state.permissions.canBan == false)
        #expect(viewModel.context.manageMemberViewModel?.state.permissions.canKick == false)
        #expect(viewModel.context.manageMemberViewModel?.state.isKickDisabled == true)
        #expect(viewModel.context.manageMemberViewModel?.state.isBanUnbanDisabled == true)
        #expect(viewModel.context.manageMemberViewModel?.id == RoomMemberProxyMock.mockAdmin.userID)
    }
    
    @Test
    func showDetailsForABannedUser() async throws {
        let viewModel = TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "",
                                                                               members: [RoomMemberProxyMock.mockAdmin,
                                                                                         RoomMemberProxyMock.mockBanned[0]],
                                                                               ownUserID: RoomMemberProxyMock.mockAdmin.userID)),
                                          timelineController: TimelineControllerMock(.init()),
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        
        var deferredState = deferFulfillment(viewModel.context.$viewState) { value in
            value.canCurrentUserKick && value.canCurrentUserBan
        }
        
        try await deferredState.fulfill()
        
        deferredState = deferFulfillment(viewModel.context.$viewState) { value in
            value.bindings.manageMemberViewModel != nil
        }
        
        viewModel.context.send(viewAction: .tappedOnSenderDetails(sender: .init(with: RoomMemberProxyMock.mockBanned[0])))
        try await deferredState.fulfill()
        
        #expect(viewModel.context.manageMemberViewModel?.state.permissions.canBan == true)
        #expect(viewModel.context.manageMemberViewModel?.state.permissions.canKick == true)
        #expect(viewModel.context.manageMemberViewModel?.state.isKickDisabled == true)
        #expect(viewModel.context.manageMemberViewModel?.state.isBanUnbanDisabled == false)
        #expect(viewModel.context.manageMemberViewModel?.state.isMemberBanned == true)
        #expect(viewModel.context.manageMemberViewModel?.id == RoomMemberProxyMock.mockBanned[0].userID)
    }
    
    // MARK: - Pins
    
    @Test
    func pinnedEvents() async throws {
        var configuration = JoinedRoomProxyMockConfiguration(name: "",
                                                             pinnedEventIDs: .init(["test1"]))
        let roomProxyMock = JoinedRoomProxyMock(configuration)
        let infoSubject = CurrentValueSubject<RoomInfoProxyProtocol, Never>(RoomInfoProxyMock(configuration))
        roomProxyMock.infoPublisher = infoSubject.asCurrentValuePublisher()
        
        let viewModel = TimelineViewModel(roomProxy: roomProxyMock,
                                          timelineController: TimelineControllerMock(.init()),
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        #expect(configuration.pinnedEventIDs == viewModel.context.viewState.pinnedEventIDs)
        
        configuration.pinnedEventIDs = ["test1", "test2"]
        let deferred = deferFulfillment(viewModel.context.$viewState) { value in
            value.pinnedEventIDs == ["test1", "test2"]
        }
        infoSubject.send(RoomInfoProxyMock(configuration))
        try await deferred.fulfill()
    }
    
    @Test
    func canUserPinEvents() async throws {
        let configuration = JoinedRoomProxyMockConfiguration(name: "",
                                                             powerLevelsConfiguration: .init(canUserPin: true))
        let roomProxyMock = JoinedRoomProxyMock(configuration)
        let infoSubject = CurrentValueSubject<RoomInfoProxyProtocol, Never>(RoomInfoProxyMock(configuration))
        roomProxyMock.infoPublisher = infoSubject.asCurrentValuePublisher()
        
        let viewModel = TimelineViewModel(roomProxy: roomProxyMock,
                                          timelineController: TimelineControllerMock(.init()),
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        
        var deferred = deferFulfillment(viewModel.context.$viewState) { value in
            value.canCurrentUserPin
        }
        try await deferred.fulfill()
        
        let powerLevelsProxyMock = RoomPowerLevelsProxyMock(.init())
        powerLevelsProxyMock.canOwnUserPinOrUnpinReturnValue = false
        
        let roomInfoProxyMock = RoomInfoProxyMock(configuration)
        roomInfoProxyMock.powerLevels = powerLevelsProxyMock
        
        deferred = deferFulfillment(viewModel.context.$viewState) { value in
            !value.canCurrentUserPin
        }
        infoSubject.send(roomInfoProxyMock)
        try await deferred.fulfill()
    }
    
    // MARK: - Tap Actions
    
    @Test
    func tapSendInfoEncryptionAuthentictyDisplaysAlert() {
        // Given a room with an event whose authenticity could not be verified
        let items = [TextRoomTimelineItem(eventID: "t1", encryptionAuthenticity: .verificationViolation(color: .red))]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        #expect(viewModel.state.bindings.alertInfo == nil)
        
        viewModel.process(viewAction: .itemSendInfoTapped(itemID: items[0].id))
        
        #expect(viewModel.state.bindings.alertInfo?.title == "Encrypted by a previously-verified user.")
    }
    
    @Test
    func tapSendInfoEncryptionForwarderDisplaysAlert() {
        // Given a room with an event whose key was forwarded
        let items = [TextRoomTimelineItem(eventID: "t1", keyForwarder: .test)]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        #expect(viewModel.state.bindings.alertInfo == nil)
        
        viewModel.process(viewAction: .itemSendInfoTapped(itemID: items[0].id))
        
        #expect(viewModel.state.bindings.alertInfo?.title == "alice (@alice:matrix.org) shared this message since you were not in the room when it was sent.")
    }
    
    @Test
    func tapSendInfoSendingFailedDisplaysAlertWithActions() {
        // Given a room with a message that failed to send for a known reason
        let items = [TextRoomTimelineItem(eventID: "t1", sendFailure: .unknown(reason: "M_TOO_LARGE"))]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        timelineController.pendingSendTargetForReturnValue = .event
        let viewModel = makeViewModel(timelineController: timelineController)
        
        viewModel.process(viewAction: .itemSendInfoTapped(itemID: items[0].id))
        
        // Then the reason and both recovery actions are offered
        #expect(viewModel.state.bindings.alertInfo?.message == "M_TOO_LARGE")
        #expect(viewModel.state.bindings.alertInfo?.verticalButtons?.count == 2)
    }
    
    @Test
    func tapSendInfoSendingFailedWithoutSendHandleStillDisplaysAlert() {
        // Given a failed message whose send handle can no longer be found
        let items = [TextRoomTimelineItem(eventID: "t1", sendFailure: .unknown(reason: "M_TOO_LARGE"))]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        viewModel.process(viewAction: .itemSendInfoTapped(itemID: items[0].id))
        
        // Then the reason is still shown, without any actions to recover with
        #expect(viewModel.state.bindings.alertInfo?.message == "M_TOO_LARGE")
        #expect(viewModel.state.bindings.alertInfo?.verticalButtons == nil)
    }
    
    // MARK: - Redaction
    
    @Test
    func redactionAsksForConfirmation() async throws {
        // Given a timeline containing a message that has been sent.
        let item = TextRoomTimelineItem(text: "Hello", sender: "bob")
        let timelineController = TimelineControllerMock(.init(timelineItems: [item]))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        // When choosing to remove it.
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.bindings.redactConfirmationInfo?.id == item.id }
        viewModel.context.send(viewAction: .handleTimelineItemMenuAction(itemID: item.id, action: .redact(isMedia: false)))
        
        // Then a confirmation should be shown without anything being redacted yet.
        try await deferred.fulfill()
        #expect(!timelineController.redactReasonCalled)
    }
    
    @Test
    func redactionSendsTheReason() async throws {
        // Given a timeline showing a redaction confirmation.
        let item = TextRoomTimelineItem(text: "Hello", sender: "bob")
        let timelineController = TimelineControllerMock(.init(timelineItems: [item]))
        let viewModel = makeViewModel(timelineController: timelineController)
        let deferredConfirmation = deferFulfillment(viewModel.context.$viewState) { $0.bindings.redactConfirmationInfo != nil }
        viewModel.context.send(viewAction: .handleTimelineItemMenuAction(itemID: item.id, action: .redact(isMedia: false)))
        try await deferredConfirmation.fulfill()
        
        // When confirming the removal with a reason.
        // The redaction runs in an unstructured task, so wait for the call rather than asserting straight after.
        await waitForConfirmation { confirmation in
            timelineController.redactReasonClosure = { _, _ in confirmation() }
            viewModel.context.send(viewAction: .redactConfirmed(itemID: item.id, reason: "Posted in the wrong room"))
        }
        
        // Then the reason should be sent with the redaction and the confirmation dismissed.
        #expect(timelineController.redactReasonReceivedArguments?.reason == "Posted in the wrong room")
        #expect(viewModel.context.redactConfirmationInfo == nil)
    }
    
    @Test
    func redactionIgnoresABlankReason() async {
        // Given a timeline containing a message that has been sent.
        let item = TextRoomTimelineItem(text: "Hello", sender: "bob")
        let timelineController = TimelineControllerMock(.init(timelineItems: [item]))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        // When confirming the removal without typing a reason.
        await waitForConfirmation { confirmation in
            timelineController.redactReasonClosure = { _, _ in confirmation() }
            viewModel.context.send(viewAction: .redactConfirmed(itemID: item.id, reason: "   "))
        }
        
        // Then no reason should be sent, behaving exactly as it did before the confirmation existed.
        #expect(timelineController.redactReasonReceivedArguments?.reason == nil)
    }
    
    @Test
    func redactionCanBeCancelled() async throws {
        // Given a timeline showing a redaction confirmation.
        let item = TextRoomTimelineItem(text: "Hello", sender: "bob")
        let timelineController = TimelineControllerMock(.init(timelineItems: [item]))
        let viewModel = makeViewModel(timelineController: timelineController)
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.bindings.redactConfirmationInfo != nil }
        viewModel.context.send(viewAction: .handleTimelineItemMenuAction(itemID: item.id, action: .redact(isMedia: false)))
        try await deferred.fulfill()
        
        // When dismissing the sheet without confirming.
        viewModel.context.redactConfirmationInfo = nil
        
        // Then nothing should be redacted.
        #expect(!timelineController.redactReasonCalled)
    }
    
    @Test
    func redactionOfAnUnsentMessageSkipsTheConfirmation() async {
        // Given a message that was never sent, so has nobody to give a reason to.
        let timelineController = TimelineControllerMock(.init(timelineItems: []))
        let viewModel = makeViewModel(timelineController: timelineController)
        let itemID = TimelineItemIdentifier.event(uniqueID: .init(UUID().uuidString),
                                                  eventOrTransactionID: .transactionID(UUID().uuidString))
        
        // When choosing to remove it.
        await waitForConfirmation { confirmation in
            timelineController.redactReasonClosure = { _, _ in confirmation() }
            viewModel.context.send(viewAction: .handleTimelineItemMenuAction(itemID: itemID, action: .redact(isMedia: false)))
        }
        
        // Then it should be redacted immediately, with no reason and no confirmation.
        #expect(viewModel.context.redactConfirmationInfo == nil)
        #expect(timelineController.redactReasonReceivedArguments?.reason == nil)
    }
    
    // MARK: - Selection
    
    @Test
    func forwardMenuActionStartsSelection() async throws {
        let items = [TextRoomTimelineItem(eventID: "$1"), TextRoomTimelineItem(eventID: "$2")]
        let viewModel = makeViewModel(items: items)
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            if case .composer(action: .removeFocus) = action {
                return true
            }
            return false
        }
        viewModel.process(viewAction: .handleTimelineItemMenuAction(itemID: items[0].id, action: .forward(itemID: items[0].id)))
        try await deferred.fulfill()
        
        #expect(viewModel.state.messageSelection.isActive)
        #expect(viewModel.state.messageSelection.selectedEventIDs == ["$1"])
    }
    
    @Test
    func forwardMenuActionStartsSelectionInThePinnedTimeline() {
        let items = [TextRoomTimelineItem(eventID: "$1")]
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init(timelineKind: .pinned, timelineItems: items)))
        
        viewModel.process(viewAction: .handleTimelineItemMenuAction(itemID: items[0].id, action: .forward(itemID: items[0].id)))
        
        #expect(viewModel.state.messageSelection.selectedEventIDs == ["$1"])
    }
    
    @Test
    func forwardMenuActionForwardsTheMessageInTheMediaTimeline() async throws {
        let items = [TextRoomTimelineItem(eventID: "$1")]
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init(timelineKind: .media(.mediaFilesScreen), timelineItems: items)))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            if case .displayMessageForwarding(let forwardingPayload) = action {
                return forwardingPayload.ids == [items[0].id]
            }
            return false
        }
        viewModel.process(viewAction: .handleTimelineItemMenuAction(itemID: items[0].id, action: .forward(itemID: items[0].id)))
        try await deferred.fulfill()
        
        #expect(!viewModel.state.messageSelection.isActive)
    }
    
    @Test
    func forwardSelectionUsesTimelineOrder() async throws {
        let items = (1...4).map { TextRoomTimelineItem(eventID: "$\($0)") }
        let viewModel = makeViewModel(items: items)
        
        // Select the last message first, then the second one.
        startSelection(items[3].id, in: viewModel)
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[1].id))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            if case .displayMessageForwarding(let forwardingPayload) = action {
                return forwardingPayload.ids == [items[1].id, items[3].id] && forwardingPayload.contents.count == 2
            }
            return false
        }
        viewModel.process(viewAction: .forwardMessageSelection)
        try await deferred.fulfill()
        
        // The selection is kept until the forwarding completes, so cancelling the picker returns to it.
        #expect(viewModel.state.messageSelection.selectedEventIDs == ["$2", "$4"])
    }
    
    @Test
    func forwardingCompletionClearsTheSelection() {
        let items = [TextRoomTimelineItem(eventID: "$1"), TextRoomTimelineItem(eventID: "$2")]
        let viewModel = makeViewModel(items: items)
        
        startSelection(items[0].id, in: viewModel)
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[1].id))
        viewModel.clearMessageSelection()
        
        #expect(!viewModel.state.messageSelection.isActive)
    }
    
    @Test
    func toggleSelectionAddsAndRemovesItems() {
        let items = [TextRoomTimelineItem(eventID: "$1"), TextRoomTimelineItem(eventID: "$2")]
        let viewModel = makeViewModel(items: items)
        
        // Toggling before entering the selection does nothing.
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[0].id))
        #expect(!viewModel.state.messageSelection.isActive)
        
        startSelection(items[0].id, in: viewModel)
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[1].id))
        #expect(viewModel.state.messageSelection.selectedEventIDs == ["$1", "$2"])
        #expect(viewModel.state.messageSelection.count == 2)
        
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[0].id))
        #expect(viewModel.state.messageSelection.selectedEventIDs == ["$2"])
        
        // Deselecting the last item keeps the selection going, with nothing selected.
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[1].id))
        #expect(viewModel.state.messageSelection.isActive)
        #expect(viewModel.state.messageSelection.selectedEventIDs.isEmpty)
        
        // Selecting again still works.
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[0].id))
        #expect(viewModel.state.messageSelection.selectedEventIDs == ["$1"])
    }
    
    @Test
    func clearMessageSelectionEndsTheSelection() {
        let items = [TextRoomTimelineItem(eventID: "$1"), TextRoomTimelineItem(eventID: "$2")]
        let viewModel = makeViewModel(items: items)
        
        startSelection(items[0].id, in: viewModel)
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[1].id))
        viewModel.process(viewAction: .clearMessageSelection)
        
        #expect(!viewModel.state.messageSelection.isActive)
        #expect(viewModel.state.messageSelection.selectedEventIDs.isEmpty)
    }
    
    @Test
    func nonSelectableItemsAreIgnored() {
        let text = TextRoomTimelineItem(eventID: "$1")
        let state = StateRoomTimelineItem(id: .randomEvent,
                                          body: "Alice joined",
                                          timestamp: .mock,
                                          isOutgoing: false,
                                          isEditable: false,
                                          canBeRepliedTo: false,
                                          sender: .init(id: "@alice:matrix.org"))
        let redacted = RedactedRoomTimelineItem(id: .randomEvent,
                                                body: "Message removed",
                                                timestamp: .mock,
                                                isOutgoing: false,
                                                isEditable: false,
                                                canBeRepliedTo: false,
                                                sender: .init(id: "@alice:matrix.org"))
        let localEcho = TextRoomTimelineItem(id: .event(uniqueID: .init("local"), eventOrTransactionID: .transactionID("txn")),
                                             timestamp: .mock,
                                             isOutgoing: true,
                                             isEditable: false,
                                             canBeRepliedTo: true,
                                             sender: .init(id: "@bob:matrix.org"),
                                             content: .init(body: "Sending"))
        let poll = PollRoomTimelineItem.mock(poll: .emptyDisclosed)
        let nonSelectableItems: [RoomTimelineItemProtocol] = [state, redacted, localEcho, poll]
        let viewModel = makeViewModel(items: [text] + nonSelectableItems)
        
        startSelection(state.id, in: viewModel)
        #expect(!viewModel.state.messageSelection.isActive)
        
        startSelection(text.id, in: viewModel)
        for item in nonSelectableItems {
            viewModel.process(viewAction: .toggleMessageSelection(itemID: item.id))
        }
        #expect(viewModel.state.messageSelection.selectedEventIDs == ["$1"])
    }
    
    @Test
    func selectionIsLimited() {
        let items = (0...TimelineMessageSelectionState.limit).map { TextRoomTimelineItem(eventID: "$\($0)") }
        let userIndicatorController = UserIndicatorControllerMock()
        let viewModel = makeViewModel(items: items, userIndicatorController: userIndicatorController)
        
        startSelection(items[0].id, in: viewModel)
        for item in items.dropFirst() {
            viewModel.process(viewAction: .toggleMessageSelection(itemID: item.id))
        }
        
        #expect(viewModel.state.messageSelection.count == TimelineMessageSelectionState.limit)
        #expect(viewModel.state.messageSelection.isAtLimit)
        #expect(!viewModel.state.messageSelection.contains(items.last?.id.eventID))
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 1)
    }
    
    @Test
    func selectionIsPrunedWhenItemsBecomeUnselectable() async throws {
        let items = [TextRoomTimelineItem(eventID: "$1"), TextRoomTimelineItem(eventID: "$2")]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        startSelection(items[0].id, in: viewModel)
        viewModel.process(viewAction: .toggleMessageSelection(itemID: items[1].id))
        #expect(viewModel.state.messageSelection.count == 2)
        
        // The first message gets redacted by someone else.
        let redacted = RedactedRoomTimelineItem(id: items[0].id,
                                                body: "Message removed",
                                                timestamp: .mock,
                                                isOutgoing: false,
                                                isEditable: false,
                                                canBeRepliedTo: false,
                                                sender: .init(id: "@alice:matrix.org"))
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.messageSelection.selectedEventIDs == ["$2"] }
        timelineController.callbacks.send(.updatedTimelineItems(timelineItems: [redacted, items[1]], isSwitchingTimelines: false))
        try await deferred.fulfill()
    }
    
    @Test
    func selectionIsClearedWhenSwitchingTimelines() async throws {
        let items = [TextRoomTimelineItem(eventID: "$1")]
        let timelineController = TimelineControllerMock(.init(timelineItems: items))
        let viewModel = makeViewModel(timelineController: timelineController)
        
        startSelection(items[0].id, in: viewModel)
        #expect(viewModel.state.messageSelection.isActive)
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { !$0.messageSelection.isActive }
        timelineController.callbacks.send(.updatedTimelineItems(timelineItems: items, isSwitchingTimelines: true))
        try await deferred.fulfill()
    }
    
    // MARK: - Attachments
    
    @Test
    func cameraAttachmentOpensThePickerWhenTheCameraIsAvailable() async throws {
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init()))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case .displayCameraPicker = action else { return false }
            return true
        }
        viewModel.process(composerAction: .attach(.camera))
        try await deferred.fulfill()
    }
    
    @Test
    func cameraAttachmentShowsAnErrorWhenTheCameraIsUnavailable() async throws {
        let userIndicatorController = UserIndicatorControllerMock()
        let viewModel = makeViewModel(timelineController: TimelineControllerMock(.init()),
                                      userIndicatorController: userIndicatorController,
                                      appMediator: AppMediatorMock(.init(isCameraAvailable: false)))
        
        let deferredFailure = deferFailure(viewModel.actions, timeout: .milliseconds(300)) { action in
            guard case .displayCameraPicker = action else { return false }
            return true
        }
        viewModel.process(composerAction: .attach(.camera))
        try await deferredFailure.fulfill()
        
        #expect(userIndicatorController.submitIndicatorDelayReceivedArguments?.indicator.title == L10n.errorCameraUnavailable)
    }
    
    @Test("A sticker picked from the sticker picker is sent to the timeline")
    func sendSticker() async throws {
        let sticker = try ImagePack.Image(shortcode: "cat", body: "A cat",
                                          mediaSource: MediaSourceProxy(url: #require(URL(string: "mxc://example.org/cat")), mimeType: nil))
        let timelineController = TimelineControllerMock(.init())
        let viewModel = makeViewModel(timelineController: timelineController)
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case .displayExpressionPicker(mode: .sticker, _, _) = action else { return false }
            return true
        }
        viewModel.process(composerAction: .attach(.sticker))
        guard case let .displayExpressionPicker(_, _, continuation) = try await deferred.fulfill() else { return }
        
        await waitForConfirmation("The sticker is sent") { confirmation in
            timelineController.sendStickerClosure = { image in
                #expect(image == sticker)
                confirmation()
                return .success(())
            }
            continuation.yield(.customImage(sticker))
        }
    }
    
    // MARK: - Reaction effects
    
    @Test("Adding a celebration reaction plays its effect from the reaction",
          arguments: [("🎉", ParticleEmitterType.confetti), ("🎉\u{FE0F}", .confetti), ("🎊", .confetti), ("🥳", .confetti),
                      ("❤️", .hearts(colors: [.systemRed, .systemPink])), ("❤", .hearts(colors: [.systemRed, .systemPink])),
                      ("♥️", .hearts(colors: [.systemRed, .systemPink])),
                      ("❤️\u{200D}🩹", .hearts(colors: [.systemRed, .systemPink])), ("😍", .hearts(colors: [.systemRed, .systemPink])), ("💖", .hearts(colors: [.systemPink])),
                      ("💙", .hearts(colors: [.systemBlue])), ("🖤", .hearts(colors: [.black, .darkGray])),
                      ("❄️", .snowfall), ("☃️", .snowfall), ("🌧️", .rainfall), ("⛈️", .rainfall), ("🌦️", .rainfall), ("☔️", .rainfall),
                      ("🔥", .fire),
                      ("✨️", .sparkles), ("✨", .sparkles), ("❇️", .sparkles), ("🌟", .sparkles), ("💫", .sparkles), ("🎆", .fireworks), ("🎇", .fireworks), ("🧨", .fireworks)])
    func playEffectForAddedReaction(key: String, type: ParticleEmitterType) async throws {
        // Given a message the user hasn't reacted to.
        let item = TextRoomTimelineItem(text: "Message", sender: "bob")
        let viewModel = makeReactionEffectsViewModel(item: item)
        
        // When adding a celebration reaction to it.
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.pendingReactionEffect != nil }
        viewModel.process(viewAction: .toggleReaction(key: key, itemID: item.id))
        try await deferred.fulfill()
        
        // Then the reaction is flagged for its effect, which plays once the reaction reports its position.
        #expect(viewModel.state.pendingReactionEffect?.itemID == item.id)
        #expect(viewModel.state.pendingReactionEffect?.key == key)
        #expect(viewModel.state.pendingReactionEffect?.type == type)
        
        viewModel.process(viewAction: .playReactionEffect(origin: CGPoint(x: 10, y: 20)))
        
        #expect(viewModel.state.pendingReactionEffect == nil)
        #expect(viewModel.state.particleEffect?.origin == CGPoint(x: 10, y: 20))
    }
    
    @Test
    func playEffectOnlyForAddedTadaReactions() async throws {
        // Given a message the user has already sent a tada reaction to.
        let sender = "@bob:server.com"
        let reactions = [AggregatedReaction(accountOwnerID: sender, key: "🎉", senders: [.init(id: sender, timestamp: .mock)])]
        let item = TextRoomTimelineItem(id: .randomEvent,
                                        timestamp: .mock,
                                        isOutgoing: true,
                                        isEditable: true,
                                        canBeRepliedTo: true,
                                        sender: .init(id: sender, displayName: "bob"),
                                        content: .init(body: "Message"),
                                        properties: RoomTimelineItemProperties(reactions: reactions))
        let viewModel = makeReactionEffectsViewModel(item: item)
        
        // When removing that reaction, or adding a different one.
        let deferred = deferFailure(viewModel.context.$viewState, timeout: .milliseconds(300)) { $0.pendingReactionEffect != nil }
        viewModel.process(viewAction: .toggleReaction(key: "🎉", itemID: item.id))
        viewModel.process(viewAction: .toggleReaction(key: "🦄", itemID: item.id))
        
        // Then no effect plays.
        try await deferred.fulfill()
    }
    
    @Test
    func discardUnshownPendingReactionEffect() async throws {
        let item = TextRoomTimelineItem(text: "Message", sender: "bob")
        let viewModel = makeReactionEffectsViewModel(item: item)
        
        // When adding a tada reaction that never reports its position.
        var deferred = deferFulfillment(viewModel.context.$viewState) { $0.pendingReactionEffect != nil }
        viewModel.process(viewAction: .toggleReaction(key: "🎉", itemID: item.id))
        try await deferred.fulfill()
        
        // Then it stops waiting, so it won't burst whenever the pill is next shown.
        deferred = deferFulfillment(viewModel.context.$viewState) { $0.pendingReactionEffect == nil }
        try await deferred.fulfill()
    }
    
    @Test
    func playEffectForTadaReactionAddedFromTheItemMenu() async throws {
        let item = TextRoomTimelineItem(text: "Message", sender: "bob")
        let viewModel = makeReactionEffectsViewModel(item: item)
        
        // When adding a tada reaction through the interaction handler.
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.pendingReactionEffect != nil }
        viewModel.process(viewAction: .handleTimelineItemMenuAction(itemID: item.id, action: .toggleReaction(key: "🎉")))
        try await deferred.fulfill()
        
        // Then it is flagged for its effect too.
        #expect(viewModel.state.pendingReactionEffect?.itemID == item.id)
    }
    
    @Test
    func skipReactionEffectOfHiddenReaction() async throws {
        let item = TextRoomTimelineItem(text: "Message", sender: "bob")
        let viewModel = makeReactionEffectsViewModel(item: item)
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.pendingReactionEffect != nil }
        viewModel.process(viewAction: .toggleReaction(key: "🎉", itemID: item.id))
        try await deferred.fulfill()
        
        // When the reaction is collapsed away and reports no origin.
        viewModel.process(viewAction: .playReactionEffect(origin: nil))
        
        // Then nothing plays and the effect isn't left pending.
        #expect(viewModel.state.pendingReactionEffect == nil)
        #expect(viewModel.state.particleEffect == nil)
    }
    
    @Test
    func playEffectForIncomingTadaReactionOnce() async throws {
        let item = TextRoomTimelineItem(text: "Message", sender: "alice")
        let timelineController = TimelineControllerMock(.init(timelineItems: [item]))
        let viewModel = makeReactionEffectsViewModel(item: item, timelineController: timelineController)
        let reactedItem = item.reacted(by: "@charlie:server.com", at: .now)
        
        // When someone else reacts with a tada.
        let deferred = deferFulfillment(viewModel.context.$viewState) { $0.pendingReactionEffect != nil }
        timelineController.callbacks.send(.updatedTimelineItems(timelineItems: [reactedItem], isSwitchingTimelines: false))
        try await deferred.fulfill()
        
        // Then its effect plays.
        #expect(viewModel.state.pendingReactionEffect?.itemID == item.id)
        viewModel.process(viewAction: .playReactionEffect(origin: CGPoint(x: 10, y: 20)))
        
        // But not again when the item is updated or scrolled back into view.
        let deferredFailure = deferFailure(viewModel.context.$viewState, timeout: .milliseconds(300)) { $0.pendingReactionEffect != nil }
        timelineController.callbacks.send(.updatedTimelineItems(timelineItems: [reactedItem], isSwitchingTimelines: false))
        try await deferredFailure.fulfill()
    }
    
    @Test
    func skipReactionEffectsOfHistoricAndOwnReactions() async throws {
        let item = TextRoomTimelineItem(text: "Message", sender: "alice")
        let otherItem = TextRoomTimelineItem(text: "Other message", sender: "alice")
        let timelineController = TimelineControllerMock(.init(timelineItems: [item, otherItem]))
        let viewModel = makeReactionEffectsViewModel(item: item, timelineController: timelineController)
        
        // When loading a tada sent before the timeline was opened and one sent by the user.
        let deferred = deferFailure(viewModel.context.$viewState, timeout: .milliseconds(300)) { $0.pendingReactionEffect != nil }
        timelineController.callbacks.send(.updatedTimelineItems(timelineItems: [item.reacted(by: "@charlie:server.com", at: .distantPast),
                                                                                otherItem.reacted(by: RoomMemberProxyMock.mockMe.userID, at: .now)],
                                                                isSwitchingTimelines: false))
        
        // Then neither plays an effect, the user's own reactions play theirs when they add them.
        try await deferred.fulfill()
    }
    
    // MARK: - Direct chats
    
    @Test("Inviting the other person back into a DM they left invites them")
    func inviteOtherDMUserBack() async throws {
        let otherPerson = RoomMemberProxyMock(with: .init(userID: "@bob:matrix.org", displayName: "Bob", membership: .leave))
        let roomProxy = JoinedRoomProxyMock(.init(isDirect: true, members: [.mockMe, otherPerson]))
        let invitedUserIDs = PassthroughSubject<String, Never>()
        roomProxy.inviteUserIDClosure = { userID in
            invitedUserIDs.send(userID)
            return .success(())
        }
        let viewModel = makeViewModel(roomProxy: roomProxy, timelineController: TimelineControllerMock(.init()))
        
        // Given the invite again alert shown when focussing the composer.
        viewModel.process(composerAction: .composerFocusedChanged(isFocused: true))
        let alertInfo = try #require(viewModel.state.bindings.alertInfo)
        #expect(alertInfo.id == .inviteAgain)
        
        // When accepting it.
        let deferred = deferFulfillment(invitedUserIDs) { $0 == otherPerson.userID }
        alertInfo.primaryButton.action?()
        
        // Then the other person is invited back.
        try await deferred.fulfill()
    }
    
    // MARK: - Link previews
    
    @Test("A room's link previews stay off until its encryption state is known")
    func linkPreviewsModeWaitsForEncryptionState() {
        let userSettings = UserSettings.mock()
        userSettings.app.unencryptedRoomsLinkPreviewsEnabled = true
        userSettings.app.encryptedRoomsLinkPreviewsMode = .apple
        
        let unencryptedViewModel = makeViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "", isEncrypted: false)),
                                                 timelineController: TimelineControllerMock(.init(timelineItems: [])),
                                                 userSettings: userSettings)
        let encryptedViewModel = makeViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "", isEncrypted: true)),
                                               timelineController: TimelineControllerMock(.init(timelineItems: [])),
                                               userSettings: userSettings)
        let unknownViewModel = makeViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "", isEncryptionStateKnown: false)),
                                             timelineController: TimelineControllerMock(.init(timelineItems: [])),
                                             userSettings: userSettings)
        
        #expect(unencryptedViewModel.context.viewState.linkPreviewsMode == .homeserver)
        #expect(encryptedViewModel.context.viewState.linkPreviewsMode == .apple)
        #expect(unknownViewModel.context.viewState.linkPreviewsMode == .off)
    }
    
    // MARK: - Helpers
    
    private func makeViewModel(items: [RoomTimelineItemProtocol],
                               userIndicatorController: UserIndicatorControllerProtocol = UserIndicatorControllerMock()) -> TimelineViewModel {
        makeViewModel(timelineController: TimelineControllerMock(.init(timelineItems: items)),
                      userIndicatorController: userIndicatorController)
    }
    
    private func makeViewModel(roomProxy: JoinedRoomProxyProtocol? = nil,
                               focussedEventID: String? = nil,
                               timelineController: TimelineControllerProtocol,
                               userIndicatorController: UserIndicatorControllerProtocol = UserIndicatorControllerMock(),
                               appMediator: AppMediatorProtocol = AppMediatorMock(.init()),
                               userSettings: UserSettings = .mock()) -> TimelineViewModel {
        TimelineViewModel(roomProxy: roomProxy ?? JoinedRoomProxyMock(.init(name: "")),
                          focussedEventID: focussedEventID,
                          timelineController: timelineController,
                          userSession: UserSessionMock(.init(userSettings: userSettings)),
                          mediaPlayerProvider: MediaPlayerProviderMock(),
                          userIndicatorController: userIndicatorController,
                          appMediator: appMediator,
                          analyticsService: AnalyticsServiceMock(.init()),
                          emojiProvider: EmojiProvider(userSettings: .mock()),
                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
    }
    
    private func makeReactionEffectsViewModel(item: RoomTimelineItemProtocol, timelineController: TimelineControllerMock? = nil) -> TimelineViewModel {
        makeViewModel(timelineController: timelineController ?? TimelineControllerMock(.init(timelineItems: [item])))
    }
    
    /// Starts a selection the way the app does, by choosing Forward on the item.
    private func startSelection(_ itemID: TimelineItemIdentifier, in viewModel: TimelineViewModel) {
        viewModel.process(viewAction: .handleTimelineItemMenuAction(itemID: itemID, action: .forward(itemID: itemID)))
    }
}

private extension TextRoomTimelineItem {
    init(text: String, sender: String, addReactions: Bool = false, addReadReceipts: [ReadReceipt] = []) {
        let reactions = addReactions ? [AggregatedReaction(accountOwnerID: "bob", key: "🦄", senders: [ReactionSender(id: sender, timestamp: Date())])] : []
        self.init(id: .randomEvent,
                  timestamp: .mock,
                  isOutgoing: sender == "bob",
                  isEditable: sender == "bob",
                  canBeRepliedTo: true,
                  sender: .init(id: "@\(sender):server.com", displayName: sender),
                  content: .init(body: text),
                  properties: RoomTimelineItemProperties(reactions: reactions, orderedReadReceipts: addReadReceipts))
    }
    
    func reacted(by senderID: String, at timestamp: Date) -> TextRoomTimelineItem {
        var item = self
        item.properties.reactions = [AggregatedReaction(accountOwnerID: "bob", key: "🎉", senders: [ReactionSender(id: senderID, timestamp: timestamp)])]
        return item
    }
}

private extension SeparatorRoomTimelineItem {
    init(uniqueID: TimelineItemIdentifier.UniqueID) {
        self.init(id: .virtual(uniqueID: uniqueID), timestamp: .mock)
    }
}

private extension TextRoomTimelineItem {
    init(eventID: String) {
        self.init(id: .event(uniqueID: .init(UUID().uuidString), eventOrTransactionID: .eventID(eventID)),
                  timestamp: .mock,
                  isOutgoing: false,
                  isEditable: false,
                  canBeRepliedTo: true,
                  sender: .init(id: ""),
                  content: .init(body: "Hello, World!"))
    }
}

private extension TextRoomTimelineItem {
    init(eventID: String, keyForwarder: TimelineItemKeyForwarder) {
        self.init(id: .event(uniqueID: .init(UUID().uuidString), eventOrTransactionID: .eventID(eventID)),
                  timestamp: .mock,
                  isOutgoing: false,
                  isEditable: false,
                  canBeRepliedTo: true,
                  sender: .init(id: ""),
                  content: .init(body: "Hello, World!"),
                  properties: RoomTimelineItemProperties(encryptionForwarder: keyForwarder))
    }
}

private extension TextRoomTimelineItem {
    init(eventID: String, encryptionAuthenticity: EncryptionAuthenticity) {
        self.init(id: .event(uniqueID: .init(UUID().uuidString), eventOrTransactionID: .eventID(eventID)),
                  timestamp: .mock,
                  isOutgoing: false,
                  isEditable: false,
                  canBeRepliedTo: true,
                  sender: .init(id: ""),
                  content: .init(body: "Hello, World!"),
                  properties: RoomTimelineItemProperties(encryptionAuthenticity: encryptionAuthenticity))
    }
}

private extension TextRoomTimelineItem {
    init(eventID: String, sendFailure: TimelineItemSendFailure) {
        self.init(id: .event(uniqueID: .init(UUID().uuidString), eventOrTransactionID: .eventID(eventID)),
                  timestamp: .mock,
                  isOutgoing: true,
                  isEditable: false,
                  canBeRepliedTo: true,
                  sender: .init(id: ""),
                  content: .init(body: "Hello, World!"),
                  properties: RoomTimelineItemProperties(deliveryStatus: .sendingFailed(sendFailure)))
    }
}

private extension TimelineItemSender {
    init(with proxy: RoomMemberProxyMock) {
        self.init(id: proxy.userID,
                  displayName: proxy.displayName ?? "",
                  isDisplayNameAmbiguous: false,
                  avatarURL: proxy.avatarURL)
    }
}

private extension TimelineItemKeyForwarder {
    static var test: TimelineItemKeyForwarder {
        TimelineItemKeyForwarder(id: "@alice:matrix.org", displayName: "alice")
    }
}

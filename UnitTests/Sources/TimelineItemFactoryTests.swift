//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct TimelineItemFactoryTests {
    @Test("A call invite is built with its sender and can't be interacted with")
    func callInvite() throws {
        let senderUserID = "@bob:matrix.org"
        let factory = makeFactory()
        
        let eventTimelineItem = EventTimelineItem.mockCallInvite(sender: senderUserID)
        
        let eventTimelineItemProxy = EventTimelineItemProxy(item: eventTimelineItem, uniqueID: .init("0"))
        
        let item = try #require(factory.buildTimelineItem(for: eventTimelineItemProxy, isDM: false) as? CallInviteRoomTimelineItem,
                                "Incorrect item type")
        
        #expect(item.isReactable == false)
        #expect(item.canBeRepliedTo == false)
        #expect(item.isEditable == false)
        #expect(item.sender == TimelineItemSender(id: senderUserID))
        #expect(item.properties.isEdited == false)
        #expect(item.properties.reactions == [])
        #expect(item.properties.deliveryStatus == nil)
    }
    
    @Test("A thread summary explains why its latest reply can't be decrypted", arguments: [
        (UtdCause.unknown, L10n.commonWaitingForDecryptionKey),
        (UtdCause.sentBeforeWeJoined, L10n.commonUnableToDecryptNoAccess)
    ])
    func undecryptableThreadSummary(cause: UtdCause, expectedLabel: String) throws {
        let threadSummary = ThreadSummarySDKMock()
        threadSummary.latestEventReturnValue = .mockUndecryptable(cause: cause)
        threadSummary.numRepliesReturnValue = 1
        let eventTimelineItem = EventTimelineItem(configuration: .init(content: .mockText(threadSummary: threadSummary)))
        
        let item = try #require(makeFactory().buildTimelineItem(for: .init(item: eventTimelineItem, uniqueID: .init("0")), isDM: false) as? TextRoomTimelineItem)
        
        guard case .loaded(_, _, let latestEventContent, _) = item.properties.threadSummary else {
            Issue.record("The thread summary should be loaded")
            return
        }
        #expect(latestEventContent == .message(.text(.init(body: expectedLabel))))
    }
    
    @Test("A reply to a message that can't be decrypted explains why")
    func undecryptableReply() {
        let inReplyTo = InReplyToDetailsSDKMock()
        inReplyTo.eventIdReturnValue = "$undecryptable"
        inReplyTo.eventReturnValue = .mockUndecryptable(cause: .unknown)
        
        let reply = makeFactory().buildTimelineItemReply(inReplyTo)
        
        guard case .loaded(_, _, let eventContent) = reply.details else {
            Issue.record("The reply details should be loaded")
            return
        }
        #expect(eventContent == .message(.text(.init(body: L10n.commonWaitingForDecryptionKey))))
    }
    
    // MARK: - Helpers
    
    private func makeFactory() -> RoomTimelineItemFactory {
        let ownUserID = "@alice:matrix.org"
        return RoomTimelineItemFactory(userID: ownUserID,
                                       attributedStringBuilder: AttributedStringBuilder(mentionBuilder: MentionBuilder(),
                                                                                        permalinkBuilder: .mock),
                                       stateEventStringBuilder: RoomStateEventStringBuilder(userID: ownUserID))
    }
}

private extension EmbeddedEventDetails {
    static func mockUndecryptable(cause: UtdCause) -> EmbeddedEventDetails {
        .ready(content: .msgLike(content: .init(kind: .unableToDecrypt(msg: .megolmV1AesSha2(sessionId: "session", cause: cause)),
                                                inReplyTo: nil,
                                                threadRoot: nil,
                                                threadSummary: nil)),
               sender: "@bob:matrix.org",
               senderProfile: .pending,
               timestamp: 0,
               eventOrTransactionId: .eventId(eventId: "$undecryptable"))
    }
}

private extension MatrixRustSDK.TimelineItemContent {
    static func mockText(threadSummary: MatrixRustSDK.ThreadSummary) -> Self {
        .msgLike(content: .init(kind: .message(content: .init(msgType: .text(content: .init(body: "Hello", formatted: nil)),
                                                              body: "Hello",
                                                              isEdited: false,
                                                              mentions: nil)),
                                inReplyTo: nil,
                                threadRoot: nil,
                                threadSummary: threadSummary))
    }
}

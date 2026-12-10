//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

struct RoomSelectionScreenShareSenderTests {
    private let sender = RoomSelectionScreenShareSender()
    private let joinedRooms: [String: JoinedRoomProxyMock]
    private let userSession: UserSessionMock
    
    init() {
        let joinedRooms = ["1": JoinedRoomProxyMock(.init(id: "1")),
                           "2": JoinedRoomProxyMock(.init(id: "2"))]
        self.joinedRooms = joinedRooms
        
        let clientProxy = ClientProxyMock(.init())
        clientProxy.roomForIdentifierClosure = { identifier in
            joinedRooms[identifier].map { .joined($0) }
        }
        userSession = UserSessionMock(.init(clientProxy: clientProxy))
    }
    
    @Test("Text is sent to every room, carrying on past the rooms that fail")
    func text() async throws {
        try timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsReturnValue = .failure(.sdkError(ClientProxyMockError.generic))
        
        let sentRoomCount = await sender.send(text: "Hello", toRoomIDs: ["1", "3", "2"], using: userSession)
        
        #expect(sentRoomCount == 1)
        #expect(try timeline("1").sendMessageHtmlInReplyToEventIDIntentionalMentionsCallsCount == 1)
        #expect(try timeline("2").sendMessageHtmlInReplyToEventIDIntentionalMentionsReceivedArguments?.message == "Hello")
    }
    
    // MARK: - Helpers
    
    private func timeline(_ roomID: String) throws -> TimelineProxyMock {
        try #require(joinedRooms[roomID]?.timeline as? TimelineProxyMock)
    }
}

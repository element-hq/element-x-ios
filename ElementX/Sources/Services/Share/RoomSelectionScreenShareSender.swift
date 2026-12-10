//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

/// Sends text that the share sheet shares straight to some rooms of one account, carrying on past the rooms that fail.
struct RoomSelectionScreenShareSender {
    /// - Returns: How many of the rooms got the text.
    func send(text: String, toRoomIDs roomIDs: [String], using userSession: UserSessionProtocol) async -> Int {
        var sentRoomCount = 0
        
        for roomID in roomIDs {
            guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
                MXLog.error("Failed sharing to \(roomID), the room isn't joined.")
                continue
            }
            
            switch await roomProxy.timeline.sendMessage(text, html: nil, inReplyToEventID: nil, intentionalMentions: .empty) {
            case .success:
                sentRoomCount += 1
            case .failure(let error):
                MXLog.error("Failed sharing to \(roomID) with error: \(error)")
            }
        }
        
        return sentRoomCount
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Intents

/// Handles the Siri messaging intents CarPlay requires: sending to, reading from and marking rooms as read.
///
/// Rooms are identified by their conversation identifier, e.g. one picked on CarPlay. Messages are read out
/// with their room and event IDs as their Siri identifier, and marking any of them as read marks their whole room.
final class MessagingIntentHandler: NSObject, INSendMessageIntentHandling, INSearchForMessagesIntentHandling, INSetMessageAttributeIntentHandling {
    private let userSessionManager: UserSessionManagerProtocol
    private let appLockService: AppLockServiceProtocol
    
    init(userSessionManager: UserSessionManagerProtocol, appLockService: AppLockServiceProtocol) {
        self.userSessionManager = userSessionManager
        self.appLockService = appLockService
    }
    
    // MARK: - Sending
    
    nonisolated func resolveRecipients(for intent: INSendMessageIntent) async -> [INSendMessageRecipientResolutionResult] {
        // The room comes from the conversation identifier, so there are no recipients to resolve.
        intent.conversationIdentifier == nil ? [.unsupported()] : [.notRequired()]
    }
    
    nonisolated func resolveContent(for intent: INSendMessageIntent) async -> INStringResolutionResult {
        guard let content = intent.content, !content.isEmpty else { return .needsValue() }
        return .success(with: content)
    }
    
    nonisolated func resolveSpeakableGroupName(for intent: INSendMessageIntent) async -> INSpeakableStringResolutionResult {
        guard let roomID = intent.conversationIdentifier, let roomName = await roomName(for: roomID) else { return .notRequired() }
        return .success(with: INSpeakableString(spokenPhrase: roomName))
    }
    
    nonisolated func handle(intent: INSendMessageIntent) async -> INSendMessageIntentResponse {
        guard let roomID = intent.conversationIdentifier, let message = intent.content else {
            return INSendMessageIntentResponse(code: .failure, userActivity: nil)
        }
        
        let isSent = await send(message, to: roomID)
        return INSendMessageIntentResponse(code: isSent ? .success : .failure, userActivity: nil)
    }
    
    // MARK: - Reading
    
    nonisolated func handle(intent: INSearchForMessagesIntent) async -> INSearchForMessagesIntentResponse {
        guard let unreadMessages = await unreadMessages(inRoomsWithIDs: intent.conversationIdentifiers) else {
            return INSearchForMessagesIntentResponse(code: .failure, userActivity: nil)
        }
        
        let response = INSearchForMessagesIntentResponse(code: .success, userActivity: nil)
        response.messages = unreadMessages.map(\.intentMessage)
        return response
    }
    
    // MARK: - Marking as read
    
    nonisolated func handle(intent: INSetMessageAttributeIntent) async -> INSetMessageAttributeIntentResponse {
        guard intent.attribute == .read, let siriIdentifiers = intent.identifiers else {
            return INSetMessageAttributeIntentResponse(code: .failure, userActivity: nil)
        }
        
        let isMarked = await markRoomsAsRead(containingMessagesWithSiriIdentifiers: siriIdentifiers)
        return INSetMessageAttributeIntentResponse(code: isMarked ? .success : .failure, userActivity: nil)
    }
    
    // MARK: - Private
    
    private func roomName(for roomID: String) -> String? {
        userSessionManager.activeSession?.clientProxy.roomSummaryForIdentifier(roomID)?.name
    }
    
    private func send(_ message: String, to roomID: String) async -> Bool {
        // Siri works while the device is locked, which would bypass the app lock.
        guard !appLockService.isEnabled else {
            MXLog.info("Refusing to send a message from Siri while the app lock is enabled.")
            return false
        }
        
        guard let userSession = userSessionManager.activeSession,
              case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
            MXLog.error("Tried to send a message from Siri to an unavailable room: \(roomID)")
            return false
        }
        
        switch await roomProxy.timeline.sendMessage(message, html: nil, inReplyToEventID: nil, intentionalMentions: .empty) {
        case .success:
            return true
        case .failure(let error):
            MXLog.error("Failed sending a message from Siri: \(error)")
            return false
        }
    }
    
    /// The unread messages of the given rooms, or of every unread room when none are given. `nil` while the app lock is enabled.
    private func unreadMessages(inRoomsWithIDs roomIDs: [String]?) async -> [RoomMessage]? {
        guard !appLockService.isEnabled else {
            MXLog.info("Refusing to read messages from Siri while the app lock is enabled.")
            return nil
        }
        
        guard let userSession = userSessionManager.activeSession else { return [] }
        let clientProxy = userSession.clientProxy
        let stringBuilder = RoomEventStringBuilder.siriEventStringBuilder(userID: clientProxy.userID,
                                                                          permalinkBuilder: PermalinkBuilder(userSettings: userSession.userSettings))
        
        let rooms = clientProxy.staticRoomSummaryProvider.roomListPublisher.value.filter { room in
            guard room.isJoined, !room.isSpace else { return false }
            
            return roomIDs.map { $0.contains(room.id) } ?? room.hasUnreadMessages
        }
        
        var messages: [RoomMessage] = []
        for room in rooms {
            guard case let .joined(roomProxy) = await clientProxy.roomForIdentifier(room.id) else { continue }
            
            // A room picked without unread messages still has its latest one read out.
            let items = await latestMessageItems(in: roomProxy, count: max(Int(room.unreadMessagesCount), 1))
            
            messages += items.compactMap { RoomMessage(item: $0, room: room, stringBuilder: stringBuilder) }
        }
        
        return messages
    }
    
    /// The room's latest messages from others, oldest first, paginating back until there are enough. Gives
    /// up with what it has after a few seconds, as Siri won't wait much longer.
    private func latestMessageItems(in roomProxy: JoinedRoomProxyProtocol, count: Int) async -> [EventTimelineItemProxy] {
        await roomProxy.subscribeForUpdates()
        let timeline = roomProxy.timeline
        
        var messageItems: [EventTimelineItemProxy] = []
        var paginatedItemCount: Int?
        let updates = timeline.timelineItemProvider.updatePublisher
            .timeout(.seconds(5), scheduler: DispatchQueue.main)
            .values
        
        for await (items, paginationState) in updates {
            messageItems = items.compactMap { item in
                guard case let .event(eventItem) = item, !eventItem.isOwn, case .msgLike = eventItem.content else { return nil }
                return eventItem
            }
            .suffix(count)
            
            // The provider starts out at the end while loading, so the end only counts once there are items.
            if messageItems.count >= count || (paginationState.backward == .endReached && !items.isEmpty) {
                break
            }
            
            if paginationState.backward == .idle, paginatedItemCount != items.count {
                paginatedItemCount = items.count
                Task { _ = await timeline.paginateBackwards(requestSize: 50) }
            }
        }
        
        return messageItems
    }
    
    private func markRoomsAsRead(containingMessagesWithSiriIdentifiers siriIdentifiers: [String]) async -> Bool {
        guard !appLockService.isEnabled else {
            MXLog.info("Refusing to mark rooms as read from Siri while the app lock is enabled.")
            return false
        }
        
        guard let userSession = userSessionManager.activeSession else { return false }
        let sharePresence = userSession.userSettings.account.sharePresence
        
        var isMarked = true
        for roomID in Set(siriIdentifiers.compactMap(RoomMessage.roomID(fromSiriIdentifier:))) {
            guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID),
                  case .success = await roomProxy.flagAsUnread(false),
                  case .success = await roomProxy.markAsRead(receiptType: sharePresence ? .read : .readPrivate) else {
                MXLog.error("Failed marking room \(roomID) as read from Siri.")
                isMarked = false
                continue
            }
        }
        
        return isMarked
    }
}

/// A message read out by Siri, extracted on the main actor so Siri can be answered from anywhere.
private nonisolated struct RoomMessage: Sendable {
    let eventID: String
    let roomID: String
    let roomName: String
    let isDirect: Bool
    let senderID: String
    let senderName: String
    let content: String
    let date: Date
    
    /// The message's identifier for Siri.
    var siriIdentifier: String {
        "\(roomID)/\(eventID)"
    }
    
    @MainActor init?(item: EventTimelineItemProxy, room: RoomSummary, stringBuilder: RoomEventStringBuilder) {
        guard let eventID = item.id.eventID, let content = stringBuilder.buildAttributedString(for: item) else { return nil }
        self.eventID = eventID
        roomID = room.id
        roomName = room.name
        isDirect = room.isDirect
        senderID = item.sender.id
        senderName = item.sender.disambiguatedDisplayName ?? item.sender.id
        self.content = String(content.characters)
        date = item.timestamp
    }
    
    var intentMessage: INMessage {
        let sender = INPerson(personHandle: INPersonHandle(value: senderID, type: .unknown),
                              nameComponents: nil,
                              displayName: senderName,
                              image: nil,
                              contactIdentifier: nil,
                              customIdentifier: senderID)
        
        return INMessage(identifier: siriIdentifier,
                         conversationIdentifier: roomID,
                         content: content,
                         dateSent: date,
                         sender: sender,
                         recipients: nil,
                         groupName: isDirect ? nil : INSpeakableString(spokenPhrase: roomName),
                         messageType: .text)
    }
    
    /// The room ID of the message with the given identifier for Siri.
    static func roomID(fromSiriIdentifier siriIdentifier: String) -> String? {
        siriIdentifier.components(separatedBy: "/").first
    }
}

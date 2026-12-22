//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Intents

/// Handles Siri's requests to call a room, by name or from the system's call history.
///
/// The call itself starts once the app receives the intent's user activity, as with calls from the history.
final class CallIntentHandler: NSObject, INStartCallIntentHandling {
    private let userSessionManager: UserSessionManagerProtocol
    private let appSettings: AppSettings
    
    init(userSessionManager: UserSessionManagerProtocol, appSettings: AppSettings) {
        self.userSessionManager = userSessionManager
        self.appSettings = appSettings
    }
    
    nonisolated func resolveContacts(for intent: INStartCallIntent) async -> [INStartCallContactResolutionResult] {
        guard let contact = intent.contacts?.first else { return [.needsValue()] }
        
        let rooms = await rooms(matching: [contact.personHandle?.value, contact.displayName].compactMap(\.self))
        let people = rooms.map { room in
            INPerson(personHandle: INPersonHandle(value: room.id, type: .unknown),
                     nameComponents: nil,
                     displayName: room.name,
                     image: nil,
                     contactIdentifier: nil,
                     customIdentifier: room.id)
        }
        
        switch people.count {
        case 0: return [.unsupported()]
        case 1: return [.success(with: people[0])]
        default: return [.disambiguation(with: people)]
        }
    }
    
    nonisolated func handle(intent: INStartCallIntent) async -> INStartCallIntentResponse {
        // Calls through the web view aren't known to the system, so they can't be started from Siri.
        guard appSettings.nativeCallEnabled else {
            return INStartCallIntentResponse(code: .failureCallingServiceNotAvailable, userActivity: nil)
        }
        
        return INStartCallIntentResponse(code: .continueInApp, userActivity: nil)
    }
    
    // MARK: - Private
    
    /// The joined rooms with one of the given IDs, as in the call history, or else whose name contains one of them.
    private func rooms(matching terms: [String]) -> [(id: String, name: String)] {
        guard let rooms = userSessionManager.activeSession?.clientProxy.staticRoomSummaryProvider.roomListPublisher.value else { return [] }
        let joinedRooms = rooms.filter { $0.isJoined && !$0.isSpace }
        
        if let room = joinedRooms.first(where: { terms.contains($0.id) }) {
            return [(room.id, room.name)]
        }
        
        return joinedRooms
            .filter { room in terms.contains { room.name.localizedCaseInsensitiveContains($0) } }
            .map { ($0.id, $0.name) }
    }
}

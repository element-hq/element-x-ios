//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import MatrixRustSDK
import SwiftUI
import UserNotifications

/// Handles one account's notifications: its pusher, whether they're on, its unread count and which of its
/// delivered notifications to remove. The `NotificationManager` does the removing, through this service's actions.
final class NotificationService: NotificationServiceProtocol {
    private let clientProxy: ClientProxyProtocol
    private let userSettings: UserSettings
    
    /// Unknown until the app registers with APNs for remote notifications.
    private var registrationParameters: RegistrationParameters?
    /// The account's joined rooms as last saved to its settings, so they're only read back once.
    private var joinedRoomIDs: Set<String>
    private var cancellables = Set<AnyCancellable>()
    
    private let actionsSubject = PassthroughSubject<NotificationServiceAction, Never>()
    var actionsPublisher: AnyPublisher<NotificationServiceAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private let badgeCountSubject: CurrentValueSubject<Int, Never>
    var badgeCountPublisher: CurrentValuePublisher<Int, Never> {
        badgeCountSubject.asCurrentValuePublisher()
    }
    
    var userID: String {
        clientProxy.userID
    }
    
    var isEnabled: Bool {
        userSettings.account.enableNotifications
    }
    
    init(clientProxy: ClientProxyProtocol, userSettings: UserSettings) {
        self.clientProxy = clientProxy
        self.userSettings = userSettings
        badgeCountSubject = .init(Int(clientProxy.totalUnreadNotifications))
        joinedRoomIDs = userSettings.account.nseJoinedRoomIDsSnapshot
        
        setupSubscriptions()
    }
    
    func register(_ parameters: RegistrationParameters) async {
        registrationParameters = parameters
        // A failure is retried on the next launch, which registers the token again.
        await updatePusher(isEnabled: isEnabled)
    }
    
    func updateRegistrationParameters(appendsPusher: Bool) {
        registrationParameters?.appendsPusher = appendsPusher
    }
    
    func requestAuthorization() {
        actionsSubject.send(.requestAuthorization)
    }
    
    func removeDeliveredMessageNotifications(for roomID: String) {
        actionsSubject.send(.removeDeliveredNotifications { $0.request.content.roomID == roomID })
    }
    
    func removeDeliveredNotificationsForFullyReadRooms(_ rooms: [RoomSummary]) {
        let roomsToLastMessageDates = rooms
            .filter { $0.hasUnreadMessages == false }
            .reduce(into: [:]) { partialResult, roomSummary in
                partialResult[roomSummary.id] = roomSummary.lastMessageDate
            }
        guard !roomsToLastMessageDates.isEmpty else { return }
        
        actionsSubject.send(.removeDeliveredNotifications { notification in
            guard let roomID = notification.request.content.roomID,
                  let lastMessageDate = roomsToLastMessageDates[roomID] else {
                return false
            }
            
            // The delivery date is later than the event's so only use it for notifications without an event date.
            let notificationDate = notification.request.content.eventDate ?? notification.date
            // Truncated to seconds to match `RoomSummary.lastMessageDate`.
            return notificationDate.timeIntervalSince1970.rounded(.down) <= lastMessageDate.timeIntervalSince1970
        })
    }
    
    func tearDown() async {
        await updatePusher(isEnabled: false)
        actionsSubject.send(.removeDeliveredNotifications { _ in true })
    }
    
    // MARK: - Private
    
    private func setupSubscriptions() {
        let roomListPublisher = clientProxy.staticRoomSummaryProvider.roomListPublisher
        
        Task { [weak self] in
            for await roomSummaries in roomListPublisher.values {
                guard let self else { return }
                
                // The summaries are published after the list reports that it has loaded, so an empty list is only real for an account without rooms.
                if roomSummaries.isEmpty, clientProxy.staticRoomSummaryProvider.statePublisher.value.totalNumberOfRooms != 0 {
                    continue
                }
                
                // Sent even when unchanged as the extension may have moved the app badge since.
                badgeCountSubject.send(Int(clientProxy.totalUnreadNotifications))
                removeDeliveredNotificationsForFullyReadRooms(roomSummaries)
                updateJoinedRoomIDs(with: roomSummaries)
            }
        }
        .store(in: &cancellables)
        
        // The settings screen turns notifications on and off through `AccountSettings.enableNotifications`.
        userSettings.account.enableNotificationsPublisher
            .dropFirst()
            .sink { [weak self] isEnabled in
                self?.enableNotificationsChanged(to: isEnabled)
            }
            .store(in: &cancellables)
    }
    
    /// Saves the rooms the account has joined for the notification extension, which only loads the room a notification is for.
    private func updateJoinedRoomIDs(with roomSummaries: [RoomSummary]) {
        let updatedRoomIDs = Set(roomSummaries.filter(\.isJoined).map(\.id))
        guard updatedRoomIDs != joinedRoomIDs else { return }
        
        joinedRoomIDs = updatedRoomIDs
        userSettings.account.nseJoinedRoomIDsSnapshot = updatedRoomIDs
    }
    
    private func enableNotificationsChanged(to isEnabled: Bool) {
        MXLog.info("Notifications turned \(isEnabled ? "on" : "off") for \(userID)")
        // The extension drops pushes for an account turned off, so a pusher that fails to update is fixed on the next launch.
        Task { await updatePusher(isEnabled: isEnabled) }
        
        if isEnabled {
            requestAuthorization()
        }
    }
    
    /// Sets the pusher when enabled and deletes it otherwise. Nothing to update until the device token is known.
    private func updatePusher(isEnabled: Bool) async {
        guard let registrationParameters else { return }
        
        let identifiers = PusherIdentifiers(pushkey: registrationParameters.deviceToken.base64EncodedString(), appId: userSettings.app.pusherAppID)
        do {
            if isEnabled {
                try await clientProxy.setPusher(with: pusherConfiguration(for: identifiers, appendsPusher: registrationParameters.appendsPusher))
                MXLog.info("Set pusher succeeded")
            } else {
                try await clientProxy.deletePusher(with: identifiers)
                MXLog.info("Delete pusher succeeded")
            }
        } catch {
            MXLog.error("Updating the pusher failed: \(error)")
        }
    }
    
    private func pusherConfiguration(for identifiers: PusherIdentifiers, appendsPusher: Bool) throws -> PusherConfiguration {
        let defaultPayload = APNSPayload(aps: APSInfo(mutableContent: 1,
                                                      alert: APSAlert(locKey: "Notification",
                                                                      locArgs: [])),
                                         pusherNotificationClientIdentifier: clientProxy.pusherNotificationClientIdentifier)
        
        return try PusherConfiguration(identifiers: identifiers,
                                       kind: .http(data: .init(url: userSettings.app.pushGatewayNotifyEndpoint.absoluteString,
                                                               format: .eventIdOnly,
                                                               defaultPayload: defaultPayload.toJsonString())),
                                       appDisplayName: "\(InfoPlistReader.main.bundleDisplayName) (iOS)",
                                       deviceDisplayName: UIDevice.current.name,
                                       profileTag: nil,
                                       lang: Bundle.app.preferredLocalizations.first ?? "en",
                                       append: appendsPusher)
    }
}

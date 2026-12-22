//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import CarPlay
import Combine
import Intents
import SwiftUI

/// Shows the active account's rooms on CarPlay. Selecting one in Chats hands the conversation over to Siri, in Calls starts a voice call.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    /// Set by the `AppCoordinator`, the same way the `SceneDelegate` is given its window manager.
    weak static var userSessionManager: UserSessionManagerProtocol?
    /// Set by the `AppCoordinator`, as calls only work on CarPlay with native calling.
    static var appSettings: AppSettings?
    /// Set by the `Application`, so CarPlay can start the app when the phone's window never appears.
    weak static var appCoordinator: AppCoordinatorProtocol?
    
    private let chatsTemplate = CPListTemplate(title: L10n.commonChats, sections: [])
    private let callsTemplate = CPListTemplate(title: UntranslatedL10n.commonCalls, sections: [])
    private let accountsTemplate = CPListTemplate(title: L10n.commonSwitchAccounts, sections: [])
    
    private lazy var tabBarTemplate = CPTabBarTemplate(templates: [chatsTemplate])
    
    private var roomListCancellable: AnyCancellable?
    private var sessionsCancellable: AnyCancellable?
    
    /// Fully loaded avatars, as the room list updates every second.
    private var renderedAvatars: [RoomAvatar: UIImage] = [:]
    /// The car screen's scale, which can differ from the phone's.
    private var carDisplayScale: CGFloat = 1
    
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        MXLog.info("CarPlay connected")
        // Launched by CarPlay alone, the main window's task never starts the app (and restores the sessions).
        Self.appCoordinator?.start()
        
        carDisplayScale = interfaceController.carTraitCollection.displayScale
        
        updateTabs(sessions: [])
        
        interfaceController.setRootTemplate(tabBarTemplate, animated: false, completion: nil)
        
        // Siri needs permission to send the replies dictated after picking a room.
        INPreferences.requestSiriAuthorization { status in MXLog.info("Siri authorization status: \(status.rawValue)") }
        
        // The sessions are ordered most recently active first, so the first one is on screen.
        roomListCancellable = Self.userSessionManager?.sessionsPublisher
            .map { sessions in
                sessions.first?.clientProxy.staticRoomSummaryProvider.roomListPublisher.eraseToAnyPublisher() ?? Just([]).eraseToAnyPublisher()
            }
            .switchToLatest()
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] rooms in
                self?.updateRooms(rooms)
            }
        
        sessionsCancellable = Self.userSessionManager?.sessionsPublisher
            .sink { [weak self] sessions in
                self?.updateTabs(sessions: sessions)
            }
    }
    
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        MXLog.info("CarPlay disconnected")
        roomListCancellable = nil
        sessionsCancellable = nil
    }
    
    /// Starts calls asked of Siri in the car, which may reach this scene rather than the phone's.
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        Self.appCoordinator?.handleUserActivity(userActivity)
    }
    
    // MARK: - Private
    
    /// Shows Calls only with native calling, and Accounts only with more than one account.
    private func updateTabs(sessions: [UserSessionProtocol]) {
        // Web view calls can't be tracked by CallKit, so they'd never show up on CarPlay.
        var templates = Self.appSettings?.nativeCallEnabled == true ? [chatsTemplate, callsTemplate] : [chatsTemplate]
        
        if sessions.count > 1 {
            templates.append(accountsTemplate)
            updateAccounts(sessions)
        }
        
        tabBarTemplate.updateTemplates(templates)
    }
    
    /// Lists the accounts, the active one first. Picking one selects it in the whole app, which Siri follows too.
    private func updateAccounts(_ sessions: [UserSessionProtocol]) {
        let items = sessions.map { session in
            let userID = session.clientProxy.userID
            
            let item = CPListItem(text: session.clientProxy.userProfilePublisher.value.displayName ?? userID, detailText: userID)
            
            item.handler = { [weak self] _, completion in
                guard let self else {
                    completion()
                    return
                }
                
                // The row may outlive its account until the list refreshes.
                guard let userSessionManager = Self.userSessionManager, userSessionManager.session(for: userID) != nil else {
                    completion()
                    return
                }
                
                userSessionManager.selectAccount(userID: userID, animated: false)
                
                tabBarTemplate.select(chatsTemplate)
                
                completion()
            }
            
            return item
        }
        
        accountsTemplate.updateSections([CPListSection(items: items)])
    }
    
    private func updateRooms(_ rooms: [RoomSummary]) {
        let rooms = rooms
            .filter { $0.isJoined && !$0.isSpace }
            .prefix(CPListTemplate.maximumItemCount)
        
        let items = rooms.map { room in
            let chatItem = CPMessageListItem(conversationIdentifier: room.id,
                                             text: room.name,
                                             leadingConfiguration: .init(leadingItem: .none, leadingImage: nil, unread: room.hasUnreadMessages),
                                             trailingConfiguration: nil,
                                             detailText: nil,
                                             trailingText: nil)
            
            let callItem = CPListItem(text: room.name, detailText: nil)
            callItem.handler = { _, completion in
                // Goes through CallKit, which puts the call on CarPlay's own call screen.
                Self.appCoordinator?.handleAppRoute(.call(roomID: room.id, isVoiceCall: true, answeredFromCallKit: false), windowType: nil)
                completion()
            }
            
            loadAvatar(for: room) { image in
                chatItem.leadingConfiguration = .init(leadingItem: .none, leadingImage: image, unread: room.hasUnreadMessages)
                callItem.setImage(image)
            }
            
            return (chatItem, callItem)
        }
        
        chatsTemplate.updateSections([CPListSection(items: items.map(\.0))])
        callsTemplate.updateSections([CPListSection(items: items.map(\.1))])
    }
    
    /// Hands over the room's avatar as the app draws it, straight away and again once its images have loaded.
    private func loadAvatar(for room: RoomSummary, completion: @escaping (UIImage) -> Void) {
        if let image = renderedAvatars[room.avatar] {
            completion(image)
            return
        }
        
        let mediaProvider = Self.userSessionManager?.activeSession?.mediaProvider
        let avatarSize = Avatars.Size.custom(CPMaximumMessageItemImageSize.width)
        let size = avatarSize.scaledSize
        
        let urls: [URL?] = switch room.avatar {
        case .room(_, _, let avatarURL), .space(_, _, let avatarURL):
            [avatarURL]
        case .heroes(let heroes):
            heroes.prefix(2).map(\.avatarURL)
        case .tombstoned:
            []
        }
        
        let sources = urls.compactMap { url in url.flatMap { try? MediaSourceProxy(url: $0, mimeType: nil) } }
        let uncachedSources = sources.filter { mediaProvider?.imageFromSource($0, size: size) == nil }
        
        // The avatar view picks up images already in the media provider's cache when rendered. Both
        // appearances go in one asset, as CarPlay picks the car's own, which apps mustn't read.
        let render = { [carDisplayScale] () -> UIImage? in
            let asset = UIImageAsset()
            for style in [UIUserInterfaceStyle.light, .dark] {
                let renderer = ImageRenderer(content: RoomAvatarImage(avatar: room.avatar, avatarSize: avatarSize, mediaProvider: mediaProvider)
                    .environment(\.colorScheme, style == .dark ? .dark : .light))
                renderer.scale = carDisplayScale
                
                guard let image = renderer.uiImage else {
                    return nil
                }
                
                asset.register(image, with: UITraitCollection(userInterfaceStyle: style))
            }
            
            return asset.image(with: UITraitCollection(userInterfaceStyle: .light))
        }
        
        guard let mediaProvider, !uncachedSources.isEmpty else {
            renderedAvatars[room.avatar] = render()
            renderedAvatars[room.avatar].map(completion)
            return
        }
        
        render().map(completion)
        
        Task {
            for source in uncachedSources {
                _ = try? await mediaProvider.loadImageRetryingOnReconnection(source, size: size).value
            }
            
            render().map(completion)
        }
    }
}

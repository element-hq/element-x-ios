//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import ElementCall
import Foundation
import MatrixRustSDK

class UserSessionStore: UserSessionStoreProtocol {
    private let keychainController: KeychainControllerProtocol
    private let clientFactory: ClientFactoryProtocol
    private let appSettings: AppSettings
    private let analyticsService: AnalyticsServiceProtocol
    private let appHooks: AppHooks
    private let networkMonitor: NetworkMonitorProtocol
    private let targetContext: Target.Context
    
    /// Whether or not there are sessions in the store.
    var hasSessions: Bool {
        !keychainController.restorationTokens().isEmpty
    }
    
    /// All the user IDs managed by the store.
    var userIDs: [String] {
        keychainController.restorationTokens().map(\.userID)
    }
    
    var clientSessionDelegate: ClientSessionDelegate {
        keychainController
    }
    
    init(keychainController: KeychainControllerProtocol,
         clientFactory: ClientFactoryProtocol = ClientFactory(),
         appSettings: AppSettings,
         analyticsService: AnalyticsServiceProtocol,
         appHooks: AppHooks,
         networkMonitor: NetworkMonitorProtocol,
         targetContext: Target.Context) {
        self.keychainController = keychainController
        self.clientFactory = clientFactory
        self.appSettings = appSettings
        self.analyticsService = analyticsService
        self.appHooks = appHooks
        self.networkMonitor = networkMonitor
        self.targetContext = targetContext
    }
    
    /// Deletes all data stored in the shared container and keychain
    func reset() {
        MXLog.warning("Resetting the UserSessionStore. All accounts will be affected.")
        try? FileManager.default.removeItem(at: .sessionsBaseDirectory)
        keychainController.removeAllRestorationTokens()
    }
    
    func restoreUserSession(userID: String) async -> Result<UserSessionProtocol, UserSessionStoreError> {
        guard let credentials = keychainController.restorationTokens().first(where: { $0.userID == userID }) else {
            return .failure(.unknownAccount)
        }
        
        let userSettings = configuredUserSettings(for: credentials)
        
        switch await restorePreviousLogin(credentials, userSettings: userSettings) {
        case .success(let clientProxy):
            return await .success(buildUserSessionWithClient(clientProxy, userSettings: userSettings, sessionDirectories: credentials.restorationToken.sessionDirectories))
        case .failure(let error):
            MXLog.error("Failed restoring login with error: \(error)")
            
            // On any restoration failure reset the token and restart
            userSettings.account.reset()
            keychainController.removeRestorationTokenForUsername(credentials.userID)
            do {
                try credentials.restorationToken.sessionDirectories.delete()
            } catch {
                fatalError("Failed deleting session directories with error \(error)")
            }
            
            return .failure(error)
        }
    }
    
    func userSession(for client: ClientProtocol, sessionDirectories: SessionDirectories, passphrase: Data) async -> Result<UserSessionProtocol, UserSessionStoreError> {
        do {
            let session = try client.session()
            let userID = try client.userId()
            let userSettings = appHooks.userSessionHook.configure(appSettings.userSettings(for: userID), forHomeserver: client.homeserver())
            let clientProxy = try await setupProxyForClient(client, userSettings: userSettings, sessionDirectories: sessionDirectories)
            
            keychainController.setRestorationToken(RestorationToken(session: session,
                                                                    sessionDirectories: sessionDirectories,
                                                                    passphrase: passphrase,
                                                                    pusherNotificationClientIdentifier: clientProxy.pusherNotificationClientIdentifier),
                                                   forUsername: userID)
            
            MXLog.info("Set up session for user \(userID) at: \(sessionDirectories)")
            
            return await .success(buildUserSessionWithClient(clientProxy, userSettings: userSettings, sessionDirectories: sessionDirectories))
        } catch {
            MXLog.error("Failed creating user session with error: \(error)")
            return .failure(.failedSettingUpSession)
        }
    }
    
    func logout(userID: String) {
        let credentials = keychainController.restorationTokens().first { $0.userID == userID }
        keychainController.removeRestorationTokenForUsername(userID)
        
        if let credentials {
            configuredUserSettings(for: credentials).account.reset()
            try? credentials.restorationToken.sessionDirectories.delete()
        }
    }
    
    // MARK: - Private
    
    /// The account's settings, with the hooks for its homeserver applied.
    private func configuredUserSettings(for credentials: KeychainCredentials) -> UserSettings {
        appHooks.userSessionHook.configure(appSettings.userSettings(for: credentials.userID),
                                           forHomeserver: credentials.restorationToken.session.homeserverUrl)
    }
    
    private func buildUserSessionWithClient(_ clientProxy: ClientProxyProtocol, userSettings: UserSettings, sessionDirectories: SessionDirectories) async -> UserSessionProtocol {
        let mediaProvider = MediaProvider(mediaLoader: clientProxy.mediaLoader,
                                          imageCache: .onlyInMemory,
                                          homeserverReachabilityPublisher: clientProxy.homeserverReachabilityPublisher)
        
        let voiceMessageMediaManager = VoiceMessageMediaManager(mediaProvider: mediaProvider)
        
        var voiceMessageTranscriptionService: VoiceMessageTranscriptionServiceProtocol?
        if #available(iOS 26.0, *) {
            voiceMessageTranscriptionService = VoiceMessageTranscriptionService(voiceMessageMediaManager: voiceMessageMediaManager,
                                                                                audioFileTranscriber: AudioFileTranscriber())
        }
        
        let liveLocationService = LiveLocationService(clientProxy: clientProxy, userSettings: userSettings)
        
        let notificationService = NotificationService(clientProxy: clientProxy, userSettings: userSettings)
        
        return UserSession(clientProxy: clientProxy,
                           userSettings: userSettings,
                           userHooks: appHooks.userSessionHook.makeUserHooks(for: clientProxy),
                           mediaProvider: mediaProvider,
                           voiceMessageMediaManager: voiceMessageMediaManager,
                           voiceMessageTranscriptionService: voiceMessageTranscriptionService,
                           liveLocationService: liveLocationService,
                           notificationService: notificationService,
                           elementCallService: ElementCallService(clientProxy: clientProxy,
                                                                  mediaProvider: mediaProvider,
                                                                  userSettings: userSettings,
                                                                  nativeCallPermissions: ElementCallSystemMediaPermissions(),
                                                                  nativeCallAnalytics: analyticsService.callAnalytics),
                           chatBackgroundStore: .init(directory: sessionDirectories.dataDirectory.appending(path: "ChatBackgrounds")))
    }
    
    private func restorePreviousLogin(_ credentials: KeychainCredentials, userSettings: UserSettings) async -> Result<ClientProxyProtocol, UserSessionStoreError> {
        guard credentials.restorationToken.sessionDirectories.isNonTransientUserDataValid() else {
            MXLog.error("Failed restoring login, missing non-transient user data")
            return .failure(.failedRestoringLogin)
        }
        
        do {
            let client = try await clientFactory.makeAppClient(credentials: credentials,
                                                               clientSessionDelegate: keychainController,
                                                               appSettings: appSettings,
                                                               appHooks: appHooks)
            
            MXLog.info("Set up session for user \(credentials.userID) at: \(credentials.restorationToken.sessionDirectories)")
            
            Task(priority: .low) {
                await appHooks.userSessionHook.updateRestoredClient(client)
                targetContext.update()
            }
            
            return try await .success(setupProxyForClient(client, userSettings: userSettings, sessionDirectories: credentials.restorationToken.sessionDirectories))
        } catch UserSessionStoreError.failedSettingUpClientProxy(let error) {
            // If this has failed, there is likely something wrong with the creation of the sync service
            // There is nothing we can do, but at the same time we don't want the user to the get logged out
            // So it's better to crash here and let the app restart
            fatalError("Failed setting up the client proxy with error: \(error)")
        } catch {
            MXLog.error("Failed restoring login with error: \(error)")
            return .failure(.failedRestoringLogin)
        }
    }
    
    private func setupProxyForClient(_ client: ClientProtocol, userSettings: UserSettings, sessionDirectories: SessionDirectories) async throws -> ClientProxyProtocol {
        do {
            return try await ClientProxy(client: client,
                                         networkMonitor: networkMonitor,
                                         userSettings: userSettings,
                                         analyticsService: analyticsService,
                                         localContactStore: .init(file: sessionDirectories.dataDirectory.appending(path: "LocalContacts.plist")))
        } catch {
            throw UserSessionStoreError.failedSettingUpClientProxy(error)
        }
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVKit
import Combine
import SwiftState
import SwiftUI

enum RootFlowCoordinatorAction {
    /// The shown account was removed, so any secondary windows showing it should close.
    case closeSecondaryWindows
    /// Logout and disable App Lock without any confirmation. The user forgot their PIN.
    case forceLogout
}

/// Switches the app's root between the authentication flow and the user session flow, and presents
/// the screens that stay in place as the root changes, such as calls and session verification.
class RootFlowCoordinator: FlowCoordinatorProtocol {
    private let navigationRootCoordinator: NavigationRootCoordinator
    private let userSessionManager: UserSessionManagerProtocol
    private let elementCallManager: ElementCallManagerProtocol
    private let sessionVerificationManager: SessionVerificationManagerProtocol
    private let appLockService: AppLockServiceProtocol
    private let bugReportService: BugReportServiceProtocol
    private let appMediator: AppMediatorProtocol
    private let appSettings: AppSettings
    private let appHooks: AppHooks
    private let analyticsService: AnalyticsServiceProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let targetContext: Target.Context
    private let authenticationServiceFactory: AuthenticationServiceFactoryProtocol
    
    private var authenticationFlowCoordinator: AuthenticationFlowCoordinator?
    private var userSessionFlowCoordinator: UserSessionFlowCoordinator?
    
    enum State: StateType {
        /// The state machine hasn't started.
        case initial(presented: PresentedState?)
        /// The authentication flow is the root.
        case authenticationFlow(isAddingAccount: Bool, presented: PresentedState?)
        /// A user session flow is the root.
        case userSessionFlow(userID: String, presented: PresentedState?)
        /// A placeholder is being shown while clearing caches.
        case clearingCache(userID: String, presented: PresentedState?)
        /// A placeholder is being shown while the active account logs out.
        case loggingOut(userID: String, presented: PresentedState?)
    }
    
    /// Something presented above the root, along with whatever was presented before it.
    ///
    /// The chain follows the order things were presented in, not how they're layered on screen,
    /// e.g. a sheet is always drawn above the call screen's overlay, even when presented first.
    indirect enum PresentedState: Hashable {
        /// The share sheet flow is picking the rooms that a share without one is sent to.
        case shareSheetFlow(previousState: PresentedState?)
        /// The session verification sheet is verifying the given account, which may not be the shown one.
        case sessionVerification(userID: String, previousState: PresentedState?)
        /// The permalink sheet is picking which account to open an unknown permalink with.
        case permalink(previousState: PresentedState?)
        /// The full screen cover is telling the user that the server logged out one or more accounts.
        case remoteLogoutFlow(previousState: PresentedState?)
        
        /// The call screen is shown full screen on the overlay, or when minimized stays on the
        /// overlay but is hidden, in picture in picture or the system's call window.
        case callScreen(PresentedCallScreen, isMinimized: Bool, previousState: PresentedState?)
    }
    
    enum Event: EventType {
        /// Request presentation of the authentication flow, either with no account signed in or to sign in another one.
        case startAuthentication(isAddingAccount: Bool)
        /// Request presentation of the given account's user session flow.
        case startUserSession(userID: String)
        /// Return to the given account's settings flow after cancelling adding another account.
        case cancelAddingAccount(userID: String)
        /// Request clearing the active account's caches.
        case clearCache
        /// Request logging out the active account.
        case logout
        
        case startShareSheetFlow
        case stopShareSheetFlow
        case presentSessionVerification(userID: String)
        case dismissedSessionVerification
        case presentPermalink
        case dismissedPermalink
        case startRemoteLogoutFlow
        case stopRemoteLogoutFlow
        
        /// Show a call screen full screen, replacing any other.
        case presentCallScreen(PresentedCallScreen)
        case minimizeCallScreen
        case restoreCallScreen
        case dismissCallScreen
    }
    
    struct EventUserInfo {
        let animated: Bool
        var sharePayload: ShareExtensionPayload?
        var sessionVerificationRequest: SessionVerificationRequest?
        var userSessionDetails: UserSessionDetails?
        var callScreenRequest: CallScreenRequest?
        var permalinkAppRoute: AppRoute?
    }
    
    /// A call screen to present, with the session of the call's account.
    struct CallScreenRequest {
        let userSession: UserSessionProtocol
        let kind: CallScreenPresentation.Kind
    }
    
    private let stateMachine: StateMachine<State, Event>
    
    /// A call screen on the overlay, which belongs to one account.
    struct PresentedCallScreen: Hashable {
        let userID: String
        let isNative: Bool
    }
    
    /// Manages routes that can't be shown straight away.
    private let pendingAppRouteService: PendingAppRouteService
    
    // periphery:ignore - retaining purpose
    private var shareSheetFlowCoordinator: ShareSheetFlowCoordinator?
    private var remoteLogoutFlowCoordinator: RemoteLogoutFlowCoordinator?
    
    private var callScreenPictureInPictureController: AVPictureInPictureController?
    private var callScreenCancellable: AnyCancellable?
    
    private var cancellables = Set<AnyCancellable>()
    
    private var canAddAccount: Bool {
        appSettings.multiAccountEnabled && userSessionManager.userIDs.count < appSettings.multiAccountUserSessionLimit
    }
    
    private let actionsSubject: PassthroughSubject<RootFlowCoordinatorAction, Never> = .init()
    var actionsPublisher: AnyPublisher<RootFlowCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(navigationRootCoordinator: NavigationRootCoordinator,
         userSessionManager: UserSessionManagerProtocol,
         elementCallManager: ElementCallManagerProtocol,
         sessionVerificationManager: SessionVerificationManagerProtocol,
         appLockService: AppLockServiceProtocol,
         bugReportService: BugReportServiceProtocol,
         appMediator: AppMediatorProtocol,
         appSettings: AppSettings,
         appHooks: AppHooks,
         analyticsService: AnalyticsServiceProtocol,
         userIndicatorController: UserIndicatorControllerProtocol,
         targetContext: Target.Context,
         authenticationServiceFactory: AuthenticationServiceFactoryProtocol = AuthenticationServiceFactory()) {
        self.navigationRootCoordinator = navigationRootCoordinator
        self.userSessionManager = userSessionManager
        self.elementCallManager = elementCallManager
        self.sessionVerificationManager = sessionVerificationManager
        self.appLockService = appLockService
        self.bugReportService = bugReportService
        self.appMediator = appMediator
        self.appSettings = appSettings
        self.appHooks = appHooks
        self.analyticsService = analyticsService
        self.userIndicatorController = userIndicatorController
        self.targetContext = targetContext
        self.authenticationServiceFactory = authenticationServiceFactory
        pendingAppRouteService = PendingAppRouteService(userSessionManager: userSessionManager)
        
        stateMachine = .init(state: .initial(presented: nil))
        configureStateMachine()
        
        setupSubscriptions()
    }
    
    func start(animated: Bool) {
        fatalError("This flow coordinator expects a route")
    }
    
    func handleAppRoute(_ appRoute: AppRoute, animated: Bool) {
        handleAppRoute(appRoute, userID: nil, awaitsRoom: false, animated: animated)
    }
    
    func handleAppRoute(_ appRoute: AppRoute, userID: String?, awaitsRoom: Bool, animated: Bool) {
        switch appRoute {
        case .authentication:
            stateMachine.tryEvent(.startAuthentication(isAddingAccount: false))
        case .accountProvisioningLink(let provisioningParameters):
            // Check if the link is for an existing account that can be shown without authentication.
            let userIDToShow = userSessionManager.userID(matching: provisioningParameters)
            
            switch stateMachine.state {
            case .initial:
                if let userIDToShow {
                    pendingAppRouteService.store(.roomList, userID: userIDToShow, awaitsRoom: false)
                } else {
                    pendingAppRouteService.store(appRoute, userID: userID, awaitsRoom: awaitsRoom)
                }
            case .authenticationFlow:
                authenticationFlowCoordinator?.handleAppRoute(appRoute, animated: animated)
            case .userSessionFlow(let activeUserID, _) where userIDToShow != nil:
                guard let userIDToShow, userIDToShow != activeUserID else { return } // The account is already shown.
                handleInactiveUserSessionRoute(.roomList, userID: userIDToShow, awaitsRoom: false, animated: animated)
            case .userSessionFlow:
                guard canAddAccount else {
                    MXLog.info("Ignoring account provisioning link, adding another account isn't allowed.")
                    return
                }
                pendingAppRouteService.store(appRoute, userID: nil, awaitsRoom: false) // Replayed by the add account flow.
                stateMachine.tryEvent(.startAuthentication(isAddingAccount: true))
            case .clearingCache, .loggingOut:
                break
            }
        case .oAuthCallback(let url):
            if case .authenticationFlow = stateMachine.state {
                authenticationFlowCoordinator?.handleOAuthCallbackURL(url)
            } else {
                MXLog.error("Received an OAuth callback without an authentication flow.")
            }
        case .roomList:
            switch stateMachine.state {
            case .initial, .authenticationFlow(isAddingAccount: false, _):
                if let activeUserID = userSessionManager.activeSession?.clientProxy.userID {
                    stateMachine.tryEvent(.startUserSession(userID: activeUserID))
                }
            case .userSessionFlow:
                handleUserSessionRoute(appRoute, userID: userID, awaitsRoom: awaitsRoom, animated: animated)
            case .authenticationFlow, .clearingCache, .loggingOut:
                break
            }
        case let .call(roomID, isVoiceCall, answeredFromCallKit):
            handleCallRoute(roomID: roomID, isVoiceCall: isVoiceCall, answeredFromCallKit: answeredFromCallKit, userID: userID)
        case .room, .roomAlias, .childRoom, .childRoomAlias,
             .roomDetails, .roomMemberDetails, .userProfile,
             .event, .eventOnRoomAlias, .childEvent, .childEventOnRoomAlias,
             .settings, .chatBackupSettings, .share, .transferOwnership, .thread, .search:
            if case .share(let payload) = appRoute, let userID, !userSessionManager.userIDs.contains(userID) {
                // The suggested room can't be used, so ask where to share with an account that's signed in.
                MXLog.info("Received a share suggested for an unknown user: \(userID), asking where to share instead.")
                handleAppRoute(.share(payload.withoutDestination()), userID: nil, awaitsRoom: false, animated: animated)
                return
            }
            
            let shouldResolveUserSession = pendingAppRouteService.shouldResolveUserSession(for: appRoute, userID: userID)
            
            switch stateMachine.state {
            case .initial where shouldResolveUserSession, .userSessionFlow where shouldResolveUserSession:
                let userSessionTask = pendingAppRouteService.resolveUserSession(for: appRoute)
                Task { await handleRoute(appRoute, withResolvedUserSession: userSessionTask, animated: animated) }
            case .initial:
                if let userID, !userSessionManager.userIDs.contains(userID) {
                    MXLog.error("Received an app route for an unknown user: \(userID).")
                    return
                }
                pendingAppRouteService.store(appRoute, userID: userID, awaitsRoom: awaitsRoom)
            case .authenticationFlow:
                MXLog.info("Ignoring app route, an authentication flow is in progress.")
            case .userSessionFlow:
                handleUserSessionRoute(appRoute, userID: userID, awaitsRoom: awaitsRoom, animated: animated)
            case .clearingCache, .loggingOut:
                break
            }
        }
    }
    
    func clearRoute(animated: Bool) {
        switch stateMachine.state {
        case .initial, .clearingCache, .loggingOut:
            break
        case .authenticationFlow:
            authenticationFlowCoordinator?.clearRoute(animated: animated)
        case .userSessionFlow:
            userSessionFlowCoordinator?.clearRoute(animated: animated)
        }
        
        navigationRootCoordinator.setRootCoordinator(nil, animated: animated)
    }
    
    func isDisplayingRoomScreen(withRoomID roomID: String) -> Bool {
        guard case .userSessionFlow = stateMachine.state else { return false }
        
        // The call screen covers the room.
        if stateMachine.state.presented?.isCallScreenMinimized == false {
            return false
        }
        
        return userSessionFlowCoordinator?.isDisplayingRoomScreen(withRoomID: roomID) ?? false
    }
    
    // MARK: - Private
    
    // swiftlint:disable:next function_body_length
    private func configureStateMachine() {
        stateMachine.addRouteMapping { event, fromState, _ in
            guard let event else { return nil }
            
            return switch (fromState, event) {
            case (.initial(let presented), .startAuthentication(isAddingAccount: false)):
                .authenticationFlow(isAddingAccount: false, presented: presented)
            case (.initial(let presented), .startUserSession(let userID)):
                .userSessionFlow(userID: userID, presented: presented)
                
            case (.authenticationFlow(_, let presented), .startUserSession(let userID)):
                .userSessionFlow(userID: userID, presented: presented)
            case (.authenticationFlow(isAddingAccount: true, let presented), .cancelAddingAccount(let userID)):
                .userSessionFlow(userID: userID, presented: presented)
            case (.authenticationFlow(isAddingAccount: true, let presented), .startAuthentication(isAddingAccount: false)):
                .authenticationFlow(isAddingAccount: false, presented: presented)
                
            case (.userSessionFlow(_, let presented), .startAuthentication(let isAddingAccount)):
                .authenticationFlow(isAddingAccount: isAddingAccount, presented: presented)
            case (.userSessionFlow(let userID, let presented), .clearCache):
                .clearingCache(userID: userID, presented: presented)
            case (.userSessionFlow(let userID, let presented), .logout):
                .loggingOut(userID: userID, presented: presented)
            case (.userSessionFlow(_, let presented), .startUserSession(let userID)):
                .userSessionFlow(userID: userID, presented: presented)
                
            case (.clearingCache(_, let presented), .startAuthentication(isAddingAccount: false)):
                .authenticationFlow(isAddingAccount: false, presented: presented)
            case (.clearingCache(_, let presented), .startUserSession(let userID)):
                .userSessionFlow(userID: userID, presented: presented)
                
            case (.loggingOut(_, let presented), .startAuthentication(isAddingAccount: false)):
                .authenticationFlow(isAddingAccount: false, presented: presented)
            case (.loggingOut(_, let presented), .startUserSession(let userID)):
                .userSessionFlow(userID: userID, presented: presented)
                
            case (.userSessionFlow(let userID, let presented), .startShareSheetFlow) where fromState.canPresentSheet:
                .userSessionFlow(userID: userID, presented: .shareSheetFlow(previousState: presented))
            case (_, .stopShareSheetFlow) where fromState.isPresenting(.shareSheetFlow):
                fromState.removingPresented(.shareSheetFlow)
                
            case (_, .presentSessionVerification(let userID)) where fromState.canPresentSheet:
                fromState.presenting(.sessionVerification(userID: userID, previousState: fromState.presented))
            case (_, .dismissedSessionVerification) where fromState.isPresenting(.sessionVerification):
                fromState.removingPresented(.sessionVerification)
                
            case (.userSessionFlow(let userID, let presented), .presentPermalink) where fromState.canPresentSheet:
                .userSessionFlow(userID: userID, presented: .permalink(previousState: presented))
            case (_, .dismissedPermalink) where fromState.isPresenting(.permalink):
                fromState.removingPresented(.permalink)
                
            // Any additional remote logouts reuse the existing flow so this is only valid once.
            case (_, .startRemoteLogoutFlow) where !fromState.isPresenting(.remoteLogoutFlow):
                fromState.presenting(.remoteLogoutFlow(previousState: fromState.presented))
            case (_, .stopRemoteLogoutFlow) where fromState.isPresenting(.remoteLogoutFlow):
                fromState.removingPresented(.remoteLogoutFlow)
                
            case (_, .presentCallScreen(let callScreen)) where fromState.isPresenting(.callScreen):
                fromState.replacingCallScreen(with: callScreen, isMinimized: false)
            case (_, .presentCallScreen(let callScreen)):
                fromState.presenting(.callScreen(callScreen, isMinimized: false, previousState: fromState.presented))
            case (_, .minimizeCallScreen) where fromState.presented?.isCallScreenMinimized == false:
                fromState.replacingCallScreen(isMinimized: true)
            case (_, .restoreCallScreen) where fromState.presented?.isCallScreenMinimized == true:
                fromState.replacingCallScreen(isMinimized: false)
            case (_, .dismissCallScreen) where fromState.isPresenting(.callScreen):
                fromState.removingPresented(.callScreen)
                
            default:
                nil
            }
        }
        
        stateMachine.addAnyHandler(.any => .any) { [weak self] context in
            guard let self else { return }
            
            MXLog.info("Transitioning from `\(context.fromState)` to `\(context.toState)` with event `\(String(describing: context.event))`.")
            
            switch (context.fromState, context.event, context.toState) {
            case (.initial, .startAuthentication(let isAddingAccount), .authenticationFlow):
                startAuthenticationFlow(isAddingAccount: isAddingAccount)
            case (.userSessionFlow, .startAuthentication(let isAddingAccount), .authenticationFlow):
                stopUserSessionFlow()
                startAuthenticationFlow(isAddingAccount: isAddingAccount)
            case (.initial, .startUserSession, .userSessionFlow):
                startUserSessionFlow(isAppLaunch: true, isNewLogin: false)
            case (.authenticationFlow, .startUserSession, .userSessionFlow):
                authenticationFlowCoordinator = nil
                targetContext.finishAuthentication()
                startUserSessionFlow(isNewLogin: true)
            case (.authenticationFlow, .cancelAddingAccount, .userSessionFlow):
                authenticationFlowCoordinator = nil
                targetContext.finishAuthentication()
                startUserSessionFlow(isNewLogin: false, showing: .settings)
            case (.authenticationFlow, .startAuthentication(isAddingAccount: false), .authenticationFlow):
                authenticationFlowCoordinator = nil
                startAuthenticationFlow(isAddingAccount: false)
            case (.userSessionFlow, .clearCache, .clearingCache(let userID, _)):
                stopUserSessionFlow()
                clearCache(userID: userID)
            case (.userSessionFlow, .logout, .loggingOut(let userID, _)):
                stopUserSessionFlow()
                logout(userID: userID)
            case (.userSessionFlow, .startUserSession, .userSessionFlow):
                stopUserSessionFlow()
                let animated = (context.userInfo as? EventUserInfo)?.animated ?? true
                startUserSessionFlow(isNewLogin: false, animated: animated)
            case (.clearingCache, .startAuthentication(let isAddingAccount), .authenticationFlow),
                 (.loggingOut, .startAuthentication(let isAddingAccount), .authenticationFlow):
                hideLoadingIndicator()
                startAuthenticationFlow(isAddingAccount: isAddingAccount)
            case (.clearingCache, .startUserSession, .userSessionFlow),
                 (.loggingOut, .startUserSession, .userSessionFlow):
                hideLoadingIndicator()
                startUserSessionFlow(isNewLogin: false)
                
            case (_, .startShareSheetFlow, _):
                guard let userInfo = context.userInfo as? EventUserInfo, let payload = userInfo.sharePayload else {
                    fatalError("The share payload is missing.")
                }
                startShareSheetFlow(for: payload, animated: userInfo.animated)
            case (_, .stopShareSheetFlow, _):
                break
                
            case (_, .presentSessionVerification, _):
                guard let userInfo = context.userInfo as? EventUserInfo, let request = userInfo.sessionVerificationRequest else {
                    fatalError("The session verification request is missing.")
                }
                presentSessionVerificationScreen(for: request, animated: userInfo.animated)
            case (_, .dismissedSessionVerification, _):
                break
                
            case (_, .presentPermalink, _):
                guard let userInfo = context.userInfo as? EventUserInfo, let appRoute = userInfo.permalinkAppRoute else {
                    fatalError("The permalink route is missing.")
                }
                presentPermalinkAccountSelectionScreen(for: appRoute, animated: userInfo.animated)
            case (_, .dismissedPermalink, _):
                break
                
            case (_, .startRemoteLogoutFlow, _):
                guard let userInfo = context.userInfo as? EventUserInfo, let userSessionDetails = userInfo.userSessionDetails else {
                    fatalError("The logged out session is missing.")
                }
                startRemoteLogoutFlow(userSessionDetails: userSessionDetails, animated: userInfo.animated)
            case (_, .stopRemoteLogoutFlow, _):
                navigationRootCoordinator.setFullScreenCoverCoordinator(nil)
                
            case (_, .presentCallScreen, _):
                guard let userInfo = context.userInfo as? EventUserInfo, let request = userInfo.callScreenRequest else {
                    fatalError("The call screen request is missing.")
                }
                presentCallScreen(for: request)
            case (_, .minimizeCallScreen, let toState):
                guard let callScreen = toState.presented?.callScreen else {
                    fatalError("The call screen is missing.")
                }
                minimizeCallScreen(isNative: callScreen.isNative)
            case (_, .restoreCallScreen, _):
                navigationRootCoordinator.setOverlayPresentationMode(.fullScreen)
            case (_, .dismissCallScreen, _):
                dismissCallScreen()
                
            default:
                fatalError("Unhandled transition: \(context)")
            }
        }
        
        stateMachine.addErrorHandler { context in
            switch context.event {
            case .minimizeCallScreen?, .restoreCallScreen?:
                // These can be redundant, e.g. a route minimizing a call that's already minimized.
                MXLog.info("Ignoring event `\(String(describing: context.event))` in state `\(context.fromState)`.")
            default:
                fatalError("Unexpected transition: \(context)")
            }
        }
    }
    
    private func setupSubscriptions() {
        userSessionManager.callbacksPublisher
            .sink { [weak self] callback in
                guard let self else { return }
                
                switch callback {
                case .didRestoreSession(let userID):
                    handleRestoredSession(userID: userID)
                case .didSelectAccount(let userID, let animated):
                    handleSelectedAccount(userID: userID, animated: animated)
                case .didRemoveAccount(let userID, let error):
                    handleRemovedAccount(userID: userID, error: error)
                }
            }
            .store(in: &cancellables)
        
        elementCallManager.actionsPublisher
            .sink { [weak self] action in
                guard let self, case .callScreen(let presentation) = action else { return }
                handleCallScreen(presentation)
            }
            .store(in: &cancellables)
        
        sessionVerificationManager.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .receivedRequest(let request):
                    guard !stateMachine.state.isPresenting(.sessionVerification) else {
                        MXLog.info("Ignoring the session verification, another verification is in progress.")
                        return
                    }
                    stateMachine.tryEvent(.presentSessionVerification(userID: request.userSession.clientProxy.userID),
                                          userInfo: EventUserInfo(animated: true, sessionVerificationRequest: request))
                }
            }
            .store(in: &cancellables)
    }
    
    private func handleRestoredSession(userID: String) {
        let pendingUserID = pendingAppRouteService.route?.userID
        
        switch stateMachine.state {
        case .initial where pendingAppRouteService.isResolvingUserSession:
            break // The resolved user session will be shown once it's known.
        case .initial:
            startIfLaunchingWith(userID)
        case .userSessionFlow where pendingUserID == userID:
            // Automatically switch to the restored account when it has a pending route.
            userSessionManager.selectAccount(userID: userID, animated: false)
        case .clearingCache(userID, _):
            // Restore the session's flow after clearing the cache.
            stateMachine.tryEvent(.startUserSession(userID: userID))
        default:
            break
        }
    }
    
    private func handleSelectedAccount(userID: String, animated: Bool) {
        guard case .userSessionFlow = stateMachine.state else {
            return // Wait for the next user session flow, which will show the selected account.
        }
        
        stateMachine.tryEvent(.startUserSession(userID: userID), userInfo: EventUserInfo(animated: animated))
    }
    
    private func handleRemovedAccount(userID: String, error: UserSessionManagerError?) {
        targetContext.update()
        
        // Will be handled elsewhere when the manager is fleshed out.
        if stateMachine.state.presented?.sessionVerificationUserID == userID {
            navigationRootCoordinator.setSheetCoordinator(nil)
        }
        
        pendingAppRouteService.removeRoute(for: userID) // Its account is gone, so the route can't be shown.
        
        switch stateMachine.state {
        case .initial:
            if userSessionManager.userIDs.isEmpty {
                stateMachine.tryEvent(.startAuthentication(isAddingAccount: false))
            } else if pendingAppRouteService.route == nil,
                      !pendingAppRouteService.isResolvingUserSession,
                      let activeSession = userSessionManager.activeSession {
                stateMachine.tryEvent(.startUserSession(userID: activeSession.clientProxy.userID))
            } else {
                // Continue waiting while other accounts are restoring.
            }
        case .userSessionFlow(userID, _), .clearingCache(userID, _), .loggingOut(userID, _):
            actionsSubject.send(.closeSecondaryWindows)
            if let activeUserID = userSessionManager.activeSession?.clientProxy.userID {
                stateMachine.tryEvent(.startUserSession(userID: activeUserID))
            } else if userSessionManager.userIDs.isEmpty {
                for presentedState in stateMachine.state.presentedStates {
                    switch presentedState {
                    case .shareSheetFlow, .permalink:
                        navigationRootCoordinator.setSheetCoordinator(nil) // There's no accounts to select!
                    case .sessionVerification, .remoteLogoutFlow, .callScreen:
                        break // These are dismissed by their session's removal.
                    }
                }
                
                stateMachine.tryEvent(.startAuthentication(isAddingAccount: false))
            } else {
                // Continue waiting while other accounts are restoring.
                // Nothing shows the next account once it restores yet, however if we were to build
                // account switching by observing the active session then this would come for free.
            }
        default:
            break
        }
        
        // Shown after the transition, as stopping a user session flow retracts every indicator.
        switch error {
        case .remoteLogout(let userSessionDetails):
            if let remoteLogoutFlowCoordinator {
                remoteLogoutFlowCoordinator.appendAdditionalSession(userSessionDetails)
            } else {
                stateMachine.tryEvent(.startRemoteLogoutFlow, userInfo: EventUserInfo(animated: true, userSessionDetails: userSessionDetails))
            }
        case .failedRestoringSession:
            showLoginErrorToast()
        case .none:
            break
        }
    }
    
    private func startAuthenticationFlow(isAddingAccount: Bool) {
        targetContext.startAuthentication()
        appHooks.rootFlowHook.configure(for: .authentication)
        
        let navigationStackCoordinator = NavigationStackCoordinator()
        let authenticationService = authenticationServiceFactory.makeAuthenticationService(userSessionManager: userSessionManager,
                                                                                           encryptionKeyProvider: EncryptionKeyProvider(),
                                                                                           classicAppManager: ClassicAppManager(),
                                                                                           appSettings: appSettings,
                                                                                           appHooks: appHooks,
                                                                                           targetContext: targetContext)
        Task { await authenticationService.setupClassicAppAccountState() }
        
        let coordinator = AuthenticationFlowCoordinator(authenticationService: authenticationService,
                                                        isAddingAccount: isAddingAccount,
                                                        navigationStackCoordinator: navigationStackCoordinator,
                                                        bugReportService: bugReportService,
                                                        appMediator: appMediator,
                                                        appSettings: appSettings,
                                                        appHooks: appHooks,
                                                        userIndicatorController: userIndicatorController)
        coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .signInComplete(let userSession):
                    userSessionManager.addNewSession(userSession)
                    stateMachine.tryEvent(.startUserSession(userID: userSession.clientProxy.userID))
                case .cancelAddingAccount:
                    if let userID = userSessionManager.activeSession?.clientProxy.userID {
                        stateMachine.tryEvent(.cancelAddingAccount(userID: userID))
                    } else {
                        MXLog.error("Cancelled adding account without a session to return to.")
                        stateMachine.tryEvent(.startAuthentication(isAddingAccount: false))
                    }
                }
            }
            .store(in: &cancellables)
        
        authenticationFlowCoordinator = coordinator
        coordinator.start()
        
        navigationRootCoordinator.setRootCoordinator(navigationStackCoordinator)
        
        if let pending = pendingAppRouteService.takeRoute() {
            if pending.appRoute.isAuthenticationRoute {
                coordinator.handleAppRoute(pending.appRoute, animated: false)
            } else {
                MXLog.info("Ignoring user session app route during authentication.")
            }
        }
    }
    
    private func startUserSessionFlow(isAppLaunch: Bool = false, isNewLogin: Bool, showing appRoute: AppRoute? = nil, animated: Bool = true) {
        guard let userSession = userSessionManager.activeSession else {
            fatalError("User session not setup")
        }
        
        appHooks.rootFlowHook.configure(for: .userSession(userSession))
        
        if let serverName = userSession.clientProxy.userIDServerName {
            analyticsService.signpost.addGlobalTag(.homeserver, value: serverName)
        }
        
        if isAppLaunch {
            analyticsService.signpost.startTransaction(.cachedRoomList)
        }
        
        let flowParameters = CommonFlowParameters(userSession: userSession,
                                                  availableSessionsPublisher: userSessionManager.sessionsPublisher.map { $0.map(UserSessionDetails.init) },
                                                  bugReportService: bugReportService,
                                                  timelineControllerFactory: TimelineControllerFactory(userSettings: userSession.userSettings),
                                                  emojiProvider: EmojiProvider(userSettings: userSession.userSettings),
                                                  linkMetadataProvider: LinkMetadataProvider(userSession: userSession),
                                                  appMediator: appMediator,
                                                  analytics: analyticsService,
                                                  userIndicatorController: userIndicatorController,
                                                  stateMachineFactory: StateMachineFactory())
        
        let coordinator = UserSessionFlowCoordinator(isNewLogin: isNewLogin,
                                                     navigationRootCoordinator: navigationRootCoordinator,
                                                     appLockService: appLockService,
                                                     flowParameters: flowParameters)
        coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .addAccount:
                    guard canAddAccount else {
                        MXLog.error("Adding another account isn't allowed.")
                        return
                    }
                    stateMachine.tryEvent(.startAuthentication(isAddingAccount: true))
                case .switchAccount(let userID, let animated):
                    userSessionManager.selectAccount(userID: userID, animated: animated)
                case .verifyUser(let userID):
                    guard !stateMachine.state.isPresenting(.sessionVerification) else {
                        MXLog.info("Ignoring the session verification, another verification is in progress.")
                        return
                    }
                    stateMachine.tryEvent(.presentSessionVerification(userID: userSession.clientProxy.userID),
                                          userInfo: EventUserInfo(animated: true, sessionVerificationRequest: .init(userSession: userSession,
                                                                                                                    kind: .toUser(userID: userID))))
                case .logout, .accountDeactivated:
                    stateMachine.tryEvent(.logout)
                case .clearCache:
                    stateMachine.tryEvent(.clearCache)
                case .forceLogout:
                    actionsSubject.send(.forceLogout)
                }
            }
            .store(in: &cancellables)
        
        userSessionFlowCoordinator = coordinator
        coordinator.start(animated: animated)
        
        if let appRoute {
            handleUserSessionRoute(appRoute, userID: nil, awaitsRoom: false, animated: false)
        } else if let pending = pendingAppRouteService.takeRoute() {
            if pending.appRoute.isAuthenticationRoute {
                if canAddAccount {
                    // Replayed by the add account flow.
                    pendingAppRouteService.store(pending.appRoute, userID: pending.userID, awaitsRoom: pending.awaitsRoom)
                    stateMachine.tryEvent(.startAuthentication(isAddingAccount: true))
                } else {
                    MXLog.info("Ignoring account provisioning link, adding another account isn't allowed.")
                }
            } else {
                handleUserSessionRoute(pending.appRoute, userID: pending.userID, awaitsRoom: pending.awaitsRoom, animated: false)
            }
        }
    }
    
    private func handleUserSessionRoute(_ appRoute: AppRoute, userID: String?, awaitsRoom: Bool, animated: Bool) {
        guard let userSession = userSessionManager.activeSession else {
            fatalError("User session not setup")
        }
        
        if let userID, userID != userSession.clientProxy.userID {
            handleInactiveUserSessionRoute(appRoute, userID: userID, awaitsRoom: awaitsRoom, animated: animated)
            return
        }
        
        for presentedState in stateMachine.state.presentedStates {
            switch presentedState {
            case .sessionVerification:
                MXLog.info("Ignoring an app route while session verification is in progress.")
                return
            case .shareSheetFlow, .permalink:
                navigationRootCoordinator.setSheetCoordinator(nil) // The route replaces it.
            case .callScreen(let callScreen, _, _):
                // Minimise any ongoing call so the route's screen is visible.
                userSessionManager.session(for: callScreen.userID)?.elementCallService.minimizeCall()
            case .remoteLogoutFlow:
                break
            }
        }
        
        if awaitsRoom {
            switch appRoute {
            case .room(let roomID, _), .event(_, let roomID, _), .thread(let roomID, _, _):
                userSession.clientProxy.roomsToAwait.insert(roomID)
            default:
                break
            }
        }
        
        if case .share(let payload) = appRoute, payload.roomID == nil {
            stateMachine.tryEvent(.startShareSheetFlow, userInfo: EventUserInfo(animated: animated, sharePayload: payload))
            return
        }
        
        userSessionFlowCoordinator?.handleAppRoute(appRoute, animated: animated)
    }
    
    /// Stores a route for another signed in account, then selects that account, once restored if needed.
    private func handleInactiveUserSessionRoute(_ appRoute: AppRoute, userID: String, awaitsRoom: Bool, animated: Bool) {
        guard userSessionManager.userIDs.contains(userID) else {
            MXLog.error("Received an app route for an unknown user: \(userID)")
            return
        }
        
        pendingAppRouteService.store(appRoute, userID: userID, awaitsRoom: awaitsRoom)
        
        if userSessionManager.session(for: userID) != nil {
            userSessionManager.selectAccount(userID: userID, animated: animated)
        } else {
            MXLog.info("Waiting for \(userID) to restore before switching to it.")
        }
    }
    
    /// Handles the given route once its user session has been resolved.
    private func handleRoute(_ appRoute: AppRoute, withResolvedUserSession resolvedUserSessionTask: Task<ResolvedUserSession?, Never>, animated: Bool) async {
        if case .userSessionFlow = stateMachine.state {
            // Show an indicator if alias resolution is slow while there's a visible session.
            showLoadingIndicator(delay: .milliseconds(500))
        }
        
        guard let resolvedUserSession = await resolvedUserSessionTask.value else {
            return // A newer route replaced it.
        }
        hideLoadingIndicator()
        
        switch (resolvedUserSession, stateMachine.state) {
        case (.userID(let userID), .initial):
            // The launch was held while resolving the user session, so carry on as though it has just restored.
            startIfLaunchingWith(userID)
        case (.userID, .userSessionFlow):
            guard let route = pendingAppRouteService.takeRoute() else { return }
            handleUserSessionRoute(route.appRoute, userID: route.userID, awaitsRoom: route.awaitsRoom, animated: animated)
        case (.userID, .clearingCache), (.userID, .loggingOut):
            break // Leave the route as as pending until we move to an appropriate state.
        case (.userID(let userID), .authenticationFlow):
            pendingAppRouteService.removeRoute(for: userID)
            MXLog.info("Ignoring app route, an authentication flow is in progress.")
        case (.selectionRequired, _):
            if case .initial = stateMachine.state, let activeSession = userSessionManager.activeSession {
                // The launch was held while resolving the session so allow it to complete in the background.
                stateMachine.tryEvent(.startUserSession(userID: activeSession.clientProxy.userID))
            }
            guard case .userSessionFlow = stateMachine.state, stateMachine.state.canPresentSheet else {
                MXLog.info("Ignoring the route, a user session can't be selected right now.")
                return
            }
            stateMachine.tryEvent(.presentPermalink, userInfo: EventUserInfo(animated: animated, permalinkAppRoute: appRoute))
        }
    }
    
    /// Determines which user session the app should be launched into and starts the
    /// flow when the given user ID is for that session.
    private func startIfLaunchingWith(_ userID: String) {
        guard case .initial = stateMachine.state else { fatalError("The root flow has already started.") }
        
        let activeUserID = userSessionManager.activeSession?.clientProxy.userID
        let pendingUserID = pendingAppRouteService.route?.userID
        
        if userID == activeUserID, pendingUserID == nil || pendingUserID == userID {
            // Start with the active account's session (unless there's a pending route for another account).
            stateMachine.tryEvent(.startUserSession(userID: userID))
        } else if pendingUserID == userID {
            // Start with the pending route's session (but it needs selecting first).
            userSessionManager.selectAccount(userID: userID, animated: false)
            stateMachine.tryEvent(.startUserSession(userID: userID))
        }
    }
    
    private func stopUserSessionFlow() {
        actionsSubject.send(.closeSecondaryWindows)
        userIndicatorController.retractAllIndicators()
        userSessionFlowCoordinator = nil
    }
    
    private func logout(userID: String) {
        navigationRootCoordinator.setRootCoordinator(PlaceholderScreenCoordinator(hideBrandChrome: appSettings.hideBrandChrome))
        showLoadingIndicator()
        
        // The account's removal moves on to the next account or authentication.
        Task { await userSessionManager.logout(userID: userID) }
    }
    
    private func clearCache(userID: String) {
        navigationRootCoordinator.setRootCoordinator(PlaceholderScreenCoordinator(hideBrandChrome: appSettings.hideBrandChrome))
        showLoadingIndicator()
        
        // The account's restoration moves on to its flow again, or its removal to the next account or authentication.
        Task { await userSessionManager.clearCaches(userID: userID) }
    }
    
    /// Shows the accounts that the server logged out in a full screen cover.
    private func startRemoteLogoutFlow(userSessionDetails: UserSessionDetails, animated: Bool) {
        let rootCoordinator = NavigationRootCoordinator()
        let coordinator = RemoteLogoutFlowCoordinator(userSessionDetails: userSessionDetails, navigationRootCoordinator: rootCoordinator)
        coordinator.actionsPublisher
            .sink { [weak self] action in
                switch action {
                case .complete:
                    self?.stateMachine.tryEvent(.stopRemoteLogoutFlow)
                }
            }
            .store(in: &cancellables)
        
        remoteLogoutFlowCoordinator = coordinator
        coordinator.start()
        
        navigationRootCoordinator.setFullScreenCoverCoordinator(rootCoordinator, animated: animated) { [weak self] in
            self?.remoteLogoutFlowCoordinator = nil
        }
    }
    
    // MARK: - Session Verification
    
    /// Shows the session verification screen in a sheet, with the session of the account being verified.
    private func presentSessionVerificationScreen(for request: SessionVerificationRequest, animated: Bool) {
        let flow = request.screenFlow
        
        if flow.isResponder {
            // Any sheet from the shown account's screens would block this one.
            userSessionFlowCoordinator?.clearRoute(animated: animated)
        }
        
        guard let sessionVerificationController = request.userSession.clientProxy.sessionVerificationController else {
            fatalError("The sessionVerificationController should aways be valid at this point")
        }
        
        let stackCoordinator = NavigationStackCoordinator()
        let coordinator = SessionVerificationScreenCoordinator(parameters: .init(sessionVerificationControllerProxy: sessionVerificationController,
                                                                                 flow: flow,
                                                                                 userSession: request.userSession))
        coordinator.actions
            .sink { [weak self] action in
                switch action {
                case .done:
                    self?.navigationRootCoordinator.setSheetCoordinator(nil)
                }
            }
            .store(in: &cancellables)
        
        stackCoordinator.setRootCoordinator(coordinator)
        
        navigationRootCoordinator.setSheetCoordinator(stackCoordinator, animated: animated) { [weak self] in
            self?.stateMachine.tryEvent(.dismissedSessionVerification)
        }
    }
    
    // MARK: - Sharing
    
    /// Shows the share sheet above the shown account's screens, to pick the rooms the payload is shared to.
    private func startShareSheetFlow(for payload: ShareExtensionPayload, animated: Bool) {
        userSessionFlowCoordinator?.clearRoute(animated: animated)
        
        guard let userSession = userSessionManager.activeSession else {
            MXLog.error("Cannot present the share sheet without an active session.")
            return
        }
        
        let stackCoordinator = NavigationStackCoordinator()
        let coordinator = ShareSheetFlowCoordinator(payload: payload,
                                                    userSession: userSession,
                                                    sessionsPublisher: userSessionManager.sessionsPublisher,
                                                    navigationStackCoordinator: stackCoordinator,
                                                    appMediator: appMediator,
                                                    userIndicatorController: userIndicatorController)
        coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .finished(let result):
                    navigationRootCoordinator.setSheetCoordinator(nil)
                    
                    switch result {
                    case .dismissed:
                        break
                    case .roomWithPayload(let roomID, let userID):
                        completeShare(payload, roomID: roomID, userID: userID, animated: animated)
                    case .room(let roomID, let userID):
                        handleUserSessionRoute(.room(roomID: roomID, via: []), userID: userID, awaitsRoom: false, animated: animated)
                    case .roomList(let userID):
                        handleUserSessionRoute(.roomList, userID: userID, awaitsRoom: false, animated: animated)
                    }
                }
            }
            .store(in: &cancellables)
        
        shareSheetFlowCoordinator = coordinator
        coordinator.start(animated: animated)
        
        navigationRootCoordinator.setSheetCoordinator(stackCoordinator, animated: animated) { [weak self] in
            self?.shareSheetFlowCoordinator = nil
            self?.stateMachine.tryEvent(.stopShareSheetFlow)
        }
    }
    
    /// Finishes a share once its room is known, handing it to the account's screens.
    private func completeShare(_ payload: ShareExtensionPayload, roomID: String, userID: String, animated: Bool) {
        handleUserSessionRoute(.share(payload.withRoomID(roomID)), userID: userID, awaitsRoom: false, animated: animated)
    }
    
    // MARK: - Permalinks
    
    /// Shows a sheet asking which account to open an unknown permalink with.
    private func presentPermalinkAccountSelectionScreen(for appRoute: AppRoute, animated: Bool) {
        userSessionFlowCoordinator?.clearRoute(animated: animated)
        
        let stackCoordinator = NavigationStackCoordinator()
        let parameters = PermalinkAccountSelectionScreenCoordinatorParameters(appRoute: appRoute,
                                                                              availableSessionsPublisher: userSessionManager.sessionsPublisher.map { $0.map(UserSessionDetails.init) })
        let coordinator = PermalinkAccountSelectionScreenCoordinator(parameters: parameters)
        coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .confirm(let userID):
                    handleUserSessionRoute(appRoute, userID: userID, awaitsRoom: false, animated: animated)
                case .cancel:
                    navigationRootCoordinator.setSheetCoordinator(nil)
                }
            }
            .store(in: &cancellables)
        
        stackCoordinator.setRootCoordinator(coordinator)
        navigationRootCoordinator.setSheetCoordinator(stackCoordinator, animated: animated) { [weak self] in
            self?.stateMachine.tryEvent(.dismissedPermalink)
        }
    }
    
    // MARK: - Calls
    
    /// Hands the call to the `ElementCallManager`, which keeps it pending until its account's session is live.
    private func handleCallRoute(roomID: String, isVoiceCall: Bool, answeredFromCallKit: Bool, userID: String?) {
        switch stateMachine.state {
        case .initial, .userSessionFlow:
            break
        case .authenticationFlow, .clearingCache, .loggingOut:
            MXLog.info("Ignoring the call in \(roomID), no account's screens are showing.")
            return
        }
        
        guard let callUserID = userID ?? userSessionManager.userIDs.first else {
            MXLog.info("Ignoring the call in \(roomID), no account is signed in.")
            return
        }
        
        guard userSessionManager.userIDs.contains(callUserID) else {
            MXLog.info("Ignoring the call for \(callUserID), it isn't signed in.")
            return
        }
        
        elementCallManager.requestCall(userID: callUserID, roomID: roomID, isVoiceCall: isVoiceCall, answeredFromCallKit: answeredFromCallKit)
    }
    
    /// Applies the call manager's call screen presentation changes.
    private func handleCallScreen(_ presentation: CallScreenPresentation) {
        switch presentation {
        case .present(let userID, let kind):
            guard let userSession = userSessionManager.session(for: userID) else {
                MXLog.error("Cannot present the call screen, \(userID) has no session.")
                return
            }
            
            if kind == .native, ProcessInfo.processInfo.isiOSAppOnMac {
                openNativeCallWindow(userSession: userSession)
            } else {
                stateMachine.tryEvent(.presentCallScreen(.init(userID: userID, isNative: kind == .native)),
                                      userInfo: EventUserInfo(animated: true, callScreenRequest: .init(userSession: userSession, kind: kind)))
            }
        case .minimize:
            stateMachine.tryEvent(.minimizeCallScreen)
        case .restore:
            if let callScreenPictureInPictureController, callScreenPictureInPictureController.isPictureInPictureActive {
                MXLog.info("Stopping picture in picture to restore the call screen.")
                // Stop the picture in picture controller and wait for its action to restore the navigation.
                callScreenPictureInPictureController.stopPictureInPicture()
            } else {
                stateMachine.tryEvent(.restoreCallScreen)
            }
        case .dismiss:
            if ProcessInfo.processInfo.isiOSAppOnMac, !stateMachine.state.isPresenting(.callScreen) {
                // The native call's own window, which isn't part of the state.
                appMediator.windowManager.closeSecondaryWindow(forType: .call)
            } else {
                stateMachine.tryEvent(.dismissCallScreen)
            }
        }
    }
    
    /// Shows the call screen on the overlay, with the session of the call's account.
    private func presentCallScreen(for request: CallScreenRequest) {
        switch request.kind {
        case .webView(let call):
            presentWebCallScreen(for: call, userSession: request.userSession)
        case .native:
            presentNativeCallScreen(userSession: request.userSession)
        }
        
        navigationRootCoordinator.setOverlayPresentationMode(.fullScreen)
    }
    
    private func presentWebCallScreen(for call: ElementCallServiceAction.RoomCall, userSession: UserSessionProtocol) {
        let colorScheme: ColorScheme = appMediator.windowManager.mainWindow.traitCollection.userInterfaceStyle == .light ? .light : .dark
        let configuration = ElementCallConfiguration(roomProxy: call.roomProxy,
                                                     clientProxy: userSession.clientProxy,
                                                     clientID: InfoPlistReader.main.bundleIdentifier,
                                                     elementCallBaseURL: userSession.userSettings.app.elementCallBaseURL,
                                                     elementCallBaseURLOverride: userSession.userSettings.app.elementCallBaseURLOverride,
                                                     voiceOnly: call.isVoiceCall,
                                                     colorScheme: colorScheme)
        
        let callScreenCoordinator = CallScreenCoordinator(parameters: .init(userSession: userSession,
                                                                            configuration: configuration,
                                                                            allowPictureInPicture: true,
                                                                            analytics: analyticsService))
        
        // Subscribed before the overlay changes: a replaced call hangs up as it goes, and its late actions must leave this call alone.
        callScreenCancellable = callScreenCoordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .pictureInPictureIsAvailable(let controller):
                    callScreenPictureInPictureController = controller
                case .pictureInPictureStarted:
                    stateMachine.tryEvent(.minimizeCallScreen)
                case .pictureInPictureStopped:
                    stateMachine.tryEvent(.restoreCallScreen)
                case .dismiss:
                    stateMachine.tryEvent(.dismissCallScreen)
                }
            }
        
        callScreenPictureInPictureController = nil
        navigationRootCoordinator.setOverlayCoordinator(callScreenCoordinator, animated: true)
        
        analyticsService.track(screen: .RoomCall)
    }
    
    private func presentNativeCallScreen(userSession: UserSessionProtocol) {
        guard let controller = userSession.elementCallService.nativeCallController else {
            fatalError("The native call controller is missing.")
        }
        
        let parameters = NativeCallScreenCoordinatorParameters(controller: controller)
        let coordinator = NativeCallScreenCoordinator(parameters: parameters)
        navigationRootCoordinator.setOverlayCoordinator(coordinator, animated: true)
        analyticsService.track(screen: .RoomCall)
    }
    
    /// Opens a native call in its own window on Mac, leaving the overlay alone.
    private func openNativeCallWindow(userSession: UserSessionProtocol) {
        guard let controller = userSession.elementCallService.nativeCallController else {
            MXLog.error("Cannot present a native call without a call stack")
            return
        }
        
        let parameters = NativeCallScreenCoordinatorParameters(controller: controller)
        let coordinator = NativeCallScreenCoordinator(parameters: parameters)
        appMediator.windowManager.registerCoordinator(coordinator, flowCoordinator: nil, forWindowType: .call)
    }
    
    private func minimizeCallScreen(isNative: Bool) {
        if !isNative {
            guard let callScreenPictureInPictureController else {
                MXLog.warning("Picture in picture isn't available, dismissing the call screen.")
                stateMachine.tryEvent(.dismissCallScreen)
                return
            }
            
            // Already running when the user started picture in picture.
            if !callScreenPictureInPictureController.isPictureInPictureActive {
                MXLog.info("Starting picture in picture to hide the call screen.")
                callScreenPictureInPictureController.startPictureInPicture()
            }
        }
        
        navigationRootCoordinator.setOverlayPresentationMode(.minimized)
    }
    
    private func dismissCallScreen() {
        callScreenCancellable = nil
        callScreenPictureInPictureController = nil
        navigationRootCoordinator.setOverlayCoordinator(nil)
    }
    
    // MARK: - User Indicators
    
    private var loadingIndicatorID: String {
        "\(Self.self)-Loading"
    }
    
    private func showLoadingIndicator(delay: Duration? = nil) {
        userIndicatorController.submitIndicator(UserIndicator(id: loadingIndicatorID,
                                                              type: .modal,
                                                              title: L10n.commonLoading,
                                                              persistent: true),
                                                delay: delay)
    }
    
    private func hideLoadingIndicator() {
        userIndicatorController.retractIndicatorWithId(loadingIndicatorID)
    }
    
    private func showLoginErrorToast() {
        userIndicatorController.submitIndicator(UserIndicator(title: "Failed logging in"))
    }
}

private extension RootFlowCoordinator.State {
    /// Everything presented above the root.
    var presented: RootFlowCoordinator.PresentedState? {
        switch self {
        case .initial(let presented),
             .authenticationFlow(_, let presented),
             .userSessionFlow(_, let presented),
             .clearingCache(_, let presented),
             .loggingOut(_, let presented):
            presented
        }
    }
    
    /// Similar to ``presented`` but with previous states mapped into an array, most recently presented first.
    var presentedStates: [RootFlowCoordinator.PresentedState] {
        guard let presented else { return [] }
        return Array(sequence(first: presented) { $0.previousState })
    }
    
    /// Whether anything of the given kind is presented above the root.
    func isPresenting(_ kind: RootFlowCoordinator.PresentedState.Kind) -> Bool {
        presented?.contains(kind) ?? false
    }
    
    /// Whether a new sheet can be presented. An ongoing verification intentionally takes priority,
    /// whereas any other sheet is free to be replaced by the new sheet.
    var canPresentSheet: Bool {
        !isPresenting(.sessionVerification)
    }
    
    /// A new copy of the state with the root preserved and the given presentation state applied.
    func presenting(_ presented: RootFlowCoordinator.PresentedState?) -> Self {
        switch self {
        case .initial:
            .initial(presented: presented)
        case .authenticationFlow(let isAddingAccount, _):
            .authenticationFlow(isAddingAccount: isAddingAccount, presented: presented)
        case .userSessionFlow(let userID, _):
            .userSessionFlow(userID: userID, presented: presented)
        case .clearingCache(let userID, _):
            .clearingCache(userID: userID, presented: presented)
        case .loggingOut(let userID, _):
            .loggingOut(userID: userID, presented: presented)
        }
    }
    
    /// A new copy of the state with the most recent presentation of the given kind taken out.
    func removingPresented(_ kind: RootFlowCoordinator.PresentedState.Kind) -> Self {
        presenting(presented?.transforming(kind) { $0.previousState })
    }
    
    /// A new copy of the state with its call screen updated to be minimised/restored or optionally replaced by a new call.
    func replacingCallScreen(with callScreen: RootFlowCoordinator.PresentedCallScreen? = nil, isMinimized: Bool) -> Self {
        presenting(presented?.transforming(.callScreen) { presented in
            guard case .callScreen(let currentCallScreen, _, let previousState) = presented else { return presented }
            return .callScreen(callScreen ?? currentCallScreen, isMinimized: isMinimized, previousState: previousState)
        })
    }
}

private extension RootFlowCoordinator.PresentedState {
    enum Kind { case shareSheetFlow, sessionVerification, permalink, remoteLogoutFlow, callScreen }
    
    var kind: Kind {
        switch self {
        case .shareSheetFlow: .shareSheetFlow
        case .sessionVerification: .sessionVerification
        case .permalink: .permalink
        case .remoteLogoutFlow: .remoteLogoutFlow
        case .callScreen: .callScreen
        }
    }
    
    /// The account being verified, or `nil` when there's no session verification.
    var sessionVerificationUserID: String? {
        switch self {
        case .sessionVerification(let userID, _): userID
        default: previousState?.sessionVerificationUserID
        }
    }
    
    /// The call screen, or `nil` when there isn't one.
    var callScreen: RootFlowCoordinator.PresentedCallScreen? {
        switch self {
        case .callScreen(let callScreen, _, _): callScreen
        default: previousState?.callScreen
        }
    }
    
    /// Whether the call screen is minimized, or `nil` when there isn't one.
    var isCallScreenMinimized: Bool? {
        switch self {
        case .callScreen(_, let isMinimized, _): isMinimized
        default: previousState?.isCallScreenMinimized
        }
    }
    
    /// Whether this or anything presented before it is of the given kind.
    func contains(_ kind: Kind) -> Bool {
        self.kind == kind || previousState?.contains(kind) == true
    }
    
    /// What was presented before this.
    var previousState: Self? {
        switch self {
        case .shareSheetFlow(let previousState),
             .sessionVerification(_, let previousState),
             .permalink(let previousState),
             .remoteLogoutFlow(let previousState),
             .callScreen(_, _, let previousState):
            previousState
        }
    }
    
    /// This presented after something else instead.
    func replacingPreviousState(with previousState: Self?) -> Self {
        switch self {
        case .shareSheetFlow:
            .shareSheetFlow(previousState: previousState)
        case .sessionVerification(let userID, _):
            .sessionVerification(userID: userID, previousState: previousState)
        case .permalink:
            .permalink(previousState: previousState)
        case .remoteLogoutFlow:
            .remoteLogoutFlow(previousState: previousState)
        case .callScreen(let callScreen, let isMinimized, _):
            .callScreen(callScreen, isMinimized: isMinimized, previousState: previousState)
        }
    }
    
    /// This with the most recent presentation of the given kind transformed, keeping everything presented after it.
    /// Unchanged when there's nothing of that kind.
    func transforming(_ kind: Kind, _ transform: (Self) -> Self?) -> Self? {
        if self.kind == kind {
            return transform(self)
        }
        
        return replacingPreviousState(with: previousState?.transforming(kind, transform))
    }
}

private extension SessionVerificationRequest {
    var screenFlow: SessionVerificationScreenFlow {
        switch kind {
        case .fromOwnDevice(let details): .deviceResponder(requestDetails: details)
        case .fromOtherUser(let details): .userResponder(requestDetails: details)
        case .toUser(let userID): .userInitiator(userID: userID)
        }
    }
}

private extension UserSessionManagerProtocol {
    /// The user ID for the existing account that the parameters refer to, if known.
    func userID(matching parameters: AccountProvisioningParameters) -> String? {
        guard let loginHint = parameters.loginHint else { return nil }
        let userID = String(loginHint.trimmingPrefix("mxid:"))
        return userIDs.contains(userID) ? userID : nil
    }
}

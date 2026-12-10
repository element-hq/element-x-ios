//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias AuthenticationStartScreenViewModelType = StateStoreViewModelV2<AuthenticationStartScreenViewState, AuthenticationStartScreenViewAction>

class AuthenticationStartScreenViewModel: AuthenticationStartScreenViewModelType, AuthenticationStartScreenViewModelProtocol {
    private let authenticationService: AuthenticationServiceProtocol
    private let provisioningParameters: AccountProvisioningParameters?
    private let appMediator: AppMediatorProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    
    private let canReportProblem: Bool
    
    private var actionsSubject: PassthroughSubject<AuthenticationStartScreenViewModelAction, Never> = .init()
    
    var actions: AnyPublisher<AuthenticationStartScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(authenticationService: AuthenticationServiceProtocol,
         provisioningParameters: AccountProvisioningParameters?,
         isAddingAccount: Bool,
         appMediator: AppMediatorProtocol,
         appSettings: AppSettings,
         mediaProvider: MediaProviderProtocol?,
         notificationCenter: NotificationCenter = .default,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.authenticationService = authenticationService
        self.provisioningParameters = provisioningParameters
        self.appMediator = appMediator
        self.userIndicatorController = userIndicatorController
        canReportProblem = appSettings.bundledBugReportRageshakeConfiguration.isEnabled
        
        let isQRCodeScanningSupported = !ProcessInfo.processInfo.isiOSAppOnMac
        
        let serverNameOrBaseURL: String?
        let showCreateAccountButton: Bool
        let showQRCodeLoginButton: Bool
        if !appSettings.allowOtherAccountProviders {
            // We don't show the create account button when custom providers are disallowed.
            // The assumption here being that if you're running a custom app, your users will already be created.
            serverNameOrBaseURL = appSettings.accountProviders.count == 1 ? appSettings.accountProviders[0].serverNameOrBaseURL : nil
            showCreateAccountButton = false
            showQRCodeLoginButton = isQRCodeScanningSupported
        } else if let provisioningParameters {
            // We only show the "Sign in to …" button when using a provisioning link.
            serverNameOrBaseURL = provisioningParameters.accountProvider
            showCreateAccountButton = false
            showQRCodeLoginButton = false
        } else {
            // The default configuration.
            serverNameOrBaseURL = nil
            showCreateAccountButton = appSettings.showCreateAccountButton
            showQRCodeLoginButton = isQRCodeScanningSupported
        }
        
        let mode: AuthenticationStartScreenViewState.Mode = if isAddingAccount {
            .addAccount
        } else if let classicAppAccount = authenticationService.classicAppAccount {
            if appSettings.allowOtherAccountProviders {
                // A provisioning link takes precedence over the Classic app account.
                provisioningParameters == nil ? .classicAppWelcomeBack(classicAppAccount) : .welcome
            } else if appSettings.accountProviders.contains(serverName: classicAppAccount.serverName,
                                                            orBaseURL: classicAppAccount.homeserverURL) {
                .classicAppWelcomeBack(classicAppAccount)
            } else {
                .welcome
            }
        } else {
            .welcome
        }
        
        let initialViewState = AuthenticationStartScreenViewState(mode: mode,
                                                                  serverNameOrBaseURL: serverNameOrBaseURL,
                                                                  showCreateAccountButton: showCreateAccountButton,
                                                                  showQRCodeLoginButton: showQRCodeLoginButton,
                                                                  hideBrandChrome: appSettings.hideBrandChrome)
        
        super.init(initialViewState: initialViewState, mediaProvider: mediaProvider)
        
        notificationCenter.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                self?.reloadClassicAppAccount()
            }
            .store(in: &cancellables)
    }
    
    override func process(viewAction: AuthenticationStartScreenViewAction) {
        switch viewAction {
        case .updateWindow(let window):
            guard state.window != window else { return }
            state.window = window
        case .reportProblem:
            if canReportProblem {
                actionsSubject.send(.reportProblem)
            }
        case .developerOptions:
            actionsSubject.send(.developerOptions)
            
        case .loginWithQR:
            actionsSubject.send(.loginWithQR)
        case .login:
            Task { await login() }
        case .register:
            actionsSubject.send(.register)
            
        case .continueWithClassic(let account):
            Task { await login(classicAppAccount: account) }
        case .otherOptions(let account):
            state.mode = .classicAppOtherOptions(account)
        case .closeOtherOptions(let account):
            state.mode = .classicAppWelcomeBack(account)
        case .openClassicApp:
            guard let classicAppDeepLinkURL = InfoPlistReader.main.classicAppDeepLinkURL else { return }
            appMediator.open(classicAppDeepLinkURL)
        case .cancelAddingAccount:
            actionsSubject.send(.cancelAddingAccount)
        }
    }
    
    // MARK: - Private
    
    private func login(classicAppAccount: ClassicAppAccount? = nil) async {
        if let classicAppAccount {
            if classicAppAccount.state.availableSecrets == .requiresBackup {
                state.bindings.showClassicAppBackupInstructions = true
            } else {
                await loginDirectly(using: classicAppAccount.serverName,
                                    loginHint: "mxid:\(classicAppAccount.userID)",
                                    fallbackHomeserverURL: classicAppAccount.homeserverURL)
            }
        } else if let serverNameOrBaseURL = state.serverNameOrBaseURL {
            await loginDirectly(using: serverNameOrBaseURL, loginHint: provisioningParameters?.loginHint)
        } else {
            actionsSubject.send(.login) // No need to configure anything here, continue the flow.
        }
    }
    
    private func loginDirectly(using serverNameOrBaseURL: String, loginHint: String? = nil, fallbackHomeserverURL: URL? = nil) async {
        startLoading()
        defer { stopLoading() }
        
        if case .failure = await authenticationService.configure(for: serverNameOrBaseURL, flow: .login) {
            // Try the fallback URL before showing an error.
            if let fallbackHomeserverURL,
               case .success = await authenticationService.configure(for: fallbackHomeserverURL.absoluteString, flow: .login) {
                // Fallback succeeded, continue with the flow.
            } else {
                // As the server was provisioned, we don't worry about the specifics and show a generic error to the user.
                // Element Classic accounts aren't shown for unsupported servers either, so nothing to do here.
                displayError()
                return
            }
        }
        
        guard authenticationService.homeserver.value.loginMode.supportsOAuthFlow else {
            actionsSubject.send(.loginDirectlyWithPassword(loginHint: loginHint))
            return
        }
        
        guard let window = state.window else {
            displayError()
            return
        }
        
        switch await authenticationService.urlForOAuthLogin(loginHint: loginHint) {
        case .success(let oAuthData):
            let (stream, continuation) = AsyncStream<Result<Never, OAuthAuthenticationPresenter.Error>>.makeStream()
            actionsSubject.send(.loginDirectlyWithOAuth(data: oAuthData, window: window, continuation: continuation))
            
            Task { [weak self] in
                let result = await stream.first()
                if case .failure(.accountAlreadyLoggedIn(let userID)) = result {
                    self?.state.bindings.alertInfo = AlertInfo(id: .accountAlreadyLoggedIn,
                                                               title: L10n.errorAccountAlreadyLoggedInTitle,
                                                               message: L10n.Error.accountAlreadyLoggedIn(userID))
                }
            }
        case .failure:
            displayError()
        }
    }
    
    @CancellableTask private var reloadClassicAppSecretsTask: Task<Void, Never>?
    private func reloadClassicAppAccount() {
        guard case let .classicAppWelcomeBack(classicAppAccount) = state.mode else { return }
        
        reloadClassicAppSecretsTask = Task { [weak self] in
            await self?.authenticationService.refreshClassicAppAccountState()
            
            guard !Task.isCancelled else { return }
            
            if let availableSecrets = classicAppAccount.state.availableSecrets, availableSecrets != .requiresBackup {
                await MainActor.run { self?.state.bindings.showClassicAppBackupInstructions = false }
            }
        }
    }
    
    // MARK: - User Indicators
    
    private let loadingIndicatorID = "\(AuthenticationStartScreenViewModel.self)-Loading"
    
    private func startLoading() {
        userIndicatorController.submitIndicator(UserIndicator(id: loadingIndicatorID,
                                                              type: .modal,
                                                              title: L10n.commonLoading,
                                                              persistent: true))
    }
    
    private func stopLoading() {
        userIndicatorController.retractIndicatorWithId(loadingIndicatorID)
    }
    
    private func displayError() {
        state.bindings.alertInfo = AlertInfo(id: .genericError)
    }
}

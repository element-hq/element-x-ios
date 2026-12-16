//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias SettingsScreenViewModelType = StateStoreViewModelV2<SettingsScreenViewState, SettingsScreenViewAction>

class SettingsScreenViewModel: SettingsScreenViewModelType, SettingsScreenViewModelProtocol {
    private let userSettings: UserSettings
    private let clientProxy: ClientProxyProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    
    private var actionsSubject: PassthroughSubject<SettingsScreenViewModelAction, Never> = .init()
    
    var actions: AnyPublisher<SettingsScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(userSession: UserSessionProtocol,
         availableSessionsPublisher: CurrentValuePublisher<[UserSessionDetails], Never>,
         isInSecondaryWindow: Bool,
         userIndicatorController: UserIndicatorControllerProtocol) {
        userSettings = userSession.userSettings
        clientProxy = userSession.clientProxy
        self.userIndicatorController = userIndicatorController
        
        super.init(initialViewState: .init(deviceID: userSession.clientProxy.deviceID,
                                           userProfile: userSession.clientProxy.userProfilePublisher.value,
                                           showLinkNewDeviceButton: userSettings.app.linkNewDeviceEnabled,
                                           isMultiAccountEnabled: userSettings.app.multiAccountEnabled,
                                           multiAccountUserSessionLimit: userSettings.app.multiAccountUserSessionLimit,
                                           showAccountDeactivation: userSession.clientProxy.canDeactivateAccount,
                                           showDeveloperOptions: userSettings.app.developerOptionsEnabled,
                                           showAnalyticsSettings: userSettings.app.canPromptForAnalytics,
                                           isBugReportServiceEnabled: userSettings.account.bugReportRageshakeConfiguration.publisher.value.isEnabled,
                                           navigationBarVisibility: isInSecondaryWindow ? .hidden : .automatic,
                                           bindings: .init(userSettings: userSettings)),
                   mediaProvider: userSession.mediaProvider)
        
        userSettings.app.developerOptionsEnabledPublisher
            .weakAssign(to: \.state.showDeveloperOptions, on: self)
            .store(in: &cancellables)
        
        userSettings.app.linkNewDeviceEnabledPublisher
            .weakAssign(to: \.state.showLinkNewDeviceButton, on: self)
            .store(in: &cancellables)
        
        userSettings.app.multiAccountEnabledPublisher
            .weakAssign(to: \.state.isMultiAccountEnabled, on: self)
            .store(in: &cancellables)
        
        let userID = userSession.clientProxy.userID
        availableSessionsPublisher
            .map { $0.filter { $0.userID != userID } }
            .weakAssign(to: \.state.otherAccounts, on: self)
            .store(in: &cancellables)
        
        userSession.clientProxy.userProfilePublisher
            .receive(on: DispatchQueue.main)
            .weakAssign(to: \.state.userProfile, on: self)
            .store(in: &cancellables)
        
        userSession.sessionSecurityStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] securityState in
                guard let self else { return }
                
                switch (securityState.verificationState, securityState.recoveryState) {
                case (.verified, .disabled):
                    state.showSecuritySectionBadge = true
                    state.securitySectionMode = .secureBackup
                case (.verified, .incomplete):
                    state.showSecuritySectionBadge = true
                    state.securitySectionMode = .secureBackup
                case (.unknown, _):
                    state.showSecuritySectionBadge = false
                    state.securitySectionMode = .none
                default:
                    state.showSecuritySectionBadge = false
                    state.securitySectionMode = .secureBackup
                }
            }
            .store(in: &cancellables)
        
        Task {
            if case .success(true) = await userSession.clientProxy.isUserStatusSupported() {
                state.showUserStatusInput = true
            }
            await userSession.clientProxy.loadUserProfileIfNeeded()
        }
        Task { await state.accountProfileURL = userSession.clientProxy.accountURL(action: .profile) }
    }
    
    override func process(viewAction: SettingsScreenViewAction) {
        switch viewAction {
        case .close:
            actionsSubject.send(.close)
            
        case .userDetails:
            actionsSubject.send(.userDetails)
        case .userStatus(.pickStatus):
            state.bindings.isPresentingStatusPicker = true
        case .userStatus(.customStatus):
            state.bindings.isPresentingStatusPicker = false
            state.bindings.isShowingCustomStatusField = true
        case .userStatus(.pickCustomEmoji):
            pickCustomEmoji()
        case .userStatus(.set(let status)):
            Task { await setUserStatus(status) }
        case .userStatus(.clear):
            Task { await clearUserStatus() }
        case .userStatus(.cancel):
            state.bindings.isPresentingStatusPicker = false
            state.bindings.isShowingCustomStatusField = false
            
        case .addAccount:
            actionsSubject.send(.addAccount)
        case .switchAccount(let userID):
            actionsSubject.send(.switchAccount(userID: userID))
            
        case let .manageAccount(url):
            actionsSubject.send(.manageAccount(url: url))
        case .linkNewDevice:
            actionsSubject.send(.linkNewDevice)
        case .notifications:
            actionsSubject.send(.notifications)
        case .secureBackup:
            actionsSubject.send(.secureBackup)
        case .moderationAndSafety:
            actionsSubject.send(.moderationAndSafety)
        case .reportBug:
            actionsSubject.send(.reportBug)
            
        case .logout:
            Task { await logout() }
        case .deactivateAccount:
            actionsSubject.send(.deactivateAccount)
            
        case .mediaUploadQuality:
            actionsSubject.send(.mediaUploadQuality)
        case .appLock:
            actionsSubject.send(.appLock)
        case .locationSharing:
            actionsSubject.send(.locationSharing)
        case .analytics:
            actionsSubject.send(.analytics)
        case .labs:
            actionsSubject.send(.labs)
        case .about:
            actionsSubject.send(.about)
            
        case .enableDeveloperOptions:
            userSettings.app.developerOptionsEnabled.toggle()
        case .developerOptions:
            actionsSubject.send(.developerOptions)
        }
    }
    
    // MARK: - Private
    
    private var pickCustomEmojiCancellable: AnyCancellable?
    private func pickCustomEmoji() {
        let (stream, continuation) = AsyncStream<ExpressionPickerItem>.makeStream()
        actionsSubject.send(.userStatusExpressionPicker(continuation))
        
        pickCustomEmojiCancellable = Task { [weak self] in
            for await case let .emoji(emoji) in stream {
                self?.state.bindings.customStatusEmoji = Character(emoji)
            }
        }
        .asCancellable()
    }
    
    private func setUserStatus(_ status: UserStatus.Raw) async {
        showSavingIndicator()
        defer { hideSavingIndicator() }
        
        state.bindings.isPresentingStatusPicker = false
        state.bindings.isShowingCustomStatusField = false
        
        if case .failure = await clientProxy.setUserStatus(status) {
            showFailureIndicator()
        }
    }
    
    /// Clears both the `UserStatus.Raw` and `UserStatus.Call` values simultaneously.
    private func clearUserStatus() async {
        showSavingIndicator()
        defer { hideSavingIndicator() }
        
        state.bindings.isPresentingStatusPicker = false
        state.bindings.isShowingCustomStatusField = false
        
        if case .failure = await clientProxy.clearUserStatus() {
            showFailureIndicator()
        }
    }
    
    private func logout() async {
        showLoadingIndicator(delay: .milliseconds(200))
        defer { hideLoadingIndicator() }
        
        guard case let .success(hasOtherVerifiedDevice) = await clientProxy.hasDevicesToVerifyAgainst() else {
            userIndicatorController.submitIndicator(.init(title: L10n.errorUnknown))
            return
        }
        
        actionsSubject.send(.logout(hasOtherVerifiedDevice: hasOtherVerifiedDevice))
    }
    
    // MARK: - Indicators
    
    private static var loadingIndicatorID: String {
        "\(Self.self)-Loading"
    }
    
    private static var savingIndicatorID: String {
        "\(Self.self)-Saving"
    }
    
    private static var failureIndicatorID: String {
        "\(Self.self)-Failure"
    }
    
    private func showLoadingIndicator(delay: Duration? = nil) {
        userIndicatorController.submitIndicator(UserIndicator(id: Self.loadingIndicatorID,
                                                              type: .modal,
                                                              title: L10n.commonLoading,
                                                              persistent: true),
                                                delay: delay)
    }
    
    private func hideLoadingIndicator() {
        userIndicatorController.retractIndicatorWithId(Self.loadingIndicatorID)
    }
    
    private func showSavingIndicator() {
        userIndicatorController.submitIndicator(UserIndicator(id: Self.savingIndicatorID,
                                                              type: .toast(progress: .indeterminate),
                                                              title: L10n.commonSaving,
                                                              persistent: true))
    }
    
    private func hideSavingIndicator() {
        userIndicatorController.retractIndicatorWithId(Self.savingIndicatorID)
    }
    
    private func showFailureIndicator() {
        userIndicatorController.submitIndicator(UserIndicator(id: Self.failureIndicatorID,
                                                              type: .toast,
                                                              title: L10n.commonFailed,
                                                              icon: \.close))
    }
}

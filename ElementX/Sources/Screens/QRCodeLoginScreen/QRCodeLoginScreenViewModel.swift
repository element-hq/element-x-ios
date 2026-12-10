//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

typealias QRCodeLoginScreenViewModelType = StateStoreViewModel<QRCodeLoginScreenViewState, QRCodeLoginScreenViewAction>

class QRCodeLoginScreenViewModel: QRCodeLoginScreenViewModelType, QRCodeLoginScreenViewModelProtocol {
    private let elementProAppStoreURL: URL
    private let appMediator: AppMediatorProtocol
    /// The time allowed between verifying the device's owner (on the previous screen), to having
    /// scanned a QR code and established a secure channel for the `linkDesktopComputer` flow.
    ///
    /// The generated QR code handles this automatically when linking a mobile device and QR login doesn't need it.
    private let linkDesktopTimeout: Duration
    
    private let actionsSubject: PassthroughSubject<QRCodeLoginScreenViewModelAction, Never> = .init()
    var actionsPublisher: AnyPublisher<QRCodeLoginScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private var currentOperation: CurrentOperation?
    private var oAuthResultTask: AnyCancellable?
    private var expirationTask: AnyCancellable?
    
    init(mode: QRCodeLoginScreenMode,
         canSignInManually: Bool,
         elementProAppStoreURL: URL,
         appMediator: AppMediatorProtocol,
         linkDesktopTimeout: Duration = .seconds(120)) {
        self.elementProAppStoreURL = elementProAppStoreURL
        self.appMediator = appMediator
        self.linkDesktopTimeout = linkDesktopTimeout
        
        let initialViewState: QRCodeLoginState = switch mode {
        case .login: .loginInstructions
        case .linkDesktop: .linkDesktopInstructions
        case .linkMobile(let operation):
            switch operation.progressPublisher.value {
            case .qrReady(let image): .displayQR(image)
            default: .error(.unknown)
            }
        }
        
        super.init(initialViewState: .init(state: initialViewState, mode: mode, canSignInManually: canSignInManually))
        setupSubscriptions()
        
        switch mode {
        case .linkDesktop:
            scheduleLinkDesktopExpiration()
        case .linkMobile(let operation):
            listenToDisplayQRProgress(operation: operation)
        case .login:
            break
        }
    }
    
    // MARK: - Public
    
    override func process(viewAction: QRCodeLoginScreenViewAction) {
        switch viewAction {
        case .cancel:
            currentOperation?.closeRendezvousChannel()
            actionsSubject.send(.cancel)
        case .errorAction(.cancel):
            actionsSubject.send(.cancel)
        case .startScan:
            Task { await startScanIfPossible() }
        case .sendCheckCode:
            Task { await sendCheckCode() }
        case .errorAction(.startOver):
            switch state.mode {
            case .login:
                // Login restarts the flow on this screen.
                state.bindings.qrResult = nil
                state.state = .loginInstructions
            case .linkDesktop, .linkMobile:
                // Linking a new device starts on the previous screen.
                actionsSubject.send(.startOver)
            }
        case .errorAction(.openSettings):
            appMediator.openAppSettings()
        case .errorAction(.signInManually):
            actionsSubject.send(.signInManually)
        }
    }
    
    // MARK: - Private
    
    private func setupSubscriptions() {
        context.$viewState
            // not using compactMap before remove duplicates because if there is an error, and the same
            // code needs to be rescanned the transition to nil to clean the state would get ignored.
            .map(\.bindings.qrResult)
            .removeDuplicates()
            .compactMap { $0 }
            // this needs to be received on the main actor or the state change for connecting won't work properly
            .receive(on: DispatchQueue.main)
            .sink { [weak self] qrData in
                guard let self else { return }
                switch state.mode {
                case .login(let qrCodeLoginService):
                    handleScan(qrData: qrData, loginService: qrCodeLoginService)
                case .linkDesktop(let linkNewDeviceService):
                    handleScan(qrData: qrData, linkService: linkNewDeviceService)
                case .linkMobile:
                    fatalError("A code should never be scanned when showing one.")
                }
            }
            .store(in: &cancellables)
    }
    
    private func startScanIfPossible() async {
        state.bindings.qrResult = nil
        state.state = await appMediator.requestAuthorizationIfNeeded() ? .scan(.scanning) : .error(.noCameraPermission)
    }
    
    private func handleScan(qrData: Data, loginService: QRCodeLoginServiceProtocol) {
        guard currentOperation == nil else { return }
        
        state.state = .scan(.connecting)
        
        MXLog.info("Login scanning QR code")
        let operation = loginService.loginWithQRCode(data: qrData)
        
        let progressCancellable = operation.progressPublisher
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] completion in
                guard let self else { return }
                currentOperation = nil
                
                switch completion {
                case .finished: break
                case .failure(.qrCodeError(let error)):
                    handleError(error)
                case .failure(.accountAlreadyLoggedIn(let userID)):
                    showAlert(.accountAlreadyLoggedIn(userID: userID))
                case .failure(.elementProRequired(let serverName)):
                    showAlert(.elementProRequired(serverName: serverName))
                case .failure:
                    handleError(.unknown)
                }
            } receiveValue: { [weak self] progress in
                MXLog.info("QR Login Progress changed to: \(progress)")
                
                guard let self,
                      // Let's not advance the state if the current state is already invalid
                      !state.state.isError else {
                    return
                }
                
                switch progress {
                case .starting:
                    break // Nothing to do, the state was set above.
                case .establishingSecureChannel(_, let stringCode):
                    state.state = .displayCode(.deviceCode(stringCode))
                case .waitingForToken(let code):
                    state.state = .displayCode(.verificationCode(code))
                case .syncingSecrets:
                    break // Nothing to do.
                case .signedIn(let session):
                    MXLog.info("QR Login completed")
                    actionsSubject.send(.signedIn(userSession: session))
                }
            }
        
        currentOperation = .init(progressCancellable: progressCancellable, closeRendezvousChannelAction: operation.closeRendezvousChannel)
    }
    
    private func handleScan(qrData: Data, linkService: LinkNewDeviceServiceProtocol) {
        guard currentOperation == nil else { return }
        
        state.state = .scan(.connecting)
        
        MXLog.info("Link scanning QR code")
        let operation = linkService.linkDesktopDevice(with: qrData)
        
        let progressCancellable = operation.progressPublisher
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] completion in
                guard let self else { return }
                currentOperation = nil
                
                if case .failure(let error) = completion {
                    handleError(error)
                }
            } receiveValue: { [weak self] progress in
                MXLog.info("Linking with QR progress changed to: \(progress)")
                
                guard let self,
                      // Let's not advance the state if the current state is already invalid
                      !state.state.isError else {
                    return
                }
                
                switch progress {
                case .starting:
                    break // Nothing to do, the state was set above.
                case .establishingSecureChannel(let checkCodeString):
                    expirationTask?.cancel()
                    state.state = .displayCode(.deviceCode(checkCodeString))
                case .waitingForAuthorisation(let verificationURL, let continuationSender):
                    requestOAuthAuthorization(url: verificationURL, continuationSender: continuationSender)
                case .syncingSecrets:
                    break // Nothing to do.
                case .done:
                    MXLog.info("Link with QR code completed.")
                    actionsSubject.send(.linkedDevice)
                }
            }
        
        currentOperation = .init(progressCancellable: progressCancellable, closeRendezvousChannelAction: operation.closeRendezvousChannel)
    }
    
    private func listenToDisplayQRProgress(operation: LinkNewDeviceService.LinkMobileOperation) {
        state.bindings.qrResult = nil
        
        MXLog.info("Link showing QR code.")
        
        let progressCancellable = operation.progressPublisher
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] completion in
                guard let self else { return }
                currentOperation = nil
                
                if case .failure(let error) = completion {
                    handleError(error)
                }
            } receiveValue: { [weak self] progress in
                MXLog.info("Linking with QR progress changed to: \(progress)")
                
                guard let self,
                      // Let's not advance the state if the current state is already invalid
                      !state.state.isError else {
                    return
                }
                
                switch progress {
                case .starting, .qrReady:
                    break // Nothing to do, we are already showing the code by the time this method is called.
                case .qrScanned(let checkCodeSender):
                    state.state = .confirmCode(.inputCode(checkCodeSender))
                case .waitingForAuthorisation(let url, let continuationSender):
                    requestOAuthAuthorization(url: url, continuationSender: continuationSender)
                case .syncingSecrets:
                    break // Nothing to do.
                case .done:
                    MXLog.info("Link with QR code completed.")
                    actionsSubject.send(.linkedDevice)
                }
            }
        
        currentOperation = .init(progressCancellable: progressCancellable, closeRendezvousChannelAction: operation.closeRendezvousChannel)
    }
    
    /// Starts the timeout for scanning a desktop's QR code. The flow will expire (closing the rendezvous channel)
    /// if the secure channel isn't established within the timeout period.
    private func scheduleLinkDesktopExpiration() {
        guard case .linkDesktop = state.mode else { fatalError("Expiration requested on an unexpected flow") }
        
        expirationTask = Task { [weak self, linkDesktopTimeout] in
            try? await Task.sleep(for: linkDesktopTimeout, tolerance: .zero)
            guard !Task.isCancelled else { return }
            self?.handleExpiration()
        }
        .asCancellable()
    }
    
    private func handleExpiration() {
        // Don't override an error that's already being shown.
        if case .error = state.state {
            currentOperation = nil // Stop listening for updates (just in case).
            return
        }
        
        MXLog.info("Timed out establishing a secure channel, expiring.")
        currentOperation?.closeRendezvousChannel()
        currentOperation = nil // Stop listening for updates.
        handleError(.expired)
    }
    
    private func sendCheckCode() async {
        guard case let .confirmCode(.inputCode(checkCodeSender)) = state.state else {
            fatalError("Attempting to check code from the wrong state.")
        }
        
        state.state = .confirmCode(.sendingCode)
        
        let stringValue = state.bindings.checkCodeInput
        let code = UInt8(stringValue) ?? 0
        
        do {
            MXLog.info("Valid code entered, sending.")
            try await checkCodeSender.send(code: code)
        } catch {
            MXLog.error("Failed to send check code: \(error)")
            handleError(.unknown)
        }
    }
    
    private func requestOAuthAuthorization(url: URL, continuationSender: ContinuationMessageSenderProxy) {
        // There's no OAuth redirect, so the WAS always returns a cancellation failure (both for a declined system prompt and
        // when closing after successful authorisation). We can't use the continuation as intended, so confirm it and continue.
        Task { await continuationSender.confirm() }
        
        let (stream, continuation) = AsyncStream<Result<Void, OAuthError>>.makeStream()
        actionsSubject.send(.requestOAuthAuthorisation(url, continuation))
        
        oAuthResultTask = Task { [weak self] in
            for await result in stream {
                guard let self else { return }
                switch result {
                case .success:
                    break // The state will be updated by the status publisher.
                case .failure(.userCancellation):
                    MXLog.info("User cancelled the WAS, the flow must be restarted.")
                    actionsSubject.send(.startOver)
                case .failure:
                    handleError(.unknown)
                }
            }
        }
        .asCancellable()
    }
    
    private func handleError(_ error: QRCodeLoginError) {
        MXLog.error("Failed to scan the QR code: \(error)")
        switch error {
        case .invalidQRCode:
            state.state = .scan(.scanFailed(.invalid))
        case .providerNotAllowed(let scannedProvider, let allowedProviders):
            state.state = .scan(.scanFailed(.notAllowed(scannedProvider: scannedProvider, allowedProviders: allowedProviders)))
        case .deviceNotSignedIn:
            state.state = .scan(.scanFailed(.deviceNotSignedIn))
        case .cancelled:
            state.state = .error(.cancelled)
        case .connectionInsecure:
            state.state = .error(.connectionNotSecure)
        case .invalidCheckCode:
            state.state = .confirmCode(.invalidCode)
        case .declined:
            state.state = .error(.declined)
        case .linkingNotSupported:
            state.state = .error(.linkingNotSupported)
        case .expired:
            state.state = .error(.expired)
        case .slidingSyncNotAvailable:
            state.state = .error(.slidingSyncNotAvailable)
        case .deviceAlreadySignedIn:
            state.state = .error(.deviceAlreadySignedIn)
        case .unknown:
            state.state = .error(.unknown)
        }
    }
    
    /// Shows an alert for an error common to all authentication flows, restarting the flow behind it.
    /// QR specific errors are shown as a screen state using ``handleError(_:)`` instead.
    private func showAlert(_ alertType: QRCodeLoginScreenAlertType) {
        state.bindings.qrResult = nil
        state.state = .loginInstructions
        
        switch alertType {
        case .accountAlreadyLoggedIn(let userID):
            state.bindings.alertInfo = AlertInfo(id: alertType,
                                                 title: L10n.errorAccountAlreadyLoggedInTitle,
                                                 message: L10n.Error.accountAlreadyLoggedIn(userID))
        case .elementProRequired(let serverName):
            state.bindings.alertInfo = AlertInfo(id: alertType,
                                                 title: L10n.screenChangeServerErrorElementProRequiredTitle,
                                                 message: L10n.screenChangeServerErrorElementProRequiredMessage(serverName),
                                                 primaryButton: .init(title: L10n.screenChangeServerErrorElementProRequiredActionIos) { [weak self] in
                                                     guard let self else { return }
                                                     appMediator.open(elementProAppStoreURL)
                                                 },
                                                 secondaryButton: .init(title: L10n.actionCancel, role: .cancel, action: nil))
        }
    }
    
    /// Only for mocking initial states
    fileprivate init(state: QRCodeLoginState, mode: QRCodeLoginScreenMode, canSignInManually: Bool, checkCodeInput: String) {
        elementProAppStoreURL = "https://apps.apple.com"
        appMediator = AppMediatorMock(.init())
        linkDesktopTimeout = .seconds(3600)
        super.init(initialViewState: .init(state: state,
                                           mode: mode,
                                           canSignInManually: canSignInManually,
                                           bindings: .init(checkCodeInput: checkCodeInput)))
    }
}

/// The screen's currently running operation. This includes a subscription to its progress and a way to close
/// its rendezvous channel early. Releasing it only stops listening to the progress. The rendezvous channel
/// can be closed mid-operation by calling ``closeRendezvousChannel()``.
private struct CurrentOperation {
    let progressCancellable: AnyCancellable
    let closeRendezvousChannelAction: () -> Void
    
    /// Closes the operation's rendezvous channel and stops listening to its progress.
    func closeRendezvousChannel() {
        // Must come first so the resulting `.cancelled` failure isn't handled.
        progressCancellable.cancel()
        closeRendezvousChannelAction()
    }
}

extension QRCodeLoginScreenViewModel {
    static func mock(state: QRCodeLoginState,
                     mode: QRCodeLoginScreenMode = .login(QRCodeLoginServiceMock()),
                     canSignInManually: Bool = true,
                     checkCodeInput: String = "") -> QRCodeLoginScreenViewModel {
        QRCodeLoginScreenViewModel(state: state,
                                   mode: mode,
                                   canSignInManually: canSignInManually,
                                   checkCodeInput: checkCodeInput)
    }
}

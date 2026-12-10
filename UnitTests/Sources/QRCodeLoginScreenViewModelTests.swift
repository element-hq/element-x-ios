//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import MatrixRustSDKMocks
import Testing

@MainActor
struct QRCodeLoginScreenViewModelTests {
    private enum Mode { case login, linkDesktop, linkMobile }
    
    var qrLoginProgressSubject: CurrentValueSubject<QRLoginProgress, AuthenticationServiceError>!
    var qrCodeLoginService: QRCodeLoginServiceMock!
    
    var linkMobileProgressSubject: CurrentValueSubject<LinkNewDeviceService.LinkMobileProgress, QRCodeLoginError>!
    var linkDesktopProgressSubject: CurrentValueSubject<LinkNewDeviceService.LinkDesktopProgress, QRCodeLoginError>!
    var linkNewDeviceService: LinkNewDeviceServiceMock!
    
    var appMediator: AppMediatorMock!
    
    var viewModel: QRCodeLoginScreenViewModelProtocol!
    var context: QRCodeLoginScreenViewModelType.Context {
        viewModel.context
    }
    
    @Test
    mutating func loginInitialState() {
        setup(mode: .login)
        
        #expect(context.viewState.state == .loginInstructions)
        #expect(context.qrResult == nil)
        #expect(!qrCodeLoginService.loginWithQRCodeDataCalled)
        #expect(!appMediator.requestAuthorizationIfNeededCalled)
        #expect(!appMediator.openAppSettingsCalled)
        
        #expect(!linkNewDeviceService.linkMobileDeviceCalled)
        #expect(!linkNewDeviceService.linkDesktopDeviceWithCalled)
    }
    
    @Test
    mutating func linkDesktopInitialState() {
        setup(mode: .linkDesktop)
        
        #expect(context.viewState.state == .linkDesktopInstructions)
        #expect(context.qrResult == nil)
        #expect(!linkNewDeviceService.linkDesktopDeviceWithCalled)
        #expect(!appMediator.requestAuthorizationIfNeededCalled)
        #expect(!appMediator.openAppSettingsCalled)
        
        #expect(!linkNewDeviceService.linkMobileDeviceCalled)
        #expect(!qrCodeLoginService.loginWithQRCodeDataCalled)
    }
    
    @Test
    mutating func linkMobileInitialState() {
        setup(mode: .linkMobile)
        
        #expect(context.viewState.state.isDisplayQR)
        #expect(linkNewDeviceService.linkMobileDeviceCalled)
        
        #expect(!linkNewDeviceService.linkDesktopDeviceWithCalled)
        #expect(!qrCodeLoginService.loginWithQRCodeDataCalled)
        #expect(context.qrResult == nil)
    }
    
    @Test
    mutating func requestCameraPermission() async throws {
        setup(mode: .login)
        appMediator.requestAuthorizationIfNeededReturnValue = false
        #expect(context.viewState.state == .loginInstructions)
        
        let deferred = deferFulfillment(viewModel.context.$viewState) { state in
            state.state == .error(.noCameraPermission)
        }
        context.send(viewAction: .startScan)
        try await deferred.fulfill()
        #expect(appMediator.requestAuthorizationIfNeededCalled)
        
        context.send(viewAction: .errorAction(.openSettings))
        await Task.yield()
        #expect(appMediator.openAppSettingsCalled)
        #expect(context.qrResult == nil)
    }
    
    @Test
    mutating func login() async throws {
        setup(mode: .login)
        #expect(context.viewState.state == .loginInstructions)
        
        var deferred = deferFulfillment(context.$viewState) { state in
            state.state == .scan(.scanning)
        }
        context.send(viewAction: .startScan)
        try await deferred.fulfill()
        #expect(appMediator.requestAuthorizationIfNeededCalled)
        
        deferred = deferFulfillment(context.$viewState) { state in
            state.state == .scan(.connecting)
        }
        context.qrResult = .init()
        try await deferred.fulfill()
        
        deferred = deferFulfillment(context.$viewState) { state in
            state.state == .displayCode(.deviceCode("01"))
        }
        qrLoginProgressSubject.send(.establishingSecureChannel(checkCode: 1, checkCodeString: "01"))
        try await deferred.fulfill()
        
        deferred = deferFulfillment(context.$viewState) { state in
            state.state == .displayCode(.verificationCode("ABCDEF"))
        }
        qrLoginProgressSubject.send(.waitingForToken(userCode: "ABCDEF"))
        try await deferred.fulfill()
        
        let deferredAction = deferFulfillment(viewModel.actionsPublisher) { action in
            switch action {
            case .signedIn: true
            default: false
            }
        }
        qrLoginProgressSubject.send(.signedIn(UserSessionMock(.init(clientProxy: ClientProxyMock(.init())))))
        try await deferredAction.fulfill()
    }
    
    @Test
    mutating func linkDesktopComputer() async throws {
        setup(mode: .linkDesktop)
        #expect(context.viewState.state == .linkDesktopInstructions)
        
        var deferred = deferFulfillment(context.$viewState) { $0.state == .scan(.scanning) }
        context.send(viewAction: .startScan)
        try await deferred.fulfill()
        #expect(appMediator.requestAuthorizationIfNeededCalled)
        
        deferred = deferFulfillment(context.$viewState) { $0.state == .scan(.connecting) }
        context.qrResult = .init()
        try await deferred.fulfill()
        
        deferred = deferFulfillment(context.$viewState) { $0.state == .displayCode(.deviceCode("01")) }
        linkDesktopProgressSubject.send(.establishingSecureChannel(checkCodeString: "01"))
        try await deferred.fulfill()
        
        var deferredAction = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .requestOAuthAuthorisation = action else { return false }
            return true
        }
        linkDesktopProgressSubject.send(.waitingForAuthorisation(verificationURL: .homeDirectory,
                                                                 continuationSender: .init(underlyingSender: ContinuationMessageSenderSDKMock())))
        try await deferredAction.fulfill()
        
        let currentState = context.viewState.state
        let deferredFailure = deferFailure(context.$viewState, timeout: .milliseconds(300)) { $0.state != currentState }
        linkDesktopProgressSubject.send(.syncingSecrets)
        try await deferredFailure.fulfill()
        
        deferredAction = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .linkedDevice = action else { return false }
            return true
        }
        linkDesktopProgressSubject.send(.done)
        try await deferredAction.fulfill()
    }
    
    @Test
    mutating func linkDesktopExpiresWithoutSecureChannel() async throws {
        setup(mode: .linkDesktop, linkDesktopTimeout: .zero)
        #expect(context.viewState.state == .linkDesktopInstructions)
        
        // The timeout begins as soon as the screen appears, so the flow expires before a channel is established.
        let deferred = deferFulfillment(context.$viewState) { $0.state == .error(.expired) }
        try await deferred.fulfill()
    }
    
    @Test
    mutating func loginDoesNotExpire() async throws {
        setup(mode: .login, linkDesktopTimeout: .zero)
        
        // The timeout only applies when linking a desktop, so signing in must never expire.
        let deferredFailure = deferFailure(context.$viewState, timeout: .milliseconds(300)) { $0.state == .error(.expired) }
        try await deferredFailure.fulfill()
    }
    
    @Test
    mutating func linkMobileDevice() async throws {
        setup(mode: .linkMobile)
        #expect(context.viewState.state.isDisplayQR)
        
        let checkCodeSender = CheckCodeSenderSDKMock()
        let checkCodeSenderProxy = CheckCodeSenderProxy(underlyingSender: checkCodeSender)
        var deferredState = deferFulfillment(context.$viewState) { $0.state == .confirmCode(.inputCode(checkCodeSenderProxy)) }
        linkMobileProgressSubject.send(.qrScanned(checkCodeSenderProxy))
        try await deferredState.fulfill()
        
        deferredState = deferFulfillment(context.$viewState) { $0.state == .confirmCode(.sendingCode) }
        context.checkCodeInput = "01"
        context.send(viewAction: .sendCheckCode)
        try await deferredState.fulfill()
        
        var deferredAction = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .requestOAuthAuthorisation = action else { return false }
            return true
        }
        linkMobileProgressSubject.send(.waitingForAuthorisation(verificationURL: .homeDirectory,
                                                                continuationSender: .init(underlyingSender: ContinuationMessageSenderSDKMock())))
        try await deferredAction.fulfill()
        
        let currentState = context.viewState.state
        let deferredFailure = deferFailure(context.$viewState, timeout: .milliseconds(300)) { $0.state != currentState }
        linkMobileProgressSubject.send(.syncingSecrets)
        try await deferredFailure.fulfill()
        
        deferredAction = deferFulfillment(viewModel.actionsPublisher) { action in
            guard case .linkedDevice = action else { return false }
            return true
        }
        linkMobileProgressSubject.send(.done)
        try await deferredAction.fulfill()
    }
    
    // MARK: - Cancellation
    
    @Test
    mutating func cancelLoginClosesRendezvousChannel() async throws {
        // Given a screen that has scanned a QR code to log in.
        let operationTask = Task { _ = try? await Task.sleep(for: .seconds(3600)) }
        setup(mode: .login, operationTask: operationTask)
        try await scanQRCode()
        
        // When cancelling.
        let deferredAction = deferFulfillment(viewModel.actionsPublisher) { $0.isCancel }
        context.send(viewAction: .cancel)
        try await deferredAction.fulfill()
        
        // Then the login's rendezvous channel should be closed.
        #expect(operationTask.isCancelled)
    }
    
    @Test
    mutating func cancelLinkDesktopClosesRendezvousChannel() async throws {
        // Given a screen that has scanned a desktop's QR code.
        let operationTask = Task { _ = try? await Task.sleep(for: .seconds(3600)) }
        setup(mode: .linkDesktop, operationTask: operationTask)
        try await scanQRCode()
        
        // When cancelling.
        let deferredAction = deferFulfillment(viewModel.actionsPublisher) { $0.isCancel }
        context.send(viewAction: .cancel)
        try await deferredAction.fulfill()
        
        // Then the link's rendezvous channel should be closed.
        #expect(operationTask.isCancelled)
    }
    
    @Test
    mutating func cancelLinkMobileClosesRendezvousChannel() async throws {
        // Given a screen showing a QR code for a mobile device to scan.
        let operationTask = Task { _ = try? await Task.sleep(for: .seconds(3600)) }
        setup(mode: .linkMobile, operationTask: operationTask)
        #expect(context.viewState.state.isDisplayQR)
        
        // When cancelling.
        let deferredAction = deferFulfillment(viewModel.actionsPublisher) { $0.isCancel }
        context.send(viewAction: .cancel)
        try await deferredAction.fulfill()
        
        // Then the link's rendezvous channel should be closed.
        #expect(operationTask.isCancelled)
    }
    
    @Test
    mutating func linkDesktopExpiryClosesRendezvousChannel() async throws {
        // Given a screen linking a desktop with a short timeout.
        let operationTask = Task { _ = try? await Task.sleep(for: .seconds(3600)) }
        setup(mode: .linkDesktop, linkDesktopTimeout: .seconds(1), operationTask: operationTask)
        
        // When the timeout passes after scanning but before a secure channel is established.
        let deferredExpiry = deferFulfillment(context.$viewState) { $0.state == .error(.expired) }
        try await scanQRCode()
        try await deferredExpiry.fulfill()
        
        // Then the link's rendezvous channel should be closed.
        #expect(operationTask.isCancelled)
    }
    
    @Test
    mutating func linkDesktopExpiryIsNotReplacedByLaterError() async throws {
        // Given a screen whose link has expired after scanning.
        setup(mode: .linkDesktop, linkDesktopTimeout: .seconds(1))
        
        let deferredExpiry = deferFulfillment(context.$viewState) { $0.state == .error(.expired) }
        try await scanQRCode()
        try await deferredExpiry.fulfill()
        
        // When Rust later reports an error for the cancelled link.
        let deferredFailure = deferFailure(context.$viewState, timeout: .milliseconds(300)) { $0.state != .error(.expired) }
        linkDesktopProgressSubject.send(completion: .failure(.cancelled))
        
        // Then the expired error should still be shown.
        try await deferredFailure.fulfill()
    }
    
    @Test
    mutating func cancelFromErrorDoesNotCloseRendezvousChannel() async throws {
        // Given a screen showing an error because the Rust SDK's link has failed.
        let operationTask = Task { _ = try? await Task.sleep(for: .seconds(3600)) }
        setup(mode: .linkDesktop, operationTask: operationTask)
        try await scanQRCode()
        
        let deferredError = deferFulfillment(context.$viewState) { $0.state == .error(.connectionNotSecure) }
        linkDesktopProgressSubject.send(completion: .failure(.connectionInsecure))
        try await deferredError.fulfill()
        
        // When cancelling from the error.
        let deferredAction = deferFulfillment(viewModel.actionsPublisher) { $0.isCancel }
        context.send(viewAction: .errorAction(.cancel))
        try await deferredAction.fulfill()
        
        // Then the flow should be dismissed without trying to close the finished rendezvous channel.
        #expect(!operationTask.isCancelled)
    }
    
    // MARK: - Helpers
    
    private func scanQRCode() async throws {
        var deferred = deferFulfillment(context.$viewState) { $0.state == .scan(.scanning) }
        context.send(viewAction: .startScan)
        try await deferred.fulfill()
        
        deferred = deferFulfillment(context.$viewState) { $0.state == .scan(.connecting) }
        context.qrResult = .init()
        try await deferred.fulfill()
    }
    
    private mutating func setup(mode: Mode, linkDesktopTimeout: Duration = .seconds(120), operationTask: Task<Void, Never>? = nil) {
        qrLoginProgressSubject = .init(.starting)
        qrCodeLoginService = QRCodeLoginServiceMock()
        qrCodeLoginService.loginWithQRCodeDataReturnValue = .init(progressPublisher: qrLoginProgressSubject.asCurrentValuePublisher(), task: operationTask)
        
        linkMobileProgressSubject = .init(.qrReady(LinkNewDeviceServiceMock.mockQRCodeImage))
        linkDesktopProgressSubject = .init(.starting)
        linkNewDeviceService = LinkNewDeviceServiceMock(.init(linkMobileOperation: .init(progressPublisher: linkMobileProgressSubject.asCurrentValuePublisher(), task: operationTask),
                                                              linkDesktopOperation: .init(progressPublisher: linkDesktopProgressSubject.asCurrentValuePublisher(), task: operationTask)))
        
        let screenMode: QRCodeLoginScreenMode
        switch mode {
        case .login:
            screenMode = .login(qrCodeLoginService)
        case .linkDesktop:
            screenMode = .linkDesktop(linkNewDeviceService)
        case .linkMobile:
            screenMode = .linkMobile(linkNewDeviceService.linkMobileDevice())
        }
        
        appMediator = AppMediatorMock(.init())
        viewModel = QRCodeLoginScreenViewModel(mode: screenMode,
                                               canSignInManually: true,
                                               elementProAppStoreURL: "https://apps.apple.com",
                                               appMediator: appMediator,
                                               linkDesktopTimeout: linkDesktopTimeout)
    }
}

private extension QRCodeLoginScreenViewModelAction {
    var isCancel: Bool {
        switch self {
        case .cancel: true
        default: false
        }
    }
}

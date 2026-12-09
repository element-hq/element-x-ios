//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

enum QRCodeLoginScreenViewModelAction: CustomStringConvertible {
    /// Restart the flow.
    ///
    /// This action should only be sent when linking a new device. When logging in it
    /// is handled internally within the screen.
    case startOver
    case signInManually
    case signedIn(userSession: UserSessionProtocol)
    case requestOAuthAuthorisation(URL, OAuthAccountSettingsPresenter.Continuation)
    case linkedDevice
    /// Cancel the flow (dismiss the modal).
    case cancel
    
    var description: String {
        switch self {
        case .startOver: "startOver"
        case .signInManually: "signInManually"
        case .signedIn: "signedIn"
        case .requestOAuthAuthorisation: "requestOAuthAuthorisation"
        case .linkedDevice: "linkedDevice"
        case .cancel: "cancel"
        }
    }
}

enum QRCodeLoginScreenMode {
    /// Configures the screen to login this device by scanning a QR code.
    case login(QRCodeLoginServiceProtocol)
    /// Configures the screen to link another device by scanning a QR code.
    case linkDesktop(LinkNewDeviceServiceProtocol)
    /// Configures the screen to link another device by showing it a QR code.
    case linkMobile(LinkNewDeviceService.LinkMobileOperation)
}

struct QRCodeLoginScreenViewState: BindableState {
    var state: QRCodeLoginState
    let mode: QRCodeLoginScreenMode
    /// Whether or not it is possible for the screen to start the manual sign in flow. This was added to avoid
    /// having to handle server configuration when ``UserSettings.allowOtherAccountProviders`` is false.
    let canSignInManually: Bool
    
    let instructions = QRCodeLoginScreenInstructions()
    var bindings = QRCodeLoginScreenViewStateBindings()
    
    var shouldDisplayCancelButton: Bool {
        switch mode {
        case .login:
            switch state {
            case .loginInstructions, .scan: true
            case .error: false
            case .linkDesktopInstructions, .displayCode, .displayQR, .confirmCode: false // Unreachable states.
            }
        case .linkDesktop, .linkMobile:
            switch state {
            case .displayCode, .confirmCode, .scan: true
            case .linkDesktopInstructions, .displayQR, .error: false
            case .loginInstructions: false // Unreachable state.
            }
        }
    }
    
    var shouldDisplayBackButton: Bool {
        switch mode {
        case .login:
            false // Login is presented modally, never show the back button.
        case .linkDesktop, .linkMobile:
            switch state {
            case .loginInstructions, .linkDesktopInstructions, .displayQR: true
            case .displayCode, .confirmCode, .scan, .error: false
            }
        }
    }
}

struct QRCodeLoginScreenViewStateBindings {
    var qrResult: Data?
    var checkCodeInput = ""
    var alertInfo: AlertInfo<QRCodeLoginScreenAlertType>?
}

/// Alerts for errors common to all authentication flows. QR specific errors are shown using ``QRCodeLoginState/ErrorState``.
enum QRCodeLoginScreenAlertType: Hashable {
    /// An alert that informs the user that they're already signed in to the scanned account.
    case accountAlreadyLoggedIn(userID: String)
    /// An alert that informs the user that Element Pro should be used for the scanned account's server.
    case elementProRequired(serverName: String)
}

enum QRCodeLoginScreenViewAction {
    /// Cancel the entire flow (dismiss the modal).
    case cancel
    case startScan
    case sendCheckCode
    case errorAction(QRCodeErrorView.Action)
}

nonisolated enum QRCodeLoginState: Equatable {
    /// Initial state where the user is informed how to login this device by scanning a QR code.
    case loginInstructions
    /// Initial state where the user is informed how to link another device by scanning it's QR code.
    case linkDesktopInstructions
    
    /// The camera is scanning a QR code.
    case scan(ScanningState)
    /// Codes are being shown.
    case displayCode(DisplayCodeState)
    
    /// Initial state where the user can link another device using the shown QR code.
    case displayQR(UIImage)
    /// The user needs to enter the two digit code to confirm the channel is secure
    case confirmCode(CheckCodeState)
    
    /// Any full screen error state
    case error(ErrorState)
    
    nonisolated enum ErrorState: Equatable, CaseIterable {
        /// The account provider doesn't support the use of QR codes.
        case notSupported
        case noCameraPermission
        case connectionNotSecure
        case cancelled
        case declined
        case expired
        /// The other device does not support linking Element X by QR code.
        case linkingNotSupported
        /// Login cannot be continued due to a lack of Sliding Sync.
        case slidingSyncNotAvailable
        /// Expected a QR code for a new device, however the processed code belongs to a device that is already signed in.
        case deviceAlreadySignedIn
        case unknown
    }
    
    nonisolated enum ScanningState: Equatable {
        /// The QR code is scanning.
        case scanning
        /// The QR code has been detected and is being processed.
        case connecting
        /// The QR code was scanned, but an error occurred.
        case scanFailed(Error)
        
        nonisolated enum Error: Equatable {
            /// The QR code has been processed and is invalid.
            case invalid
            /// The QR code has been processed but it is for an account provider that isn't allowed.
            case notAllowed(scannedProvider: String, allowedProviders: [String])
            /// The QR code has been processed but it belongs to a device not signed in.
            case deviceNotSignedIn
            
            var title: String {
                switch self {
                case .invalid:
                    L10n.screenQrCodeLoginInvalidScanStateSubtitle
                case .notAllowed(let scannedProvider, _):
                    L10n.screenChangeServerErrorUnauthorizedHomeserverTitle(scannedProvider)
                case .deviceNotSignedIn:
                    L10n.screenQrCodeLoginDeviceNotSignedInScanStateSubtitle
                }
            }
            
            var description: String {
                switch self {
                case .invalid:
                    L10n.screenQrCodeLoginInvalidScanStateDescription
                case .notAllowed(_, let allowedProviders):
                    L10n.screenChangeServerErrorUnauthorizedHomeserverContent(allowedProviders.formatted(.list(type: .and)))
                case .deviceNotSignedIn:
                    L10n.screenQrCodeLoginDeviceNotSignedInScanStateDescription
                }
            }
        }
    }
    
    nonisolated enum DisplayCodeState: Equatable {
        case deviceCode(String)
        case verificationCode(String)
        
        var code: String {
            switch self {
            case .deviceCode(let code): code
            case .verificationCode(let code): code
            }
        }
    }
    
    nonisolated enum CheckCodeState: Equatable {
        /// The user needs to input the confirmation code.
        case inputCode(CheckCodeSenderProxy)
        /// The code supplied by the user didn't pass local validation.
        case invalidCode
        /// The code is being sent.
        case sendingCode
        
        var isSending: Bool {
            switch self {
            case .sendingCode: true
            default: false
            }
        }
    }
    
    var isScanning: Bool {
        switch self {
        case .scan(.scanning): true
        default: false
        }
    }
    
    var isDisplayQR: Bool {
        switch self {
        case .displayQR: true
        default: false
        }
    }
    
    var isError: Bool {
        switch self {
        case .error, .scan(.scanFailed): true
        default: false
        }
    }
}

struct QRCodeLoginScreenInstructions {
    private static let loginItem3 = {
        let boldPlaceholder = "{bold}"
        var finalString = AttributedString(L10n.screenQrCodeLoginInitialStateItem3(boldPlaceholder))
        var boldString = AttributedString(L10n.screenQrCodeLoginInitialStateItem3Action)
        boldString.bold()
        finalString.replace(boldPlaceholder, with: boldString)
        return finalString
    }()
    
    let loginItems = [
        AttributedString(L10n.screenQrCodeLoginInitialStateItem1(InfoPlistReader.main.productionAppName)), // "Open Element on another device"
        AttributedString(L10n.screenQrCodeLoginInitialStateItem2), // "Click or tap on your avatar"
        loginItem3,
        AttributedString(L10n.screenQrCodeLoginInitialStateItem4)
    ]
    
    private static let linkDesktopItem2 = {
        let boldPlaceholder = "{bold}"
        var finalString = AttributedString(L10n.screenLinkNewDeviceMobileStep2(boldPlaceholder))
        var boldString = AttributedString(L10n.screenLinkNewDeviceMobileStep2Action)
        boldString.bold()
        finalString.replace(boldPlaceholder, with: boldString)
        return finalString
    }()
    
    let linkDesktopItems = [
        AttributedString(L10n.screenLinkNewDeviceDesktopStep1(InfoPlistReader.main.productionAppName)),
        linkDesktopItem2,
        AttributedString(L10n.screenLinkNewDeviceDesktopStep3)
    ]
    
    private static let linkMobile = {
        let boldPlaceholder = "{bold}"
        var finalString = AttributedString(L10n.screenLinkNewDeviceMobileStep2(boldPlaceholder))
        var boldString = AttributedString(L10n.screenLinkNewDeviceMobileStep2Action)
        boldString.bold()
        finalString.replace(boldPlaceholder, with: boldString)
        return finalString
    }()
    
    let linkMobileItems = [
        AttributedString(L10n.screenLinkNewDeviceMobileStep1(InfoPlistReader.main.productionAppName)),
        linkMobile,
        AttributedString(L10n.screenLinkNewDeviceMobileStep3)
    ]
}

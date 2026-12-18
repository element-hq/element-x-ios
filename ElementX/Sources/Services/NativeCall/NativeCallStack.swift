//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import ElementCall
import SwiftUI

/// The call package's stack for one logged-in session, turning what the call does into the
/// navigation the host owes it.
///
/// Built with the session and kept for its life, as the call package expects of its controller.
@MainActor
final class NativeCallStack {
    /// The call itself, for the screen that is built from it. Everything else asks this type.
    let controller: ElementCallController
    
    var actions: AnyPublisher<NativeCallPresentation, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    /// Prefix for native call related logs
    nonisolated static let logPrefix = "[NativeCall]"
    
    private let system: NativeCallSystem
    private let actionsSubject = PassthroughSubject<NativeCallPresentation, Never>()
    private var cancellables = Set<AnyCancellable>()
    
    private struct CallRequest {
        let roomProxy: JoinedRoomProxyProtocol
        let isVoiceCall: Bool
        let answeredFromCallKit: Bool
    }
    
    /// A call requested while another one was still running, started once that one has ended.
    private var pendingCallRequest: CallRequest?
    
    init(backend: any ElementCallMatrixBackendProtocol,
         system: NativeCallSystem,
         options: ElementCallOptions,
         style: ElementCallStyle,
         permissions: ElementCallMediaPermissionsProtocol,
         analytics: ElementCallAnalyticsProtocol?) {
        self.system = system
        controller = ElementCallController(backend: backend,
                                           system: system,
                                           options: options,
                                           style: style,
                                           logger: Logger(),
                                           permissions: permissions,
                                           analytics: analytics)
        
        controller.actions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] action in
                self?.handle(action)
            }
            .store(in: &cancellables)
    }
    
    func start() async {
        Self.installRTCLogBridge()
    }
    
    /// Hangs up the call in progress, closes a failed call's screen and drops the call queued behind it.
    func endCall() {
        MXLog.info("\(Self.logPrefix) Ending the native call, holds a room: \(controller.room != nil)")
        
        pendingCallRequest = nil
        
        if controller.room != nil {
            controller.hangUp()
        }
    }
    
    /// Starts, or returns to, the call in the room. `answeredFromCallKit` takes over that answered call.
    func handleCallRequest(roomProxy: JoinedRoomProxyProtocol, isVoiceCall: Bool, answeredFromCallKit: Bool) {
        if controller.isInCall {
            guard controller.room?.roomID != roomProxy.id else {
                // Reached while the call is still joining, before the service has an ongoing call
                // for its own room check to match against.
                MXLog.info("\(Self.logPrefix) Returning to the call already starting in this room.")
                actionsSubject.send(.restore)
                return
            }
            
            // The controller ignores a second call, so wait for the running one to leave its room.
            MXLog.info("\(Self.logPrefix) Leaving the ongoing call to start the one requested in another room.")
            pendingCallRequest = CallRequest(roomProxy: roomProxy, isVoiceCall: isVoiceCall, answeredFromCallKit: answeredFromCallKit)
            controller.hangUp()
            return
        }
        
        // Starting rings the room; joining one already running happens quietly.
        // Always an intent, never nil: the Join buttons already pass the running call's own
        // intent, which is what the package would fall back to. CallKit's answer screen is our
        // pre-call screen, so a call answered there joins without the lobby. Neither is there one
        // in the car, where nobody can tap the phone to join.
        let isCarPlayConnected = UIApplication.shared.connectedScenes.contains { $0.session.role == .carTemplateApplication }
        let callData = ElementCallData(intent: isVoiceCall ? .audio : .video,
                                       isStartingCall: !roomProxy.infoPublisher.value.hasRoomCall,
                                       skipsLobby: answeredFromCallKit || isCarPlayConnected)
        system.answeredFromCallKit = answeredFromCallKit
        controller.startCall(callData, room: NativeCallRoomContext(roomProxy: roomProxy))
        actionsSubject.send(.present)
    }
    
    /// Asks the call to minimize. The screen only comes down once the controller says a system
    /// window has started, which it answers through ``actions``.
    func minimize() {
        controller.requestMinimize()
    }
    
    func restore() {
        controller.restore()
    }
    
    // MARK: - Private
    
    private func handle(_ action: ElementCallControllerAction) {
        switch action {
        case .minimizeRequested:
            // Nothing to do until we know what the call is minimizing into: the controller follows
            // this with either window or no window.
            break
        case .restoreRequested:
            actionsSubject.send(.restore)
        case .ended:
            actionsSubject.send(.dismiss)
            controller.reset()
            startPendingCall()
        case .pictureInPictureStarted:
            // Also reached when the system started the window on backgrounding, so this isn't
            // necessarily a minimize we asked for.
            actionsSubject.send(.minimize)
        case .pictureInPictureUnavailable:
            // Hiding the screen without a window to minimize into would leave the call running with
            // no way back to mute or hang up.
            MXLog.info("\(Self.logPrefix) Staying on the call screen: no system window is available.")
            actionsSubject.send(.restore)
        }
    }
    
    private func startPendingCall() {
        guard let pendingCallRequest else { return }
        self.pendingCallRequest = nil
        handleCallRequest(roomProxy: pendingCallRequest.roomProxy,
                          isVoiceCall: pendingCallRequest.isVoiceCall,
                          answeredFromCallKit: pendingCallRequest.answeredFromCallKit)
    }
    
    /// Sends the call package's log lines to `MXLog`, keeping the package's own file and line so
    /// entries point at its source rather than at here. Shared with the Matrix backend.
    struct Logger: ElementCallLoggingProtocol {
        func log(_ record: ElementCallLogRecord) {
            let message = "\(NativeCallStack.logPrefix) \(record.message)"
            switch record.level {
            case .debug: MXLog.debug(message, file: record.file, line: record.line)
            case .info: MXLog.info(message, file: record.file, line: record.line)
            case .warning: MXLog.warning(message, file: record.file, line: record.line)
            case .error: MXLog.error(message, file: record.file, line: record.line)
            }
        }
    }
    
    /// Feeds the Rust RTC core's own records into `MXLog` too, so they end up in rageshakes next to
    /// the SDK's. Idempotent, and must run before anything else uses the call package.
    private static func installRTCLogBridge() {
        MatrixRTCLogging.install { record in
            // The core's own position when it has one, its module path otherwise.
            let file = record.file ?? record.target
            let line = Int(record.line ?? 0)
            let message = "\(logPrefix) \(record.target): \(record.message)"
            switch record.level {
            case .error: MXLog.error(message, file: file, line: line)
            case .warning: MXLog.warning(message, file: file, line: line)
            case .info: MXLog.info(message, file: file, line: line)
            case .debug: MXLog.debug(message, file: file, line: line)
            case .verbose: MXLog.verbose(message, file: file, line: line)
            }
        }
    }
}

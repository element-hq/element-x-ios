//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

enum ShareSheetFlowCoordinatorAction {
    case finished(Result)
    
    enum Result {
        /// Nothing left to show, e.g. the share was cancelled or went to several rooms.
        case dismissed
        /// Opens the room with the shared text in its composer.
        case roomWithPayload(roomID: String)
        /// Opens the only picked room once it got the shared media.
        case room(roomID: String)
    }
}

/// Shares a payload to the rooms the user picks, previewing any media before it's sent.
class ShareSheetFlowCoordinator: FlowCoordinatorProtocol {
    private let payload: ShareExtensionPayload
    private let userSession: UserSessionProtocol
    private let navigationStackCoordinator: NavigationStackCoordinator
    private let appMediator: AppMediatorProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    
    private var cancellables = Set<AnyCancellable>()
    
    private let actionsSubject: PassthroughSubject<ShareSheetFlowCoordinatorAction, Never> = .init()
    var actionsPublisher: AnyPublisher<ShareSheetFlowCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(payload: ShareExtensionPayload,
         userSession: UserSessionProtocol,
         navigationStackCoordinator: NavigationStackCoordinator,
         appMediator: AppMediatorProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.payload = payload
        self.userSession = userSession
        self.navigationStackCoordinator = navigationStackCoordinator
        self.appMediator = appMediator
        self.userIndicatorController = userIndicatorController
    }
    
    func start(animated: Bool) {
        presentRoomSelectionScreen()
    }
    
    func handleAppRoute(_ appRoute: AppRoute, animated: Bool) {
        fatalError()
    }
    
    func clearRoute(animated: Bool) {
        fatalError()
    }
    
    // MARK: - Private
    
    private func presentRoomSelectionScreen() {
        let coordinator = RoomSelectionScreenCoordinator(parameters: .init(payload: payload,
                                                                           userSession: userSession,
                                                                           roomSummaryProvider: userSession.clientProxy.alternateRoomSummaryProvider,
                                                                           appMediator: appMediator,
                                                                           userIndicatorController: userIndicatorController))
        coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .dismiss:
                    actionsSubject.send(.finished(.dismissed))
                case .openRoomWithPayload(let roomID):
                    actionsSubject.send(.finished(.roomWithPayload(roomID: roomID)))
                case .presentMediaUploadPreview(let mediaURLs, let mediaSenders, let continuation):
                    presentMediaUploadPreview(for: mediaURLs, mediaSenders: mediaSenders, continuation: continuation)
                case .openRoom(let roomID):
                    actionsSubject.send(.finished(.room(roomID: roomID)))
                }
            }
            .store(in: &cancellables)
        
        navigationStackCoordinator.setRootCoordinator(coordinator)
    }
    
    /// Shows the shared media's preview, yielding how many rooms it sent the media to.
    private func presentMediaUploadPreview(for mediaURLs: [URL],
                                           mediaSenders: [MediaSenderProtocol],
                                           continuation: AsyncStream<Int>.Continuation) {
        let parameters = MediaUploadPreviewScreenCoordinatorParameters(mediaURLs: mediaURLs,
                                                                       caption: nil,
                                                                       title: mediaURLs.count == 1 ? mediaURLs.first?.lastPathComponent : nil,
                                                                       shouldShowCaptionWarning: userSession.userSettings.app.shouldShowMediaCaptionWarning,
                                                                       galleryEnabled: userSession.userSettings.app.galleryEnabled,
                                                                       mediaUploadingPreprocessor: MediaUploadingPreprocessor(userSettings: userSession.userSettings),
                                                                       mediaSenders: mediaSenders,
                                                                       clientProxy: userSession.clientProxy,
                                                                       userIndicatorController: userIndicatorController)
        let coordinator = MediaUploadPreviewScreenCoordinator(parameters: parameters)
        coordinator.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .dismiss(let sentRoomCount):
                    // Yield first, closing the preview finishes the continuation and would drop the value.
                    if let sentRoomCount {
                        continuation.yield(sentRoomCount)
                    }
                    navigationStackCoordinator.setSheetCoordinator(nil)
                }
            }
            .store(in: &cancellables)
        
        navigationStackCoordinator.setSheetCoordinator(coordinator) {
            continuation.finish()
        }
    }
}

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct RoomSelectionScreenCoordinatorParameters {
    let payload: ShareExtensionPayload
    let userSession: UserSessionProtocol
    let roomSummaryProvider: RoomSummaryProviderProtocol
    let appMediator: AppMediatorProtocol
    let userIndicatorController: UserIndicatorControllerProtocol
}

enum RoomSelectionScreenCoordinatorAction {
    case dismiss
    /// Opens the room with the shared text in its composer.
    case openRoomWithPayload(roomID: String)
    /// Previews the shared media, which the preview then sends to the picked rooms' timelines,
    /// yielding how many rooms got at least one of the files.
    case presentMediaUploadPreview(mediaURLs: [URL], mediaSenders: [MediaSenderProtocol], continuation: AsyncStream<Int>.Continuation)
    /// Opens the only picked room once it got the shared media.
    case openRoom(roomID: String)
}

final class RoomSelectionScreenCoordinator: CoordinatorProtocol {
    private var viewModel: RoomSelectionScreenViewModelProtocol
    private let actionsSubject: PassthroughSubject<RoomSelectionScreenCoordinatorAction, Never> = .init()
    private var cancellables = Set<AnyCancellable>()
    
    var actionsPublisher: AnyPublisher<RoomSelectionScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: RoomSelectionScreenCoordinatorParameters) {
        viewModel = RoomSelectionScreenViewModel(payload: parameters.payload,
                                                 userSession: parameters.userSession,
                                                 roomSummaryProvider: parameters.roomSummaryProvider,
                                                 appMediator: parameters.appMediator,
                                                 userIndicatorController: parameters.userIndicatorController)
    }
    
    func start() {
        viewModel.actionsPublisher.sink { [weak self] action in
            switch action {
            case .dismiss:
                self?.actionsSubject.send(.dismiss)
            case .openRoomWithPayload(let roomID):
                self?.actionsSubject.send(.openRoomWithPayload(roomID: roomID))
            case .presentMediaUploadPreview(let mediaURLs, let mediaSenders, let continuation):
                self?.actionsSubject.send(.presentMediaUploadPreview(mediaURLs: mediaURLs, mediaSenders: mediaSenders, continuation: continuation))
            case .openRoom(let roomID):
                self?.actionsSubject.send(.openRoom(roomID: roomID))
            }
        }
        .store(in: &cancellables)
    }
    
    func stop() {
        viewModel.stop()
    }
    
    func toPresentable() -> AnyView {
        AnyView(RoomSelectionScreen(context: viewModel.context))
    }
}

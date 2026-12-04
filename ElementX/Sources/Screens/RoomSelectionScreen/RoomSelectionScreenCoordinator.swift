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
    /// The account the share sheet starts on.
    let userSession: UserSessionProtocol
    let sessionsPublisher: CurrentValuePublisher<[UserSessionProtocol], Never>
    let appMediator: AppMediatorProtocol
    let userIndicatorController: UserIndicatorControllerProtocol
}

enum RoomSelectionScreenCoordinatorAction {
    case dismiss
    /// Opens the account's room with the shared text in its composer.
    case openRoomWithPayload(roomID: String, userID: String)
    /// Previews the shared media with the chosen account, which the preview then sends to the picked rooms' timelines,
    /// yielding how many rooms got at least one of the files.
    case presentMediaUploadPreview(mediaURLs: [URL], mediaSenders: [MediaSenderProtocol], userSession: UserSessionProtocol, continuation: AsyncStream<Int>.Continuation)
    /// Opens the account's only picked room once it got the shared media.
    case openRoom(roomID: String, userID: String)
    /// Shows the account's chats once a share to several rooms went out.
    case openRoomList(userID: String)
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
                                                 sessionsPublisher: parameters.sessionsPublisher,
                                                 appMediator: parameters.appMediator,
                                                 userIndicatorController: parameters.userIndicatorController)
    }
    
    func start() {
        viewModel.actionsPublisher.sink { [weak self] action in
            switch action {
            case .dismiss:
                self?.actionsSubject.send(.dismiss)
            case .openRoomWithPayload(let roomID, let userID):
                self?.actionsSubject.send(.openRoomWithPayload(roomID: roomID, userID: userID))
            case .presentMediaUploadPreview(let mediaURLs, let mediaSenders, let userSession, let continuation):
                self?.actionsSubject.send(.presentMediaUploadPreview(mediaURLs: mediaURLs, mediaSenders: mediaSenders, userSession: userSession, continuation: continuation))
            case .openRoom(let roomID, let userID):
                self?.actionsSubject.send(.openRoom(roomID: roomID, userID: userID))
            case .openRoomList(let userID):
                self?.actionsSubject.send(.openRoomList(userID: userID))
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

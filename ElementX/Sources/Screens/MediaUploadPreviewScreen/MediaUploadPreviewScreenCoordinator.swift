//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct MediaUploadPreviewScreenCoordinatorParameters {
    let mediaURLs: [URL]
    let caption: NSAttributedString?
    let title: String?
    let shouldShowCaptionWarning: Bool
    /// When `false`, multiple attachments are sent as individual messages.
    let galleryEnabled: Bool
    let mediaUploadingPreprocessor: MediaUploadingPreprocessor
    /// The senders the media goes through one after the other, e.g. one per room.
    let mediaSenders: [MediaSenderProtocol]
    let clientProxy: ClientProxyProtocol
    let userIndicatorController: UserIndicatorControllerProtocol
}

enum MediaUploadPreviewScreenCoordinatorAction {
    /// The screen is done, with how many rooms got at least one of the files, or `nil` when nothing was sent.
    case dismiss(sentRoomCount: Int?)
}

final class MediaUploadPreviewScreenCoordinator: CoordinatorProtocol {
    private var viewModel: MediaUploadPreviewScreenViewModelProtocol
    private let actionsSubject: PassthroughSubject<MediaUploadPreviewScreenCoordinatorAction, Never> = .init()
    private var cancellables = Set<AnyCancellable>()
    
    var actions: AnyPublisher<MediaUploadPreviewScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: MediaUploadPreviewScreenCoordinatorParameters) {
        viewModel = MediaUploadPreviewScreenViewModel(mediaURLs: parameters.mediaURLs,
                                                      caption: parameters.caption,
                                                      title: parameters.title,
                                                      shouldShowCaptionWarning: parameters.shouldShowCaptionWarning,
                                                      galleryEnabled: parameters.galleryEnabled,
                                                      mediaUploadingPreprocessor: parameters.mediaUploadingPreprocessor,
                                                      mediaSenders: parameters.mediaSenders,
                                                      clientProxy: parameters.clientProxy,
                                                      userIndicatorController: parameters.userIndicatorController)
    }
    
    func start() {
        viewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .dismiss(let sentRoomCount):
                    actionsSubject.send(.dismiss(sentRoomCount: sentRoomCount))
                }
            }
            .store(in: &cancellables)
    }
    
    func stop() {
        viewModel.stopProcessing()
    }
    
    func toPresentable() -> AnyView {
        AnyView(MediaUploadPreviewScreen(context: viewModel.context))
    }
}

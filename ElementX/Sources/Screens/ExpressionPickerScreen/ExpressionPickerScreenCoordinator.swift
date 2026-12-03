//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct ExpressionPickerScreenCoordinatorParameters {
    let mode: ExpressionPickerScreenMode
    /// Any emojis that should be displayed as already selected.
    let selectedEmojis: Set<String>
    let emojiProvider: EmojiProviderProtocol
    /// Provides the custom images offered alongside the emojis, if any.
    var imagePackProvider: ImagePackProviderProtocol?
    var mediaProvider: MediaProviderProtocol?
    /// A continuation that yields the selected emoji.
    let continuation: ExpressionPickerScreenContinuation
}

enum ExpressionPickerScreenCoordinatorAction {
    case dismiss
}

final class ExpressionPickerScreenCoordinator: CoordinatorProtocol {
    private var viewModel: ExpressionPickerScreenViewModelProtocol
    
    private let actionsSubject: PassthroughSubject<ExpressionPickerScreenCoordinatorAction, Never> = .init()
    private var cancellables = Set<AnyCancellable>()
    
    var actions: AnyPublisher<ExpressionPickerScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: ExpressionPickerScreenCoordinatorParameters) {
        viewModel = ExpressionPickerScreenViewModel(mode: parameters.mode,
                                                    selectedEmojis: parameters.selectedEmojis,
                                                    emojiProvider: parameters.emojiProvider,
                                                    imagePackProvider: parameters.imagePackProvider,
                                                    mediaProvider: parameters.mediaProvider,
                                                    continuation: parameters.continuation)
    }
    
    func start() {
        viewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .dismiss:
                    actionsSubject.send(.dismiss)
                }
            }
            .store(in: &cancellables)
    }
    
    func stop() {
        viewModel.stop()
    }
    
    func toPresentable() -> AnyView {
        AnyView(ExpressionPickerScreen(context: viewModel.context))
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct MultiAccountLimitScreenCoordinatorParameters {
    let userSessionLimit: Int
}

enum MultiAccountLimitScreenCoordinatorAction {
    case done
}

final class MultiAccountLimitScreenCoordinator: CoordinatorProtocol {
    private let viewModel: MultiAccountLimitScreenViewModelProtocol
    
    private var cancellables = Set<AnyCancellable>()
    
    private let actionsSubject: PassthroughSubject<MultiAccountLimitScreenCoordinatorAction, Never> = .init()
    var actionsPublisher: AnyPublisher<MultiAccountLimitScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: MultiAccountLimitScreenCoordinatorParameters) {
        viewModel = MultiAccountLimitScreenViewModel(userSessionLimit: parameters.userSessionLimit)
    }
    
    func start() {
        viewModel.actionsPublisher.sink { [weak self] action in
            MXLog.info("Coordinator: received view model action: \(action)")
            
            guard let self else { return }
            switch action {
            case .done:
                actionsSubject.send(.done)
            }
        }
        .store(in: &cancellables)
    }
    
    func toPresentable() -> AnyView {
        AnyView(MultiAccountLimitScreen(context: viewModel.context))
    }
}

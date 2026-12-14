//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

// periphery:ignore:all - this is just a permalinkAccountSelection remove this comment once generating the final file

import Combine
import SwiftUI

struct PermalinkAccountSelectionScreenCoordinatorParameters {
    /// The permalink's route, which must be for a room, event or user.
    let appRoute: AppRoute
    /// The signed in user sessions, most recently active first.
    ///
    /// Must not be empty, the first is chosen to begin with.
    let availableSessionsPublisher: CurrentValuePublisher<[UserSessionDetails], Never>
}

enum PermalinkAccountSelectionScreenCoordinatorAction {
    /// Opens the permalink with the chosen user session.
    case confirm(userID: String)
    case cancel
}

final class PermalinkAccountSelectionScreenCoordinator: CoordinatorProtocol {
    private let parameters: PermalinkAccountSelectionScreenCoordinatorParameters
    private let viewModel: PermalinkAccountSelectionScreenViewModelProtocol
    
    private var cancellables = Set<AnyCancellable>()
    
    private let actionsSubject: PassthroughSubject<PermalinkAccountSelectionScreenCoordinatorAction, Never> = .init()
    var actionsPublisher: AnyPublisher<PermalinkAccountSelectionScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: PermalinkAccountSelectionScreenCoordinatorParameters) {
        self.parameters = parameters
        
        viewModel = PermalinkAccountSelectionScreenViewModel(appRoute: parameters.appRoute,
                                                             availableSessionsPublisher: parameters.availableSessionsPublisher)
    }
    
    func start() {
        viewModel.actionsPublisher.sink { [weak self] action in
            MXLog.info("Coordinator: received view model action: \(action)")
            
            guard let self else { return }
            switch action {
            case .confirm(let userID):
                actionsSubject.send(.confirm(userID: userID))
            case .cancel:
                actionsSubject.send(.cancel)
            }
        }
        .store(in: &cancellables)
    }
    
    func toPresentable() -> AnyView {
        AnyView(PermalinkAccountSelectionScreen(context: viewModel.context))
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias MultiAccountLimitScreenViewModelType = StateStoreViewModelV2<MultiAccountLimitScreenViewState, MultiAccountLimitScreenViewAction>

class MultiAccountLimitScreenViewModel: MultiAccountLimitScreenViewModelType, MultiAccountLimitScreenViewModelProtocol {
    private let actionsSubject: PassthroughSubject<MultiAccountLimitScreenViewModelAction, Never> = .init()
    var actionsPublisher: AnyPublisher<MultiAccountLimitScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(userSessionLimit: Int) {
        super.init(initialViewState: MultiAccountLimitScreenViewState(userSessionLimit: userSessionLimit))
    }
    
    // MARK: - Public
    
    override func process(viewAction: MultiAccountLimitScreenViewAction) {
        MXLog.info("View model: received view action: \(viewAction)")
        
        switch viewAction {
        case .done:
            actionsSubject.send(.done)
        }
    }
}

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine

protocol ExpressionPickerScreenViewModelProtocol {
    var actions: AnyPublisher<ExpressionPickerScreenViewModelAction, Never> { get }
    var context: ExpressionPickerScreenViewModelType.Context { get }
    
    func stop()
}

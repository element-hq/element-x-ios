//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import SwiftUI

/// Publishes the additional Security rows held by `additionalSecurityRowsSubject` for every room.
@MainActor final class RoomDetailsScreenHookMock: RoomDetailsScreenHookProtocol {
    let additionalSecurityRowsSubject: CurrentValueSubject<AnyView?, Never>
    
    init(additionalSecurityRows: AnyView? = AnyView(Text("Row"))) {
        additionalSecurityRowsSubject = .init(additionalSecurityRows)
    }
    
    func update(_ viewState: RoomDetailsScreenViewState) -> RoomDetailsScreenViewState {
        viewState
    }
    
    func additionalSecurityRowsPublisher(roomProxy: JoinedRoomProxyProtocol) -> AnyPublisher<AnyView?, Never> {
        additionalSecurityRowsSubject.eraseToAnyPublisher()
    }
}

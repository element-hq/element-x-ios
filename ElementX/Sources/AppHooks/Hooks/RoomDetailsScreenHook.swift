//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

nonisolated protocol RoomDetailsScreenHookProtocol: Sendable {
    @MainActor func update(_ viewState: RoomDetailsScreenViewState) -> RoomDetailsScreenViewState
    @MainActor func supplementarySecurityRowsPublisher(roomProxy: JoinedRoomProxyProtocol) -> AnyPublisher<AnyView?, Never>
}

@MainActor
extension RoomDetailsScreenHookProtocol {
    func supplementarySecurityRowsPublisher(roomProxy: JoinedRoomProxyProtocol) -> AnyPublisher<AnyView?, Never> {
        Just(nil).eraseToAnyPublisher()
    }
}

struct DefaultRoomDetailsScreenHook: RoomDetailsScreenHookProtocol {
    func update(_ viewState: RoomDetailsScreenViewState) -> RoomDetailsScreenViewState {
        viewState
    }
}

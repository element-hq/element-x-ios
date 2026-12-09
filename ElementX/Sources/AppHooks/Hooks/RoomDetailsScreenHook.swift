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
    /// Extra rows shown at the top of the Security section, published again whenever they change.
    /// Publish `nil` to show nothing, never an empty view.
    @MainActor func additionalSecurityRowsPublisher(roomProxy: JoinedRoomProxyProtocol) -> AnyPublisher<AnyView?, Never>
}

@MainActor
extension RoomDetailsScreenHookProtocol {
    func additionalSecurityRowsPublisher(roomProxy: JoinedRoomProxyProtocol) -> AnyPublisher<AnyView?, Never> {
        Just(nil).eraseToAnyPublisher()
    }
}

struct DefaultRoomDetailsScreenHook: RoomDetailsScreenHookProtocol {
    func update(_ viewState: RoomDetailsScreenViewState) -> RoomDetailsScreenViewState {
        viewState
    }
}

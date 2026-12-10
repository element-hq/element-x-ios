//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

enum RoomSelectionScreenViewModelAction {
    case dismiss
    /// Opens the room with the shared text in its composer.
    case openRoomWithPayload(roomID: String)
    /// Previews the shared media, which the preview then sends to the picked rooms' timelines,
    /// yielding how many rooms got at least one of the files.
    case presentMediaUploadPreview(mediaURLs: [URL], mediaSenders: [MediaSenderProtocol], continuation: AsyncStream<Int>.Continuation)
    /// Opens the only picked room once it got the shared media.
    case openRoom(roomID: String)
}

struct RoomSelectionScreenViewState: BindableState {
    var rooms: [RoomSelectionRoom] = []
    /// The picked rooms, in the order they were picked.
    var selectedRooms: [RoomSelectionRoom] = []
    let maxRoomSelectionCount = 5
    var bindings = RoomSelectionScreenViewStateBindings()
    
    var isAtRoomSelectionLimit: Bool {
        selectedRooms.count >= maxRoomSelectionCount
    }
    
    var isSearching: Bool {
        !bindings.searchQuery.isEmpty
    }
    
    var showsNoResults: Bool {
        isSearching && rooms.isEmpty
    }
}

struct RoomSelectionScreenViewStateBindings {
    var searchQuery = ""
}

enum RoomSelectionScreenViewAction {
    case cancel
    case confirm
    case toggleRoom(roomID: String)
    case removeRoom(roomID: String)
    case reachedTop
    case reachedBottom
}

struct RoomSelectionRoom: Identifiable, Equatable {
    let id: String
    let title: String
    let description: String
    let avatar: RoomAvatar
}

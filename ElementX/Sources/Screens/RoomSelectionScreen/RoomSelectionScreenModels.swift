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
    /// Opens the account's room with the shared text in its composer.
    case openRoomWithPayload(roomID: String, userID: String)
    /// Previews the shared media with the chosen account, which the preview then sends to the picked rooms' timelines,
    /// yielding how many rooms got at least one of the files.
    case presentMediaUploadPreview(mediaURLs: [URL], mediaSenders: [MediaSenderProtocol], userSession: UserSessionProtocol, continuation: AsyncStream<Int>.Continuation)
    /// Opens the account's only picked room once it got the shared media.
    case openRoom(roomID: String, userID: String)
    /// Shows the account's chats once a share to several rooms went out.
    case openRoomList(userID: String)
}

struct RoomSelectionScreenViewState: BindableState {
    /// The account the chats are listed from and the share goes out with.
    var selectedAccount: UserSessionDetails
    /// The other signed in accounts that can be chosen instead.
    var otherAccounts: [UserSessionDetails] = []
    /// Whether the chosen account's chats can't be listed, e.g. its session went away or they never loaded while offline.
    var hasRoomListError = false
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
        isSearching && rooms.isEmpty && !hasRoomListError
    }
    
    var showsAccountSwitcher: Bool {
        !otherAccounts.isEmpty && !isSearching
    }
}

struct RoomSelectionScreenViewStateBindings {
    var searchQuery = ""
    var isAccountSwitcherExpanded = false
}

enum RoomSelectionScreenViewAction {
    case cancel
    case confirm
    case selectAccount(userID: String)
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

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum SpacesScreenViewModelAction {
    case selectSpace(SpaceRoomListProxyProtocol)
    case showSettings
    case switchAccount(userID: String)
    case showCreateSpace
}

struct SpacesScreenViewState: BindableState {
    var userProfile: UserProfile
    var availableSessions: [UserSessionDetails] = []
    
    var topLevelSpaces: [SpaceServiceRoom]
    var selectedSpaceID: String?
}

enum SpacesScreenViewAction {
    case spaceAction(SpaceRoomCell.Action)
    case showSettings
    case switchAccount(userID: String)
    case createSpace
}

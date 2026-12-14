//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum PermalinkAccountSelectionScreenViewModelAction: Equatable {
    /// Opens the permalink with the chosen user session.
    case confirm(userID: String)
    case cancel
}

struct PermalinkAccountSelectionScreenViewState: BindableState {
    /// The pill showing the permalink's raw identifier.
    let pillContext: PillContext
    /// The user session the permalink will be opened with.
    var selectedUserSession: UserSessionDetails
    /// The other user sessions that can be chosen instead.
    var otherUserSessions: [UserSessionDetails] = []
    var bindings = PermalinkAccountSelectionScreenViewStateBindings()
}

struct PermalinkAccountSelectionScreenViewStateBindings {
    var isAccountPickerExpanded = true
}

enum PermalinkAccountSelectionScreenViewAction {
    case selectUserSession(userID: String)
    case confirm
    case cancel
}

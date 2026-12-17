//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum MultiAccountLimitScreenViewModelAction {
    case done
}

struct MultiAccountLimitScreenViewState: BindableState {
    /// The maximum number of simultaneous user sessions that the app allows.
    let userSessionLimit: Int
    
    var title: String {
        L10n.screenMultiAccountLimitTitle(userSessionLimit)
    }
    
    var subtitle: String {
        userSessionLimit == 1 ? L10n.screenMultiAccountLimitSubtitleDisabled : L10n.screenMultiAccountLimitSubtitle
    }
}

enum MultiAccountLimitScreenViewAction {
    case done
}

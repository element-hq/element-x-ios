//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct HomeScreenNewSoundBanner: View {
    let dismissAction: () -> Void
    
    var body: some View {
        AnnouncementView(title: L10n.bannerNewSoundTitle,
                         message: L10n.bannerNewSoundMessage,
                         primaryButton: .init(title: L10n.actionOk, action: dismissAction),
                         dismissAction: dismissAction)
    }
}

struct HomeScreenNewSoundBanner_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        HomeScreenNewSoundBanner { }
            .padding(.horizontal, 16)
    }
}

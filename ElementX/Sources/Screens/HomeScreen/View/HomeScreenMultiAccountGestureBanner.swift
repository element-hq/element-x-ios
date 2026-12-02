//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct HomeScreenMultiAccountGestureBanner: View {
    let dismissAction: () -> Void
    
    var body: some View {
        AnnouncementView(title: L10n.bannerSwipeAvatarTitle,
                         message: L10n.bannerSwipeAvatarContent,
                         dismissAction: dismissAction)
    }
}

struct HomeScreenMultiAccountGestureBanner_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        HomeScreenMultiAccountGestureBanner { }
            .padding(.horizontal, 16)
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

extension AccountPicker {
    /// A row for another signed in account that can be chosen instead, with its unread count.
    struct AccountRow: View {
        let account: UserSessionDetails
        let action: () -> Void
        
        private var profile: UserProfile {
            account.userProfile
        }
        
        private var title: String {
            let name = profile.displayName ?? profile.id
            guard let emoji = profile.status.displayed?.emoji else { return name }
            return "\(name) \(emoji)"
        }
        
        var body: some View {
            ListRow(label: .avatar(title: title,
                                   description: profile.displayName != nil ? profile.id : nil,
                                   icon: LoadableAvatarImage(url: profile.avatarURL,
                                                             name: profile.displayName,
                                                             contentID: profile.id,
                                                             avatarSize: .user(on: .settingsOtherAccount),
                                                             mediaProvider: account.mediaProvider)),
                    details: account.unreadCount > 0 ? .icon(NotificationCountBadge(count: account.unreadCount)) : nil,
                    kind: .button(action: action))
        }
    }
}

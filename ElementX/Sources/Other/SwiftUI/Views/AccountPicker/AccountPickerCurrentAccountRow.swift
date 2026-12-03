//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

extension AccountPicker {
    /// A row for the current account, showing its avatar, name and user ID.
    struct CurrentAccountRow: View {
        let profile: UserProfile
        let mediaProvider: MediaProviderProtocol?
        /// Makes the row a button with a navigation chevron when given.
        var action: (() -> Void)?
        
        var body: some View {
            ListRow(kind: .custom {
                row
            })
        }
        
        @ViewBuilder
        private var row: some View {
            if let action {
                Button(action: action) {
                    content
                }
            } else {
                content
                    .accessibilityElement(children: .combine)
            }
        }
        
        private var content: some View {
            HStack(spacing: 12) {
                LoadableAvatarImage(url: profile.avatarURL,
                                    name: profile.displayName,
                                    contentID: profile.id,
                                    avatarSize: .user(on: .settings),
                                    mediaProvider: mediaProvider)
                    .accessibilityHidden(true)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.displayName ?? profile.id)
                        .font(.compound.headingMD)
                        .foregroundStyle(.compound.textPrimary)
                    
                    if profile.displayName != nil {
                        Text(profile.id)
                            .font(.compound.bodySM)
                            .foregroundStyle(.compound.textSecondary)
                    }
                }
                
                Spacer()
                
                if action != nil {
                    ListRowAccessory.navigationLink
                }
            }
            .padding(.horizontal, ListRowPadding.horizontal)
            .padding(.vertical, 8)
        }
    }
}

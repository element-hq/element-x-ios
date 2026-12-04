//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

extension AccountPicker {
    /// The row that expands or collapses the list of other accounts, showing their avatars while collapsed.
    struct HeaderRow: View {
        let otherAccounts: [UserSessionDetails]
        let isExpanded: Bool
        let action: () -> Void
        
        private let stackedAccountsLimit = 3
        
        var body: some View {
            ListRow(label: .plain(title: L10n.commonSwitchAccounts),
                    details: .icon(accessories),
                    kind: .button(action: action))
                .accessibilityValue(isExpanded ? L10n.a11yStateExpanded : L10n.a11yStateCollapsed)
        }
        
        private var accessories: some View {
            HStack(spacing: 16) {
                if !isExpanded {
                    HStack(spacing: 4) {
                        StackedAvatarsView(overlap: 8,
                                           lineWidth: 2,
                                           shouldStackFromLast: true,
                                           avatars: otherAccounts.prefix(stackedAccountsLimit).map { account in
                                               .init(url: account.userProfile.avatarURL,
                                                     name: account.userProfile.displayName,
                                                     contentID: account.userID,
                                                     mediaProvider: account.mediaProvider)
                                           },
                                           avatarSize: .user(on: .settingsOtherAccountsStack),
                                           mediaProvider: nil)
                        
                        if otherAccounts.count > stackedAccountsLimit {
                            Text("+\(otherAccounts.count - stackedAccountsLimit)")
                                .font(.compound.bodySM)
                                .foregroundStyle(.compound.textPrimary)
                        }
                    }
                }
                
                CompoundIcon(\.chevronDown, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconPrimary)
                    .padding(2)
                    .background(.compound.bgCanvasDefault, in: .circle)
                    .overlay {
                        Circle()
                            .strokeBorder(.compound.borderInteractiveSecondary, lineWidth: 1)
                    }
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .accessibilityHidden(true)
        }
    }
}

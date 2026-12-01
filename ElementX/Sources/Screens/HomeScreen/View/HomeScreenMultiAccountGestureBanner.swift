//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct HomeScreenMultiAccountGestureBanner: View {
    let dismissAction: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 16) {
                Text(L10n.bannerSwipeAvatarTitle)
                    .font(.compound.bodyLGSemibold)
                    .foregroundColor(.compound.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                Button(action: dismissAction) {
                    CompoundIcon(\.close, size: .medium, relativeTo: .compound.bodyLGSemibold)
                        .foregroundColor(.compound.iconSecondary)
                }
            }
            
            Text(L10n.bannerSwipeAvatarContent)
                .font(.compound.bodyMD)
                .foregroundColor(.compound.textSecondary)
        }
        .padding(16)
        .background(Color.compound.bgSubtleSecondary)
        .cornerRadius(14)
        .padding(.horizontal, 16)
    }
}

struct HomeScreenMultiAccountGestureBanner_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        HomeScreenMultiAccountGestureBanner { }
    }
}

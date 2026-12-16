//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Marks an invisible chat (Hadron): a room held by its members' devices, which no server sees.
struct InvisibleBadge: View {
    let relativeTo: Font
    
    var body: some View {
        CompoundIcon(customImage: Asset.Images.invisible.swiftUIImage, size: .xSmall, relativeTo: relativeTo)
            .foregroundStyle(.compound.iconSecondary)
            .accessibilityLabel("Invisible chat")
    }
}

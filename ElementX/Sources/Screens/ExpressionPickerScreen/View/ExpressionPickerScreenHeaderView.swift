//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct ExpressionPickerScreenHeaderView: View {
    let title: String
    var subtitle: String?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.compound.bodyMD.bold())
                .foregroundColor(.compound.textPrimary)
            
            if let subtitle {
                Text(subtitle)
                    .font(.compound.bodySM)
                    .foregroundColor(.compound.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ExpressionPickerScreenHeaderView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        ExpressionPickerScreenHeaderView(title: "Title")
    }
}

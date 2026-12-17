//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct MultiAccountLimitScreen: View {
    let context: MultiAccountLimitScreenViewModel.Context
    
    var body: some View {
        FullscreenDialog(topPadding: UIConstants.startScreenBreakerScreenTopPadding) {
            TitleAndIcon(title: context.viewState.title,
                         subtitle: context.viewState.subtitle,
                         icon: \.errorSolid,
                         iconStyle: .alertSolid)
                .padding(.horizontal, 8)
        } bottomContent: {
            Button(L10n.actionOk) {
                context.send(viewAction: .done)
            }
            .buttonStyle(.compound(.primary))
            .accessibilityIdentifier(A11yIdentifiers.multiAccountLimitScreen.done)
        }
        .background()
        .backgroundStyle(.compound.bgCanvasDefault)
    }
}

// MARK: - Previews

struct MultiAccountLimitScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = MultiAccountLimitScreenViewModel(userSessionLimit: 5)
    static let multiAccountDisabledViewModel = MultiAccountLimitScreenViewModel(userSessionLimit: 1)
    
    static var previews: some View {
        MultiAccountLimitScreen(context: viewModel.context)
            .previewDisplayName("Default")
        
        MultiAccountLimitScreen(context: multiAccountDisabledViewModel.context)
            .previewDisplayName("Multi-account Disabled")
    }
}

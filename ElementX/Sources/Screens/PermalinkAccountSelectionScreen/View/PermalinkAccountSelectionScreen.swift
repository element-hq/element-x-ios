//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct PermalinkAccountSelectionScreen: View {
    @Bindable var context: PermalinkAccountSelectionScreenViewModel.Context
    
    var body: some View {
        FullscreenDialog(topPadding: UIConstants.titleTopPaddingToNavigationBar) {
            VStack(spacing: 32) {
                header
                accountPicker
            }
        } bottomContent: {
            Button(L10n.actionContinue) {
                context.send(viewAction: .confirm)
            }
            .buttonStyle(.compound(.primary))
            .accessibilityIdentifier(A11yIdentifiers.permalinkAccountSelectionScreen.continue)
        }
        .background()
        .backgroundStyle(.compound.bgSubtleSecondaryLevel0)
        .navigationTitle(L10n.commonChooseAccount)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
    }
    
    /// Like `TitleAndIcon`, but with the permalink's pill between the title and subtitle.
    private var header: some View {
        VStack(spacing: 16) {
            BigIcon(icon: \.userProfileSolid, style: .default)
            
            VStack(spacing: 8) {
                Text(L10n.screenSelectAccountPermalinkTitle)
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.compound.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                
                PillView(context: context.viewState.pillContext) { }
                
                if context.viewState.isRoomPermalink {
                    Text(L10n.screenSelectAccountPermalinkRoomSubtitle)
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.horizontal, 24)
    }
    
    private var accountPicker: some View {
        AccountPicker(currentAccount: context.viewState.selectedUserSession,
                      otherAccounts: context.viewState.otherUserSessions,
                      isExpanded: $context.isAccountPickerExpanded) { userID in
            withAnimation(.elementDefault) {
                context.send(viewAction: .selectUserSession(userID: userID))
            }
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            ToolbarButton(role: .close) {
                context.send(viewAction: .cancel)
            }
            .accessibilityIdentifier(A11yIdentifiers.permalinkAccountSelectionScreen.close)
        }
    }
}

// MARK: - Previews

struct PermalinkAccountSelectionScreen_Previews: PreviewProvider, TestablePreview {
    static let roomViewModel = makeViewModel(appRoute: .roomAlias("#foundation-and-empire:matrix.org"))
    static let eventViewModel = makeViewModel(appRoute: .event(eventID: "$event", roomID: "!room:matrix.org", via: []))
    static let userViewModel = makeViewModel(appRoute: .userProfile(userID: "@dan:matrix.org"))
    static let collapsedViewModel = makeViewModel(appRoute: .roomAlias("#foundation-and-empire:matrix.org"), isAccountPickerExpanded: false)
    
    static var previews: some View {
        ElementNavigationStack {
            PermalinkAccountSelectionScreen(context: roomViewModel.context)
        }
        .previewDisplayName("Room")
        
        ElementNavigationStack {
            PermalinkAccountSelectionScreen(context: eventViewModel.context)
        }
        .previewDisplayName("Event")
        
        ElementNavigationStack {
            PermalinkAccountSelectionScreen(context: userViewModel.context)
        }
        .previewDisplayName("User")
        
        ElementNavigationStack {
            PermalinkAccountSelectionScreen(context: collapsedViewModel.context)
        }
        .previewDisplayName("User sessions collapsed")
    }
    
    static func makeViewModel(appRoute: AppRoute, isAccountPickerExpanded: Bool = true) -> PermalinkAccountSelectionScreenViewModel {
        let viewModel = PermalinkAccountSelectionScreenViewModel(appRoute: appRoute,
                                                                 availableSessionsPublisher: .init([.mockDan, .mockBob, .mockErin]))
        viewModel.context.isAccountPickerExpanded = isAccountPickerExpanded
        
        return viewModel
    }
}

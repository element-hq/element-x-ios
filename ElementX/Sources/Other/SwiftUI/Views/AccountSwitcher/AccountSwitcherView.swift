//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// A card showing the chosen account with a collapsible list of the other accounts to choose instead.
struct AccountSwitcherView: View {
    let currentAccount: UserSessionDetails
    let otherAccounts: [UserSessionDetails]
    @Binding var isExpanded: Bool
    /// Called with the user ID of the account to choose instead.
    let selectAction: (String) -> Void
    
    @ScaledMetric private var otherAccountAvatarSize = Avatars.Size.user(on: .settingsOtherAccount).value
    
    var body: some View {
        VStack(spacing: 4) {
            currentAccountRow
                .background(.compound.bgCanvasDefaultLevel1)
                .clipShape(cardShape(isTop: true))
            
            VStack(spacing: 0) {
                SwitchAccountsRow(otherAccounts: otherAccounts, isExpanded: isExpanded) {
                    withAnimation {
                        isExpanded.toggle()
                    }
                }
                
                if isExpanded {
                    ForEach(otherAccounts, id: \.userID) { account in
                        separator(leadingInset: account.userID == otherAccounts.first?.userID ? 0 : otherAccountTextInset)
                        
                        OtherAccountRow(account: account) {
                            selectAction(account.userID)
                        }
                    }
                }
            }
            .background(.compound.bgCanvasDefaultLevel1)
            .clipShape(cardShape(isTop: false))
        }
        // List rows otherwise grow to fill the height they're offered outside of a list.
        .fixedSize(horizontal: false, vertical: true)
    }
    
    private var otherAccountTextInset: CGFloat {
        ListRowPadding.horizontal + otherAccountAvatarSize + ListRowPadding.labelIconSpacing
    }
    
    private var currentAccountRow: some View {
        let profile = currentAccount.userProfile
        
        return ListRow(kind: .custom {
            HStack(spacing: 12) {
                LoadableAvatarImage(url: profile.avatarURL,
                                    name: profile.displayName,
                                    contentID: profile.id,
                                    avatarSize: .user(on: .settings),
                                    mediaProvider: currentAccount.mediaProvider)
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
            }
            .padding(.horizontal, ListRowPadding.horizontal)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        })
    }
    
    private func separator(leadingInset: CGFloat) -> some View {
        ListRowColor.separatorTint
            .frame(height: 1)
            .padding(.leading, leadingInset)
    }
    
    /// The shape of the card's top or bottom part, rounded on the outer corners only.
    private func cardShape(isTop: Bool) -> AnyShape {
        if #available(iOS 26, *) {
            let rounded = Edge.Corner.Style.concentric(minimum: 26)
            return AnyShape(ConcentricRectangle(uniformTopCorners: isTop ? rounded : .fixed(0),
                                                uniformBottomCorners: isTop ? .fixed(0) : rounded))
        } else {
            let radius: CGFloat = 10
            return AnyShape(UnevenRoundedRectangle(topLeadingRadius: isTop ? radius : 0,
                                                   bottomLeadingRadius: isTop ? 0 : radius,
                                                   bottomTrailingRadius: isTop ? 0 : radius,
                                                   topTrailingRadius: isTop ? radius : 0))
        }
    }
}

// MARK: - Previews

struct AccountSwitcherView_Previews: PreviewProvider, TestablePreview {
    static let currentAccount = account(userID: "@alice:example.com", displayName: "Alice Liddell", status: .mockFocussing)
    static let twoOtherAccounts = [account(userID: "@bob:matrix.org", displayName: "Bob", unreadCount: 5, status: .mockHoliday),
                                   account(userID: "@charlie:element.io", unreadCount: 12)]
    static let fiveOtherAccounts = twoOtherAccounts + [account(userID: "@dan:matrix.org", displayName: "Dan"),
                                                       account(userID: "@eve:example.com", displayName: "Eve"),
                                                       account(userID: "@frank:example.org", displayName: "Frank")]
    
    static var previews: some View {
        card(otherAccounts: twoOtherAccounts, isExpanded: false)
            .previewDisplayName("Collapsed")
        
        card(otherAccounts: twoOtherAccounts, isExpanded: true)
            .previewDisplayName("Expanded")
        
        card(otherAccounts: fiveOtherAccounts, isExpanded: false)
            .previewDisplayName("Many accounts")
    }
    
    private static func card(otherAccounts: [UserSessionDetails], isExpanded: Bool) -> some View {
        AccountSwitcherView(currentAccount: currentAccount,
                            otherAccounts: otherAccounts,
                            isExpanded: .constant(isExpanded)) { _ in }
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(.compound.bgSubtleSecondaryLevel0)
    }
    
    private static func account(userID: String, displayName: String? = nil, unreadCount: Int = 0, status: UserStatus = .init()) -> UserSessionDetails {
        UserSessionDetails(userProfile: UserProfile(userID: userID, displayName: displayName, status: status),
                           unreadCount: unreadCount,
                           mediaProvider: MediaProviderMock(.init()))
    }
}

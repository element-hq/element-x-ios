//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// The chosen account with a collapsible list of the other accounts to choose instead.
struct AccountPicker: View {
    @Environment(\.pixelLength) private var pixelLength
    
    let currentAccount: UserSessionDetails
    let otherAccounts: [UserSessionDetails]
    @Binding var isExpanded: Bool
    /// Called with the user ID of the account to choose instead.
    let selectAction: (String) -> Void
    
    @ScaledMetric private var otherAccountAvatarSize = Avatars.Size.user(on: .settingsOtherAccount).value
    
    private let cornerRadius: CGFloat = Compound.supportsGlass ? 26 : 10
    
    var body: some View {
        VStack(spacing: 4) {
            CurrentAccountRow(profile: currentAccount.userProfile, mediaProvider: currentAccount.mediaProvider)
                .background(.compound.bgCanvasDefaultLevel1)
                .clipShape(.rect(topLeadingRadius: cornerRadius, topTrailingRadius: cornerRadius))
            
            VStack(spacing: 0) {
                HeaderRow(otherAccounts: otherAccounts, isExpanded: isExpanded) {
                    withAnimation {
                        isExpanded.toggle()
                    }
                }
                
                if isExpanded {
                    ForEach(otherAccounts, id: \.userID) { account in
                        separator(leadingInset: account.userID == otherAccounts.first?.userID ? 0 : otherAccountTextInset)
                        
                        AccountRow(account: account) {
                            selectAction(account.userID)
                        }
                        .accessibilityIdentifier(A11yIdentifiers.accountPicker.otherAccount(account.userID))
                    }
                }
            }
            .background(.compound.bgCanvasDefaultLevel1)
            .clipShape(.rect(bottomLeadingRadius: cornerRadius, bottomTrailingRadius: cornerRadius))
        }
        // List rows otherwise grow to fill the height they're offered outside of a list.
        .fixedSize(horizontal: false, vertical: true)
    }
    
    private var otherAccountTextInset: CGFloat {
        ListRowPadding.horizontal + otherAccountAvatarSize + ListRowPadding.labelIconSpacing
    }
    
    private func separator(leadingInset: CGFloat) -> some View {
        ListRowColor.separatorTint
            .frame(height: pixelLength)
            .padding(.leading, leadingInset)
    }
}

// MARK: - Previews

struct AccountPicker_Previews: PreviewProvider, TestablePreview {
    static let currentAccount = account(userID: "@alice:example.com", displayName: "Alice Liddell", status: .mockFocussing)
    static let twoOtherAccounts = [account(userID: "@bob:matrix.org", displayName: "Bob", unreadCount: 5, status: .mockHoliday),
                                   account(userID: "@charlie:element.io", unreadCount: 12)]
    static let fiveOtherAccounts = twoOtherAccounts + [account(userID: "@dan:matrix.org", displayName: "Dan"),
                                                       account(userID: "@eve:example.com", displayName: "Eve"),
                                                       account(userID: "@frank:example.org", displayName: "Frank")]
    
    static var previews: some View {
        picker(otherAccounts: twoOtherAccounts, isExpanded: false)
            .previewDisplayName("Collapsed")
        
        picker(otherAccounts: twoOtherAccounts, isExpanded: true)
            .previewDisplayName("Expanded")
        
        picker(otherAccounts: fiveOtherAccounts, isExpanded: false)
            .previewDisplayName("Many accounts")
    }
    
    private static func picker(otherAccounts: [UserSessionDetails], isExpanded: Bool) -> some View {
        AccountPicker(currentAccount: currentAccount,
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

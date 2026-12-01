//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// A card that announces something to the user with a title, message and
/// optional dismiss and action buttons.
struct AnnouncementView: View {
    private let title: String
    private let message: String
    private let primaryButton: ButtonDetails?
    private let secondaryButton: ButtonDetails?
    private let dismissAction: (() -> Void)?
    
    private var hasButtons: Bool {
        primaryButton != nil || secondaryButton != nil
    }
    
    init(title: String,
         message: String,
         primaryButton: ButtonDetails? = nil,
         secondaryButton: ButtonDetails? = nil,
         dismissAction: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.primaryButton = primaryButton
        self.secondaryButton = secondaryButton
        self.dismissAction = dismissAction
    }
    
    var body: some View {
        VStack(spacing: 16) {
            content
            
            if hasButtons {
                buttons
            }
        }
        .padding(16)
        .background(.compound.bgSubtleSecondary, in: .rect(cornerRadius: 14))
    }
    
    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 16) {
                Text(title)
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .padding(.vertical, 1) // Compensation for Figma line height.
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                if let dismissAction {
                    Button(action: dismissAction) {
                        CompoundIcon(\.close, size: .medium, relativeTo: .compound.bodyLGSemibold)
                            .foregroundStyle(.compound.iconSecondary)
                    }
                    .accessibilityLabel(L10n.actionClose)
                }
            }
            
            Text(message)
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textSecondary)
        }
    }
    
    private var buttons: some View {
        VStack(spacing: 16) {
            if let primaryButton {
                AnnouncementButton(details: primaryButton, kind: .primary)
            }
            
            if let secondaryButton {
                AnnouncementButton(details: secondaryButton, kind: .tertiary)
            }
        }
    }
}

extension AnnouncementView {
    /// Everything required to construct one of the `AnnouncementView`'s buttons.
    struct ButtonDetails {
        let title: String
        let accessibilityIdentifier: String?
        let action: () -> Void
        
        init(title: String, accessibilityIdentifier: String? = nil, action: @escaping () -> Void) {
            self.title = title
            self.accessibilityIdentifier = accessibilityIdentifier
            self.action = action
        }
    }
}

/// A full width button shown at the bottom of an `AnnouncementView`.
private struct AnnouncementButton: View {
    let details: AnnouncementView.ButtonDetails
    let kind: CompoundButtonStyle.Kind
    
    var body: some View {
        Button(action: details.action) {
            Text(details.title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.compound(kind, size: .medium))
        .accessibilityIdentifier(details.accessibilityIdentifier ?? "")
    }
}

// MARK: - Previews

struct AnnouncementView_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 16) {
            AnnouncementView(title: "Headline",
                             message: "Text description goes here.") { }
            
            AnnouncementView(title: "Headline",
                             message: "Text description goes here.",
                             primaryButton: .init(title: "Label") { }) { }
            
            AnnouncementView(title: "Headline",
                             message: "Text description goes here.",
                             primaryButton: .init(title: "Label") { },
                             secondaryButton: .init(title: "Label") { })
        }
        .padding(.horizontal, 16)
    }
}

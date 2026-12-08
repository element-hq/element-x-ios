//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct SettingsScreenUserStatusRow: View {
    enum Mode: Equatable {
        case pickStatusButton, customStatusInput(emoji: Character), showingStatus(UserStatus.Displayed)
        
        var isCustomStatusInput: Bool {
            switch self {
            case .customStatusInput: true
            default: false
            }
        }
    }
    
    let mode: Mode
    let action: (SettingsScreenViewAction.UserStatusAction) -> Void
    
    private let maxCustomTextLength = 30
    
    @State private var customText = ""
    @FocusState private var isCustomFieldFocused: Bool
    
    var body: some View {
        rowContent
            .onChange(of: mode.isCustomStatusInput) { _, newValue in
                guard newValue else { return }
                customText = ""
            }
    }
    
    @ViewBuilder
    var rowContent: some View {
        switch mode {
        case .pickStatusButton:
            ListRow(label: .default(title: L10n.screenSettingsUserStatusPlaceholder, icon: \.reaction),
                    kind: .button { action(.pickStatus) })
        case .customStatusInput(let emoji):
            ListRow(kind: .custom {
                HStack(alignment: .top, spacing: 12) {
                    Button { action(.pickCustomEmoji) } label: {
                        Text(String(emoji))
                            .font(.compound.headingSM)
                            .foregroundStyle(.compound.textPrimary)
                            .accessibilityLabel(L10n.a11yCustomEmoji)
                            .accessibilityValue(String(emoji))
                    }
                    .buttonStyle(EditEmojiButtonStyle())
                    
                    TextField(L10n.screenSettingsUserStatusCustomHint, text: $customText)
                        .textFieldStyle(.compound(.raised,
                                                  isCompact: true,
                                                  footerText: "\(customText.count)/\(maxCustomTextLength)"))
                        .focused($isCustomFieldFocused)
                        .onAppear(perform: focusCustomField)
                        .onChange(of: customText) { _, newValue in
                            if newValue.count > maxCustomTextLength {
                                customText = String(newValue.prefix(maxCustomTextLength))
                            }
                        }
                        .accessibilityLabel(L10n.screenSettingsUserStatusCustomHint)
                    
                    Button(action: customText.isEmpty ? { action(.cancel) } : saveCustomStatus) {
                        CompoundIcon(customText.isEmpty ? \.close : \.check)
                    }
                    .buttonStyle(SubmitButtonStyle(isTinted: !customText.isEmpty))
                    .accessibilityLabel(customText.isEmpty ? L10n.actionCancel : L10n.actionSave)
                }
                .padding(.horizontal, ListRowPadding.horizontal)
                .padding(.vertical, 8)
            })
        case .showingStatus(let status):
            ListRow(kind: .custom {
                HStack(spacing: ListRowPadding.labelIconSpacing) {
                    Button { action(.pickStatus) } label: {
                        HStack(spacing: ListRowPadding.labelIconSpacing) {
                            CompoundIcon(\.reaction)
                                .hidden()
                                .overlay {
                                    Text(String(status.emoji))
                                        .font(.compound.bodyLG)
                                        .foregroundStyle(.compound.textPrimary)
                                }
                            
                            Text(status.text)
                                .font(.compound.bodyLG)
                                .foregroundStyle(.compound.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.a11yStatus)
                    .accessibilityValue(Text(String(status.emoji)) + Text(status.text))
                    .buttonStyle(.plain)
                    
                    Button(L10n.actionClear) { action(.clear) }
                        .buttonStyle(.compound(.textLink))
                }
                .padding(ListRowPadding.insets)
            })
        }
    }
    
    private func focusCustomField() {
        guard !ProcessInfo.isRunningTests else { return }
        isCustomFieldFocused = true
    }
    
    private func saveCustomStatus() {
        guard case let .customStatusInput(emoji) = mode else { return }
        action(.set(.init(text: customText, emoji: emoji)))
    }
    
    struct EditEmojiButtonStyle: ButtonStyle {
        @Environment(\.colorScheme) private var colorScheme
        
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(6)
                .background {
                    ZStack {
                        Circle().fill(.compound.bgCanvasDefaultLevel1)
                        Circle().inset(by: 0.5).stroke(.compound.borderInteractiveSecondary)
                    }
                }
                .drawingGroup()
                .opacity(configuration.isPressed ? (colorScheme == .light ? 0.3 : 0.6) : 1)
        }
    }
    
    struct SubmitButtonStyle: ButtonStyle {
        let isTinted: Bool
        
        @Environment(\.colorScheme) private var colorScheme
        
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(isTinted ? .compound.iconOnSolidPrimary : .compound.iconPrimary)
                .padding(6)
                .background(backgroundColor(configuration: configuration), in: Circle())
                .opacity(opacity(configuration: configuration))
        }
        
        private func backgroundColor(configuration: Configuration) -> Color {
            guard isTinted else { return .clear }
            return configuration.isPressed ? .compound.bgAccentPressed : .compound.bgAccentRest
        }
        
        private func opacity(configuration: Configuration) -> Double {
            guard !isTinted, configuration.isPressed else { return 1 }
            return colorScheme == .light ? 0.3 : 0.6
        }
    }
}

struct SettingsScreenUserStatusRow_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        Form {
            Section {
                SettingsScreenUserStatusRow(mode: .pickStatusButton) { _ in }
            }
            
            Section {
                SettingsScreenUserStatusRow(mode: .customStatusInput(emoji: "😄")) { _ in }
            }
            
            Section {
                SettingsScreenUserStatusRow(mode: .showingStatus(.userSet(.init(text: "Away", emoji: "🌴")))) { _ in }
            }
            
            Section {
                SettingsScreenUserStatusRow(mode: .showingStatus(.inCall(.init(joinedDate: nil)))) { _ in }
            }
        }
        .compoundList()
    }
}

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// A text field that enables secure entry of a numerical PIN code.
/// The view itself handles validation and the base text field type.
struct PINTextField: View {
    @Binding var pinCode: String
    var isSecure = false
    var maxLength = 4
    /// Whether the digits are raised above a subtle background, rather than sitting on the default canvas.
    var isRaised = false
    
    var body: some View {
        textField
            .textFieldStyle(PINTextFieldStyle(pinCode: pinCode, isSecure: isSecure, maxLength: maxLength, isRaised: isRaised))
            .keyboardType(.numberPad)
            // Keep the label persistent: the field's title behaves as a placeholder and is only announced while empty.
            .accessibilityLabel(L10n.a11yPinField)
            .accessibilityIdentifier(A11yIdentifiers.appLockSetupPINScreen.textField)
            .onChange(of: pinCode) { _, newValue in
                let sanitized = sanitize(newValue)
                if sanitized != newValue {
                    MXLog.warning("PIN code input sanitized.")
                    pinCode = sanitized
                }
            }
    }
    
    @ViewBuilder
    var textField: some View {
        if isSecure {
            SecureField(L10n.a11yPinField, text: $pinCode)
        } else {
            TextField(L10n.a11yPinField, text: $pinCode)
        }
    }
    
    func sanitize(_ pinCode: String) -> String {
        var sanitized = pinCode
        if sanitized.count > maxLength {
            sanitized = String(pinCode.prefix(maxLength))
        }
        return sanitized.filter(\.isNumber)
    }
}

/// A text field style for displaying individual digits of a PIN code.
private struct PINTextFieldStyle: TextFieldStyle {
    @FocusState private var isFocussed
    let pinCode: String
    let isSecure: Bool
    let maxLength: Int
    let isRaised: Bool
    
    /// The digit that shows the keyboard focus: the next one to enter, or the last one once they're all entered.
    private var focusedIndex: Int {
        min(pinCode.count, maxLength - 1)
    }
    
    // periphery:ignore - called by SwiftUI via the TextFieldStyle protocol
    func _body(configuration: TextField<_Label>) -> some View {
        HStack(spacing: 12) {
            ForEach(0..<maxLength, id: \.self) { index in
                PINDigitField(digit: digit(index), isRaised: isRaised, isFocused: isFocussed && index == focusedIndex)
            }
        }
        .overlay {
            configuration
                .focused($isFocussed)
                // Textfield isn't accessible for UI tests otherwise
                .opacity(0.01)
        }
        .onTapGesture { isFocussed = true }
    }
    
    func digit(_ index: Int) -> Character? {
        guard pinCode.count > index else { return nil }
        let stringIndex = pinCode.index(pinCode.startIndex, offsetBy: index)
        return isSecure ? "●" : pinCode[stringIndex]
    }
}

/// A single digit shown within the text field style.
struct PINDigitField: View {
    @Environment(\.isEnabled) private var isEnabled
    
    let digit: Character?
    let isRaised: Bool
    let isFocused: Bool
    
    private var borderColor: Color {
        guard isEnabled else { return .clear }
        return isFocused ? .compound.borderInteractivePrimary : .compound.borderInteractiveSecondary
    }
    
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        
        // An empty field lays out a hidden digit, so that the caret shows where the digit will start.
        Text(String(digit ?? "0"))
            .font(.compound.bodyLGSemibold)
            .foregroundStyle(.compound.textPrimary)
            .opacity(digit == nil ? 0 : 1)
            .accessibilityHidden(digit == nil)
            .overlay(alignment: digit == nil ? .leading : .trailing) {
                if isFocused {
                    PINCaret()
                        .padding(.leading, digit == nil ? 0 : 1)
                        // The zero width keeps the caret beside the digit's edge instead of on top of it.
                        .frame(width: 0, alignment: .leading)
                }
            }
            .frame(width: 44, height: 44)
            .background(isRaised ? Color.compound.bgCanvasDefault : .compound.bgSubtleSecondary, in: shape)
            .overlay { shape.strokeBorder(borderColor) }
    }
}

/// The blinking caret shown in the focused digit of the text field style.
private struct PINCaret: View {
    @State private var isBlinkedOut = false
    
    var body: some View {
        Capsule()
            .fill(Color.compound.borderAccentPrimary)
            .frame(width: 2, height: 24)
            .opacity(isBlinkedOut ? 0 : 1)
            .onAppear {
                guard !ProcessInfo.isRunningTests, !AccessibilitySettings.prefersNonBlinkingTextInsertionIndicator else { return }
                withAnimation(.easeInOut(duration: 0.5).repeatForever()) { isBlinkedOut = true }
            }
    }
}

struct PINTextField_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 8) {
            PreviewWrapper(pinCode: "", isSecure: false)
            PreviewWrapper(pinCode: "12", isSecure: false)
            PreviewWrapper(pinCode: "1234", isSecure: false)
                .padding(.bottom)
            
            PreviewWrapper(pinCode: "", isSecure: true)
            PreviewWrapper(pinCode: "12", isSecure: true)
            PreviewWrapper(pinCode: "1234", isSecure: true)
                .padding(.bottom)
            
            PreviewWrapper(pinCode: "123456", isSecure: false, maxLength: 6)
                .disabled(true)
            PreviewWrapper(pinCode: "12", isSecure: false, maxLength: 2)
                .padding(.bottom)
            
            // The text field can't be focused in a preview, so show the focused digits directly.
            HStack(spacing: 12) {
                PINDigitField(digit: nil, isRaised: false, isFocused: true)
                PINDigitField(digit: "4", isRaised: false, isFocused: true)
            }
        }
    }
    
    struct PreviewWrapper: View {
        @State var pinCode = ""
        let isSecure: Bool
        var maxLength = 4
        
        var body: some View {
            PINTextField(pinCode: $pinCode, isSecure: isSecure, maxLength: maxLength)
        }
    }
}

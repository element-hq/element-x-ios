//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

nonisolated extension AttributedString {
    /// faster than doing `String(characters)`: https://forums.swift.org/t/attributedstring-to-string/61667
    var string: String {
        String(characters[...])
    }
    
    var formattedComponents: [AttributedStringBuilderComponent] {
        var components = [AttributedStringBuilderComponent]()
        
        for run in runs[\.blockquote, \.codeBlock, \.details, \.table] {
            let isBlockquote = run.0 != nil
            let isCodeBlock = run.1 != nil
            let details = run.2
            let table = run.3
            var attributedString = AttributedString(self[run.4])
            
            // Remove trailing new lines if any
            if attributedString.characters.last?.isNewline ?? false,
               let range = attributedString.range(of: "\n", options: .backwards, locale: nil) {
                attributedString.removeSubrange(range)
            }
            
            let componentType: AttributedStringBuilderComponent.ComponentType = switch (details, isBlockquote, isCodeBlock, table) {
            case (.some(let summary), _, _, _):
                .details(summary: summary)
            case (_, true, _, _):
                .blockquote
            case (_, false, true, _):
                .codeBlock
            case (_, false, false, .some(let table)):
                .table(cells: AttributedStringBuilderComponent.TableCell.cells(of: table, in: attributedString))
            case (_, false, false, .none):
                .plainText
            }
            
            // Hash attributes as well as characters so formatting-only edits change the ID and refresh the view.
            components.append(AttributedStringBuilderComponent(id: String(attributedString.hashValue),
                                                               attributedString: attributedString,
                                                               type: componentType))
        }
        
        return components
    }
    
    /// `Text` ignores UIKit attributes, so this converts the ones that the builder sets. Fonts become
    /// presentation intents so the view's Compound font and Dynamic Type still apply.
    fileprivate var convertedForText: AttributedString {
        var text = self
        
        for run in runs {
            if let font = run.uiKit.font {
                let traits = font.fontDescriptor.symbolicTraits
                var intent = InlinePresentationIntent()
                if traits.contains(.traitBold) {
                    intent.insert(.stronglyEmphasized)
                }
                if traits.contains(.traitItalic) {
                    intent.insert(.emphasized)
                }
                if traits.contains(.traitMonoSpace) {
                    intent.insert(.code)
                }
                text[run.range].inlinePresentationIntent = intent.isEmpty ? nil : intent
                text[run.range].uiKit.font = nil
                // Superscript and subscript need their smaller font.
                if let baselineOffset = run.uiKit.baselineOffset {
                    text[run.range].swiftUI.font = .system(size: font.pointSize)
                    text[run.range].swiftUI.baselineOffset = baselineOffset
                }
            }
            if let backgroundColor = run.uiKit.backgroundColor {
                text[run.range].swiftUI.backgroundColor = Color(uiColor: backgroundColor)
            }
            if let underlineStyle = run.uiKit.underlineStyle {
                text[run.range].swiftUI.underlineStyle = Text.LineStyle(nsUnderlineStyle: underlineStyle)
            }
            if let strikethroughStyle = run.uiKit.strikethroughStyle {
                text[run.range].swiftUI.strikethroughStyle = Text.LineStyle(nsUnderlineStyle: strikethroughStyle)
            }
        }
        
        return text
    }
    
    /// Replaces the specified placeholder with the supplied attributed string.
    /// - Parameters:
    ///   - placeholder: The text in the string that will be replaced. Make sure this is unique within the string.
    ///   - attributedString: The text for the link that will be substituted into the placeholder.
    mutating func replace(_ placeholder: String, with replacement: AttributedString) {
        guard let range = range(of: placeholder) else {
            MXLog.failure("Failed to find the placeholder to be replaced.")
            return
        }
        
        // Replace the placeholder.
        replaceSubrange(range, with: replacement)
    }
    
    /// Returns a new attributed string, created by replacing any hard coded `UIFont` with
    /// a simple presentation intent. This allows simple formatting to respond to Dynamic Type.
    ///
    /// Currently only supports regular and bold weights.
    func replacingFontWithPresentationIntent() -> AttributedString {
        var newValue = self
        for run in newValue.runs {
            guard let font = run.uiKit.font else { continue }
            newValue[run.range].inlinePresentationIntent = font.fontDescriptor.symbolicTraits.contains(.traitBold) ? .stronglyEmphasized : nil
            newValue[run.range].uiKit.font = nil
        }
        return newValue
    }
    
    /// Makes the entire string bold by setting the presentation intent to strongly emphasized.
    ///
    /// In practice, this is rendered as semibold for smaller font sizes and just so happens to nicely
    /// line up with the semibold → bold font switch used by compound.
    mutating func bold() {
        self[startIndex..<endIndex].inlinePresentationIntent = .stronglyEmphasized
    }
}

nonisolated extension AttributedStringBuilderComponent.TableCell {
    /// The cells of a table in reading order, converted for rendering with `Text`.
    static func cells(of table: TableAttribute.Value, in attributedString: AttributedString) -> [Self] {
        var cells = table.emptyCells.map { Self(position: $0, text: AttributedString()) }
        
        for run in attributedString.runs[\.tableCell] {
            guard let position = run.0 else { continue }
            cells.append(Self(position: position, text: AttributedString(attributedString[run.1]).convertedForText))
        }
        
        return cells.sorted { ($0.position.row, $0.position.column) < ($1.position.row, $1.position.column) }
    }
}

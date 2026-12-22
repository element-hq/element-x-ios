//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct FormattedBodyText: View {
    private let attributedString: AttributedString
    private let trailingReservedSize: CGSize
    private let boostFontSize: Bool
    
    private let defaultAttributesContainer: AttributeContainer = {
        var container = AttributeContainer()
        // Equivalent to compound's bodyLG
        container.font = UIFont.preferredFont(forTextStyle: .body)
        container.foregroundColor = UIColor.compound.textPrimary
        return container
    }()
    
    private var attributedComponents: [AttributedStringBuilderComponent] {
        var adjustedAttributedString = attributedString
        
        // Required to allow the underlying TextView to use  body font when no font is specified in the AttributedString.
        adjustedAttributedString.mergeAttributes(defaultAttributesContainer, mergePolicy: .keepCurrent)
        
        let string = String(attributedString.characters)
        
        if boostFontSize, let range = adjustedAttributedString.range(of: string) {
            adjustedAttributedString[range].font = UIFont.systemFont(ofSize: 48.0)
        }
        
        return adjustedAttributedString.formattedComponents
    }
    
    init(attributedString: AttributedString,
         trailingReservedSize: CGSize = .zero,
         boostFontSize: Bool = false) {
        self.attributedString = attributedString
        self.trailingReservedSize = trailingReservedSize
        self.boostFontSize = boostFontSize
    }
    
    init(text: String, trailingReservedSize: CGSize = .zero, boostFontSize: Bool = false) {
        self.init(attributedString: AttributedString(text),
                  trailingReservedSize: trailingReservedSize,
                  boostFontSize: boostFontSize)
    }
    
    /// Details components contain a control that VoiceOver needs to reach, so their children can't be merged away.
    private var containsDetails: Bool {
        attributedString.runs[\.details].contains { $0.0 != nil }
    }
    
    var body: some View {
        layout
            .tint(.compound.textLinkExternal)
            .accessibilityElement(children: containsDetails ? .contain : .ignore)
            .accessibilityLabel(Text(attributedString))
    }
    
    /// The attributed components laid out for the bubbles timeline style.
    var layout: some View {
        // The trailing reserved area must only be applied to the last plain text
        // component so that the bubble's natural size accommodates the overlaid
        // timestamp, and TextKit decides whether to keep the timestamp on the last
        // line or push it to a new one.
        var components = attributedComponents
        // When the body ends in a block component (blockquote/codeBlock) the overlaid
        // timestamp would land on top of it, so append an empty trailing plain-text
        // component that exists solely to reserve space for the timestamp underneath.
        if trailingReservedSize != .zero, let last = components.last, last.type != .plainText {
            components.append(AttributedStringBuilderComponent(id: "",
                                                               attributedString: AttributedString(),
                                                               type: .plainText))
        }
        let lastPlainTextIndex = components.lastIndex { $0.type == .plainText }
        
        return TimelineBubbleLayout(spacing: 8) {
            // The `ForEach` needs to iterate over the id of the element to allow
            // SwiftUI animations to work properly ater any edit.
            ForEach(Array(components.enumerated()), id: \.element.id) { index, component in
                switch component.type {
                case .blockquote:
                    BlockquoteView(attributedString: component.attributedString, mode: .rendering)
                        .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))
                case .codeBlock:
                    CodeBlockView(attributedString: component.attributedString, mode: .rendering)
                        .timelineBubbleLayoutSize(.bubbleWidth(mode: .rendering))
                        .contextMenu {
                            Button(L10n.actionCopy) {
                                UIPasteboard.general.string = component.attributedString.string
                            }
                        }
                case .table(let cells):
                    TableView(cells: cells)
                        .padding(.horizontal, 4)
                        .timelineBubbleLayoutSize(.natural)
                case .details(let summary):
                    DetailsView(summary: summary, attributedString: component.attributedString)
                        .padding(.horizontal, 4)
                        .timelineBubbleLayoutSize(.natural)
                case .plainText:
                    MessageText(attributedString: component.attributedString,
                                trailingReservedSize: index == lastPlainTextIndex ? trailingReservedSize : .zero)
                        .padding(.horizontal, 4)
                        .fixedSize(horizontal: false, vertical: true)
                        .timelineBubbleLayoutSize(.natural)
                }
            }
            
            // Make a second iteration through the components adding naturally sized versions of the
            // block quotes and code blocks which are used for layout calculations but won't be rendered.
            ForEach(components) { component in
                switch component.type {
                case .blockquote:
                    BlockquoteView(attributedString: component.attributedString, mode: .layout)
                        .timelineBubbleLayoutSize(.bubbleWidth(mode: .layout))
                        .hidden()
                case .codeBlock:
                    CodeBlockView(attributedString: component.attributedString, mode: .layout)
                        .timelineBubbleLayoutSize(.bubbleWidth(mode: .layout))
                        .hidden()
                case .details, .plainText, .table:
                    EmptyView()
                }
            }
        }
    }
    
    // MARK: - Component Views
    
    /// The view used to render a blockquote component. It can be configured in one of 2 modes:
    /// - `.layout`: The view is given it's natural size to be used for layout calculations.
    /// - `.rendering`: The view has a greedy width that, in combination with the custom layout,
    /// will fill any available space, whilst remaining constrained by the bubble's calculated width.
    struct BlockquoteView: View {
        let attributedString: AttributedString
        let mode: TimelineBubbleLayout.Size.BubbleWidthMode
        
        var body: some View {
            MessageText(attributedString: attributedString.mergingAttributes(blockquoteAttributes))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: mode == .rendering ? .infinity : nil, alignment: .leading)
                .padding(.leading, 12.0)
                .overlay(alignment: .leading) {
                    // Use an overlay here so that the rectangle's infinite height doesn't take priority
                    if mode == .rendering {
                        Capsule()
                            .frame(width: 2.0)
                            .padding(.leading, 5.0)
                            .foregroundColor(.compound.textSecondary)
                            .padding(.vertical, 2)
                    }
                }
        }
        
        private var blockquoteAttributes: AttributeContainer {
            // The paragraph style removes the block style paragraph that the parser adds by default
            // Set directly in the constructor to avoid `Conformance to 'Sendable'` warnings
            var container = AttributeContainer([.paragraphStyle: NSParagraphStyle.default])
            // Sadly setting SwiftUI fonts do not work so we would need UIFont equivalents for compound, this one is bodyMD
            container.font = UIFont.preferredFont(forTextStyle: .subheadline)
            container.foregroundColor = UIColor.compound.textSecondary
            
            return container
        }
    }
    
    /// The view used to render a `<details>` component, collapsing its content behind its `<summary>`.
    private struct DetailsView: View {
        let summary: String
        let attributedString: AttributedString
        
        @State private var isExpanded = false
        
        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Button { isExpanded.toggle() } label: {
                    HStack(alignment: .center, spacing: 4) {
                        CompoundIcon(\.chevronRight, size: .xSmall, relativeTo: .compound.bodyLG)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        Text(summary)
                    }
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
                }
                .buttonStyle(.plain)
                
                if isExpanded {
                    MessageText(attributedString: attributedString)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    
    /// The view used to render a code block component. It can be configured in one of 2 modes:
    /// - `.layout`: The view is given it's natural size to be used for layout calculations.
    /// - `.rendering`: The view has a greedy width that, in combination with the custom layout,
    /// will fill any available space, whilst remaining constrained by the bubble's calculated width.
    private struct CodeBlockView: View {
        let attributedString: AttributedString
        let mode: TimelineBubbleLayout.Size.BubbleWidthMode
        
        @State private var maxWidth: CGFloat = .zero
        
        var body: some View {
            ScrollView(.horizontal) {
                MessageText(attributedString: attributedString)
                    .padding([.horizontal, .top], 4)
                    .padding(.bottom, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { maxWidth = $0 }
            }
            .frame(maxWidth: mode == .layout ? maxWidth : nil)
            .background(.compound._bgCodeBlock)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicatorsFlash(onAppear: true)
            .padding(.horizontal, 4)
        }
    }
    
    /// The view used to render a table component. Like a browser, the columns shrink to fit their content, wrapping
    /// it when there isn't enough space, and the table only scrolls horizontally when even that isn't enough.
    private struct TableView: View {
        let cells: [AttributedStringBuilderComponent.TableCell]
        
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        @Environment(\.legibilityWeight) private var legibilityWeight
        
        var body: some View {
            // Measured once here as both layouts below need them.
            let minimumWidths = cells.map { minimumWidth(of: $0.text) }
            
            // Before letting the table scroll at its narrowest width, try a layout pass constrained by the current width.
            ViewThatFits(in: .horizontal) {
                TableGridView(cells: cells, minimumWidths: minimumWidths)
                
                ScrollView(.horizontal) {
                    TableGridView(cells: cells, minimumWidths: minimumWidths)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .scrollIndicatorsFlash(onAppear: true)
            }
        }
        
        /// The width of the widest segment of the text that can't be wrapped, measured with the same
        /// line breaking rules that `Text` uses. Narrower than this and `Text` would break up words.
        private func minimumWidth(of text: AttributedString) -> CGFloat {
            let traitCollection = UITraitCollection { traits in
                traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                traits.legibilityWeight = legibilityWeight == .bold ? .bold : .regular
            }
            // Matches Compound's bodyMD.
            let baseFont = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traitCollection)
            
            var text = text
            for (intent, range) in text.runs[\.inlinePresentationIntent] {
                text[range].uiKit.font = baseFont.withInlinePresentationIntent(intent)
            }
            let string = NSAttributedString(text)
            
            let tokenizer = CFStringTokenizerCreate(nil, string.string as CFString, CFRange(location: 0, length: string.length), kCFStringTokenizerUnitLineBreak, nil)
            var width: CGFloat = 0
            while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
                let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
                let segment = string.attributedSubstring(from: NSRange(location: range.location, length: range.length))
                // Trailing whitespace hangs off the end of a wrapped line so doesn't need to fit.
                let trimmedLength = segment.string.lastIndex { !$0.isWhitespace }.map { segment.string[...$0].utf16.count } ?? 0
                width = max(width, segment.attributedSubstring(from: NSRange(location: 0, length: trimmedLength)).size().width)
            }
            
            // Rounded up with a point to spare as measuring with UIKit may not exactly match `Text`.
            return width.rounded(.up) + 1
        }
    }
    
    /// The cells of a table laid out in a grid, with borders between them.
    private struct TableGridView: View {
        let cells: [AttributedStringBuilderComponent.TableCell]
        let minimumWidths: [CGFloat]
        
        var body: some View {
            // The spacing lets the background show through as the cell borders.
            TableLayout(spacing: 1) {
                ForEach(cells.indices, id: \.self) { index in
                    let position = cells[index].position
                    TableCellView(text: cells[index].text, isStriped: !position.row.isMultiple(of: 2), minimumWidth: minimumWidths[index])
                        .tableLayoutCellPosition(row: position.row, column: position.column, rowSpan: position.rowSpan, columnSpan: position.columnSpan)
                }
            }
            .padding(1)
            .background(.compound.borderInteractiveSecondary)
        }
    }
    
    /// A single table cell, striped on alternate rows.
    private struct TableCellView: View {
        let text: AttributedString
        let isStriped: Bool
        /// The width of the text's widest segment that can't be wrapped.
        let minimumWidth: CGFloat
        
        private let horizontalPadding: CGFloat = 8
        
        var body: some View {
            Text(text)
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textPrimary)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(isStriped ? Color.compound.bgSubtleSecondary : .compound.bgCanvasDefault)
                .tableLayoutMinimumCellWidth(minimumWidth + 2 * horizontalPadding)
        }
    }
}

private extension UIFont {
    /// This font with the bold, italic and code styles of the given intent applied.
    func withInlinePresentationIntent(_ intent: InlinePresentationIntent?) -> UIFont {
        guard let intent else { return self }
        
        var descriptor = fontDescriptor
        if intent.contains(.code) {
            descriptor = descriptor.withDesign(.monospaced) ?? descriptor
        }
        
        var traits = descriptor.symbolicTraits
        if intent.contains(.stronglyEmphasized) {
            traits.insert(.traitBold)
        }
        if intent.contains(.emphasized) {
            traits.insert(.traitItalic)
        }
        descriptor = descriptor.withSymbolicTraits(traits) ?? descriptor
        
        return UIFont(descriptor: descriptor, size: 0)
    }
}

// MARK: - Previews

struct FormattedBodyText_Previews: PreviewProvider, TestablePreview {
    static let attributedStringBuilder = AttributedStringBuilder(cacheKey: "FormattedBodyText", mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
    static var previews: some View {
        htmlFixtures
        
        basicText
            .previewLayout(.sizeThatFits)
            .previewDisplayName("basicText")
        
        singleColumnComponents
            .previewLayout(.sizeThatFits)
            .previewDisplayName("singleColumnComponents")
    }
    
    static var basicText: some View {
        VStack(alignment: .leading, spacing: 4.0) {
            FormattedBodyText(attributedString: AttributedString("Some plain text wrapped in an AttributedString."))
                .bubbleBackground()
            
            FormattedBodyText(text: "Some plain text that's not an attributed component.")
                .bubbleBackground()
            
            FormattedBodyText(text: "❤️", boostFontSize: true)
                .bubbleBackground()
        }
        .padding()
    }
    
    /// A preview to help ensure that none of the component types we support result
    /// in a bubble's width becoming wider than the natural width of its contents.
    @ViewBuilder
    static var singleColumnComponents: some View {
        let html = """
        <blockquote>A</blockquote>
        <pre><code>B</code></pre>
        <p>C</p>
        <details><summary>D</summary><p>E</p></details>
        <table><tr><td>F</td></tr></table>
        """
        
        if let attributedString = attributedStringBuilder.fromHTML(html) {
            FormattedBodyText(attributedString: attributedString)
                .bubbleBackground()
                .padding(4.0)
        }
    }
    
    @ViewBuilder
    static var htmlFixtures: some View {
        let htmlFixtures = HTMLFixtures.allCases
        
        ForEach(htmlFixtures, id: \.rawValue) { htmlFixture in
            HStack(alignment: .top, spacing: 0) {
                let htmlString = htmlFixture.rawValue
                Text(htmlString)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .padding(4.0)
                
                Divider()
                    .background(.black)
                
                if let attributedString = attributedStringBuilder.fromHTML(htmlString) {
                    FormattedBodyText(attributedString: attributedString)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .bubbleBackground()
                        .padding(4.0)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .border(.black)
            .padding()
            .previewLayout(.sizeThatFits)
            .previewDisplayName("\(htmlFixture)")
        }
    }
}

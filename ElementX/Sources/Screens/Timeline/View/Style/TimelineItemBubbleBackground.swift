//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

extension View {
    /// - Parameters:
    ///   - isOutgoing: rounds the corners according to the side it shows on, defaults to true
    ///   - insets: defaults to what we use for file timeline items, text uses custom values
    ///   - color: self explanatory, defaults to subtle secondary
    ///   - borderColor: an optional colour for a border around the bubble
    func bubbleBackground(isOutgoing: Bool = true,
                          insets: EdgeInsets = .init(top: 8, leading: 12, bottom: 8, trailing: 12),
                          color: @autoclosure @MainActor () -> Color? = .compound.bgSubtleSecondary,
                          borderColor: @autoclosure @MainActor () -> Color? = nil) -> some View {
        modifier(TimelineItemBubbleBackgroundModifier(isOutgoing: isOutgoing,
                                                      insets: insets,
                                                      color: color(),
                                                      borderColor: borderColor()))
    }
}

private struct TimelineItemBubbleBackgroundModifier: ViewModifier {
    @Environment(\.timelineGroupStyle) private var timelineGroupStyle
    
    let isOutgoing: Bool
    let insets: EdgeInsets
    var color: Color?
    var borderColor: Color?
    
    func body(content: Content) -> some View {
        content
            .padding(insets)
            .background(color)
            .clipShape(bubbleShape)
            .overlay {
                if let borderColor {
                    bubbleShape
                        .stroke(borderColor)
                }
            }
    }
    
    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: cornerRadii, style: .circular)
    }
    
    private var cornerRadii: RectangleCornerRadii {
        let radius: CGFloat = 12
        
        switch timelineGroupStyle {
        case .single:
            return .init(topLeading: radius, bottomLeading: radius, bottomTrailing: radius, topTrailing: radius)
        case .first:
            if isOutgoing {
                return .init(topLeading: radius, bottomLeading: radius, topTrailing: radius)
            } else {
                return .init(topLeading: radius, bottomTrailing: radius, topTrailing: radius)
            }
        case .middle:
            return isOutgoing ? .init(topLeading: radius, bottomLeading: radius) : .init(bottomTrailing: radius, topTrailing: radius)
        case .last:
            if isOutgoing {
                return .init(topLeading: radius, bottomLeading: radius, bottomTrailing: radius)
            } else {
                return .init(bottomLeading: radius, bottomTrailing: radius, topTrailing: radius)
            }
        }
    }
}

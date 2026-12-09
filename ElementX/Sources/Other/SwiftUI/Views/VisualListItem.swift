//
// Copyright 2025 Element Creations Ltd.
// Copyright 2021-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Represents the position of a checkmark item in a list.
enum ListPosition {
    case single, top, middle, bottom
    
    /// The corner radii for this position, rounding only the outer corners of the list with the given radius.
    func cornerRadii(radius: CGFloat) -> RectangleCornerRadii {
        switch self {
        case .single:
            return .init(topLeading: radius, bottomLeading: radius, bottomTrailing: radius, topTrailing: radius)
        case .top:
            return .init(topLeading: radius, topTrailing: radius)
        case .middle:
            return .init()
        case .bottom:
            return .init(bottomLeading: radius, bottomTrailing: radius)
        }
    }
}

struct VisualListItem<Icon: View>: View {
    let title: String
    let position: ListPosition
    let iconContent: () -> Icon
    
    var body: some View {
        Label { Text(title) } icon: {
            iconContent()
        }
        .labelStyle(VisualListItemLabelStyle())
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.compound.bgSubtleSecondary, in: UnevenRoundedRectangle(cornerRadii: position.cornerRadii(radius: 14), style: .circular))
    }
}

private struct VisualListItemLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .top, spacing: 12) {
            configuration.icon
            configuration.title
        }
        .font(.compound.bodyMDSemibold)
        .foregroundColor(.compound.textPrimary)
    }
}

// MARK: - Previews

struct VisualListItem_Previews: PreviewProvider, TestablePreview {
    static let strings = AnalyticsPromptScreenStrings(termsURL: AppSettings.volatile().analyticsTermsURL)
    
    static var testImage1: some View {
        Image(systemName: "circle")
    }
    
    static var testImage2: some View {
        Image(systemName: "square")
    }
    
    static var previews: some View {
        VStack(alignment: .leading, spacing: 4) {
            VisualListItem(title: strings.point1, position: .top) {
                testImage1
            }
            VisualListItem(title: strings.point2, position: .middle) {
                testImage2
            }
            VisualListItem(title: "This is a short string.", position: .middle) {
                testImage1
            }
            VisualListItem(title: "This is a very long string that will be used to test the layout over multiple lines of text to ensure everything is correct.",
                           position: .bottom) {
                testImage2
            }
        }
        .padding()
    }
}

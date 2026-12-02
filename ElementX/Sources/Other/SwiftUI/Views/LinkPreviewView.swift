//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// A card previewing a link, showing a spinner while its metadata is `nil`.
struct LinkPreviewView: View {
    let url: URL
    let metadata: LinkMetadata?
    
    var body: some View {
        VStack(spacing: 0) {
            if let image = metadata?.image {
                // Tall images are cropped to a square.
                Color.clear
                    .aspectRatio(max(image.size.width / image.size.height, 1), contentMode: .fit)
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipped()
            }
            
            HStack(spacing: 12) {
                if metadata?.image == nil, let icon = metadata?.icon {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    if let title = metadata?.title {
                        Text(title)
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(.compound.textPrimary)
                            .lineLimit(2)
                    }
                    
                    Text(url.host() ?? url.absoluteString)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                if metadata == nil {
                    ProgressView()
                }
            }
            .padding(12)
        }
        .background(.compound.bgCanvasDefault)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

struct LinkPreviewView_Previews: PreviewProvider, TestablePreview {
    static let url: URL = "https://www.lunch.club"
    static let image = Bundle.main.url(forResource: "preview_avatar_room", withExtension: "jpg").flatMap { UIImage(contentsOfFile: $0.path()) }
    
    static var previews: some View {
        VStack(spacing: 16) {
            LinkPreviewView(url: url, metadata: .init(title: "Lunch club", image: image))
            LinkPreviewView(url: url, metadata: .init(title: "Lunch club", image: nil, icon: image))
            LinkPreviewView(url: url, metadata: .init(title: nil, image: nil))
            LinkPreviewView(url: url, metadata: nil)
        }
        .frame(width: TimelineMediaFrame.maxLinkPreviewWidth)
        .padding()
        .background(.compound.bgSubtleSecondary)
        .previewLayout(.sizeThatFits)
    }
}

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
        VStack(alignment: .leading, spacing: 8) {
            if let image = metadata?.image {
                Color.clear
                    // Keeps the image's own shape, only cropping tall images to a square.
                    .aspectRatio(max(image.size.width / image.size.height, 1), contentMode: .fit)
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipped()
                    .overlay(alignment: .bottomLeading) { icon.padding(8) }
            }
            
            HStack(spacing: 8) {
                if metadata?.image == nil {
                    icon
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(metadata?.siteName ?? url.host() ?? url.absoluteString)
                        .font(.compound.bodyXSSemibold)
                        .foregroundStyle(.compound.textSecondary)
                        .lineLimit(1)
                    
                    if let title = metadata?.title {
                        Text(title)
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(.compound.textPrimary)
                            .lineLimit(2)
                    }
                    
                    if let description = metadata?.description {
                        Text(description)
                            .font(.compound.bodyXS)
                            .foregroundStyle(.compound.textSecondary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                if metadata == nil {
                    ProgressView()
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, metadata?.image == nil ? 8 : 0)
        }
        .padding(.bottom, 8)
        .background(.compound.bgCanvasDefault)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel { label in
            Text(L10n.a11yLink)
            label
        }
    }
    
    @ViewBuilder
    private var icon: some View {
        if let icon = metadata?.icon {
            Image(uiImage: icon)
                .resizable()
                .scaledToFill()
                .scaledFrame(size: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

struct LinkPreviewView_Previews: PreviewProvider, TestablePreview {
    static let url: URL = "https://www.lunch.club"
    static let description = "Grab a bite with your colleagues every Friday and get to know the people you work with."
    static let image = Bundle.main.url(forResource: "preview_avatar_room", withExtension: "jpg").flatMap { UIImage(contentsOfFile: $0.path()) }
    
    static var previews: some View {
        VStack(spacing: 16) {
            LinkPreviewView(url: url, metadata: .init(siteName: "Lunch Club", title: "New Friday Club!", description: description, image: image, icon: image))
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

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct LinkMetadataProviderItem {
    let metadata: LinkMetadata?
}

/// The details shown in a link preview.
struct LinkMetadata {
    let title: String?
    let image: UIImage?
    /// The site's icon, only shown when there's no image.
    var icon: UIImage?
}

protocol LinkMetadataProviderProtocol {
    var metadataItems: [URL: LinkMetadataProviderItem] { get }
    /// Links without a preview, which aren't fetched again.
    var failedURLs: Set<URL> { get }
    
    func fetchMetadataFor(url: URL, mode: LinkPreviewMode) async -> Result<LinkMetadataProviderItem, Error>
}

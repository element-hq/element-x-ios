//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
@preconcurrency import MatrixRustSDK

nonisolated struct MediaSourceProxy: Hashable {
    /// The media source provided by Rust.
    let underlyingSource: MediaSource
    /// The media's mime type, used when loading the media's file.
    /// This is optional when loading images and thumbnails in memory.
    let mimeType: String?
    
    let url: URL!
    
    init(source: MediaSource, mimeType: String?) {
        underlyingSource = source
        url = URL(string: underlyingSource.url())
        self.mimeType = mimeType
    }
    
    init(url: URL, mimeType: String?) throws {
        underlyingSource = try MediaSource.fromUrl(url: url.absoluteString)
        self.url = URL(string: underlyingSource.url())
        self.mimeType = mimeType
    }
    
    // MARK: - Hashable
    
    static func == (lhs: MediaSourceProxy, rhs: MediaSourceProxy) -> Bool {
        lhs.url == rhs.url
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(url)
    }
}

nonisolated extension MediaSourceProxy {
    // MARK: - Mocks
    
    static var mockImage: MediaSourceProxy {
        guard let mediaSource = try? MediaSourceProxy(url: .mockMXCImage, mimeType: "image/jpg") else {
            fatalError("Invalid mock media source URL")
        }
        return mediaSource
    }
    
    static var mockVideoThumbnail: MediaSourceProxy {
        guard let mediaSource = try? MediaSourceProxy(url: .mockMXCVideo, mimeType: "image/jpg") else {
            fatalError("Invalid mock media source URL")
        }
        return mediaSource
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Metadata describing an image, sent along with it in an event.
nonisolated struct ImageInfo: Hashable {
    var width: UInt64?
    var height: UInt64?
    var mimeType: String?
    var fileSize: UInt64?
    var thumbnailInfo: ThumbnailInfo?
    var thumbnailSource: MediaSourceProxy?
    var blurhash: String?
    var isAnimated: Bool?
    
    var rustValue: MatrixRustSDK.ImageInfo {
        MatrixRustSDK.ImageInfo(height: height,
                                width: width,
                                mimetype: mimeType,
                                size: fileSize,
                                thumbnailInfo: thumbnailInfo?.rustValue,
                                thumbnailSource: thumbnailSource?.underlyingSource,
                                blurhash: blurhash,
                                isAnimated: isAnimated)
    }
}

extension ImageInfo {
    init(rustValue: MatrixRustSDK.ImageInfo) {
        width = rustValue.width
        height = rustValue.height
        mimeType = rustValue.mimetype
        fileSize = rustValue.size
        thumbnailInfo = rustValue.thumbnailInfo.map(ThumbnailInfo.init)
        thumbnailSource = rustValue.thumbnailSource.map { MediaSourceProxy(source: $0, mimeType: rustValue.thumbnailInfo?.mimetype) }
        blurhash = rustValue.blurhash
        isAnimated = rustValue.isAnimated
    }
}

/// Metadata describing the thumbnail of an image.
nonisolated struct ThumbnailInfo: Hashable {
    var width: UInt64?
    var height: UInt64?
    var mimeType: String?
    var fileSize: UInt64?
    
    var rustValue: MatrixRustSDK.ThumbnailInfo {
        MatrixRustSDK.ThumbnailInfo(height: height, width: width, mimetype: mimeType, size: fileSize)
    }
}

extension ThumbnailInfo {
    init(rustValue: MatrixRustSDK.ThumbnailInfo) {
        width = rustValue.width
        height = rustValue.height
        mimeType = rustValue.mimetype
        fileSize = rustValue.size
    }
}

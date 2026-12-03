//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import MatrixRustSDK
import Testing

struct ImageInfoTests {
    @Test("Every field of the SDK's image info survives the round trip")
    func roundTrip() throws {
        // Given the SDK's info of an animated image with a thumbnail.
        let thumbnailSource = try MediaSource.fromUrl(url: "mxc://example.org/thumbnail")
        let imageInfo = MatrixRustSDK.ImageInfo(height: 128, width: 256, mimetype: "image/gif", size: 4096,
                                                thumbnailInfo: MatrixRustSDK.ThumbnailInfo(height: 32, width: 64, mimetype: "image/jpeg", size: 512),
                                                thumbnailSource: thumbnailSource, blurhash: "LEHV6nWB2yk8", isAnimated: true)
        
        // When mapping it to the app's type and back.
        let info = ImageInfo(rustValue: imageInfo)
        let rustValue = info.rustValue
        
        // Then nothing should be lost along the way.
        #expect(info.thumbnailSource?.mimeType == "image/jpeg")
        #expect(rustValue.width == 256)
        #expect(rustValue.height == 128)
        #expect(rustValue.mimetype == "image/gif")
        #expect(rustValue.size == 4096)
        #expect(rustValue.thumbnailInfo?.width == 64)
        #expect(rustValue.thumbnailInfo?.height == 32)
        #expect(rustValue.thumbnailInfo?.mimetype == "image/jpeg")
        #expect(rustValue.thumbnailInfo?.size == 512)
        #expect(rustValue.thumbnailSource?.url() == "mxc://example.org/thumbnail")
        #expect(rustValue.blurhash == "LEHV6nWB2yk8")
        #expect(rustValue.isAnimated == true)
    }
}

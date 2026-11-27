//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

/// Something that sends prepared media into a room.
protocol MediaSenderProtocol: Sendable {
    /// Sends the media with the caption, as one gallery or as one message per file.
    /// - Returns: How many files were sent, and the last error when any of them failed.
    func sendMedia(_ mediaInfos: [MediaInfo], caption: String?, galleryEnabled: Bool) async -> (sentCount: Int, error: TimelineProxyError?)
}

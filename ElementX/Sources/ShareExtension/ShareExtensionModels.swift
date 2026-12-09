//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum ShareExtensionConstants {
    static let urlPath = "share"
}

enum ShareExtensionPayload: Hashable, Codable, CustomStringConvertible {
    case mediaFiles(roomID: String?, userID: String? = nil, mediaFiles: [ShareExtensionMediaFile])
    case text(roomID: String?, userID: String? = nil, text: String)
    
    var roomID: String? {
        switch self {
        case .mediaFiles(let roomID, _, _),
             .text(let roomID, _, _):
            roomID
        }
    }
    
    /// The account the share was suggested for, if any.
    var userID: String? {
        switch self {
        case .mediaFiles(_, let userID, _),
             .text(_, let userID, _):
            userID
        }
    }
    
    // Leaves out the shared text and files, as the routes and flow events holding a payload get logged.
    var description: String {
        switch self {
        case .mediaFiles(let roomID, let userID, let mediaFiles):
            "mediaFiles(roomID: \(roomID ?? "nil"), userID: \(userID ?? "nil"), count: \(mediaFiles.count))"
        case .text(let roomID, let userID, _):
            "text(roomID: \(roomID ?? "nil"), userID: \(userID ?? "nil"))"
        }
    }
    
    /// The same payload aimed at the given room.
    func withRoomID(_ roomID: String) -> ShareExtensionPayload {
        switch self {
        case .mediaFiles(_, let userID, let mediaFiles):
            .mediaFiles(roomID: roomID, userID: userID, mediaFiles: mediaFiles)
        case .text(_, let userID, let text):
            .text(roomID: roomID, userID: userID, text: text)
        }
    }
    
    /// The same payload aimed at no room or account.
    func withoutDestination() -> ShareExtensionPayload {
        switch self {
        case .mediaFiles(_, _, let mediaFiles):
            .mediaFiles(roomID: nil, mediaFiles: mediaFiles)
        case .text(_, _, let text):
            .text(roomID: nil, text: text)
        }
    }
    
    /// Moves any files in the payload from our `appGroupTemporaryDirectory` to the
    /// system's `temporaryDirectory` returning a modified payload with updated file URLs.
    func withDefaultTemporaryDirectory() throws -> Self {
        switch self {
        case .mediaFiles(let roomID, let userID, let mediaFiles):
            return try .mediaFiles(roomID: roomID, userID: userID, mediaFiles: mediaFiles.map { mediaFile in
                let path = mediaFile.url.path.replacing(URL.appGroupTemporaryDirectory.path, with: "").trimmingPrefix("/")
                let newURL = URL.temporaryDirectory.appending(path: path)
                
                try? FileManager.default.removeItem(at: newURL)
                try FileManager.default.moveItem(at: mediaFile.url, to: newURL)
                
                return mediaFile.replacingURL(with: newURL)
            })
        case .text:
            return self
        }
    }
}

struct ShareExtensionMediaFile: Hashable, Codable {
    let url: URL
    let suggestedName: String?
    
    fileprivate func replacingURL(with newURL: URL) -> ShareExtensionMediaFile {
        ShareExtensionMediaFile(url: newURL, suggestedName: suggestedName)
    }
}

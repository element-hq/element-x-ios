//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Builds permalinks to users and room aliases in the app's configured ``PermalinkType``.
nonisolated struct PermalinkBuilder: Sendable {
    let userSettings: UserSettings
    
    func fromUserID(_ userID: String) -> URL? {
        let permalinkType = userSettings.app.permalinkType ?? userSettings.app.defaultPermalinkType
        let urlString = switch permalinkType {
        case .matrixTo: try? matrixToUserPermalink(userId: userID)
        case .uri: try? matrixUserPermalink(userId: userID)
        }
        return urlString.flatMap(URL.init(string:))
    }
    
    func fromRoomAlias(_ roomAlias: String) -> URL? {
        let permalinkType = userSettings.app.permalinkType ?? userSettings.app.defaultPermalinkType
        let urlString = switch permalinkType {
        case .matrixTo: try? matrixToRoomAliasPermalink(roomAlias: roomAlias)
        case .uri: try? matrixRoomAliasPermalink(roomAlias: roomAlias)
        }
        return urlString.flatMap(URL.init(string:))
    }
}

// MARK: - Mocks

nonisolated extension PermalinkBuilder {
    static var mock: PermalinkBuilder {
        PermalinkBuilder(userSettings: .mock())
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct PermalinkBuilderTests {
    @Test("User permalinks are generated as the configured permalink type",
          arguments: [(PermalinkType.matrixTo, "https://matrix.to/#/@alice:matrix.org"),
                      (.uri, "matrix:u/alice:matrix.org")])
    func userID(type: PermalinkType, expectedURL: String) {
        let permalinkBuilder = makePermalinkBuilder(permalinkType: type)
        #expect(permalinkBuilder.fromUserID("@alice:matrix.org")?.absoluteString == expectedURL)
    }
    
    @Test("Room alias permalinks are generated as the configured permalink type",
          arguments: [(PermalinkType.matrixTo, "https://matrix.to/#/%23room:matrix.org"),
                      (.uri, "matrix:r/room:matrix.org")])
    func roomAlias(type: PermalinkType, expectedURL: String) {
        let permalinkBuilder = makePermalinkBuilder(permalinkType: type)
        #expect(permalinkBuilder.fromRoomAlias("#room:matrix.org")?.absoluteString == expectedURL)
    }
    
    @Test("The default permalink type is used until the feature flag is set")
    func defaultPermalinkType() {
        let permalinkBuilder = makePermalinkBuilder(permalinkType: nil)
        #expect(permalinkBuilder.fromUserID("@alice:matrix.org")?.absoluteString == "https://matrix.to/#/@alice:matrix.org")
    }
    
    @Test("No permalink is generated for an invalid user ID", arguments: [PermalinkType.matrixTo, .uri])
    func invalidUserID(type: PermalinkType) {
        let permalinkBuilder = makePermalinkBuilder(permalinkType: type)
        #expect(permalinkBuilder.fromUserID("alice") == nil)
    }
    
    // MARK: - Helpers
    
    private func makePermalinkBuilder(permalinkType: PermalinkType?) -> PermalinkBuilder {
        let userSettings = UserSettings.mock()
        userSettings.app.permalinkType = permalinkType
        return PermalinkBuilder(userSettings: userSettings)
    }
}

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct AppRouteURLParserTests {
    var appSettings: AppSettings
    var appRouteURLParser: AppRouteURLParser
    
    init() {
        appSettings = AppSettings.volatile()
        appRouteURLParser = AppRouteURLParser(appSettings: appSettings)
    }
    
    @Test("An OAuth callback for this app parses as the OAuth callback route")
    func oAuthCallbackRoute() {
        // Given an OAuth callback for this app.
        let callbackURL = appSettings.oAuthRedirectURL.appending(queryItems: [URLQueryItem(name: "state", value: "12345"),
                                                                              URLQueryItem(name: "code", value: "67890")])
        
        // When parsing that route.
        let route = appRouteURLParser.route(from: callbackURL)
        
        // Then it should be considered a valid OAuth callback.
        #expect(route == .oAuthCallback(url: callbackURL))
    }
    
    @Test("An OAuth callback for another app variant is ignored")
    func oAuthCallbackAppVariantRoute() {
        // Given an OAuth callback for a different app variant.
        let callbackURL = appSettings.oAuthRedirectURL
            .deletingLastPathComponent()
            .appending(component: "io.element.elementz")
            .appending(queryItems: [URLQueryItem(name: "state", value: "12345"),
                                    URLQueryItem(name: "code", value: "67890")])
        
        // When parsing that route in this app.
        let route = appRouteURLParser.route(from: callbackURL)
        
        // Then the route shouldn't be considered valid and should be ignored.
        #expect(route == nil)
    }
    
    @Test("A matrix.to user link parses as the user profile route")
    func matrixUserURL() throws {
        let userID = "@test:matrix.org"
        let url = try #require(URL(string: "https://matrix.to/#/\(userID)"))
        
        let route = appRouteURLParser.route(from: url)
        
        #expect(route == .userProfile(userID: userID))
    }
    
    @Test("A matrix.to room ID link parses as the room route")
    func matrixRoomIdentifierURL() throws {
        let id = "!abcdefghijklmnopqrstuvwxyz1234567890:matrix.org"
        let url = try #require(URL(string: "https://matrix.to/#/\(id)"))
        
        let route = appRouteURLParser.route(from: url)
        
        #expect(route == .room(roomID: id, via: []))
    }
    
    @Test("An Element Web room ID link parses as the room route")
    func webRoomIDURL() throws {
        let id = "!abcdefghijklmnopqrstuvwxyz1234567890:matrix.org"
        let url = try #require(URL(string: "https://app.element.io/#/room/\(id)"))
        
        let route = appRouteURLParser.route(from: url)
        
        #expect(route == .room(roomID: id, via: []))
    }
    
    @Test("An Element Web user link parses as the user profile route")
    func webUserIDURL() throws {
        let id = "@alice:matrix.org"
        let url = try #require(URL(string: "https://develop.element.io/#/user/\(id)"))
        
        let route = appRouteURLParser.route(from: url)
        
        #expect(route == .userProfile(userID: id))
    }
    
    @Test("A share link carries its room and account, and still parses without an account")
    func shareRoute() throws {
        let payload = ShareExtensionPayload.text(roomID: "!room:matrix.org", userID: "@alice:matrix.org", text: "Hello")
        let json = try #require(String(bytes: JSONEncoder().encode(payload), encoding: .utf8))
        #expect(try appRouteURLParser.route(from: shareURL(json: json)) == .share(payload))
        
        // A link made before the account was added.
        let oldJSON = #"{"text":{"roomID":"!room:matrix.org","text":"Hello"}}"#
        #expect(try appRouteURLParser.route(from: shareURL(json: oldJSON)) == .share(.text(roomID: "!room:matrix.org", text: "Hello")))
    }
    
    @Test("A share route's description leaves out what was shared, so it's safe to log")
    func shareRouteDescription() {
        let textRoute = AppRoute.share(.text(roomID: "!room:matrix.org", userID: "@alice:matrix.org", text: "A private note"))
        #expect(!"\(textRoute)".contains("A private note"))
        #expect("\(textRoute)".contains("!room:matrix.org"))
        #expect("\(textRoute)".contains("@alice:matrix.org"))
        
        let mediaFile = ShareExtensionMediaFile(url: URL(filePath: "/private/holiday.jpg"), suggestedName: "payslip.pdf")
        let mediaRoute = AppRoute.share(.mediaFiles(roomID: nil, mediaFiles: [mediaFile]))
        #expect(!"\(mediaRoute)".contains("holiday"))
        #expect(!"\(mediaRoute)".contains("payslip"))
    }
    
    // MARK: - Helpers
    
    /// The link the share extension opens the app with for the given payload JSON.
    private func shareURL(json: String) throws -> URL {
        let query = try #require(json.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed))
        return try #require(URL(string: "\(InfoPlistReader.app.appScheme):/\(ShareExtensionConstants.urlPath)?\(query)"))
    }
}

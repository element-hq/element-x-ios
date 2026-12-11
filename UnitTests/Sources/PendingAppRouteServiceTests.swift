//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Testing

struct PendingAppRouteServiceTests {
    private let roomID = "!room:matrix.org"
    private let roomAlias = "#room:matrix.org"
    private let eventID = "$event"
    private let otherUserID = "@dan:matrix.org"
    
    private var userSessionManager: UserSessionManagerMock!
    private var sessionsSubject: CurrentValueSubject<[UserSessionProtocol], Never>!
    /// The user sessions that `simulateRestore(userID:)` can make live.
    private var restoringUserSessions: [TestUserSession] = []
    private var pendingAppRouteService: PendingAppRouteService!
    
    // MARK: Pending routes
    
    @Test("Storing a route keeps it until another route replaces it")
    mutating func store() {
        setupService()
        #expect(pendingAppRouteService.route == nil)
        
        pendingAppRouteService.store(.room(roomID: roomID, via: []), userID: "@alice:matrix.org", awaitsRoom: true)
        #expect(pendingAppRouteService.route?.appRoute == .room(roomID: roomID, via: []))
        #expect(pendingAppRouteService.route?.userID == "@alice:matrix.org")
        #expect(pendingAppRouteService.route?.awaitsRoom == true)
        
        pendingAppRouteService.store(.settings, userID: nil, awaitsRoom: false)
        #expect(pendingAppRouteService.route?.appRoute == .settings)
        #expect(pendingAppRouteService.route?.userID == nil)
        #expect(pendingAppRouteService.route?.awaitsRoom == false)
    }
    
    @Test("Taking the route returns it once, leaving nothing pending")
    mutating func takeRoute() {
        setupService()
        pendingAppRouteService.store(.settings, userID: "@alice:matrix.org", awaitsRoom: false)
        #expect(pendingAppRouteService.route != nil)
        
        let route = pendingAppRouteService.takeRoute()
        #expect(route?.appRoute == .settings)
        #expect(route?.userID == "@alice:matrix.org")
        #expect(pendingAppRouteService.route == nil)
        #expect(pendingAppRouteService.takeRoute() == nil)
    }
    
    @Test("Removing the route for its user ID discards it")
    mutating func removeRoute() {
        setupService()
        pendingAppRouteService.store(.settings, userID: "@alice:matrix.org", awaitsRoom: false)
        #expect(pendingAppRouteService.route != nil)
        
        pendingAppRouteService.removeRoute(for: "@alice:matrix.org")
        #expect(pendingAppRouteService.route == nil)
    }
    
    @Test("Removing the route for another user ID keeps it", arguments: ["@bob:matrix.org", nil])
    mutating func removeRouteForOtherUserID(routeUserID: String?) {
        setupService()
        pendingAppRouteService.store(.settings, userID: routeUserID, awaitsRoom: false)
        #expect(pendingAppRouteService.route != nil)
        
        pendingAppRouteService.removeRoute(for: "@alice:matrix.org")
        #expect(pendingAppRouteService.route?.appRoute == .settings)
        #expect(pendingAppRouteService.route?.userID == routeUserID)
    }
    
    // MARK: Whether to resolve a user session
    
    @Test("A permalink without a user ID should have its user session resolved when there's more than one")
    mutating func permalinkWithoutUserID() {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"), .init(userID: "@bob:matrix.org")])
        
        let permalinks: [AppRoute] = [.room(roomID: roomID, via: []),
                                      .roomAlias(roomAlias),
                                      .event(eventID: eventID, roomID: roomID, via: []),
                                      .eventOnRoomAlias(eventID: eventID, alias: roomAlias),
                                      .userProfile(userID: otherUserID)]
        for permalink in permalinks {
            #expect(pendingAppRouteService.shouldResolveUserSession(for: permalink, userID: nil), "\(permalink)")
        }
    }
    
    @Test("A route with a user ID shouldn't have its user session resolved")
    mutating func routeWithUserID() {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"), .init(userID: "@bob:matrix.org")])
        
        #expect(!pendingAppRouteService.shouldResolveUserSession(for: .room(roomID: roomID, via: []), userID: "@bob:matrix.org"))
    }
    
    @Test("A route that isn't a permalink shouldn't have its user session resolved")
    mutating func nonPermalinkRoute() {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"), .init(userID: "@bob:matrix.org")])
        
        #expect(!pendingAppRouteService.shouldResolveUserSession(for: .childRoom(roomID: roomID, via: []), userID: nil))
        #expect(!pendingAppRouteService.shouldResolveUserSession(for: .settings, userID: nil))
    }
    
    @Test("A permalink shouldn't have its user session resolved when there's only one")
    mutating func permalinkWithSingleUserSession() {
        setupService(userSessions: [.init(userID: "@alice:matrix.org")])
        
        #expect(!pendingAppRouteService.shouldResolveUserSession(for: .room(roomID: roomID, via: []), userID: nil))
    }
    
    // MARK: Resolving a user session
    
    @Test("A permalink to a room or message uses the only user session that joined the room", arguments: [false, true])
    mutating func joinedRoomPermalink(isEvent: Bool) async {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"),
                                    .init(userID: "@bob:matrix.org", hasJoinedRoom: true)])
        let permalink: AppRoute = isEvent ? .event(eventID: eventID, roomID: roomID, via: []) : .room(roomID: roomID, via: [])
        #expect(pendingAppRouteService.route == nil)
        
        let resolvedUserSession = await pendingAppRouteService.resolveUserSession(for: permalink).value
        
        #expect(resolvedUserSession == .userID("@bob:matrix.org"))
        #expect(pendingAppRouteService.route == .init(appRoute: permalink, userID: "@bob:matrix.org", awaitsRoom: false))
    }
    
    @Test("A permalink to a room joined by several user sessions uses the most recently active one")
    mutating func joinedRoomPermalinkWithSeveralUserSessions() async {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"),
                                    .init(userID: "@bob:matrix.org", hasJoinedRoom: true),
                                    .init(userID: "@carol:matrix.org", hasJoinedRoom: true)])
        
        let resolvedUserSession = await pendingAppRouteService.resolveUserSession(for: .room(roomID: roomID, via: [])).value
        
        #expect(resolvedUserSession == .userID("@bob:matrix.org"))
        #expect(pendingAppRouteService.route?.userID == "@bob:matrix.org")
    }
    
    @Test("A permalink to a room that no user session has joined requires picking one, without storing it")
    mutating func unjoinedRoomPermalink() async {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"),
                                    .init(userID: "@bob:matrix.org")])
        
        let resolvedUserSession = await pendingAppRouteService.resolveUserSession(for: .room(roomID: roomID, via: [])).value
        
        #expect(resolvedUserSession == .selectionRequired)
        #expect(pendingAppRouteService.route == nil)
    }
    
    @Test("A permalink to an alias uses the most recently active user session that resolves it to a joined room, opening the room it resolved to",
          arguments: [false, true])
    mutating func aliasPermalink(isEvent: Bool) async {
        // Alice's server can't reach the alias, even though she has joined its room.
        setupService(userSessions: [.init(userID: "@alice:matrix.org", hasJoinedRoom: true, canResolveAlias: false),
                                    .init(userID: "@bob:matrix.org"),
                                    .init(userID: "@carol:matrix.org", hasJoinedRoom: true),
                                    .init(userID: "@dave:matrix.org", hasJoinedRoom: true)])
        let permalink: AppRoute = isEvent ? .eventOnRoomAlias(eventID: eventID, alias: roomAlias) : .roomAlias(roomAlias)
        
        let resolvedUserSession = await pendingAppRouteService.resolveUserSession(for: permalink).value
        
        #expect(resolvedUserSession == .userID("@carol:matrix.org"))
        let expectedRoute: AppRoute = isEvent ? .event(eventID: eventID, roomID: roomID, via: ["matrix.org"]) : .room(roomID: roomID, via: ["matrix.org"])
        #expect(pendingAppRouteService.route == .init(appRoute: expectedRoute, userID: "@carol:matrix.org", awaitsRoom: false))
    }
    
    @Test("A permalink to a user uses the most recently active user session with a DM with them")
    mutating func userPermalink() async {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"),
                                    .init(userID: "@bob:matrix.org", hasDirectRoom: true),
                                    .init(userID: "@carol:matrix.org", hasDirectRoom: true)])
        
        let resolvedUserSession = await pendingAppRouteService.resolveUserSession(for: .userProfile(userID: otherUserID)).value
        
        #expect(resolvedUserSession == .userID("@bob:matrix.org"))
        #expect(pendingAppRouteService.route == .init(appRoute: .userProfile(userID: otherUserID), userID: "@bob:matrix.org", awaitsRoom: false))
    }
    
    @Test("A permalink to a user that no user session has a DM with requires picking one, without storing it")
    mutating func userPermalinkWithoutDirectRoom() async {
        setupService(userSessions: [.init(userID: "@alice:matrix.org"),
                                    .init(userID: "@bob:matrix.org")])
        
        let resolvedUserSession = await pendingAppRouteService.resolveUserSession(for: .userProfile(userID: otherUserID)).value
        
        #expect(resolvedUserSession == .selectionRequired)
        #expect(pendingAppRouteService.route == nil)
    }
    
    @Test("A permalink waits for a more recently active user session to restore before resolving one")
    mutating func permalinkWhileRestoring() async throws {
        setupService(userSessions: [.init(userID: "@alice:matrix.org", isRestoring: true, hasJoinedRoom: true),
                                    .init(userID: "@bob:matrix.org", hasJoinedRoom: true)])
        
        let resolvedUserSessionTask = pendingAppRouteService.resolveUserSession(for: .room(roomID: roomID, via: []))
        #expect(pendingAppRouteService.isResolvingUserSession)
        try await deferFailure(resolvedUserSessionTask.valueStream, timeout: .seconds(1)) { _ in true }.fulfill()
        
        simulateRestore(userID: "@alice:matrix.org")
        
        #expect(await resolvedUserSessionTask.value == .userID("@alice:matrix.org"))
        #expect(pendingAppRouteService.route?.userID == "@alice:matrix.org")
        #expect(!pendingAppRouteService.isResolvingUserSession)
    }
    
    @Test("A permalink skips a user session that's removed while waiting for it to restore")
    mutating func permalinkWhileRemovingUserSession() async throws {
        setupService(userSessions: [.init(userID: "@alice:matrix.org", isRestoring: true, hasJoinedRoom: true),
                                    .init(userID: "@bob:matrix.org", hasJoinedRoom: true)])
        
        let resolvedUserSessionTask = pendingAppRouteService.resolveUserSession(for: .room(roomID: roomID, via: []))
        try await deferFailure(resolvedUserSessionTask.valueStream, timeout: .seconds(1)) { _ in true }.fulfill()
        
        simulateRemove(userID: "@alice:matrix.org")
        
        #expect(await resolvedUserSessionTask.value == .userID("@bob:matrix.org"))
        #expect(pendingAppRouteService.route?.userID == "@bob:matrix.org")
    }
    
    @Test("A newer permalink replaces one whose user session is still being resolved")
    mutating func replacedPermalink() async throws {
        setupService(userSessions: [.init(userID: "@alice:matrix.org", isRestoring: true, hasJoinedRoom: true),
                                    .init(userID: "@bob:matrix.org", hasJoinedRoom: true)])
        let resolvedUserSessionTask = pendingAppRouteService.resolveUserSession(for: .room(roomID: roomID, via: []))
        try await deferFailure(resolvedUserSessionTask.valueStream, timeout: .seconds(1)) { _ in true }.fulfill()
        
        let newerPermalink: AppRoute = .event(eventID: eventID, roomID: roomID, via: [])
        let newerResolvedUserSessionTask = pendingAppRouteService.resolveUserSession(for: newerPermalink)
        #expect(await resolvedUserSessionTask.value == nil)
        #expect(pendingAppRouteService.isResolvingUserSession)
        
        simulateRestore(userID: "@alice:matrix.org")
        
        #expect(await newerResolvedUserSessionTask.value == .userID("@alice:matrix.org"))
        #expect(pendingAppRouteService.route?.appRoute == newerPermalink)
    }
    
    // MARK: - Helpers
    
    /// A user session signed in for a test.
    fileprivate struct TestUserSession {
        let userID: String
        var isRestoring = false
        /// Whether the user session has joined the room, which is also the room the alias resolves to.
        var hasJoinedRoom = false
        var hasDirectRoom = false
        /// Whether the user session's server can resolve the alias.
        var canResolveAlias = true
    }
    
    /// Builds the service with the given user sessions signed in, most recently active first.
    private mutating func setupService(userSessions: [TestUserSession] = [.init(userID: "@alice:matrix.org")]) {
        let sessions = userSessions.filter { !$0.isRestoring }.map { UserSessionMock($0, roomID: roomID) }
        sessionsSubject = .init(sessions)
        
        userSessionManager = UserSessionManagerMock(.init(sessions: sessions))
        userSessionManager.userIDs = userSessions.map(\.userID)
        userSessionManager.sessionsPublisher = sessionsSubject.asCurrentValuePublisher()
        restoringUserSessions = userSessions.filter(\.isRestoring)
        
        pendingAppRouteService = PendingAppRouteService(userSessionManager: userSessionManager)
    }
    
    /// Makes a restoring user session live, publishing the sessions like the manager does.
    private func simulateRestore(userID: String) {
        guard let testUserSession = restoringUserSessions.first(where: { $0.userID == userID }) else {
            Issue.record("\(userID) isn't restoring.")
            return
        }
        sessionsSubject.send(sessionsSubject.value + [UserSessionMock(testUserSession, roomID: roomID)])
    }
    
    /// Removes a user session, publishing the sessions like the manager does.
    private func simulateRemove(userID: String) {
        userSessionManager.userIDs.removeAll { $0 == userID }
        sessionsSubject.send(sessionsSubject.value.filter { $0.clientProxy.userID != userID })
    }
}

@MainActor
private extension UserSessionMock {
    convenience init(_ testUserSession: PendingAppRouteServiceTests.TestUserSession, roomID: String) {
        let overrides = ClientProxyMockConfiguration.Overrides()
        overrides.joinedRoomIDs = testUserSession.hasJoinedRoom ? [roomID] : []
        let clientProxy = ClientProxyMock(.init(userID: testUserSession.userID, overrides: overrides))
        clientProxy.directRoomForUserIDReturnValue = .success(testUserSession.hasDirectRoom ? "!direct:matrix.org" : nil)
        clientProxy.resolveRoomAliasReturnValue = testUserSession.canResolveAlias ? .success(.init(roomId: roomID, servers: ["matrix.org"])) : .failure(.failedResolvingRoomAlias)
        self.init(.init(clientProxy: clientProxy))
    }
}

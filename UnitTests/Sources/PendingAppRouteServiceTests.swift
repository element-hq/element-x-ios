//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

struct PendingAppRouteServiceTests {
    let pendingAppRouteService = PendingAppRouteService()
    
    @Test("Storing a route keeps it until another route replaces it")
    func store() {
        #expect(pendingAppRouteService.route == nil)
        
        pendingAppRouteService.store(.room(roomID: "!room:matrix.org", via: []), userID: "@alice:matrix.org", awaitsRoom: true)
        #expect(pendingAppRouteService.route?.appRoute == .room(roomID: "!room:matrix.org", via: []))
        #expect(pendingAppRouteService.route?.userID == "@alice:matrix.org")
        #expect(pendingAppRouteService.route?.awaitsRoom == true)
        
        pendingAppRouteService.store(.settings, userID: nil, awaitsRoom: false)
        #expect(pendingAppRouteService.route?.appRoute == .settings)
        #expect(pendingAppRouteService.route?.userID == nil)
        #expect(pendingAppRouteService.route?.awaitsRoom == false)
    }
    
    @Test("Taking the route returns it once, leaving nothing pending")
    func takeRoute() {
        pendingAppRouteService.store(.settings, userID: "@alice:matrix.org", awaitsRoom: false)
        #expect(pendingAppRouteService.route != nil)
        
        let route = pendingAppRouteService.takeRoute()
        #expect(route?.appRoute == .settings)
        #expect(route?.userID == "@alice:matrix.org")
        #expect(pendingAppRouteService.route == nil)
        #expect(pendingAppRouteService.takeRoute() == nil)
    }
    
    @Test("Removing the route for its account discards it")
    func removeRoute() {
        pendingAppRouteService.store(.settings, userID: "@alice:matrix.org", awaitsRoom: false)
        #expect(pendingAppRouteService.route != nil)
        
        pendingAppRouteService.removeRoute(for: "@alice:matrix.org")
        #expect(pendingAppRouteService.route == nil)
    }
    
    @Test("Removing the route for another account keeps it", arguments: ["@bob:matrix.org", nil])
    func removeRouteForOtherAccount(routeUserID: String?) {
        pendingAppRouteService.store(.settings, userID: routeUserID, awaitsRoom: false)
        #expect(pendingAppRouteService.route != nil)
        
        pendingAppRouteService.removeRoute(for: "@alice:matrix.org")
        #expect(pendingAppRouteService.route?.appRoute == .settings)
        #expect(pendingAppRouteService.route?.userID == routeUserID)
    }
}

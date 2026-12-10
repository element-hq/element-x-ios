//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// An ``AppRoute`` that can be re-played when ready, along with the account it's for when known.
struct PendingAppRoute {
    let appRoute: AppRoute
    let userID: String?
    let awaitsRoom: Bool
}

/// Holds a route that was received before the app was ready to show it.
final class PendingAppRouteService {
    /// The route waiting to be shown.
    private(set) var route: PendingAppRoute?
    
    /// Stores a route to be shown once ready, replacing any other.
    func store(_ appRoute: AppRoute, userID: String?, awaitsRoom: Bool) {
        route = .init(appRoute: appRoute, userID: userID, awaitsRoom: awaitsRoom)
    }
    
    /// Removes the route, returning it to be shown.
    func takeRoute() -> PendingAppRoute? {
        route.take()
    }
    
    /// Discards the route if it's for the given account, e.g. because the account was removed.
    func removeRoute(for userID: String) {
        if route?.userID == userID {
            route = nil
        }
    }
}

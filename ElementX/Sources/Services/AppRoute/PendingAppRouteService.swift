//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

/// An ``AppRoute`` that can be re-played when ready, along with the user ID it's for (when known).
struct PendingAppRoute: Equatable {
    let appRoute: AppRoute
    let userID: String?
    let awaitsRoom: Bool
}

/// The user resolved for a route by ``PendingAppRouteService/resolveUserSession(for:)``.
enum ResolvedUserSession: Equatable {
    /// The user ID to show the route with, which is now the pending route's.
    case userID(String)
    /// None of the user sessions have joined the room, or have a DM with the user, so the user needs to pick one.
    case selectionRequired
}

/// Manages app routes that can't be shown straight away.
final class PendingAppRouteService {
    private let userSessionManager: UserSessionManagerProtocol
    
    /// The route waiting to be shown.
    private(set) var route: PendingAppRoute?
    
    /// Resolves the user session for the most recent route.
    private var userSessionTask: Task<(userID: String, appRoute: AppRoute)?, Never>?
    /// Whether a route's user session is still being resolved, so the app shouldn't show a user session in the meantime.
    var isResolvingUserSession: Bool {
        userSessionTask != nil
    }
    
    init(userSessionManager: UserSessionManagerProtocol) {
        self.userSessionManager = userSessionManager
    }
    
    /// Whether the route's user session needs resolving with ``resolveUserSession(for:)`` before it's shown.
    ///
    /// Only external permalinks lack a user ID: links tapped in the app become child routes (e.g. `.childRoom`) for their own session.
    func shouldResolveUserSession(for appRoute: AppRoute, userID: String?) -> Bool {
        guard userID == nil, userSessionManager.userIDs.count > 1 else { return false }
        
        return switch appRoute {
        case .room, .roomAlias, .event, .eventOnRoomAlias, .userProfile: true
        default: false
        }
    }
    
    /// Resolves the user session to show a route with, storing the route for it when one is found.
    /// ``isResolvingUserSession`` will be `true` while this is in progress.
    ///
    /// - Returns: A task with the resolved user session, or `nil` if a newer route replaced it.
    @discardableResult func resolveUserSession(for appRoute: AppRoute) -> Task<ResolvedUserSession?, Never> {
        userSessionTask?.cancel()
        let preferredUserSessionTask = Task { await preferredUserSession(for: appRoute) }
        userSessionTask = preferredUserSessionTask
        
        return Task {
            let preferredUserSession = await preferredUserSessionTask.value
            guard !preferredUserSessionTask.isCancelled else { return nil }
            userSessionTask = nil
            
            guard let preferredUserSession else { return .selectionRequired }
            store(preferredUserSession.appRoute, userID: preferredUserSession.userID, awaitsRoom: false)
            return .userID(preferredUserSession.userID)
        }
    }
    
    /// Stores a route to be shown once ready, replacing any other.
    func store(_ appRoute: AppRoute, userID: String?, awaitsRoom: Bool) {
        route = .init(appRoute: appRoute, userID: userID, awaitsRoom: awaitsRoom)
    }
    
    /// Removes the route, returning it to be shown.
    func takeRoute() -> PendingAppRoute? {
        route.take()
    }
    
    /// Discards the route if it's for the given user ID, e.g. because its user session was removed.
    func removeRoute(for userID: String) {
        if route?.userID == userID {
            route = nil
        }
    }
    
    // MARK: - Private
    
    /// The user session the user would expect the route to be shown with, along with the route to show.
    ///
    /// That's the most recently active one that has joined the route's room (or has a DM with its user),
    /// waiting for each user session to restore before checking it.
    private func preferredUserSession(for appRoute: AppRoute) async -> (userID: String, appRoute: AppRoute)? {
        for userID in userSessionManager.userIDs {
            let userSession = await restoredUserSession(for: userID)
            guard !Task.isCancelled else { return nil }
            guard let userSession else { continue } // The user session was removed.
            
            if let joinedRoute = await userSession.clientProxy.joinedRoute(for: appRoute) {
                return (userID, joinedRoute)
            }
        }
        
        return nil
    }
    
    /// The user session for the given user ID once it has restored, or `nil` if it's removed first.
    private func restoredUserSession(for userID: String) async -> UserSessionProtocol? {
        // Mapped to Void as the sessions aren't sendable, they're read from the publisher's current value instead.
        for await _ in userSessionManager.sessionsPublisher.map({ _ in () }).values {
            if let userSession = userSessionManager.sessionsPublisher.value.first(where: { $0.clientProxy.userID == userID }) {
                return userSession
            }
            if !userSessionManager.userIDs.contains(userID) {
                return nil
            }
        }
        
        return nil // Cancelled.
    }
}

private extension ClientProxyProtocol {
    /// The route to show with this client, or `nil` when it hasn't joined the route's room
    /// or doesn't have a DM with its user. An alias is replaced by the room it resolves to.
    func joinedRoute(for appRoute: AppRoute) async -> AppRoute? {
        switch appRoute {
        case .room(let roomID, _), .event(_, let roomID, _):
            return hasJoinedRoom(roomID) ? appRoute : nil
        case .roomAlias(let alias):
            // Asked of each user session (resolving any alias itself), as the servers may not federate.
            guard case .success(let resolved) = await resolveRoomAlias(alias), hasJoinedRoom(resolved.roomId) else {
                return nil
            }
            return .room(roomID: resolved.roomId, via: resolved.servers)
        case .eventOnRoomAlias(let eventID, let alias):
            guard case .success(let resolved) = await resolveRoomAlias(alias), hasJoinedRoom(resolved.roomId) else {
                return nil
            }
            return .event(eventID: eventID, roomID: resolved.roomId, via: resolved.servers)
        case .userProfile(let userID):
            guard case .success(.some) = directRoomForUserID(userID) else { return nil }
            return appRoute
        default:
            return nil
        }
    }
}

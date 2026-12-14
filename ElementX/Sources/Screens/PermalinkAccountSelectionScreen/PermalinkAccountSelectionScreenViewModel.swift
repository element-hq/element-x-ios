//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias PermalinkAccountSelectionScreenViewModelType = StateStoreViewModelV2<PermalinkAccountSelectionScreenViewState, PermalinkAccountSelectionScreenViewAction>

class PermalinkAccountSelectionScreenViewModel: PermalinkAccountSelectionScreenViewModelType, PermalinkAccountSelectionScreenViewModelProtocol {
    private let availableSessionsPublisher: CurrentValuePublisher<[UserSessionDetails], Never>
    
    private let actionsSubject: PassthroughSubject<PermalinkAccountSelectionScreenViewModelAction, Never> = .init()
    var actionsPublisher: AnyPublisher<PermalinkAccountSelectionScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(appRoute: AppRoute, availableSessionsPublisher: CurrentValuePublisher<[UserSessionDetails], Never>) {
        // The sessions come most recently active first.
        guard let activeSession = availableSessionsPublisher.value.first else {
            fatalError("There must be at least one session to choose from.")
        }
        
        self.availableSessionsPublisher = availableSessionsPublisher
        
        super.init(initialViewState: PermalinkAccountSelectionScreenViewState(pillContext: PillContext(type: appRoute.pillType),
                                                                              selectedUserSession: activeSession))
        
        availableSessionsPublisher
            .sink { [weak self] sessions in
                self?.updateUserSessions(with: sessions)
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Public
    
    override func process(viewAction: PermalinkAccountSelectionScreenViewAction) {
        MXLog.info("View model: received view action: \(viewAction)")
        
        switch viewAction {
        case .selectUserSession(let userID):
            updateSelectedUserSession(userID: userID)
        case .confirm:
            actionsSubject.send(.confirm(userID: state.selectedUserSession.userID))
        case .cancel:
            actionsSubject.send(.cancel)
        }
    }
    
    // MARK: - Private
    
    private func updateSelectedUserSession(userID: String) {
        guard let newUserSession = availableSessionsPublisher.value.first(where: { $0.userID == userID }) else { return }
        
        MXLog.info("Selection updated: \(userID).")
        state.selectedUserSession = newUserSession
        updateUserSessions(with: availableSessionsPublisher.value)
    }
    
    /// Updates the user sessions from the published sessions, falling back to the active one when the chosen user session went away.
    private func updateUserSessions(with sessions: [UserSessionDetails]) {
        if let selectedSession = sessions.first(where: { $0.userID == state.selectedUserSession.userID }) {
            state.selectedUserSession = selectedSession
        } else if let activeSession = sessions.first {
            // The sessions come most recently active first.
            MXLog.info("The selected session (\(state.selectedUserSession.userID)) went away, it is now \(activeSession.userID).")
            state.selectedUserSession = activeSession
        }
        
        let selectedUserID = state.selectedUserSession.userID
        state.otherUserSessions = sessions.filter { $0.userID != selectedUserID }
    }
}

private extension AppRoute {
    /// The permalink rebuilt from the route, for showing in a pill.
    var pillType: PillType {
        switch self {
        case .room(let roomID, _):
            .roomID(roomID)
        case .roomAlias(let alias):
            .roomAlias(alias)
        case .event(_, let roomID, _):
            .event(room: .roomID(roomID))
        case .eventOnRoomAlias(_, let alias):
            .event(room: .roomAlias(alias))
        case .userProfile(let userID):
            .user(userID: userID)
        default:
            // Includes child routes, which are never external permalinks.
            // The route isn't logged as some (e.g. shares) contain user content.
            fatalError("The route isn't a permalink.")
        }
    }
}

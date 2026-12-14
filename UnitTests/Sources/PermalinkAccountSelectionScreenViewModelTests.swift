//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Testing

struct PermalinkAccountSelectionScreenViewModelTests {
    private let dan = UserSessionDetails.mockDan
    private let bob = UserSessionDetails.mockBob
    private let erin = UserSessionDetails.mockErin
    private let sessionsSubject: CurrentValueSubject<[UserSessionDetails], Never>
    private let viewModel: PermalinkAccountSelectionScreenViewModelProtocol
    
    private var context: PermalinkAccountSelectionScreenViewModelType.Context {
        viewModel.context
    }
    
    init() {
        sessionsSubject = .init([dan, bob, erin])
        viewModel = PermalinkAccountSelectionScreenViewModel(appRoute: .roomAlias("#room:matrix.org"),
                                                             availableSessionsPublisher: sessionsSubject.asCurrentValuePublisher())
    }
    
    @Test("The active user session is chosen to begin with, with the other user sessions to choose instead")
    func initialState() {
        #expect(context.viewState.selectedUserSession.userID == dan.userID)
        #expect(context.viewState.otherUserSessions.map(\.userID) == [bob.userID, erin.userID])
        #expect(context.isAccountPickerExpanded)
    }
    
    @Test("Choosing another user session swaps it with the chosen one and keeps the picker expanded")
    func selectUserSession() {
        #expect(context.viewState.selectedUserSession.userID == dan.userID)
        
        context.send(viewAction: .selectUserSession(userID: bob.userID))
        
        #expect(context.viewState.selectedUserSession.userID == bob.userID)
        #expect(context.viewState.otherUserSessions.map(\.userID) == [dan.userID, erin.userID])
        #expect(context.isAccountPickerExpanded)
    }
    
    @Test("Continuing opens the permalink with the chosen user session")
    func confirm() async throws {
        context.send(viewAction: .selectUserSession(userID: bob.userID))
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .confirm(userID: bob.userID) }
        context.send(viewAction: .confirm)
        try await deferred.fulfill()
    }
    
    @Test("Closing the screen cancels it")
    func cancel() async throws {
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0 == .cancel }
        context.send(viewAction: .cancel)
        try await deferred.fulfill()
    }
    
    @Test("The active user session takes over when the chosen user session goes away")
    func removedSession() {
        context.send(viewAction: .selectUserSession(userID: bob.userID))
        #expect(context.viewState.selectedUserSession.userID == bob.userID)
        
        sessionsSubject.send([dan, erin])
        
        #expect(context.viewState.selectedUserSession.userID == dan.userID)
        #expect(context.viewState.otherUserSessions.map(\.userID) == [erin.userID])
    }
}

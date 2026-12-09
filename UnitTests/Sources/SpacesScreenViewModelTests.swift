//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Testing

struct SpacesScreenViewModelTests {
    var topLevelSpacesSubject: CurrentValueSubject<[SpaceServiceRoom], Never>
    let userSettings = UserSettings.mock()
    
    var viewModel: SpacesScreenViewModelProtocol
    
    var context: SpacesScreenViewModelType.Context {
        viewModel.context
    }
    
    init() {
        let clientProxy = ClientProxyMock(.init())
        let userSession = UserSessionMock(.init(clientProxy: clientProxy, userSettings: userSettings))
        
        topLevelSpacesSubject = .init([
            SpaceServiceRoom.mock(id: "space1", isSpace: true),
            SpaceServiceRoom.mock(id: "space2", isSpace: true),
            SpaceServiceRoom.mock(id: "space3", isSpace: true)
        ])
        let spaceServiceProxy = SpaceServiceProxyMock(.init())
        spaceServiceProxy.topLevelSpacesPublisher = topLevelSpacesSubject.asCurrentValuePublisher()
        spaceServiceProxy.spaceRoomListSpaceIDClosure = { [topLevelSpacesSubject] spaceID in
            guard let spaceServiceRoom = topLevelSpacesSubject.value.first(where: { $0.id == spaceID }) else { return .failure(.missingSpace) }
            return .success(SpaceRoomListProxyMock(.init(spaceServiceRoom: spaceServiceRoom)))
        }
        clientProxy.spaceService = spaceServiceProxy
        
        let availableSessions = [UserSessionDetails(userSession: userSession),
                                 UserSessionDetails(userProfile: .init(userID: "@other:client.com"), unreadCount: 0, mediaProvider: MediaProviderMock(.init()))]
        
        viewModel = SpacesScreenViewModel(userSession: userSession,
                                          availableSessionsPublisher: .init(availableSessions),
                                          selectedSpacePublisher: .init(nil),
                                          userIndicatorController: UserIndicatorControllerMock())
    }
    
    @Test("The top level spaces and every signed in account are shown")
    func initialState() {
        #expect(context.viewState.topLevelSpaces.count == 3)
        #expect(context.viewState.availableSessions.map(\.userID) == [context.viewState.userProfile.id, "@other:client.com"])
    }
    
    @Test("The spaces list follows the top level spaces")
    func topLevelSpacesSubscription() async throws {
        var deferred = deferFulfillment(context.observe(\.viewState.topLevelSpaces)) { $0.isEmpty }
        topLevelSpacesSubject.send([])
        try await deferred.fulfill()
        #expect(context.viewState.topLevelSpaces.isEmpty)
        
        deferred = deferFulfillment(context.observe(\.viewState.topLevelSpaces)) { $0.count == 1 }
        topLevelSpacesSubject.send([
            SpaceServiceRoom.mock(isSpace: true)
        ])
        try await deferred.fulfill()
        #expect(context.viewState.topLevelSpaces.count == 1)
    }
    
    @Test("Selecting a space asks to present it")
    func selectSpace() async throws {
        let selectedSpace = topLevelSpacesSubject.value[0]
        let deferred = deferFulfillment(viewModel.actionsPublisher) { _ in true }
        viewModel.context.send(viewAction: .spaceAction(.select(selectedSpace)))
        let action = try await deferred.fulfill()
        
        switch action {
        case .selectSpace(let spaceRoomListProxy) where spaceRoomListProxy.id == selectedSpace.id:
            break
        default:
            Issue.record("The action should select the space.")
        }
    }
    
    @Test("Selecting another account asks to switch to it")
    func switchAccount() async throws {
        userSettings.app.hasSeenMultiAccountGestureBanner = false
        
        let deferred = deferFulfillment(viewModel.actionsPublisher) { $0.switchAccountUserID == "@other:client.com" }
        context.send(viewAction: .avatarAction(.switchAccount(userID: "@other:client.com")))
        try await deferred.fulfill()
        #expect(userSettings.app.hasSeenMultiAccountGestureBanner)
    }
}

private extension SpacesScreenViewModelAction {
    var switchAccountUserID: String? {
        switch self {
        case .switchAccount(let userID): userID
        default: nil
        }
    }
}

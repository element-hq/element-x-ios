//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct ClientProxyTests {
    @Test("Looking up an unknown room finishes once an account without any rooms has loaded")
    func unknownRoomOnEmptyAccount() async throws {
        // Given an account without any rooms, whose room list is still loading.
        let roomList = RoomListSDKMock(.init(loadingState: .notLoaded))
        let roomListService = RoomListServiceSDKMock(.init(roomList: roomList))
        let client = ClientSDKMock(.init(userID: "@alice:matrix.org"))
        client.syncServiceReturnValue = SyncServiceBuilderSDKMock(.init(syncService: SyncServiceSDKMock(.init(roomListService: roomListService))))
        let clientProxy = try await ClientProxy(client: client,
                                                networkMonitor: NetworkMonitorMock(.init()),
                                                userSettings: UserSettings.mock(),
                                                analyticsService: AnalyticsServiceMock(.init()))
        #expect(!clientProxy.roomSummaryProvider.statePublisher.value.isLoaded)
        
        // The SDK publishes the empty list before it reports that the list has loaded.
        let entriesListener = try #require(roomList.entriesWithDynamicAdaptersPageSizeListenerReceivedArguments?.listener)
        let deferredRooms = deferFulfillment(clientProxy.roomSummaryProvider.roomListPublisher.dropFirst()) { $0.isEmpty }
        entriesListener.onUpdate(roomEntriesUpdate: [.reset(values: [])])
        try await deferredRooms.fulfill()
        
        // When looking up a room that the account isn't in and the room list finishes loading.
        let (lookups, continuation) = AsyncStream<Bool>.makeStream()
        let deferredLookup = deferFulfillment(lookups, message: "The lookup should finish.") { _ in true }
        Task {
            let room = await clientProxy.roomForIdentifier("!unknown:matrix.org")
            continuation.yield(room == nil)
        }
        
        let loadingStateListener = try #require(roomList.loadingStateListenerReceivedListener)
        let deferredState = deferFulfillment(clientProxy.roomSummaryProvider.statePublisher) { $0.isLoaded }
        roomList.loadingStateListenerReturnValue = .init(state: .loaded(maximumNumberOfRooms: 0), stateStream: TaskHandleSDKMock())
        loadingStateListener.onUpdate(state: .loaded(maximumNumberOfRooms: 0))
        try await deferredState.fulfill()
        
        // Then the lookup should finish without finding a room.
        #expect(try await deferredLookup.fulfill())
    }
}

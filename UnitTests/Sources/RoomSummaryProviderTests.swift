//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct RoomSummaryProviderTests {
    private let baseFilters: [RoomListEntriesDynamicFilterKind] = [.any(filters: [.all(filters: [.nonSpace, .nonLeft]),
                                                                                  .all(filters: [.space, .invite])]),
                                                                   .deduplicateVersions]
    
    var roomList: RoomListSDKMock!
    var dynamicEntriesController: RoomListDynamicEntriesControllerSDKMock!
    var roomSummaryProvider: RoomSummaryProvider!
    
    @Test("Default Rust filters are applied and combined with user filters")
    mutating func defaultRustFilters() {
        // Given a new room provider.
        setupProvider()
        
        // Then it should have the default Rust filters enabled.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 1)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: baseFilters))
        
        // When setting one of our user filters.
        roomSummaryProvider.setFilter(.all(filters: [.favourites]))
        
        // Then that filter should be added to the default Rust filters.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 2)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: [.all(filters: [.favourite, .joined])] + baseFilters))
    }
    
    @Test("Joined-only providers append the joined filter to default and search filters")
    mutating func joinedRoomsOnlyRustFilters() {
        // Given a new room provider that only includes joined rooms.
        setupProvider(includesOnlyJoinedRooms: true)
        
        // Then the joined filter should be added to the default Rust filters.
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: baseFilters + [.joined]))
        
        // When searching.
        roomSummaryProvider.setFilter(.search(query: "Foundation"))
        
        // Then the search should be restricted to joined rooms too.
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: [.normalizedMatchRoomName(pattern: "Foundation")] + baseFilters + [.joined]))
    }
    
    @Test("A filter set before attaching the room list is applied instead of the default filter")
    mutating func filterBeforeRoomList() {
        // Given a new room provider that is filtered before it has a room list.
        setupProvider(setsRoomList: false)
        roomSummaryProvider.setFilter(.search(query: "Foundation"))
        
        // When setting its room list.
        roomSummaryProvider.setRoomList(roomList)
        
        // Then the filter should be applied instead of the default one.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 1)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: [.normalizedMatchRoomName(pattern: "Foundation")] + baseFilters))
    }
    
    @Test("Low-priority filter toggles the non-low-priority Rust filter appropriately")
    mutating func lowPriorityRustFilters() {
        // Given a new room provider with the low priority filter enabled.
        setupProvider(isLowPriorityFilterEnabled: true)
        
        // Then the default Rust filters should include the non-low priority filter,
        // so that low priority rooms are hidden from the top of the room list.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 1)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: baseFilters + [.nonLowPriority]))
        
        // When setting the low priority filter.
        roomSummaryProvider.setFilter(.all(filters: [.lowPriority]))
        
        // Then the non-low priority filter should be replaced with the low priority filter.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 2)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: [.all(filters: [.lowPriority, .joined])] + baseFilters))
        
        // When setting another one of our filters.
        roomSummaryProvider.setFilter(.all(filters: [.rooms]))
        
        // Then the filter should be combined with the non-low priority filter.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 3)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: [.all(filters: [.category(expect: .group), .joined])] + baseFilters + [.nonLowPriority]))
    }
    
    @Test("Room identifier filters combine user filters with the requested room IDs")
    mutating func roomIdentifierFilters() {
        setupProvider()
        
        // Then it should have the default Rust filters enabled.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 1)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: baseFilters))
        
        // When setting one of our user filters.
        roomSummaryProvider.setFilter(.rooms(roomsIDs: ["SomeRoom"], filters: [.favourites]))
        
        // Then that filter should be added to the default Rust filters.
        #expect(dynamicEntriesController.setFilterKindCallsCount == 2)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: [.all(filters: [.favourite, .joined])] + baseFilters + [.identifiers(identifiers: ["SomeRoom"])]))
    }
    
    @Test("Beeper metadata distinguishes direct chats from groups and updates on membership or leave changes")
    func beeperMetadata() throws {
        var metadata = BeeperRoomMetadata()
        let result = try apply("""
        {
          "next_batch": "1",
          "account_data": {"events": [{"type": "m.direct", "content": {"@contact:test": ["!group:test", "!legacy:test", "!native:test"]}}]},
          "rooms": {"join": {
            "!dm:test": {"state": {"events": [
              {"type": "m.bridge", "state_key": "", "content": {"bridgebot": "@bot:test", "com.beeper.room_type.v2": "dm"}},
              {"type": "m.room.member", "state_key": "@me:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@bot:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@contact:test", "content": {"membership": "join", "displayname": "Contact", "avatar_url": "mxc://test/avatar"}}
            ]}},
            "!group:test": {"state": {"events": [
              {"type": "m.bridge", "state_key": "", "content": {"bridgebot": "@bot:test", "com.beeper.room_type.v2": "group_dm"}},
              {"type": "m.room.member", "state_key": "@me:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@bot:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@contact:test", "content": {"membership": "join"}}
            ]}},
            "!legacy:test": {"state": {"events": [
              {"type": "uk.half-shot.bridge", "state_key": "", "content": {"bridgebot": "@bot:test", "com.beeper.room_type": "dm"}},
              {"type": "io.element.functional_members", "state_key": "", "content": {"service_members": ["@helper:test"]}},
              {"type": "m.room.member", "state_key": "@me:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@contact:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@helper:test", "content": {"membership": "join"}}
            ]}},
            "!unknown:test": {"state": {"events": [
              {"type": "m.bridge", "state_key": "", "content": {"bridgebot": "@bot:test", "com.beeper.room_type": "dm"}},
              {"type": "m.room.member", "state_key": "@me:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@contact:test", "content": {"membership": "join"}}
            ]}},
            "!native:test": {"state": {"events": [
              {"type": "m.room.member", "state_key": "@me:test", "content": {"membership": "join"}},
              {"type": "m.room.member", "state_key": "@contact:test", "content": {"membership": "join"}}
            ]}}
          }}
        }
        """, to: &metadata)
        
        #expect(result["!dm:test"] == .direct(.init(userID: "@contact:test", displayName: "Contact", avatarURL: URL(string: "mxc://test/avatar"))))
        #expect(result["!group:test"] == .group)
        #expect(result["!legacy:test"] == .direct(.init(userID: "@contact:test")))
        #expect(result["!unknown:test"] == nil)
        #expect(result["!native:test"] == nil)
        
        let updated = try apply("""
        {
          "next_batch": "2",
          "rooms": {
            "join": {"!dm:test": {"timeline": {"events": [
              {"type": "m.room.member", "state_key": "@second:test", "content": {"membership": "join"}}
            ]}}},
            "leave": {"!legacy:test": {}}
          }
        }
        """, to: &metadata)
        
        #expect(updated["!dm:test"] == nil)
        #expect(updated["!legacy:test"] == nil)
        #expect(updated["!group:test"] == .group)
    }
    
    @Test("Beeper people and rooms filters share the chats presentation")
    mutating func beeperFilters() async throws {
        setupProvider(usesBeeperRoomPresentation: true)
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: baseFilters))
        
        roomSummaryProvider.setFilter(.all(filters: [.people]))
        #expect(dynamicEntriesController.setFilterKindReceivedInvocations.last == .all(filters: [.joined] + baseFilters))
        
        let direct = room(id: "!dm:test")
        let group = room(id: "!group:test")
        let native = room(id: "!native:test", isDM: true)
        
        let contact = UserProfile(userID: "@contact:test", displayName: "Contact")
        roomSummaryProvider.setBeeperPresentations(["!dm:test": .direct(contact), "!group:test": .group])
        let populated = deferFulfillment(roomSummaryProvider.roomListPublisher) { $0.count == 2 }
        let listener = try #require(roomList.entriesWithDynamicAdaptersPageSizeListenerReceivedArguments?.listener)
        listener.onUpdate(roomEntriesUpdate: [.reset(values: [direct, group, native])])
        try await populated.fulfill()
        let rooms = roomSummaryProvider.roomListPublisher.value
        #expect(rooms.map(\.id) == ["!dm:test", "!native:test"])
        #expect(rooms.first?.name == "Contact")
        #expect(rooms.first?.heroes == [contact])
        
        roomSummaryProvider.setFilter(.all(filters: [.rooms]))
        #expect(roomSummaryProvider.roomListPublisher.value.map(\.id) == ["!group:test"])
    }
    
    @Test("Reaching the bottom with an empty end range requests the next page once")
    mutating func reachingTheBottom() async throws {
        // Given a provider showing its first page of rooms.
        setupProvider(roomListPageSize: 10)
        try await loadRooms(count: 10)
        
        // When a picker reports reaching the bottom with an empty range at the end of the list.
        roomSummaryProvider.updateVisibleRange(10..<10)
        
        // Then the next page should be requested.
        #expect(dynamicEntriesController.addOnePageCallsCount == 1)
        
        // When reaching the bottom again before that page has loaded.
        roomSummaryProvider.updateVisibleRange(10..<10)
        
        // Then the request shouldn't be repeated.
        #expect(dynamicEntriesController.addOnePageCallsCount == 1)
    }
    
    @Test("Scrolling within half a page of the bottom prefetches the next page")
    mutating func scrollingNearTheBottom() async throws {
        // Given a provider showing its first page of rooms.
        setupProvider(roomListPageSize: 10)
        try await loadRooms(count: 10)
        
        // When scrolling to more than half a page away from the bottom.
        roomSummaryProvider.updateVisibleRange(0..<4)
        
        // Then no page should be requested yet.
        #expect(dynamicEntriesController.addOnePageCallsCount == 0)
        
        // When scrolling to half a page away from the bottom.
        roomSummaryProvider.updateVisibleRange(1..<5)
        
        // Then the next page should be requested.
        #expect(dynamicEntriesController.addOnePageCallsCount == 1)
    }
    
    @Test("Reaching the top with an empty start range does not request a page")
    mutating func reachingTheTop() async throws {
        // Given a provider with fewer rooms than half a page.
        setupProvider(roomListPageSize: 10)
        try await loadRooms(count: 4)
        
        // When a picker reports reaching the top with an empty range at the start of the list.
        roomSummaryProvider.updateVisibleRange(0..<0)
        
        // Then no page should be requested.
        #expect(dynamicEntriesController.addOnePageCallsCount == 0)
    }
    
    // MARK: - Helpers
    
    private enum TestError: Error {
        case missingRoomInfo
    }
    
    private func apply(_ json: String, to metadata: inout BeeperRoomMetadata) throws -> [String: BeeperRoomPresentation] {
        let response = try JSONDecoder().decode(BeeperRoomMetadata.Response.self, from: Data(json.utf8))
        return metadata.apply(response, ownUserID: "@me:test")
    }
    
    private func room(id: String, isDM: Bool = false) -> RoomSDKMock {
        let room = RoomSDKMock()
        room.idReturnValue = id
        room.latestEventReturnValue = LatestEventValue.none
        room.roomInfoReturnValue = RoomInfo(id: id,
                                            encryptionState: .notEncrypted,
                                            creators: nil,
                                            displayName: id,
                                            rawName: nil,
                                            topic: nil,
                                            avatarUrl: nil,
                                            isDirect: isDM,
                                            isDm: isDM,
                                            isPublic: false,
                                            isSpace: false,
                                            successorRoom: nil,
                                            isFavourite: false,
                                            isLowPriority: false,
                                            canonicalAlias: nil,
                                            alternativeAliases: [],
                                            membership: .joined,
                                            inviter: nil,
                                            heroes: [],
                                            activeMembersCount: 3,
                                            invitedMembersCount: 0,
                                            joinedMembersCount: 3,
                                            activeServiceMembersCount: 0,
                                            serviceMembers: [],
                                            highlightCount: 0,
                                            notificationCount: 0,
                                            cachedUserDefinedNotificationMode: nil,
                                            hasRoomCall: false,
                                            activeRoomCallParticipants: [],
                                            activeRoomCallConsensusIntent: .none,
                                            isMarkedUnread: false,
                                            numUnreadMessages: 0,
                                            numUnreadNotifications: 0,
                                            numUnreadMentions: 0,
                                            pinnedEventIds: [],
                                            joinRule: nil,
                                            historyVisibility: .joined,
                                            powerLevels: nil,
                                            roomVersion: nil,
                                            privilegedCreatorsRole: false)
        return room
    }
    
    private mutating func setupProvider(isLowPriorityFilterEnabled: Bool = false,
                                        includesOnlyJoinedRooms: Bool = false,
                                        roomListPageSize: UInt32 = 100,
                                        setsRoomList: Bool = true,
                                        usesBeeperRoomPresentation: Bool = false) {
        let userSettings = UserSettings.mock()
        userSettings.app.lowPriorityFilterEnabled = isLowPriorityFilterEnabled
        
        let stateEventStringBuilder = RoomStateEventStringBuilder(userID: "@me:matrix.org")
        let attributedStringBuilder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let eventStringBuilder = RoomEventStringBuilder(stateEventStringBuilder: stateEventStringBuilder,
                                                        messageEventStringBuilder: RoomMessageEventStringBuilder(attributedStringBuilder: attributedStringBuilder,
                                                                                                                 style: .senderPrefixed),
                                                        shouldPrefixSenderName: true)
        
        roomSummaryProvider = RoomSummaryProvider(roomListService: RoomListServiceSDKMock(),
                                                  eventStringBuilder: eventStringBuilder,
                                                  name: "Test",
                                                  includesOnlyJoinedRooms: includesOnlyJoinedRooms,
                                                  roomListPageSize: roomListPageSize,
                                                  notificationSettings: NotificationSettingsProxyMock(with: .init()),
                                                  userSettings: userSettings,
                                                  usesBeeperRoomPresentation: usesBeeperRoomPresentation)
        
        dynamicEntriesController = RoomListDynamicEntriesControllerSDKMock()
        dynamicEntriesController.setFilterKindReturnValue = true
        let dynamicAdaptersResult = RoomListEntriesWithDynamicAdaptersResultSDKMock()
        dynamicAdaptersResult.controllerReturnValue = dynamicEntriesController
        roomList = RoomListSDKMock()
        roomList.entriesWithDynamicAdaptersPageSizeListenerReturnValue = dynamicAdaptersResult
        roomList.loadingStateListenerReturnValue = .some(.init(state: .notLoaded, stateStream: TaskHandleSDKMock()))
        
        if setsRoomList {
            roomSummaryProvider.setRoomList(roomList)
        }
    }
    
    private func loadRooms(count: Int) async throws {
        let listener = try #require(roomList.entriesWithDynamicAdaptersPageSizeListenerReceivedArguments?.listener)
        let rooms = (0..<count).map { index in
            let room = RoomSDKMock()
            room.idReturnValue = "!room\(index):matrix.org"
            room.latestEventReturnValue = LatestEventValue.none
            // Only the room count matters, so placeholder summaries avoid mocking a whole RoomInfo.
            room.roomInfoThrowableError = TestError.missingRoomInfo
            return room
        }
        
        let deferred = deferFulfillment(roomSummaryProvider.roomListPublisher) { $0.count == count }
        listener.onUpdate(roomEntriesUpdate: [.append(values: rooms)])
        try await deferred.fulfill()
    }
}

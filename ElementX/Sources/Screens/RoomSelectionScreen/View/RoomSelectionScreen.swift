//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct RoomSelectionScreen: View {
    @ObservedObject var context: RoomSelectionScreenViewModel.Context
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                if context.viewState.showsAccountSwitcher {
                    accountSwitcher
                }
                
                Section {
                    content
                } header: {
                    selectedRooms
                }
            }
        }
        .animation(.easeInOut, value: context.viewState.selectedRooms.isEmpty)
        // The rooms scroll beneath a solid background, without the glass effect of iOS 26+.
        .backportScrollEdgeEffectHidden()
        .background(Color.compound.bgSubtleSecondaryLevel0.ignoresSafeArea())
        .toolbarBackground(Color.compound.bgSubtleSecondaryLevel0, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationTitle(L10n.screenRoomlistMainSpaceTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .roomSelectionSearch(query: $context.searchQuery)
        .disableAutocorrection(true)
    }
    
    /// The account switcher, which scrolls away with the rooms.
    private var accountSwitcher: some View {
        AccountSwitcherView(currentAccount: context.viewState.selectedAccount,
                            otherAccounts: context.viewState.otherAccounts,
                            isExpanded: $context.isAccountSwitcherExpanded) { userID in
            withAnimation {
                context.send(viewAction: .selectAccount(userID: userID))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 24)
    }
    
    /// The picked rooms, pinned above the rooms as they scroll, sliding and fading in when the first room is picked.
    private var selectedRooms: some View {
        ZStack {
            if !context.viewState.selectedRooms.isEmpty {
                SelectedItemsCarousel(rooms: context.viewState.selectedRooms, mediaProvider: context.viewState.selectedAccount.mediaProvider) { room in
                    context.send(viewAction: .removeRoom(roomID: room.id))
                }
                .padding(.vertical, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        // Without picked rooms the stack has no width, which would make it grow out of its centre.
        .frame(maxWidth: .infinity)
        .background(Color.compound.bgSubtleSecondaryLevel0)
        .clipped()
    }
    
    @ViewBuilder
    private var content: some View {
        if context.viewState.hasRoomListError {
            roomListError
        } else if context.viewState.showsNoResults {
            noResults
        } else {
            rooms
        }
    }
    
    private var rooms: some View {
        VStack(spacing: 0) {
            if context.viewState.isSearching {
                Text(L10n.commonResultsFor(context.searchQuery))
                    .compoundListSectionHeader()
                    .textCase(.none)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16 + ListRowPadding.horizontal)
                    .padding(.top, 15)
                    .padding(.bottom, 8)
            }
            
            LazyVStack(spacing: 0) {
                // Replace these with ScrollView's `scrollPosition` when dropping iOS 16.
                emptyRectangle
                    .onAppear {
                        context.send(viewAction: .reachedTop)
                    }
                
                ForEach(context.viewState.rooms) { room in
                    let isSelected = context.viewState.selectedRooms.contains { $0.id == room.id }
                    RoomSelectionListRow(room: room,
                                         isSelected: isSelected,
                                         showsSeparator: room.id != context.viewState.rooms.last?.id,
                                         mediaProvider: context.viewState.selectedAccount.mediaProvider) {
                        context.send(viewAction: .toggleRoom(roomID: room.id))
                    }
                    .disabled(!isSelected && context.viewState.isAtRoomSelectionLimit)
                }
                
                emptyRectangle
                    .onAppear {
                        context.send(viewAction: .reachedBottom)
                    }
            }
            .background(.compound.bgCanvasDefaultLevel1)
            .clipShape(roomsShape)
            .padding(.horizontal, 16)
        }
        .padding(.top, context.viewState.selectedRooms.isEmpty ? 8 : 24)
        .padding(.bottom, 16)
        // Moves the card and its rows as one block while the picked rooms slide in or out.
        .geometryGroup()
    }
    
    private var roomListError: some View {
        TitleAndIcon(title: L10n.commonSomethingWentWrong,
                     subtitle: L10n.screenRoomSelectErrorCannotLoadRooms,
                     icon: \.errorSolid,
                     iconStyle: .alertSolid)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 40)
    }
    
    private var noResults: some View {
        VStack(spacing: 8) {
            Text(L10n.commonNoResults)
                .font(.compound.headingMDBold)
                .foregroundStyle(.compound.textPrimary)
            
            Text(L10n.commonNoResultsFor(context.searchQuery))
                .font(.compound.bodyMD)
                .foregroundStyle(.compound.textSecondary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 24)
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
    
    /// The greedy size of Rectangle can create an issue with the navigation bar when the search is highlighted, so is best to use a fixed frame instead of hidden() or EmptyView()
    private var emptyRectangle: some View {
        Rectangle()
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }
    
    private var roomsShape: AnyShape {
        if #available(iOS 26, *) {
            AnyShape(ConcentricRectangle(corners: .concentric(minimum: 26)))
        } else {
            AnyShape(RoundedRectangle(cornerRadius: 10))
        }
    }
    
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            ToolbarButton(role: .cancel) {
                context.send(viewAction: .cancel)
            }
        }
        
        ToolbarItem(placement: .confirmationAction) {
            ToolbarButton(role: .confirm(title: L10n.actionShare)) {
                context.send(viewAction: .confirm)
            }
            .disabled(context.viewState.selectedRooms.isEmpty)
        }
    }
}

private struct RoomSelectionListRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.pixelLength) private var pixelLength
    
    let room: RoomSelectionRoom
    let isSelected: Bool
    let showsSeparator: Bool
    let mediaProvider: MediaProviderProtocol?
    let action: () -> Void
    
    @ScaledMetric private var selectionIconSize = 24
    @ScaledMetric private var avatarSize = Avatars.Size.room(on: .roomSelection).value
    
    var body: some View {
        ListRow(label: .avatar(title: room.title,
                               description: room.description,
                               icon: avatar),
                kind: .multiSelection(isSelected: isSelected, action: action))
            .overlay(alignment: .bottom) {
                if showsSeparator {
                    ListRowColor.separatorTint
                        .frame(height: pixelLength)
                        .padding(.leading, separatorInset)
                }
            }
            // Moves the swapped selection icon along with the row while the picked rooms slide in or out.
            .geometryGroup()
            .accessibilityIdentifier(A11yIdentifiers.roomSelectionScreen.roomName(room.title))
    }
    
    @ViewBuilder
    private var avatar: some View {
        if dynamicTypeSize < .accessibility3 {
            RoomAvatarImage(avatar: room.avatar,
                            avatarSize: .room(on: .roomSelection),
                            mediaProvider: mediaProvider)
                .dynamicTypeSize(dynamicTypeSize < .accessibility1 ? dynamicTypeSize : .accessibility1)
                .accessibilityHidden(true)
        }
    }
    
    /// Where the row's text starts: after the selection circle, the row's padding and the avatar when it's shown.
    private var separatorInset: CGFloat {
        let textInset = ListRowPadding.horizontal + selectionIconSize + ListRowPadding.horizontal
        return dynamicTypeSize < .accessibility3 ? textInset + avatarSize + ListRowPadding.labelIconSpacing : textInset
    }
}

private extension View {
    /// Adds the search field, which iOS 26 places at the bottom of the screen on iPhone.
    @ViewBuilder
    func roomSelectionSearch(query: Binding<String>) -> some View {
        if #available(iOS 26, *) {
            searchable(text: query, prompt: L10n.screenRoomSelectSearchPlaceholder)
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                .compoundSearchField()
        } else {
            searchController(query: query, placeholder: L10n.screenRoomSelectSearchPlaceholder, showsCancelButton: false)
                .compoundSearchField()
        }
    }
}

// MARK: - Previews

struct RoomSelectionScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = makeViewModel()
    static let selectedViewModel = makeViewModel(selectedRoomIDs: ["2", "3"])
    static let atLimitViewModel = makeViewModel(selectedRoomIDs: ["1", "2", "3", "4", "5"])
    static let resultsViewModel = makeViewModel(searchQuery: "Foundation and")
    static let noResultsViewModel = makeViewModel(searchQuery: "Nothing matches this")
    static let accountsViewModel = makeViewModel(hasOtherAccounts: true)
    static let accountsExpandedViewModel = makeViewModel(hasOtherAccounts: true, isAccountSwitcherExpanded: true)
    static let accountsSelectedViewModel = makeViewModel(selectedRoomIDs: ["2", "3"], hasOtherAccounts: true)
    static let errorViewModel = makeViewModel(hasOtherAccounts: true, isOffline: true)
    
    static var previews: some View {
        ElementNavigationStack {
            RoomSelectionScreen(context: viewModel.context)
        }
        .previewDisplayName("Rooms")
        
        ElementNavigationStack {
            RoomSelectionScreen(context: selectedViewModel.context)
        }
        .previewDisplayName("Selected")
        
        ElementNavigationStack {
            RoomSelectionScreen(context: atLimitViewModel.context)
        }
        .previewDisplayName("At limit")
        
        ElementNavigationStack {
            RoomSelectionScreen(context: resultsViewModel.context)
        }
        .previewDisplayName("Results")
        .snapshotPreferences(expect: resultsViewModel.context.$viewState.map { $0.rooms.count == 2 },
                             precision: 0.999) // The search field's clear button renders inconsistently in snapshots.
        
        ElementNavigationStack {
            RoomSelectionScreen(context: noResultsViewModel.context)
        }
        .previewDisplayName("No results")
        .snapshotPreferences(expect: noResultsViewModel.context.$viewState.map(\.showsNoResults),
                             precision: 0.999)
        
        ElementNavigationStack {
            RoomSelectionScreen(context: accountsViewModel.context)
        }
        .previewDisplayName("Accounts")
        
        ElementNavigationStack {
            RoomSelectionScreen(context: accountsExpandedViewModel.context)
        }
        .previewDisplayName("Accounts expanded")
        
        ElementNavigationStack {
            RoomSelectionScreen(context: accountsSelectedViewModel.context)
        }
        .previewDisplayName("Accounts selected")
        
        ElementNavigationStack {
            RoomSelectionScreen(context: errorViewModel.context)
        }
        .previewDisplayName("Error")
    }
    
    static func makeViewModel(selectedRoomIDs: [String] = [],
                              searchQuery: String? = nil,
                              hasOtherAccounts: Bool = false,
                              isAccountSwitcherExpanded: Bool = false,
                              isOffline: Bool = false) -> RoomSelectionScreenViewModel {
        let userSession = makeUserSession(userID: "@alice:example.com", displayName: "Alice", isLoaded: !isOffline)
        var sessions = [userSession]
        if hasOtherAccounts {
            sessions.append(makeUserSession(userID: "@bob:matrix.org", displayName: "Bob", unreadCount: 5))
            sessions.append(makeUserSession(userID: "@charlie:element.io", displayName: nil))
        }
        
        let networkMonitor = NetworkMonitorMock(.init(reachabilityPublisher: .init(isOffline ? .unreachable : .reachable)))
        let viewModel = RoomSelectionScreenViewModel(payload: .text(roomID: nil, text: "Shared text"),
                                                     userSession: userSession,
                                                     sessionsPublisher: .init(sessions),
                                                     appMediator: AppMediatorMock(.init(networkMonitor: networkMonitor)),
                                                     userIndicatorController: UserIndicatorControllerMock())
        
        for roomID in selectedRoomIDs {
            viewModel.context.send(viewAction: .toggleRoom(roomID: roomID))
        }
        
        if let searchQuery {
            viewModel.context.searchQuery = searchQuery
        }
        
        viewModel.context.isAccountSwitcherExpanded = isAccountSwitcherExpanded
        
        return viewModel
    }
    
    private static func makeUserSession(userID: String, displayName: String?, unreadCount: Int = 0, isLoaded: Bool = true) -> UserSessionMock {
        let clientProxy = ClientProxyMock(.init(userID: userID, displayName: displayName))
        clientProxy.alternateRoomSummaryProvider = RoomSummaryProviderMock(.init(state: isLoaded ? .loaded(.mockRooms) : .loading))
        return UserSessionMock(.init(clientProxy: clientProxy,
                                     notificationService: NotificationServiceMock(.init(userID: userID, badgeCount: unreadCount))))
    }
}

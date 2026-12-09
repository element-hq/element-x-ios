//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

typealias RoomSelectionScreenViewModelType = StateStoreViewModel<RoomSelectionScreenViewState, RoomSelectionScreenViewAction>

class RoomSelectionScreenViewModel: RoomSelectionScreenViewModelType, RoomSelectionScreenViewModelProtocol {
    private let payload: ShareExtensionPayload
    private let sessionsPublisher: CurrentValuePublisher<[UserSessionProtocol], Never>
    private let appMediator: AppMediatorProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let shareSender = RoomSelectionScreenShareSender()
    
    /// The chosen account's session, `nil` once no signed in account is left.
    private var userSession: UserSessionProtocol?
    private var roomSummaryProviderCancellables = Set<AnyCancellable>()
    private var isSharing = false
    
    private var actionsSubject: PassthroughSubject<RoomSelectionScreenViewModelAction, Never> = .init()
    
    var actionsPublisher: AnyPublisher<RoomSelectionScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private var roomSummaryProvider: RoomSummaryProviderProtocol? {
        userSession?.clientProxy.alternateRoomSummaryProvider
    }
    
    init(payload: ShareExtensionPayload,
         userSession: UserSessionProtocol,
         sessionsPublisher: CurrentValuePublisher<[UserSessionProtocol], Never>,
         appMediator: AppMediatorProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.payload = payload
        self.userSession = userSession
        self.sessionsPublisher = sessionsPublisher
        self.appMediator = appMediator
        self.userIndicatorController = userIndicatorController
        
        super.init(initialViewState: RoomSelectionScreenViewState(selectedAccount: UserSessionDetails(userSession: userSession)))
        
        observeRoomSummaryProvider()
        
        sessionsPublisher
            .sink { [weak self] sessions in
                self?.updateAccounts(with: sessions)
            }
            .store(in: &cancellables)
        
        appMediator.networkMonitor.reachabilityPublisher
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.showRoomListErrorIfNeeded()
            }
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.bindings.searchQuery)
            .removeDuplicates()
            .sink { [weak self] searchQuery in
                self?.applySearchFilter(searchQuery)
            }
            .store(in: &cancellables)
    }
    
    override func process(viewAction: RoomSelectionScreenViewAction) {
        switch viewAction {
        case .cancel:
            actionsSubject.send(.dismiss)
        case .confirm:
            confirm()
        case .selectAccount(let userID):
            selectAccount(userID: userID)
        case .toggleRoom(let roomID):
            toggleRoom(roomID: roomID)
        case .removeRoom(let roomID):
            removeRoom(roomID: roomID)
        case .reachedTop:
            updateVisibleRange(edge: .top)
        case .reachedBottom:
            updateVisibleRange(edge: .bottom)
        }
    }
    
    func stop() {
        // This is a shared provider so we should reset the filtering when we are done with the view
        roomSummaryProvider?.setFilter(.all(filters: []))
    }
    
    // MARK: - Private
    
    /// Shares the payload with the picked rooms: text for a single room goes to its composer, media is previewed before it's sent.
    private func confirm() {
        let roomIDs = state.selectedRooms.map(\.id)
        guard let firstRoomID = roomIDs.first, let userSession, !isSharing else { return }
        
        // Ends search editing first, or the search keyboard can stay up over the media preview and come back after it.
        appMediator.windowManager.mainWindow?.endEditing(true)
        
        switch payload {
        case .text where roomIDs.count == 1:
            actionsSubject.send(.openRoomWithPayload(roomID: firstRoomID, userID: userSession.clientProxy.userID))
        case .text(_, _, let text):
            sendText(text, toRoomIDs: roomIDs, using: userSession)
        case .mediaFiles(_, _, let mediaFiles):
            previewMedia(at: mediaFiles.map(\.url), forRoomIDs: roomIDs, using: userSession)
        }
    }
    
    /// Sends the text to the picked rooms, keeping the share sheet open when none of them got it.
    private func sendText(_ text: String, toRoomIDs roomIDs: [String], using userSession: UserSessionProtocol) {
        isSharing = true
        showLoadingIndicator()
        
        Task {
            defer {
                isSharing = false
                hideLoadingIndicator()
            }
            
            let sentRoomCount = await shareSender.send(text: text, toRoomIDs: roomIDs, using: userSession)
            
            if sentRoomCount == 0 {
                MXLog.error("The share sheet failed sending to all \(roomIDs.count) rooms.")
                showFailureToast()
            } else {
                finishSharing(sentRoomCount: sentRoomCount, pickedRoomIDs: roomIDs, isFailureShown: false, userID: userSession.clientProxy.userID)
            }
        }
    }
    
    /// Previews the media for the picked rooms, the preview then sends it to each of their timelines.
    private func previewMedia(at mediaURLs: [URL], forRoomIDs roomIDs: [String], using userSession: UserSessionProtocol) {
        isSharing = true
        
        Task {
            defer { isSharing = false }
            
            var mediaSenders: [MediaSenderProtocol] = []
            for roomID in roomIDs {
                guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
                    MXLog.error("Failed sharing to \(roomID), the room isn't joined.")
                    showFailureToast()
                    return
                }
                mediaSenders.append(roomProxy.timeline)
            }
            
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            actionsSubject.send(.presentMediaUploadPreview(mediaURLs: mediaURLs, mediaSenders: mediaSenders, userSession: userSession, continuation: continuation))
            
            // The preview shows any failure itself, and the share sheet stays when no room got the media.
            for await sentRoomCount in stream where sentRoomCount > 0 {
                finishSharing(sentRoomCount: sentRoomCount, pickedRoomIDs: roomIDs, isFailureShown: true, userID: userSession.clientProxy.userID)
            }
        }
    }
    
    /// Finishes the share in the account once rooms got it. The only picked room opens, otherwise the account's chats show
    /// with a toast saying how many rooms got it, or that some of them didn't, unless a failure was already shown.
    private func finishSharing(sentRoomCount: Int, pickedRoomIDs: [String], isFailureShown: Bool, userID: String) {
        MXLog.info("The share sheet sent to \(sentRoomCount) of \(pickedRoomIDs.count) rooms with \(userID).")
        
        if pickedRoomIDs.count == 1, let roomID = pickedRoomIDs.first {
            actionsSubject.send(.openRoom(roomID: roomID, userID: userID))
            return
        }
        
        // The toast follows the action, as switching to the account retracts any toast shown before.
        actionsSubject.send(.openRoomList(userID: userID))
        
        if sentRoomCount == pickedRoomIDs.count {
            userIndicatorController.submitIndicator(UserIndicator(title: L10n.screenRoomSelectSentToast(sentRoomCount)))
        } else if !isFailureShown {
            showFailureToast()
        }
    }
    
    private func selectAccount(userID: String) {
        guard let newUserSession = sessionsPublisher.value.first(where: { $0.clientProxy.userID == userID }) else { return }
        
        MXLog.info("The share sheet switched to \(userID).")
        switchAccount(to: newUserSession)
        updateAccounts(with: sessionsPublisher.value)
    }
    
    /// Lists the account's chats instead, forgetting the picked chats as they belong to the previous account.
    private func switchAccount(to newUserSession: UserSessionProtocol) {
        // This is a shared provider so reset the filtering before switching accounts.
        roomSummaryProvider?.setFilter(.all(filters: []))
        
        userSession = newUserSession
        state.selectedAccount = UserSessionDetails(userSession: newUserSession)
        state.selectedRooms = []
        state.bindings.isAccountPickerExpanded = false
        
        observeRoomSummaryProvider()
        applySearchFilter(state.bindings.searchQuery)
    }
    
    /// Updates the accounts from the signed in sessions, switching to the active account when the chosen account's session went away.
    private func updateAccounts(with sessions: [UserSessionProtocol]) {
        if let selectedSession = sessions.first(where: { $0.clientProxy.userID == state.selectedAccount.userID }) {
            state.selectedAccount = UserSessionDetails(userSession: selectedSession)
        } else if let activeSession = sessions.first {
            // The sessions come most recently active first.
            MXLog.info("The share sheet's account \(state.selectedAccount.userID) went away, switching to \(activeSession.clientProxy.userID).")
            switchAccount(to: activeSession)
        } else if userSession != nil {
            MXLog.info("The share sheet's last account \(state.selectedAccount.userID) went away.")
            userSession = nil
            observeRoomSummaryProvider()
        }
        
        let selectedUserID = state.selectedAccount.userID
        state.otherAccounts = sessions
            .filter { $0.clientProxy.userID != selectedUserID }
            .map(UserSessionDetails.init)
        
        showRoomListErrorIfNeeded()
    }
    
    /// Observes the chosen account's chats, replacing the previous account's observations.
    private func observeRoomSummaryProvider() {
        roomSummaryProviderCancellables.removeAll()
        
        if let roomSummaryProvider {
            roomSummaryProvider.roomListPublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.updateRooms()
                }
                .store(in: &roomSummaryProviderCancellables)
            
            roomSummaryProvider.statePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.showRoomListErrorIfNeeded()
                }
                .store(in: &roomSummaryProviderCancellables)
        }
        
        updateRooms()
        showRoomListErrorIfNeeded()
    }
    
    private func applySearchFilter(_ searchQuery: String) {
        if searchQuery.isEmpty {
            roomSummaryProvider?.setFilter(.all(filters: []))
        } else {
            roomSummaryProvider?.setFilter(.search(query: searchQuery))
        }
    }
    
    /// Shows the error when the chosen account's chats never loaded while offline, or no signed in account is left.
    /// A loaded list without any chats isn't an error, nor is one that's still loading while online.
    private func showRoomListErrorIfNeeded() {
        let hasRoomListError = if let roomSummaryProvider {
            !roomSummaryProvider.statePublisher.value.isLoaded && appMediator.networkMonitor.reachabilityPublisher.value != .reachable
        } else {
            true
        }
        
        guard hasRoomListError != state.hasRoomListError else { return }
        
        if hasRoomListError {
            MXLog.info("The share sheet can't list the chats of \(state.selectedAccount.userID).")
            state.selectedRooms = []
        }
        state.hasRoomListError = hasRoomListError
    }
    
    private func toggleRoom(roomID: String) {
        if state.selectedRooms.contains(where: { $0.id == roomID }) {
            removeRoom(roomID: roomID)
        } else if !state.isAtRoomSelectionLimit, let room = state.rooms.first(where: { $0.id == roomID }) {
            state.selectedRooms.append(room)
        }
    }
    
    /// Removes the room by ID, as a search may have filtered it out of the list.
    private func removeRoom(roomID: String) {
        state.selectedRooms.removeAll { $0.id == roomID }
    }
    
    private func updateRooms() {
        var rooms = [RoomSelectionRoom]()
        
        for summary in roomSummaryProvider?.roomListPublisher.value ?? [] where !summary.isTombstoned {
            rooms.append(.init(id: summary.id,
                               title: summary.name,
                               description: summary.roomListDescription,
                               avatar: summary.avatar))
        }
        
        state.rooms = rooms
    }
    
    /// The actual range values don't matter as long as they contain the lower
    /// or upper bounds. updateVisibleRange is a hybrid API that powers both
    /// sliding sync visible range update and list paginations
    /// For lists other than the home screen one we don't care about visible ranges,
    /// we just need the respective bounds to be there to trigger a next page load or
    /// a reset to just one page
    private func updateVisibleRange(edge: UIRectEdge) {
        guard let roomSummaryProvider else { return }
        
        switch edge {
        case .top:
            roomSummaryProvider.updateVisibleRange(0..<0)
        case .bottom:
            let roomCount = roomSummaryProvider.roomListPublisher.value.count
            roomSummaryProvider.updateVisibleRange(roomCount..<roomCount)
        default:
            break
        }
    }
    
    private static let loadingIndicatorID = "\(RoomSelectionScreenViewModel.self)-Loading"
    
    private func showLoadingIndicator() {
        userIndicatorController.submitIndicator(UserIndicator(id: Self.loadingIndicatorID,
                                                              type: .modal,
                                                              title: L10n.commonLoading,
                                                              persistent: true))
    }
    
    private func hideLoadingIndicator() {
        userIndicatorController.retractIndicatorWithId(Self.loadingIndicatorID)
    }
    
    private func showFailureToast() {
        userIndicatorController.submitIndicator(UserIndicator(title: L10n.errorUnknown))
    }
}

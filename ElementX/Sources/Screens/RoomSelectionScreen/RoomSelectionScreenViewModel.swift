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
    private let userSession: UserSessionProtocol
    private let roomSummaryProvider: RoomSummaryProviderProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let shareSender = RoomSelectionScreenShareSender()
    
    private var isSharing = false
    /// The found rooms in the order of the media preview's senders, and every room picked for the media.
    private var mediaShare: (roomIDs: [String], pickedRoomIDs: [String])?
    
    private var actionsSubject: PassthroughSubject<RoomSelectionScreenViewModelAction, Never> = .init()
    
    var actionsPublisher: AnyPublisher<RoomSelectionScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(payload: ShareExtensionPayload,
         userSession: UserSessionProtocol,
         roomSummaryProvider: RoomSummaryProviderProtocol,
         userIndicatorController: UserIndicatorControllerProtocol) {
        self.payload = payload
        self.userSession = userSession
        self.roomSummaryProvider = roomSummaryProvider
        self.userIndicatorController = userIndicatorController
        
        super.init(initialViewState: RoomSelectionScreenViewState(), mediaProvider: userSession.mediaProvider)
        
        roomSummaryProvider.roomListPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateRooms()
            }
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.bindings.searchQuery)
            .removeDuplicates()
            .sink { [weak self] searchQuery in
                if searchQuery.isEmpty {
                    self?.roomSummaryProvider.setFilter(.all(filters: []))
                } else {
                    self?.roomSummaryProvider.setFilter(.search(query: searchQuery))
                }
            }
            .store(in: &cancellables)
        
        updateRooms()
    }
    
    override func process(viewAction: RoomSelectionScreenViewAction) {
        switch viewAction {
        case .cancel:
            actionsSubject.send(.dismiss)
        case .confirm:
            confirm()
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
        roomSummaryProvider.setFilter(.all(filters: []))
    }
    
    func finishSharingMedia(sentRoomCount: Int) {
        guard let mediaShare else { return }
        self.mediaShare = nil
        
        guard sentRoomCount > 0 else {
            // The preview showed its failure, the share sheet stays to try again.
            MXLog.error("The share sheet failed sending media to all \(mediaShare.pickedRoomIDs.count) rooms.")
            return
        }
        
        // The preview showed a failure when one of the rooms it sent to got nothing.
        finishSharing(sentRoomCount: sentRoomCount,
                      pickedRoomIDs: mediaShare.pickedRoomIDs,
                      isFailureShown: sentRoomCount < mediaShare.roomIDs.count)
    }
    
    // MARK: - Private
    
    /// Shares the payload with the picked rooms: text for a single room goes to its composer, media is previewed before it's sent.
    private func confirm() {
        let roomIDs = state.selectedRooms.map(\.id)
        guard let firstRoomID = roomIDs.first, !isSharing else { return }
        
        switch payload {
        case .text where roomIDs.count == 1:
            actionsSubject.send(.openRoomWithPayload(roomID: firstRoomID))
        case .text(_, let text):
            sendText(text, toRoomIDs: roomIDs)
        case .mediaFiles(_, let mediaFiles):
            previewMedia(at: mediaFiles.map(\.url), forRoomIDs: roomIDs)
        }
    }
    
    /// Sends the text to the picked rooms, keeping the share sheet open when none of them got it.
    private func sendText(_ text: String, toRoomIDs roomIDs: [String]) {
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
                finishSharing(sentRoomCount: sentRoomCount, pickedRoomIDs: roomIDs, isFailureShown: false)
            }
        }
    }
    
    /// Previews the media for the picked rooms that are found, the preview then sends it to each of their timelines.
    private func previewMedia(at mediaURLs: [URL], forRoomIDs roomIDs: [String]) {
        isSharing = true
        
        Task {
            defer { isSharing = false }
            
            var foundRoomIDs: [String] = []
            var mediaSenders: [MediaSenderProtocol] = []
            for roomID in roomIDs {
                guard case let .joined(roomProxy) = await userSession.clientProxy.roomForIdentifier(roomID) else {
                    MXLog.error("Failed sharing to \(roomID), the room isn't joined.")
                    continue
                }
                foundRoomIDs.append(roomID)
                mediaSenders.append(roomProxy.timeline)
            }
            
            guard !mediaSenders.isEmpty else {
                MXLog.error("The share sheet found none of the \(roomIDs.count) rooms.")
                showFailureToast()
                return
            }
            
            mediaShare = (roomIDs: foundRoomIDs, pickedRoomIDs: roomIDs)
            actionsSubject.send(.presentMediaUploadPreview(mediaURLs: mediaURLs, mediaSenders: mediaSenders))
        }
    }
    
    /// Closes the share sheet once rooms got the share. The only picked room opens, several rooms get a toast
    /// saying how many got it, and a toast says when some of them didn't, unless a failure was already shown.
    private func finishSharing(sentRoomCount: Int, pickedRoomIDs: [String], isFailureShown: Bool) {
        MXLog.info("The share sheet sent to \(sentRoomCount) of \(pickedRoomIDs.count) rooms.")
        
        if sentRoomCount < pickedRoomIDs.count {
            if !isFailureShown {
                showFailureToast()
            }
            actionsSubject.send(.dismiss)
        } else if pickedRoomIDs.count == 1, let roomID = pickedRoomIDs.first {
            actionsSubject.send(.openRoom(roomID: roomID))
        } else {
            userIndicatorController.submitIndicator(UserIndicator(title: L10n.screenRoomSelectSentToast(sentRoomCount)))
            actionsSubject.send(.dismiss)
        }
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
        
        for summary in roomSummaryProvider.roomListPublisher.value where !summary.isTombstoned {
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

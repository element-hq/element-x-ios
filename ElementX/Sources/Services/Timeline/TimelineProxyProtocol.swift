//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import MatrixRustSDK

enum TimelineKind: Equatable {
    case live
    case detached
    case pinned
    case thread(rootEventID: String)
    
    enum MediaPresentation { case roomScreenLive, roomScreenDetached, roomScreenThread, pinnedEventsScreen, mediaFilesScreen }
    case media(MediaPresentation)
    
    var isThread: Bool {
        threadRootEventID != nil
    }
    
    var threadRootEventID: String? {
        switch self {
        case .thread(let rootEventID):
            rootEventID
        default:
            nil
        }
    }
}

enum TimelineFocus {
    case live
    case eventID(String)
    case thread(eventID: String)
    case pinned
}

enum TimelineAllowedMessageType {
    case audio, file, image, video, gallery
    
    /// The gallery attachments this type allows, so that a gallery event's attachments can be
    /// filtered client side to match. A gallery can't contain another gallery, hence the `nil`.
    var allowedGalleryItemType: TimelineAllowedGalleryItemType? {
        switch self {
        case .audio: .audio
        case .file: .file
        case .image: .image
        case .video: .video
        case .gallery: nil
        }
    }
}

/// The gallery attachments a timeline allows, mirroring the message types it is filtered to. The SDK can
/// only filter whole events, so a gallery's attachments are filtered by these client side. Unlike a
/// message type there's no gallery case, as a gallery can't contain another one.
enum TimelineAllowedGalleryItemType {
    case audio, file, image, video
}

extension [TimelineAllowedMessageType] {
    /// The gallery attachments these types allow, or `nil` when they place no restriction on them,
    /// which is the case for a timeline made up of galleries alone.
    var allowedGalleryItemTypes: [TimelineAllowedGalleryItemType]? {
        let types = compactMap(\.allowedGalleryItemType)
        return types.isEmpty ? nil : types
    }
}

enum TimelineProxyError: Error {
    case sdkError(Error)
}

// sourcery: AutoMockable
/// Element X proxies generally wrap the counterpart RustSDK objects while providing platform specific
/// interfaces. In this case it composes methods for interacting with a room's timeline and should be used alongside
/// the ``TimelineItemProviderProtocol`` which offers a reactive interface to timeline changes.
protocol TimelineProxyProtocol: MediaSenderProtocol {
    var timelineItemProvider: TimelineItemProviderProtocol { get }
    
    func subscribeForUpdates() async
    
    func fetchDetails(for eventID: String)
    
    func messageEventContent(for timelineItemID: TimelineItemIdentifier) async -> RoomMessageEventContentWithoutRelation?
    
    func retryDecryption(sessionIDs: [String]?)
    
    func paginateBackwards(requestSize: UInt16) async -> Result<Void, TimelineProxyError>
    func paginateForwards(requestSize: UInt16) async -> Result<Void, TimelineProxyError>
    
    func edit(_ eventOrTransactionID: TimelineItemIdentifier.EventOrTransactionID,
              newContent: EditedContent) async -> Result<Void, TimelineProxyError>
    
    func redact(_ eventOrTransactionID: TimelineItemIdentifier.EventOrTransactionID,
                reason: String?) async -> Result<Void, TimelineProxyError>
    
    func retrySend(_ eventOrTransactionID: TimelineItemIdentifier.EventOrTransactionID,
                   target: SendTarget) async -> Result<Bool, TimelineProxyError>
    
    func abortSend(_ eventOrTransactionID: TimelineItemIdentifier.EventOrTransactionID,
                   target: SendTarget) async -> Result<Bool, TimelineProxyError>
    
    func pin(eventID: String) async -> Result<Bool, TimelineProxyError>
    
    func unpin(eventID: String) async -> Result<Bool, TimelineProxyError>
    
    // MARK: - Sending
    
    func sendAudio(url: URL,
                   audioInfo: AudioInfo,
                   caption: String?,
                   requestHandle: @MainActor (SendAttachmentJoinHandleProtocol) -> Void) async -> Result<Void, TimelineProxyError>
    
    func sendFile(url: URL,
                  fileInfo: FileInfo,
                  caption: String?,
                  requestHandle: @MainActor (SendAttachmentJoinHandleProtocol) -> Void) async -> Result<Void, TimelineProxyError>
    
    func sendImage(url: URL,
                   thumbnailURL: URL,
                   imageInfo: ImageInfo,
                   caption: String?,
                   requestHandle: @MainActor (SendAttachmentJoinHandleProtocol) -> Void) async -> Result<Void, TimelineProxyError>
    
    func sendLocation(body: String,
                      geoURI: GeoURI,
                      description: String?,
                      zoomLevel: UInt8?,
                      assetType: AssetType?) async -> Result<Void, TimelineProxyError>
    
    func sendVideo(url: URL,
                   thumbnailURL: URL,
                   videoInfo: VideoInfo,
                   caption: String?,
                   requestHandle: @MainActor (SendAttachmentJoinHandleProtocol) -> Void) async -> Result<Void, TimelineProxyError>
    
    func sendVoiceMessage(url: URL,
                          audioInfo: AudioInfo,
                          waveform: [Float],
                          inReplyToEventID: String?,
                          requestHandle: @MainActor (SendAttachmentJoinHandleProtocol) -> Void) async -> Result<Void, TimelineProxyError>
    
    func sendGallery(itemInfos: [GalleryItemInfo],
                     caption: String?,
                     inReplyToEventID: String?) async -> Result<Void, TimelineProxyError>
    
    func sendReadReceipt(for eventID: String, type: ReceiptType) async -> Result<Void, TimelineProxyError>
    func markAsRead(receiptType: ReceiptType) async -> Result<Void, TimelineProxyError>
    
    /// The closest visible event at or before the user's `m.fully_read` marker, which may point to an
    /// event that isn't rendered. The marker's own event ID if neither is loaded.
    var fullyReadEventID: String? { get }
    /// Updates to ``fullyReadEventID``, delivered on the main actor.
    var fullyReadEventIDPublisher: AnyPublisher<String?, Never> { get }
    
    func sendMessageEventContent(_ messageContent: RoomMessageEventContentWithoutRelation) async -> Result<Void, TimelineProxyError>
    
    func sendMessage(_ message: String,
                     html: String?,
                     inReplyToEventID: String?,
                     intentionalMentions: IntentionalMentions) async -> Result<Void, TimelineProxyError>
    
    func toggleReaction(_ reaction: String, to eventID: TimelineItemIdentifier.EventOrTransactionID) async -> Result<Void, TimelineProxyError>
    
    func sendSticker(_ image: ImagePack.Image) async -> Result<Void, TimelineProxyError>
    
    func createPoll(question: String, answers: [String], maxSelections: Int, pollKind: Poll.Kind) async -> Result<Void, TimelineProxyError>
    
    func editPoll(original eventID: String,
                  question: String,
                  answers: [String],
                  maxSelections: Int,
                  pollKind: Poll.Kind) async -> Result<Void, TimelineProxyError>
    
    func sendPollResponse(pollStartID: String, answers: [String]) async -> Result<Void, TimelineProxyError>
    
    func endPoll(pollStartID: String, text: String) async -> Result<Void, TimelineProxyError>
    
    func getLoadedReplyDetails(eventID: String) async -> Result<InReplyToDetails, TimelineProxyError>
    
    func buildMessageContentFor(_ message: String,
                                html: String?,
                                intentionalMentions: Mentions) -> RoomMessageEventContentWithoutRelation
}

extension TimelineProxyProtocol {
    /// Sends the media as one gallery when galleries are enabled and there are several files, otherwise as one message per file.
    ///
    /// The caption goes on the first file that's sent, and a file that fails doesn't stop the others.
    /// - Returns: How many files were sent, or the last error when none of them were.
    func sendMedia(_ mediaInfos: [MediaInfo], caption: String?, galleryEnabled: Bool) async -> Result<Int, TimelineProxyError> {
        if galleryEnabled, mediaInfos.count > 1 {
            return await sendGallery(itemInfos: mediaInfos.map(\.galleryItemInfo), caption: caption, inReplyToEventID: nil).map { mediaInfos.count }
        }
        
        var sentCount = 0
        var lastError: TimelineProxyError?
        for mediaInfo in mediaInfos {
            switch await sendAttachment(mediaInfo, caption: sentCount == 0 ? caption : nil) {
            case .success:
                sentCount += 1
            case .failure(let error):
                MXLog.error("Failed sending a file with error: \(error)")
                lastError = error
            }
        }
        
        if sentCount == 0, let lastError {
            return .failure(lastError)
        }
        return .success(sentCount)
    }
    
    private func sendAttachment(_ mediaInfo: MediaInfo, caption: String?) async -> Result<Void, TimelineProxyError> {
        switch mediaInfo {
        case let .image(imageURL, thumbnailURL, imageInfo):
            await sendImage(url: imageURL, thumbnailURL: thumbnailURL, imageInfo: imageInfo, caption: caption) { _ in }
        case let .video(videoURL, thumbnailURL, videoInfo):
            await sendVideo(url: videoURL, thumbnailURL: thumbnailURL, videoInfo: videoInfo, caption: caption) { _ in }
        case let .audio(audioURL, audioInfo):
            await sendAudio(url: audioURL, audioInfo: audioInfo, caption: caption) { _ in }
        case let .file(fileURL, fileInfo):
            await sendFile(url: fileURL, fileInfo: fileInfo, caption: caption) { _ in }
        }
    }
}

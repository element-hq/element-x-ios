//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

final class MediaUploadPreviewScreenViewModelTests {
    var timelineProxy: TimelineProxyMock!
    var clientProxy: ClientProxyMock!
    var userIndicatorController: UserIndicatorControllerMock
    private let userSettings: UserSettings
    
    var viewModel: MediaUploadPreviewScreenViewModel!
    var context: MediaUploadPreviewScreenViewModel.Context {
        viewModel.context
    }
    
    enum TestError: Swift.Error {
        case unexpectedParameter
        case unknown
    }
    
    init() {
        userSettings = UserSettings.mock()
        userSettings.app.optimizeMediaUploads = false
        
        userIndicatorController = UserIndicatorControllerMock()
    }
    
    @Test("Cancelling while send waits for preparation sends nothing and shows no error")
    func cancelWhileSendWaitsForPreparation() async throws {
        // Given a screen whose media preparation is still running.
        let (startedStream, startedContinuation) = AsyncStream<Void>.makeStream()
        let (resumeStream, resumeContinuation) = AsyncStream<Void>.makeStream()
        defer { resumeContinuation.finish() }
        
        let preparationStarted = deferFulfillment(startedStream) { _ in true }
        setUpViewModel(urls: [imageURL], expectedCaption: nil) {
            startedContinuation.yield()
            var iterator = resumeStream.makeAsyncIterator()
            _ = await iterator.next() // Only returns once the preparation is cancelled.
            return .success(100 * 1024 * 1024)
        }
        try await preparationStarted.fulfill()
        
        // When sending and then dismissing the screen before the preparation finishes.
        context.send(viewAction: .send)
        let loadingFinished = deferFulfillment(context.observe(\.viewState.shouldDisableInteraction)) { !$0 }
        context.send(viewAction: .cancel)
        viewModel.stopProcessing() // Called by the coordinator when the screen is dismissed.
        try await loadingFinished.fulfill()
        
        // Then nothing is sent and no error is shown.
        #expect(timelineProxy.sendImageUrlThumbnailURLImageInfoCaptionRequestHandleCallsCount == 0)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 1, "Only the loading indicator should be shown")
        #expect(context.viewState.bindings.alertInfo == nil)
    }
    
    @Test("An image is sent without a caption")
    func imageUploadWithoutCaption() async throws {
        setUpViewModel(urls: [imageURL], expectedCaption: nil)
        context.caption = .init("")
        try await send()
    }
    
    @Test("An image with a blank caption is sent without a caption")
    func imageUploadWithBlankCaption() async throws {
        setUpViewModel(urls: [imageURL], expectedCaption: nil)
        context.caption = .init("     ")
        try await send()
    }
    
    @Test("An image is sent with its caption")
    func imageUploadWithCaption() async throws {
        let caption = "This is a really great image!"
        setUpViewModel(urls: [imageURL], expectedCaption: caption)
        context.caption = .init(string: caption)
        try await send()
    }
    
    @Test("A video is sent without a caption", .timeLimit(.minutes(2))) // Transcoding videos can be slow on a busy CI runner.
    func videoUploadWithoutCaption() async throws {
        setUpViewModel(urls: [videoURL], expectedCaption: nil)
        context.caption = .init("")
        // The preprocessor transcodes the video for real which can take a while on a busy CI runner.
        try await send(timeout: .seconds(60))
    }
    
    @Test("A video is sent with its caption", .timeLimit(.minutes(2))) // Transcoding videos can be slow on a busy CI runner.
    func videoUploadWithCaption() async throws {
        let caption = "Check out this video!"
        setUpViewModel(urls: [videoURL], expectedCaption: caption)
        context.caption = .init(string: caption)
        // The preprocessor transcodes the video for real which can take a while on a busy CI runner.
        try await send(timeout: .seconds(60))
    }
    
    @Test("An audio file is sent without a caption")
    func audioUploadWithoutCaption() async throws {
        setUpViewModel(urls: [audioURL], expectedCaption: nil)
        context.caption = .init("")
        try await send()
    }
    
    @Test("An audio file is sent with its caption")
    func audioUploadWithCaption() async throws {
        let caption = "Listen to this!"
        setUpViewModel(urls: [audioURL], expectedCaption: caption)
        context.caption = .init(string: caption)
        try await send()
    }
    
    @Test("A file is sent without a caption")
    func fileUploadWithoutCaption() async throws {
        setUpViewModel(urls: [fileURL], expectedCaption: nil)
        context.caption = .init("")
        try await send()
    }
    
    @Test("A file is sent with its caption")
    func fileUploadWithCaption() async throws {
        let caption = "Please will you check my article."
        setUpViewModel(urls: [fileURL], expectedCaption: caption)
        context.caption = .init(string: caption)
        try await send()
    }
    
    @Test("A processing failure keeps the screen visible and shows an error")
    func processingFailure() async throws {
        // Given an upload screen for a non-existent file.
        setUpViewModel(urls: [badImageURL], expectedCaption: nil)
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 0)
        
        // When attempting to send the file
        let deferredFailure = deferFailure(viewModel.actions, timeout: .milliseconds(300), message: "The screen should remain visible.") { $0.isDismiss }
        context.send(viewAction: .send)
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while sending.")
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 1) // Loading indicator
        
        // Then the failure should occur preventing the screen from being dismissed.
        // The interaction being re-enabled is what marks the end of the send, the timeout above only proves
        // that no dismissal happened within it — processing may still be in flight when it elapses.
        let deferredInteraction = deferFulfillment(context.observe(\.viewState.shouldDisableInteraction)) { !$0 }
        try await deferredFailure.fulfill()
        try await deferredInteraction.fulfill()
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 2, "An error indicator should be shown.")
    }
    
    @Test("An unknown max upload size shows an alert and retrying sends the media")
    func uploadWithUnknownMaxUploadSize() async throws {
        // Given an upload screen that is unable to fetch the max upload size.
        setUpViewModel(urls: [imageURL], expectedCaption: nil, maxUploadSizeResult: .failure(.sdkError(ClientProxyMockError.generic)))
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(context.alertInfo == nil)
        
        // When attempting to send the media.
        let deferredAlert = deferFulfillment(context.observe(\.viewState.bindings.alertInfo)) { $0 != nil }
        let deferredFailure = deferFailure(viewModel.actions, timeout: .milliseconds(300), message: "The screen should remain visible.") { $0.isDismiss }
        context.send(viewAction: .send)
        
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while sending.")
        
        // Then alert should be shown to tell the user it failed.
        try await deferredAlert.fulfill()
        try await deferredFailure.fulfill()
        
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(context.alertInfo?.id == .maxUploadSizeUnknown)
        
        // When trying with the max upload size now available.
        let deferredDismiss = deferFulfillment(viewModel.actions) { $0.isDismiss }
        clientProxy.underlyingMaxMediaUploadSize = .success(100 * 1024 * 1024)
        context.alertInfo?.primaryButton.action?()
        
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while retrying.")
        
        // Then the file should upload successfully.
        try await deferredDismiss.fulfill()
    }
    
    @Test("Media larger than the max upload size shows an alert")
    func uploadExceedingMaxUploadSize() async throws {
        // Given an upload screen with a really small max upload size.
        setUpViewModel(urls: [imageURL], expectedCaption: nil, maxUploadSizeResult: .success(100))
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(context.alertInfo == nil)
        
        // When attempting to send an image that is larger the limit.
        let deferredAlert = deferFulfillment(context.observe(\.viewState.bindings.alertInfo)) { $0 != nil }
        let deferredFailure = deferFailure(viewModel.actions, timeout: .milliseconds(300), message: "The screen should remain visible.") { $0.isDismiss }
        context.send(viewAction: .send)
        
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while sending.")
        
        // Then an alert should be shown to inform the user of the max upload size.
        try await deferredAlert.fulfill()
        try await deferredFailure.fulfill()
        
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(context.alertInfo?.id == .maxUploadSizeExceeded(limit: 100))
    }
    
    @Test("Multiple media are sent as a single gallery")
    func gallery() async throws {
        // Given an upload screen with multiple media files.
        setUpViewModel(urls: [fileURL, imageURL, fileURL], expectedCaption: nil)
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 0)
        
        // When attempting to send the files.
        let deferredDismiss = deferFulfillment(viewModel.actions) { $0.isDismiss }
        context.send(viewAction: .send)
        
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while sending.")
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 1) // Loading indicator
        
        // Then the screen should be dismissed once the gallery has been sent in a single request.
        try await deferredDismiss.fulfill()
        #expect(timelineProxy.sendGalleryItemInfosCaptionInReplyToEventIDCallsCount == 1)
        #expect(timelineProxy.sendGalleryItemInfosCaptionInReplyToEventIDReceivedArguments?.itemInfos.count == 3)
        #expect(timelineProxy.sendImageUrlThumbnailURLImageInfoCaptionRequestHandleCallsCount == 0)
        #expect(timelineProxy.sendFileUrlFileInfoCaptionRequestHandleCallsCount == 0)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 1, "Only a loading indicator should be shown.")
    }
    
    @Test("A gallery processing failure keeps the screen visible and shows an error")
    func galleryWithProcessingFailure() async throws {
        // Given an upload screen for a non-existent file.
        setUpViewModel(urls: [imageURL, fileURL, badImageURL], expectedCaption: nil)
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 0)
        
        // When attempting to send the file
        let deferredFailure = deferFailure(viewModel.actions, timeout: .milliseconds(300), message: "The screen should remain visible.") { $0.isDismiss }
        context.send(viewAction: .send)
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while sending.")
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 1) // Loading indicator
        
        // Then the failure should occur preventing the screen from being dismissed.
        // Preprocessing the valid files can outlast the timeout above, so wait for the interaction to be
        // re-enabled rather than assuming the send has finished by the time it elapses.
        let deferredInteraction = deferFulfillment(context.observe(\.viewState.shouldDisableInteraction)) { !$0 }
        try await deferredFailure.fulfill()
        try await deferredInteraction.fulfill()
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 2, "An error indicator should be shown.")
    }
    
    @Test("A gallery send failure dismisses the screen and shows an error")
    func galleryWithSendFailure() async throws {
        // Given an upload screen with multiple media files where the gallery send fails.
        setUpViewModel(urls: [fileURL, imageURL, imageURL, fileURL], expectedCaption: nil, simulateGallerySendFailure: true)
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 0)
        
        // When attempting to send the files.
        let deferredDismiss = deferFulfillment(viewModel.actions) { $0.isDismiss }
        context.send(viewAction: .send)
        
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while sending.")
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 1) // Loading indicator
        
        // Then the screen should still be dismissed and an error indicator surfaced.
        try await deferredDismiss.fulfill()
        #expect(timelineProxy.sendGalleryItemInfosCaptionInReplyToEventIDCallsCount == 1)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 2, "An error indicator should be shown.")
    }
    
    @Test("With galleries disabled each media is sent as its own message")
    func galleryDisabled() async throws {
        // Given an upload screen with multiple media files and gallery sending disabled.
        setUpViewModel(urls: [fileURL, imageURL, fileURL], expectedCaption: nil, galleryEnabled: false)
        #expect(!context.viewState.shouldDisableInteraction)
        
        // When attempting to send the files.
        let deferredDismiss = deferFulfillment(viewModel.actions) { $0.isDismiss }
        context.send(viewAction: .send)
        
        // Then each file should be sent as an individual message rather than a single gallery.
        try await deferredDismiss.fulfill()
        #expect(timelineProxy.sendGalleryItemInfosCaptionInReplyToEventIDCallsCount == 0)
        #expect(timelineProxy.sendFileUrlFileInfoCaptionRequestHandleCallsCount == 2)
        #expect(timelineProxy.sendImageUrlThumbnailURLImageInfoCaptionRequestHandleCallsCount == 1)
    }
    
    @Test("A file that fails to send doesn't stop the others, and the caption moves to the next one sent")
    func partialSendFailure() async throws {
        // Given two files with galleries disabled, where the first one fails to send.
        let caption = "Some caption"
        setUpViewModel(urls: [fileURL, imageURL], expectedCaption: caption, galleryEnabled: false)
        timelineProxy.sendFileUrlFileInfoCaptionRequestHandleClosure = { _, _, _, _ in .failure(.sdkError(TestError.unknown)) }
        context.caption = .init(string: caption)
        
        // When sending them.
        try await send()
        
        // Then the second file is still sent, with the caption, and an error is shown.
        #expect(timelineProxy.sendFileUrlFileInfoCaptionRequestHandleCallsCount == 1)
        #expect(timelineProxy.sendImageUrlThumbnailURLImageInfoCaptionRequestHandleCallsCount == 1)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 2, "An error indicator should be shown.")
    }
    
    @Test("Media is sent with every sender, and one that fails shows an error and isn't counted")
    func severalSenders() async throws {
        // Given a file sent with two senders, where the second one fails.
        let failingTimelineProxy = TimelineProxyMock(.init())
        failingTimelineProxy.sendFileUrlFileInfoCaptionRequestHandleReturnValue = .failure(.sdkError(TestError.unknown))
        setUpViewModel(urls: [fileURL], expectedCaption: nil, otherMediaSenders: [failingTimelineProxy])
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 0)
        
        // When sending it.
        let sentRoomCount = try await send()
        
        // Then both senders tried it, an error is shown and only the one that sent it is counted.
        #expect(timelineProxy.sendFileUrlFileInfoCaptionRequestHandleCallsCount == 1)
        #expect(failingTimelineProxy.sendFileUrlFileInfoCaptionRequestHandleCallsCount == 1)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 2, "An error indicator should be shown.")
        #expect(sentRoomCount == 1)
    }
    
    @Test("Only still pictures can be drawn on")
    func drawableMedia() {
        // Given a still picture, an animated GIF, a video and a PDF.
        let urls = [assertResourceURL(filename: "test_image.png"), imageURL, videoURL, fileURL]
        
        // When previewing them, then only the still picture can be drawn on.
        setUpViewModel(urls: urls, expectedCaption: nil)
        #expect(context.viewState.drawableMediaIndices == [0])
    }
    
    @Test("Saving a drawing reloads the preview and prepares the pictures again")
    func savedDrawing() async throws {
        // Given a picture whose preparation has started once.
        let (startsStream, startsContinuation) = AsyncStream<Int>.makeStream()
        var preparationStarts = 0
        setUpViewModel(urls: [assertResourceURL(filename: "test_image.png")], expectedCaption: nil) {
            preparationStarts += 1
            startsContinuation.yield(preparationStarts)
            return .success(100 * 1024 * 1024)
        }
        
        // When QuickLook has saved a drawing into the picture.
        let preparedAgain = deferFulfillment(startsStream) { $0 == 2 }
        context.send(viewAction: .savedDrawing(index: 0, didDraw: true))
        
        // Then the preview reloads and the picture is prepared again.
        #expect(context.viewState.mediaEditVersion == 1)
        try await preparedAgain.fulfill()
    }
    
    @Test("Saving a drawing blocks sending until it lands")
    func savingDrawing() {
        // Given a picture that can be drawn on.
        setUpViewModel(urls: [assertResourceURL(filename: "test_image.png")], expectedCaption: nil)
        
        // When Save is tapped in the drawing editor, before QuickLook has written the drawing.
        context.send(viewAction: .savingDrawing)
        
        // Then the screen is blocked and Send does nothing.
        #expect(context.viewState.shouldDisableInteraction)
        context.send(viewAction: .send)
        #expect(userIndicatorController.submitIndicatorDelayCallsCount == 0)
        
        // When the drawing lands, then the screen is unblocked.
        context.send(viewAction: .savedDrawing(index: 0, didDraw: true))
        #expect(!context.viewState.shouldDisableInteraction)
    }
    
    @Test("Saving without a drawing unblocks sending without reloading")
    func savingWithoutDrawing() {
        // Given a picture that can be drawn on.
        setUpViewModel(urls: [assertResourceURL(filename: "test_image.png")], expectedCaption: nil)
        
        // When Save is tapped in the drawing editor and no drawing follows.
        context.send(viewAction: .savingDrawing)
        #expect(context.viewState.shouldDisableInteraction)
        
        // When the editor finishes without a drawing, then the screen is unblocked and nothing reloads.
        context.send(viewAction: .savedDrawing(index: 0, didDraw: false))
        #expect(!context.viewState.shouldDisableInteraction)
        #expect(context.viewState.mediaEditVersion == 0)
    }
    
    // MARK: - Helpers
    
    private var audioURL: URL {
        assertResourceURL(filename: "test_audio.mp3")
    }
    
    private var fileURL: URL {
        assertResourceURL(filename: "test_pdf.pdf")
    }
    
    private var imageURL: URL {
        assertResourceURL(filename: "test_animated_image.gif")
    }
    
    private var videoURL: URL {
        assertResourceURL(filename: "landscape_test_video.mov")
    }
    
    private var badImageURL = URL(filePath: "/home/user/this_file_doesn't_exist.jpg")
    
    private func assertResourceURL(filename: String) -> URL {
        guard let url = Bundle(for: Self.self).url(forResource: filename, withExtension: nil) else {
            Issue.record("Failed retrieving test asset")
            return .picturesDirectory
        }
        return url
    }
    
    private func setUpViewModel(urls: [URL],
                                expectedCaption: String?,
                                maxUploadSizeResult: Result<UInt, ClientProxyError>? = nil,
                                simulateGallerySendFailure: Bool = false,
                                galleryEnabled: Bool = true,
                                otherMediaSenders: [MediaSenderProtocol] = [],
                                maxUploadSizeClosure: (() async -> Result<UInt, ClientProxyError>)? = nil) {
        timelineProxy = TimelineProxyMock(.init())
        timelineProxy.sendAudioUrlAudioInfoCaptionRequestHandleClosure = { [weak self] _, _, caption, _ in
            self?.verifyCaption(caption, expectedCaption: expectedCaption) ?? .failure(.sdkError(TestError.unknown))
        }
        timelineProxy.sendFileUrlFileInfoCaptionRequestHandleClosure = { [weak self] _, _, caption, _ in
            self?.verifyCaption(caption, expectedCaption: expectedCaption) ?? .failure(.sdkError(TestError.unknown))
        }
        timelineProxy.sendImageUrlThumbnailURLImageInfoCaptionRequestHandleClosure = { [weak self] _, _, _, caption, _ in
            self?.verifyCaption(caption, expectedCaption: expectedCaption) ?? .failure(.sdkError(TestError.unknown))
        }
        timelineProxy.sendVideoUrlThumbnailURLVideoInfoCaptionRequestHandleClosure = { [weak self] _, _, _, caption, _ in
            self?.verifyCaption(caption, expectedCaption: expectedCaption) ?? .failure(.sdkError(TestError.unknown))
        }
        timelineProxy.sendGalleryItemInfosCaptionInReplyToEventIDClosure = { [weak self] _, caption, _ in
            guard !simulateGallerySendFailure else { return .failure(.sdkError(TestError.unknown)) }
            return self?.verifyCaption(caption, expectedCaption: expectedCaption) ?? .failure(.sdkError(TestError.unknown))
        }
        
        clientProxy = ClientProxyMock(.init())
        if let maxUploadSizeResult {
            clientProxy.underlyingMaxMediaUploadSize = maxUploadSizeResult
        }
        clientProxy.maxMediaUploadSizeClosure = maxUploadSizeClosure
        
        viewModel = MediaUploadPreviewScreenViewModel(mediaURLs: urls,
                                                      caption: nil,
                                                      title: "Some File",
                                                      shouldShowCaptionWarning: true,
                                                      galleryEnabled: galleryEnabled,
                                                      mediaUploadingPreprocessor: MediaUploadingPreprocessor(userSettings: userSettings),
                                                      mediaSenders: [timelineProxy] + otherMediaSenders,
                                                      clientProxy: clientProxy,
                                                      userIndicatorController: userIndicatorController)
    }
    
    private func verifyCaption(_ caption: String?, expectedCaption: String?) -> Result<Void, TimelineProxyError> {
        guard caption == expectedCaption else {
            Issue.record("The sent caption '\(caption ?? "nil")' does not match the expected value '\(expectedCaption ?? "nil")'")
            return .failure(.sdkError(TestError.unexpectedParameter))
        }
        return .success(())
    }
    
    /// Sends the media, returning the room count the screen is dismissed with.
    @discardableResult
    private func send(timeout: Duration = .seconds(10)) async throws -> Int? {
        #expect(!context.viewState.shouldDisableInteraction, "Attempting to send when interaction is disabled.")
        
        let deferred = deferFulfillment(viewModel.actions, timeout: timeout) { $0.isDismiss }
        context.send(viewAction: .send)
        
        #expect(context.viewState.shouldDisableInteraction, "The interaction should be disabled while sending.")
        
        return try await deferred.fulfill().sentRoomCount
    }
}

private extension MediaUploadPreviewScreenViewModelAction {
    var isDismiss: Bool {
        switch self {
        case .dismiss: true
        }
    }
    
    var sentRoomCount: Int? {
        switch self {
        case .dismiss(let sentRoomCount): sentRoomCount
        }
    }
}

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import GameKit
import MatrixRustSDK
import SwiftUI
import WysiwygComposer

typealias ComposerToolbarViewModelType = StateStoreViewModel<ComposerToolbarViewState, ComposerToolbarViewAction>

final class ComposerToolbarViewModel: ComposerToolbarViewModelType, ComposerToolbarViewModelProtocol {
    private var initialText: String?
    private let wysiwygViewModel: WysiwygComposerViewModel
    private let completionSuggestionService: CompletionSuggestionServiceProtocol
    private let roomProxy: JoinedRoomProxyProtocol
    private let analyticsService: AnalyticsServiceProtocol
    private let draftService: ComposerDraftServiceProtocol
    private let permalinkBuilder: PermalinkBuilder
    private var identityPinningViolations = [String: RoomMemberProxyProtocol]()
    
    private let mentionBuilder: MentionBuilderProtocol
    private let attributedStringBuilder: AttributedStringBuilderProtocol
    
    private var hasAppeard = false
    
    private let actionsSubject: PassthroughSubject<ComposerToolbarViewModelAction, Never> = .init()
    var actions: AnyPublisher<ComposerToolbarViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    private struct WysiwygLinkData {
        let range: NSRange
        var url: String
        var text: String
    }
    
    private var currentLinkData: WysiwygLinkData?
    
    private struct ComposerContent: Equatable {
        // periphery:ignore - used via the synthesized Equatable conformance
        let plain: String
        // periphery:ignore - used via the synthesized Equatable conformance
        let html: String?
    }
    
    private var originalEditContent: ComposerContent?
    
    private var currentContent: ComposerContent {
        if context.composerFormattingEnabled {
            .init(plain: wysiwygViewModel.content.markdown, html: wysiwygViewModel.content.html)
        } else {
            .init(plain: plainComposerContent.text, html: nil)
        }
    }
    
    private var replyLoadingTask: Task<Void, Never>?
    
    init(initialText: String? = nil,
         roomProxy: JoinedRoomProxyProtocol,
         wysiwygViewModel: WysiwygComposerViewModel,
         completionSuggestionService: CompletionSuggestionServiceProtocol,
         mediaProvider: MediaProviderProtocol,
         mentionDisplayHelper: MentionDisplayHelper,
         userSettings: UserSettings,
         analyticsService: AnalyticsServiceProtocol,
         composerDraftService: ComposerDraftServiceProtocol,
         imagePackProvider: ImagePackProviderProtocol? = nil) {
        self.initialText = initialText
        self.wysiwygViewModel = wysiwygViewModel
        self.completionSuggestionService = completionSuggestionService
        self.analyticsService = analyticsService
        self.roomProxy = roomProxy
        draftService = composerDraftService
        permalinkBuilder = PermalinkBuilder(userSettings: userSettings)
        
        mentionBuilder = MentionBuilder()
        attributedStringBuilder = AttributedStringBuilder(cacheKey: "Composer", mentionBuilder: mentionBuilder, permalinkBuilder: permalinkBuilder)
        
        super.init(initialViewState: ComposerToolbarViewState(wysiwygViewModel: wysiwygViewModel,
                                                              isRoomEncrypted: roomProxy.infoPublisher.value.isEncrypted,
                                                              isLocationSharingEnabled: userSettings.account.mapTilerConfiguration.publisher.value.isEnabled,
                                                              bindings: .init()),
                   mediaProvider: mediaProvider)
        
        state.keyCommands = [
            .enter { [weak self] in
                self?.process(viewAction: .sendMessage)
            }
        ]
        
        if let imagePackProvider {
            Task { [weak self] in
                guard case let .success(packs) = await imagePackProvider.imagePacks() else { return }
                self?.state.hasStickerPacks = packs.contains { $0.isStickerPack && !$0.images.isEmpty }
            }
        }
        
        roomProxy.infoPublisher
            .map(\.isEncrypted)
            .receive(on: DispatchQueue.main)
            .removeDuplicates()
            .weakAssign(to: \.state.isRoomEncrypted, on: self)
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.composerMode)
            .removeDuplicates()
            .sink { [weak self] in
                self?.wysiwygViewModel.shouldReplaceText = $0.isTextEditingEnabled
                self?.actionsSubject.send(.composerModeChanged(mode: $0))
            }
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.bindings.composerFocused)
            .removeDuplicates()
            .sink { [weak self] in self?.actionsSubject.send(.composerFocusedChanged(isFocused: $0)) }
            .store(in: &cancellables)
        
        wysiwygViewModel.$isContentEmpty
            .removeDuplicates()
            .sink { [weak self] isEmpty in
                self?.state.composerEmpty = isEmpty
                self?.actionsSubject.send(.contentChanged(isEmpty: isEmpty))
            }
            .store(in: &cancellables)
        
        // Needs to be observable or the placeholder and the dictation state will not be managed correctly.
        wysiwygViewModel.objectWillChange
            .sink { [weak self] _ in
                self?.context.objectWillChange.send()
            }
            .store(in: &cancellables)
        
        context.$viewState
            .map(\.bindings.plainComposerText)
            .removeDuplicates()
            .sink { [weak self] plainComposerText in
                self?.actionsSubject.send(.contentChanged(isEmpty: plainComposerText.string.isEmpty))
            }
            .store(in: &cancellables)
        
        wysiwygViewModel.$actionStates
            .map { actions in
                FormatType
                    .allCases
                    .map { type in
                        FormatItem(type: type,
                                   state: actions[type.composerAction] ?? .disabled)
                    }
            }
            .weakAssign(to: \.state.bindings.formatItems, on: self)
            .store(in: &cancellables)
        
        wysiwygViewModel.$suggestionPattern
            .sink { [weak self] suggestionPattern in
                self?.completionSuggestionService.setSuggestionTrigger(suggestionPattern?.toElementPattern)
            }
            .store(in: &cancellables)
        
        completionSuggestionService.suggestionsPublisher
            .weakAssign(to: \.state.suggestions, on: self)
            .store(in: &cancellables)
        
        setupMentionsHandling(mentionDisplayHelper: mentionDisplayHelper)
        focusComposerIfHardwareKeyboardConnected()
        
        let identityStatusChangesPublisher = roomProxy.identityStatusChangesPublisher.receive(on: DispatchQueue.main)
        
        Task { [weak self] in
            for await changes in identityStatusChangesPublisher.values {
                guard !Task.isCancelled else {
                    return
                }
                
                await self?.processIdentityStatusChanges(changes)
            }
        }
        .store(in: &cancellables)
        
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification).sink { [weak self] _ in
            self?.saveDraft()
        }
        .store(in: &cancellables)
    }
    
    // MARK: - Public
    
    func start() {
        Task { await loadDraft() }
    }
    
    func stop() {
        saveDraft()
    }
    
    override func process(viewAction: ComposerToolbarViewAction) {
        switch viewAction {
        case .composerAppeared:
            if !hasAppeard {
                hasAppeard = true
                wysiwygViewModel.setup()
            }
        case .composerDisappeared:
            saveDraft()
        case .sendMessage:
            guard !state.sendButtonDisabled else { return }
            
            switch state.composerMode {
            case .previewVoiceMessage:
                actionsSubject.send(.voiceMessage(.send(inReplyToEventID: state.voiceMessageReply?.eventID)))
            case .recordVoiceMessage:
                MXLog.warning("Ignoring send action while recording a voice message.")
            default:
                if state.composerMode.isEdit, currentContent == originalEditContent {
                    MXLog.info("Edit content is unchanged, cancelling the edit instead of sending it.")
                    cancelEdit()
                    return
                }
                
                if context.composerFormattingEnabled {
                    actionsSubject.send(.sendMessage(plain: wysiwygViewModel.content.markdown,
                                                     html: wysiwygViewModel.content.html,
                                                     mode: state.composerMode,
                                                     intentionalMentions: wysiwygViewModel.getMentionsState().toIntentionalMentions()))
                } else {
                    sendPlainComposerText()
                }
            }
        case .editLastMessage:
            actionsSubject.send(.editLastMessage)
        case .cancelReply:
            if state.isVoiceMessageModeActivated {
                state.voiceMessageReply = nil
            } else {
                set(mode: .default)
            }
        case .cancelEdit:
            cancelEdit()
        case .attach(let attachment):
            state.bindings.composerFocused = false
            actionsSubject.send(.attach(attachment))
        case .handlePasteOrDrop(let providers):
            actionsSubject.send(.handlePasteOrDrop(providers: providers))
        case .enableTextFormatting:
            state.bindings.composerFormattingEnabled = true
            state.bindings.composerFocused = true
            
            analyticsService.trackInteraction(name: .MobileRoomComposerFormattingEnabled)
        case .composerAction(let action):
            if action == .link {
                createLinkAlert()
            } else {
                wysiwygViewModel.apply(action)
            }
        case .selectedSuggestion(let suggestion):
            handleSuggestion(suggestion)
        case .highlightSuggestion(let offset):
            guard let index = state.highlightedSuggestionIndex else { return }
            let count = state.suggestions.count
            state.highlightedSuggestionIndex = ((index + offset) % count + count) % count
        case .selectHighlightedSuggestion:
            guard let index = state.highlightedSuggestionIndex, state.suggestions.indices.contains(index) else { return }
            handleSuggestion(state.suggestions[index])
        case .dismissSuggestions:
            state.suggestions = []
        case .voiceMessage(let voiceMessageAction):
            processVoiceMessageAction(voiceMessageAction)
        case .plainComposerTextChanged:
            completionSuggestionService.processTextMessage(state.bindings.plainComposerText.string, selectedRange: context.viewState.bindings.selectedRange)
        case .selectedTextChanged:
            completionSuggestionService.processTextMessage(state.bindings.plainComposerText.string, selectedRange: context.viewState.bindings.selectedRange)
        case .didToggleFormattingOptions:
            if context.composerFormattingEnabled {
                guard !context.plainComposerText.string.isEmpty else {
                    return
                }
                DispatchQueue.main.async {
                    self.wysiwygViewModel.textView.flushPills()
                    self.wysiwygViewModel.setMarkdownContent(self.context.plainComposerText.string)
                }
            } else {
                context.plainComposerText = NSAttributedString(string: wysiwygViewModel.attributedContent.text.string)
            }
        }
    }
    
    func process(timelineAction: TimelineComposerAction) {
        switch timelineAction {
        case .setMode(mode: let mode):
            if state.composerMode.isComposingNewMessage, mode.isEdit {
                handleSaveDraft(isVolatile: true)
            }
            set(mode: mode)
        case .setText(let plainText, let htmlText):
            if let htmlText, context.composerFormattingEnabled {
                set(text: htmlText)
            } else {
                set(text: plainText)
            }
            
            if state.composerMode.isEdit {
                originalEditContent = currentContent
            }
        case .setFocus:
            state.bindings.composerFocused = true
        case .removeFocus:
            state.bindings.composerFocused = false
        case .clear:
            if let draft = draftService.loadVolatileDraft() {
                handleLoadDraft(draft)
                draftService.clearVolatileDraft()
            } else {
                set(mode: .default)
                set(text: "")
            }
        }
    }
    
    func loadDraft() async {
        if let initialText {
            set(text: initialText)
            set(mode: .default)
            state.bindings.composerFocused = true
        } else {
            guard case let .success(draft) = await draftService.loadDraft(),
                  let draft else {
                return
            }
            handleLoadDraft(draft)
        }
    }
    
    func saveDraft() {
        handleSaveDraft(isVolatile: false)
    }
    
    // MARK: - Private
    
    private func handleLoadDraft(_ draft: ComposerDraftProxy) {
        if let html = draft.htmlText {
            context.composerFormattingEnabled = true
            DispatchQueue.main.async {
                self.set(text: html)
            }
        } else {
            context.composerFormattingEnabled = false
            set(text: draft.plainText)
        }
        
        switch draft.draftType {
        case .newMessage:
            set(mode: .default)
        case .edit(let eventID):
            set(mode: .edit(originalEventOrTransactionID: .eventID(eventID), type: .default))
        case .reply(let eventID):
            set(mode: .reply(eventID: eventID, replyDetails: .loading(eventID: eventID), isThread: false))
            replyLoadingTask = Task {
                let reply = switch await draftService.getReply(eventID: eventID) {
                case .success(let reply):
                    reply
                case .failure:
                    TimelineItemReply(details: .error(eventID: eventID, message: L10n.commonSomethingWentWrong), isThreaded: false)
                }
                
                guard !Task.isCancelled else {
                    return
                }
                
                let replyMode = ComposerMode.reply(eventID: eventID, replyDetails: reply.details, isThread: reply.isThreaded)
                // A voice message may have been started while the reply was loading.
                if state.voiceMessageReply?.eventID == eventID {
                    state.voiceMessageReply = replyMode.reply
                } else if state.composerMode.replyEventID == eventID {
                    set(mode: replyMode)
                }
            }
        }
    }
    
    private func handleSaveDraft(isVolatile: Bool) {
        let plainText: String
        let htmlText: String?
        let type: ComposerDraftProxy.ComposerDraftType
        // Keep the reply of a voice message being recorded.
        let composerMode = state.voiceMessageReply?.composerMode ?? state.composerMode
        
        if context.composerFormattingEnabled {
            if wysiwygViewModel.isContentEmpty, composerMode == .default {
                if isVolatile {
                    draftService.clearVolatileDraft()
                } else {
                    Task {
                        await draftService.clearDraft()
                    }
                }
                return
            }
            plainText = wysiwygViewModel.content.markdown
            htmlText = wysiwygViewModel.content.html
        } else {
            if context.plainComposerText.string.isEmpty, composerMode == .default {
                if isVolatile {
                    draftService.clearVolatileDraft()
                } else {
                    Task {
                        await draftService.clearDraft()
                    }
                }
                return
            }
            plainText = plainComposerContent.text
            htmlText = nil
        }
        
        switch composerMode {
        case .default:
            type = .newMessage
        case .edit(.eventID(let originalEventID), .default):
            type = .edit(eventID: originalEventID)
        case .reply(let eventID, _, _):
            type = .reply(eventID: eventID)
        default:
            if isVolatile {
                draftService.clearVolatileDraft()
            } else {
                Task {
                    await draftService.clearDraft()
                }
            }
            return
        }
        
        if isVolatile {
            draftService.saveVolatileDraft(.init(plainText: plainText, htmlText: htmlText, draftType: type))
        } else {
            Task {
                await draftService.saveDraft(.init(plainText: plainText, htmlText: htmlText, draftType: type))
            }
        }
    }
    
    private var plainComposerContent: PlainComposerContent {
        let attributedString = NSMutableAttributedString(attributedString: context.plainComposerText)
        
        var shouldMakeAnotherPass = false
        var userIDs = Set<String>()
        var containsAtRoom = false
        
        repeat { // Don't enumerate and mutate at the same time, big no no
            shouldMakeAnotherPass = false
            attributedString.enumerateAttribute(.link, in: .init(location: 0, length: attributedString.length), options: []) { value, range, stop in
                guard let value else { return }
                shouldMakeAnotherPass = true
                
                // Remove the attribute so it doesn't get inherited by the new string
                attributedString.removeAttribute(.link, range: range)
                
                if let userID = attributedString.attribute(.MatrixUserID, at: range.location, effectiveRange: nil) as? String {
                    let displayName = attributedString.attribute(.MatrixUserDisplayName, at: range.location, effectiveRange: nil)
                    attributedString.replaceCharacters(in: range, with: "[\(displayName ?? userID)](\(value))")
                    userIDs.insert(userID)
                    stop.pointee = true
                } else if let roomAlias = attributedString.attribute(.MatrixRoomAlias, at: range.location, effectiveRange: nil) as? String {
                    let displayName = attributedString.attribute(.MatrixRoomDisplayName, at: range.location, effectiveRange: nil)
                    attributedString.replaceCharacters(in: range, with: "[\(displayName ?? roomAlias)](\(value))")
                    stop.pointee = true
                } else {
                    return
                }
            }
        } while shouldMakeAnotherPass
        
        repeat {
            shouldMakeAnotherPass = false
            attributedString.enumerateAttribute(.MatrixAllUsersMention, in: .init(location: 0, length: attributedString.length), options: []) { value, range, stop in
                guard value != nil else { return }
                
                shouldMakeAnotherPass = true
                
                // Remove the attribute so it doesn't get inherited by the new string
                attributedString.removeAttribute(.MatrixAllUsersMention, range: range)
                
                attributedString.replaceCharacters(in: range, with: PillUtilities.atRoom)
                containsAtRoom = true
                
                stop.pointee = true
            }
        } while shouldMakeAnotherPass
        
        // Emoticons are sent as inline HTML, which the markdown parser keeps in the formatted body.
        let fullRange = NSRange(location: 0, length: attributedString.length)
        attributedString.enumerateAttribute(.attachment, in: fullRange, options: .reverse) { value, range, _ in
            guard let emoticon = value as? EmoticonTextAttachment else { return }
            let fallbackText = emoticon.fallbackText.replacingOccurrences(of: "\"", with: "&quot;")
            let title = emoticon.shortcode.map { " title=\"\($0.replacingOccurrences(of: "\"", with: "&quot;"))\"" } ?? ""
            attributedString.replaceCharacters(in: range,
                                               with: "<img data-mx-emoticon src=\"\(emoticon.url.absoluteString)\" alt=\"\(fallbackText)\"\(title) height=\"32\">")
        }
        
        return .init(text: attributedString.string, mentionedUserIDs: userIDs, containsAtRoomMention: containsAtRoom)
    }
    
    private func sendPlainComposerText() {
        let plainComposerContent = plainComposerContent
        actionsSubject.send(.sendMessage(plain: plainComposerContent.text, html: nil,
                                         mode: state.composerMode,
                                         intentionalMentions: .init(userIDs: plainComposerContent.mentionedUserIDs, atRoom: plainComposerContent.containsAtRoomMention)))
    }
    
    private func cancelEdit() {
        if let draft = draftService.loadVolatileDraft() {
            handleLoadDraft(draft)
            draftService.clearVolatileDraft()
        } else {
            set(text: "")
            set(mode: .default)
        }
    }
    
    private func processVoiceMessageAction(_ action: ComposerToolbarVoiceMessageAction) {
        switch action {
        case .startRecording:
            state.bindings.composerFormattingEnabled = false
            actionsSubject.send(.voiceMessage(.startRecording))
        case .stopRecording:
            actionsSubject.send(.voiceMessage(.stopRecording))
        case .cancelRecording:
            actionsSubject.send(.voiceMessage(.cancelRecording))
        case .deleteRecording:
            actionsSubject.send(.voiceMessage(.deleteRecording))
        case .startPlayback:
            actionsSubject.send(.voiceMessage(.startPlayback))
        case .pausePlayback:
            actionsSubject.send(.voiceMessage(.pausePlayback))
        case .scrubPlayback(let scrubbing):
            actionsSubject.send(.voiceMessage(.scrubPlayback(scrubbing: scrubbing)))
        case .seekPlayback(let progress):
            actionsSubject.send(.voiceMessage(.seekPlayback(progress: progress)))
        case .send:
            break
        }
    }
    
    private func setupMentionsHandling(mentionDisplayHelper: MentionDisplayHelper) {
        wysiwygViewModel.mentionDisplayHelper = mentionDisplayHelper
        
        wysiwygViewModel.mentionReplacer = ComposerMentionReplacer { [weak self] urlString, string in
            guard let self else {
                return NSMutableAttributedString(string: string)
            }
            
            let attributedString: NSMutableAttributedString
            // This is the all room mention special case
            if urlString == PillUtilities.composerAtRoomURLString {
                attributedString = NSMutableAttributedString(string: string, attributes: [.MatrixAllUsersMention: true])
            } else {
                attributedString = NSMutableAttributedString(string: string, attributes: [.link: URL(string: urlString) as Any])
            }
            
            attributedStringBuilder.addMatrixEntityPermalinkAttributesTo(attributedString)
            
            // In RTE mentions don't need to be handled as links
            attributedString.removeAttribute(.link, range: NSRange(location: 0, length: attributedString.length))
            return attributedString
        }
    }
    
    private func handleSuggestion(_ suggestion: SuggestionItem) {
        switch suggestion.suggestionType {
        case let .user(user):
            guard let url = permalinkBuilder.fromUserID(user.id) else {
                MXLog.error("Could not build user permalink")
                return
            }
            
            if context.composerFormattingEnabled {
                wysiwygViewModel.setMention(url: url.absoluteString, name: user.id, mentionType: .user)
            } else {
                replaceSuggestion(suggestion) { mentionBuilder.handleUserMention(for: $0, in: suggestion.range, url: url, userID: user.id, userDisplayName: user.displayName) }
            }
        case .allUsers:
            if context.composerFormattingEnabled {
                wysiwygViewModel.setAtRoomMention()
            } else {
                replaceSuggestion(suggestion) { mentionBuilder.handleAllUsersMention(for: $0, in: suggestion.range) }
            }
        case let .room(room):
            guard let url = permalinkBuilder.fromRoomAlias(room.canonicalAlias) else {
                MXLog.error("Could not build alias permalink")
                return
            }
            
            if context.composerFormattingEnabled {
                wysiwygViewModel.setMention(url: url.absoluteString, name: room.name, mentionType: .room)
            } else {
                replaceSuggestion(suggestion) { mentionBuilder.handleRoomAliasMention(for: $0, in: suggestion.range, url: url, roomAlias: room.canonicalAlias, roomDisplayName: room.name) }
            }
        case let .emoji(emoji):
            replaceSuggestion(suggestion) { $0.replaceCharacters(in: suggestion.range, with: emoji.unicode) }
        case let .emoticon(emoticon):
            // Without a body the alt text is the shortcode, wrapped in colons so text-only renderings read like it was typed.
            let fallbackText = emoticon.body == emoticon.shortcode ? ":\(emoticon.shortcode):" : emoticon.body
            let attachment = EmoticonTextAttachment(url: emoticon.mediaSource.url, shortcode: emoticon.shortcode, fallbackText: fallbackText, font: .preferredFont(forTextStyle: .body))
            replaceSuggestion(suggestion) { $0.replaceCharacters(in: suggestion.range, with: NSAttributedString(attachment: attachment)) }
        }
    }
    
    /// Replaces the suggestion's trigger text in the plain composer using `edit`, moving the cursor after the replacement.
    private func replaceSuggestion(_ suggestion: SuggestionItem, using edit: (NSMutableAttributedString) -> Void) {
        let attributedString = NSMutableAttributedString(attributedString: state.bindings.plainComposerText)
        // The text may have shrunk since the suggestion was made.
        guard NSMaxRange(suggestion.range) <= attributedString.length else {
            MXLog.error("Ignoring a suggestion outside of the composer's text")
            return
        }
        let lengthBefore = attributedString.length
        edit(attributedString)
        state.bindings.plainComposerText = attributedString
        state.bindings.selectedRange = NSRange(location: suggestion.range.upperBound + attributedString.length - lengthBefore, length: 0)
    }
    
    private func processIdentityStatusChanges(_ changes: [IdentityStatusChange]) async {
        for change in changes {
            switch change.changedTo {
            case .verificationViolation:
                guard case let .success(member) = await roomProxy.getMember(userID: change.userId) else {
                    MXLog.error("Failed retrieving room member for identity status change: \(change)")
                    continue
                }
                
                identityPinningViolations[change.userId] = member
            default:
                // clear
                identityPinningViolations[change.userId] = nil
            }
        }
        
        state.canSend = identityPinningViolations.isEmpty
    }
    
    private func set(mode: ComposerMode) {
        if state.composerMode.isLoadingReply, state.composerMode.replyEventID != mode.replyEventID, mode.isTextEditingEnabled {
            replyLoadingTask?.cancel()
        }
        
        guard mode != state.composerMode else { return }
        
        switch (state.composerMode, mode) {
        case (.reply, .recordVoiceMessage):
            state.voiceMessageReply = state.composerMode.reply
        case (_, .recordVoiceMessage), (_, .previewVoiceMessage):
            break
        case (.recordVoiceMessage, .reply), (.previewVoiceMessage(_, _, isUploading: false), .reply):
            // Replying to another message keeps the voice message and sends it as a reply to that one instead.
            state.voiceMessageReply = mode.reply
            return
        case (.recordVoiceMessage, .default), (.previewVoiceMessage(_, _, isUploading: false), .default):
            guard let voiceMessageReply = state.voiceMessageReply else { break }
            // The voice message was discarded, go back to replying without popping the keyboard.
            state.voiceMessageReply = nil
            state.composerMode = voiceMessageReply.composerMode
            return
        default:
            // Any other mode (sent voice message or edit) drops the stored reply.
            state.voiceMessageReply = nil
        }
        
        state.composerMode = mode
        originalEditContent = nil
        switch mode {
        case .default:
            break
        case .recordVoiceMessage, .previewVoiceMessage:
            break
        case .edit, .reply:
            // Focus composer when switching to reply/edit
            state.bindings.composerFocused = true
        }
    }
    
    private func set(text: String) {
        if context.composerFormattingEnabled {
            wysiwygViewModel.textView.flushPills()
            wysiwygViewModel.setHtmlContent(text)
        } else {
            let attributedString = NSMutableAttributedString(string: text)
            
            parseUserMentionsMarkdown(text) { range, url in
                // Call your handleUserMention function here
                attributedString.addAttribute(.link, value: url, range: range)
            }
            
            let matches = MatrixEntityRegex.allUsersRegex.matches(in: attributedString.string)
            for match in matches {
                attributedString.addAttribute(.MatrixAllUsersMention, value: true, range: match.range)
            }
            
            attributedStringBuilder.addMatrixEntityPermalinkAttributesTo(attributedString)
            addEmoticons(to: attributedString)
            
            state.bindings.plainComposerText = attributedString
        }
    }
    
    /// Turns the inline HTML emoticons of sent messages and drafts back into images.
    private func addEmoticons(to attributedString: NSMutableAttributedString) {
        let string = attributedString.string
        for match in string.matches(of: /<img [^>]*data-mx-emoticon[^>]*>/).reversed() {
            let tag = string[match.range]
            guard let src = tag.firstMatch(of: /src="([^"]*)"/)?.1,
                  let url = URL(string: String(src)) else {
                continue
            }
            let fallbackText = tag.firstMatch(of: /alt="([^"]*)"/).map { String($0.1).replacingOccurrences(of: "&quot;", with: "\"") } ?? ""
            let shortcode = tag.firstMatch(of: /title="([^"]*)"/).map { String($0.1).replacingOccurrences(of: "&quot;", with: "\"") }
            let attachment = EmoticonTextAttachment(url: url, shortcode: shortcode, fallbackText: fallbackText, font: .preferredFont(forTextStyle: .body))
            attributedString.replaceCharacters(in: NSRange(match.range, in: string), with: NSAttributedString(attachment: attachment))
        }
    }
    
    private func parseUserMentionsMarkdown(_ text: String, callback: (NSRange, URL) -> Void) {
        // Define the regex pattern
        let pattern = "\\[(.*?)\\]\\((https://matrix\\.to/#/@.*?|matrix:u/.*?)\\)"
        
        // Create the regex
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return
        }
        
        // Find matches in the input text
        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        
        // Process each match
        for match in matches.sorted(by: { $0.range.length > $1.range.length }) {
            // Extract the full range and URL
            guard match.numberOfRanges == 3 else { continue }
            
            let urlRange = match.range(at: 2)
            let fullRange = match.range(at: 0)
            
            let urlString = nsText.substring(with: urlRange)
            
            if let url = URL(string: urlString) {
                callback(fullRange, url)
            }
        }
    }
    
    private func createLinkAlert() {
        let linkAction = wysiwygViewModel.getLinkAction()
        currentLinkData = WysiwygLinkData(range: wysiwygViewModel.attributedContent.selection,
                                          url: linkAction.url ?? "",
                                          text: "")
        
        let urlBinding: Binding<String> = .init { [weak self] in
            self?.currentLinkData?.url ?? ""
        } set: { [weak self] value in
            self?.currentLinkData?.url = value
        }
        
        let textBinding: Binding<String> = .init { [weak self] in
            self?.currentLinkData?.text ?? ""
        } set: { [weak self] value in
            self?.currentLinkData?.text = value
        }
        
        switch linkAction {
        case .createWithText:
            state.bindings.alertInfo = makeCreateWithTextAlertInfo(urlBinding: urlBinding, textBinding: textBinding)
        case .create:
            state.bindings.alertInfo = makeSetUrlAlertInfo(urlBinding: urlBinding, isEdit: false)
        case .edit:
            state.bindings.alertInfo = makeEditChoiceAlertInfo(urlBinding: urlBinding)
        case .disabled:
            break
        }
    }
    
    private func makeCreateWithTextAlertInfo(urlBinding: Binding<String>, textBinding: Binding<String>) -> AlertInfo<UUID> {
        AlertInfo(id: UUID(),
                  title: L10n.richTextEditorCreateLink,
                  primaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionCancel) {
                      self.restoreComposerSelectedRange()
                  },
                  secondaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionSave) {
                      self.restoreComposerSelectedRange()
                      self.createLinkWithText()
                      
                  },
                  textFields: [AlertInfo<UUID>.AlertTextField(placeholder: L10n.commonText,
                                                              text: textBinding,
                                                              autoCapitalization: .never,
                                                              autoCorrectionDisabled: false),
                               AlertInfo<UUID>.AlertTextField(placeholder: L10n.richTextEditorUrlPlaceholder,
                                                              text: urlBinding,
                                                              autoCapitalization: .never,
                                                              autoCorrectionDisabled: true)])
    }
    
    private func makeSetUrlAlertInfo(urlBinding: Binding<String>, isEdit: Bool) -> AlertInfo<UUID> {
        AlertInfo(id: UUID(),
                  title: isEdit ? L10n.richTextEditorEditLink : L10n.richTextEditorCreateLink,
                  primaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionCancel) {
                      self.restoreComposerSelectedRange()
                  },
                  secondaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionSave) {
                      self.restoreComposerSelectedRange()
                      self.setLink()
                      
                  },
                  textFields: [AlertInfo<UUID>.AlertTextField(placeholder: L10n.richTextEditorUrlPlaceholder,
                                                              text: urlBinding,
                                                              autoCapitalization: .never,
                                                              autoCorrectionDisabled: true)])
    }
    
    private func makeEditChoiceAlertInfo(urlBinding: Binding<String>) -> AlertInfo<UUID> {
        AlertInfo(id: UUID(),
                  title: L10n.richTextEditorEditLink,
                  primaryButton: AlertInfo<UUID>.AlertButton(title: L10n.actionRemove, role: .destructive) {
                      self.restoreComposerSelectedRange()
                      self.removeLinks()
                  },
                  verticalButtons: [AlertInfo<UUID>.AlertButton(title: L10n.actionEdit) {
                      self.state.bindings.alertInfo = nil
                      DispatchQueue.main.async {
                          self.state.bindings.alertInfo = self.makeSetUrlAlertInfo(urlBinding: urlBinding, isEdit: true)
                      }
                  }])
    }
    
    private func restoreComposerSelectedRange() {
        guard let currentLinkData else { return }
        wysiwygViewModel.select(range: currentLinkData.range)
    }
    
    private func setLink() {
        guard let currentLinkData else { return }
        wysiwygViewModel.applyLinkOperation(.setLink(urlString: currentLinkData.url))
    }
    
    private func createLinkWithText() {
        guard let currentLinkData else { return }
        wysiwygViewModel.applyLinkOperation(.createLink(urlString: currentLinkData.url,
                                                        text: currentLinkData.text))
    }
    
    private func removeLinks() {
        wysiwygViewModel.applyLinkOperation(.removeLinks)
    }
    
    private func focusComposerIfHardwareKeyboardConnected() {
        // The simulator always detects the hardware keyboard as connected
        #if !targetEnvironment(simulator)
        if GCKeyboard.coalesced != nil {
            MXLog.info("Hardware keyboard is connected")
            state.bindings.composerFocused = true
        }
        
        NotificationCenter.default.addObserver(self, selector: #selector(hardwareKeyboardDidConnect), name: .GCKeyboardDidConnect, object: nil)
        #endif
    }
    
    // periphery:ignore:parameters notification
    @objc private func hardwareKeyboardDidConnect(_ notification: Notification) {
        MXLog.info("Did connect hardware keyboard")
        state.bindings.composerFocused = true
    }
}

private extension LinkAction {
    var url: String? {
        guard case .edit(let url) = self else {
            return nil
        }
        return url
    }
}

private final class ComposerMentionReplacer: MentionReplacer {
    let replacementForMentionClosure: (_ urlString: String, _ text: String) -> (NSAttributedString?)
    
    init(replacementForMentionClosure: @escaping (String, String) -> (NSAttributedString?)) {
        self.replacementForMentionClosure = replacementForMentionClosure
    }
    
    /// There is no internal Markdown to RTE switch implemented yet in the room so this one is never called
    func postProcessMarkdown(in attributedString: NSAttributedString) -> NSAttributedString {
        attributedString
    }
    
    /// There is no internal RTE to Markdown switch implemented yet in the room so this one is never called
    func restoreMarkdown(in attributedString: NSAttributedString) -> String {
        attributedString.string
    }
    
    func replacementForMention(_ url: String, text: String) -> NSAttributedString? {
        replacementForMentionClosure(url, text)
    }
}

// MARK: - Mocks

extension ComposerToolbarViewModel {
    enum MockMode { case editing, recordVoiceMessage, previewVoiceMessage(isUploading: Bool, isReplying: Bool = false), reply(isLoading: Bool) }
    
    static func mock(focused: Bool = false,
                     message: String = "",
                     mockMode: MockMode? = nil,
                     hasSuggestions: Bool = false,
                     canSend: Bool = true) -> ComposerToolbarViewModel {
        let suggestions: [SuggestionItem] = if hasSuggestions {
            [.init(suggestionType: .user(.init(id: "@user_mention_1:matrix.org", displayName: "User 1", avatarURL: nil)), range: .init(), rawSuggestionText: ""),
             .init(suggestionType: .user(.init(id: "@user_mention_2:matrix.org", displayName: "User 2", avatarURL: .mockMXCUserAvatar)), range: .init(), rawSuggestionText: "")]
        } else {
            []
        }
        
        let roomProxy = JoinedRoomProxyMock(.init())
        
        if !canSend {
            roomProxy.identityStatusChangesPublisher = .init([.init(userId: RoomMemberProxyMock.mockAlice.userID, changedTo: .verificationViolation)])
        }
        
        let wysiwygViewModel = WysiwygComposerViewModel()
        let viewModel = ComposerToolbarViewModel(roomProxy: roomProxy,
                                                 wysiwygViewModel: wysiwygViewModel,
                                                 completionSuggestionService: CompletionSuggestionServiceMock(configuration: .init(suggestions: suggestions)),
                                                 mediaProvider: MediaProviderMock(.init()),
                                                 mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                                 userSettings: .mock(),
                                                 analyticsService: AnalyticsServiceMock(.init()),
                                                 composerDraftService: ComposerDraftServiceMock(.init()))
        viewModel.state.bindings.composerFocused = focused
        viewModel.state.bindings.plainComposerText = NSAttributedString(string: message)
        
        let loadedReplyDetails = TimelineItemReplyDetails.loaded(sender: .init(id: "", displayName: "Test"),
                                                                 eventID: "",
                                                                 eventContent: .message(.text(.init(body: "Hello World!"))))
        
        switch mockMode {
        case .editing:
            viewModel.state.composerMode = .edit(originalEventOrTransactionID: .eventID(""), type: .default)
        case .recordVoiceMessage:
            viewModel.state.composerMode = .recordVoiceMessage(state: AudioRecorderState())
        case .previewVoiceMessage(let isUploading, let isReplying):
            if isReplying {
                viewModel.state.voiceMessageReply = .init(eventID: UUID().uuidString, replyDetails: loadedReplyDetails, isThread: false)
            }
            viewModel.state.composerMode = .previewVoiceMessage(state: AudioPlayerState(id: .recorderPreview,
                                                                                        title: L10n.commonVoiceMessage,
                                                                                        duration: 10.0),
                                                                waveform: .data(Array(repeating: 1.0, count: 1000)),
                                                                isUploading: isUploading)
        case .reply(let isLoading):
            let replyDetails: TimelineItemReplyDetails = if isLoading {
                .loading(eventID: "")
            } else {
                loadedReplyDetails
            }
            viewModel.state.composerMode = .reply(eventID: UUID().uuidString, replyDetails: replyDetails, isThread: false)
        case nil:
            break
        }
        
        return viewModel
    }
}

private struct PlainComposerContent {
    let text: String
    let mentionedUserIDs: Set<String>
    let containsAtRoomMention: Bool
}

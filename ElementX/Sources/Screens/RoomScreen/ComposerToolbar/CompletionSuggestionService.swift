//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

private enum SuggestionTriggerRegex {
    /// Matches any string of characters after an @ or # that is not a whitespace, or a shortcode after a :
    static let trigger = /[@#]\S*|:[\w+-]+/
    
    static let at: Character = "@"
    static let hash: Character = "#"
    static let colon: Character = ":"
}

final class CompletionSuggestionService: CompletionSuggestionServiceProtocol {
    private let roomProxy: JoinedRoomProxyProtocol
    private let emojiProvider: EmojiProviderProtocol
    private let imagePackProvider: ImagePackProviderProtocol?
    private var canMentionAllUsers = false
    
    private(set) var suggestionsPublisher: AnyPublisher<[SuggestionItem], Never> = Empty().eraseToAnyPublisher()
    
    private let suggestionTriggerSubject = CurrentValueSubject<SuggestionTrigger?, Never>(nil)
    
    private var cancellables = Set<AnyCancellable>()
    
    private let emojisSubject = CurrentValueSubject<[EmojiItem], Never>([])
    private let emoticonsSubject = CurrentValueSubject<[ImagePack.Image], Never>([])
    private var loadEmojisTask: Task<Void, Never>?
    
    init(roomProxy: JoinedRoomProxyProtocol,
         roomListPublisher: AnyPublisher<[RoomSummary], Never>,
         emojiProvider: EmojiProviderProtocol,
         imagePackProvider: ImagePackProviderProtocol?) {
        self.roomProxy = roomProxy
        self.emojiProvider = emojiProvider
        self.imagePackProvider = imagePackProvider
        
        suggestionsPublisher = suggestionTriggerSubject
            .combineLatest(roomProxy.membersPublisher, roomListPublisher, emojisSubject.combineLatest(emoticonsSubject))
            .map { [weak self, ownUserID = roomProxy.ownUserID] suggestionTrigger, members, roomSummaries, emojisAndEmoticons -> [SuggestionItem] in
                guard let self,
                      let suggestionTrigger else {
                    return []
                }
                
                switch suggestionTrigger.type {
                case .user:
                    return membersSuggestions(suggestionTrigger: suggestionTrigger, members: members, ownUserID: ownUserID)
                case .room:
                    return roomSuggestions(suggestionTrigger: suggestionTrigger, roomSummaries: roomSummaries)
                case .emoji:
                    return emojiSuggestions(suggestionTrigger: suggestionTrigger, emojis: emojisAndEmoticons.0, emoticons: emojisAndEmoticons.1)
                }
            }
            // We only debounce if the suggestion is nil
            .debounceAndRemoveDuplicates(on: DispatchQueue.main) { [weak self] _ in
                self?.suggestionTriggerSubject.value != nil ? .milliseconds(500) : .milliseconds(0)
            }
        
        roomProxy.infoPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] roomInfo in
                self?.updateRoomInfo(roomInfo)
            }
            .store(in: &cancellables)
        
        updateRoomInfo(roomProxy.infoPublisher.value)
    }
    
    func processTextMessage(_ textMessage: String, selectedRange: NSRange) {
        setSuggestionTrigger(detectTriggerInText(textMessage, selectedRange: selectedRange))
    }
    
    func setSuggestionTrigger(_ suggestionTrigger: SuggestionTrigger?) {
        suggestionTriggerSubject.value = suggestionTrigger
        
        if suggestionTrigger?.type == .emoji, loadEmojisTask == nil {
            loadEmojis()
        }
    }
    
    // MARK: - Private
    
    private func updateRoomInfo(_ roomInfo: RoomInfoProxyProtocol) {
        if let powerLevels = roomInfo.powerLevels {
            canMentionAllUsers = powerLevels.canOwnUserTriggerRoomNotification()
        }
    }
    
    private func membersSuggestions(suggestionTrigger: SuggestionTrigger,
                                    members: [RoomMemberProxyProtocol],
                                    ownUserID: String) -> [SuggestionItem] {
        var membersSuggestion = members
            .compactMap { member -> SuggestionItem? in
                guard member.userID != ownUserID,
                      member.membership == .join,
                      Self.shouldIncludeMember(userID: member.userID, displayName: member.displayName, searchText: suggestionTrigger.text) else {
                    return nil
                }
                return .init(suggestionType: .user(.init(id: member.userID, displayName: member.displayName, avatarURL: member.avatarURL, status: member.status)),
                             range: suggestionTrigger.range, rawSuggestionText: suggestionTrigger.text)
            }
        
        if canMentionAllUsers,
           !roomProxy.infoPublisher.value.isDM,
           Self.shouldIncludeMember(userID: PillUtilities.atRoom, displayName: PillUtilities.everyone, searchText: suggestionTrigger.text) {
            membersSuggestion
                .insert(SuggestionItem(suggestionType: .allUsers(roomProxy.details.avatar), range: suggestionTrigger.range, rawSuggestionText: suggestionTrigger.text), at: 0)
        }
        
        return membersSuggestion
    }
    
    private func roomSuggestions(suggestionTrigger: SuggestionTrigger,
                                 roomSummaries: [RoomSummary]) -> [SuggestionItem] {
        roomSummaries
            .compactMap { roomSummary -> SuggestionItem? in
                guard let canonicalAlias = roomSummary.canonicalAlias,
                      Self.shouldIncludeRoom(roomName: roomSummary.name, roomAlias: canonicalAlias, searchText: suggestionTrigger.text) else {
                    return nil
                }
                
                return .init(suggestionType: .room(.init(id: roomSummary.id,
                                                         canonicalAlias: canonicalAlias,
                                                         name: roomSummary.name,
                                                         avatar: roomSummary.avatar)),
                             range: suggestionTrigger.range, rawSuggestionText: suggestionTrigger.text)
            }
    }
    
    private func emojiSuggestions(suggestionTrigger: SuggestionTrigger,
                                  emojis: [EmojiItem],
                                  emoticons: [ImagePack.Image]) -> [SuggestionItem] {
        let text = suggestionTrigger.text
        let emoticonSuggestions = emoticons
            .filter { $0.shortcode.localizedStandardContains(text) }
            .map { SuggestionItem(suggestionType: .emoticon($0), range: suggestionTrigger.range, rawSuggestionText: text) }
        let emojiSuggestions = emojis.compactMap { emoji -> SuggestionItem? in
            guard let shortcode = emoji.shortcodes.first(where: { $0.range(of: text, options: [.caseInsensitive, .anchored]) != nil }) else {
                return nil
            }
            return .init(suggestionType: .emoji(.init(unicode: emoji.unicode, shortcode: shortcode)), range: suggestionTrigger.range, rawSuggestionText: text)
        }
        
        return emoticonSuggestions + emojiSuggestions
    }
    
    /// Loads the emojis and the room's custom emoticons the first time they're needed.
    private func loadEmojis() {
        loadEmojisTask = Task { [weak self, emojiProvider, imagePackProvider] in
            if case let .success(packs) = await imagePackProvider?.imagePacks() {
                self?.emoticonsSubject.value = packs.filter(\.isEmoticonPack).flatMap(\.images)
            }
            
            self?.emojisSubject.value = await emojiProvider.categories(searchString: nil)
                .filter { $0.id != EmojiCategory.frequentlyUsedCategoryIdentifier }
                .flatMap(\.emojis)
        }
    }
    
    private func detectTriggerInText(_ text: String, selectedRange: NSRange) -> SuggestionTrigger? {
        let matches = text.matches(of: SuggestionTriggerRegex.trigger)
        let match = matches.first { matchResult in
            let lowerBound = matchResult.range.lowerBound.utf16Offset(in: matchResult.base)
            let upperBound = matchResult.range.upperBound.utf16Offset(in: matchResult.base)
            return selectedRange.location >= lowerBound
                && selectedRange.location <= upperBound
                && selectedRange.length <= upperBound - lowerBound
        }
        
        guard let match else {
            return nil
        }
        
        var suggestionText = String(text[match.range])
        let firstChar = suggestionText.removeFirst()
        
        switch firstChar {
        case SuggestionTriggerRegex.at:
            return .init(type: .user, text: suggestionText, range: NSRange(match.range, in: text))
        case SuggestionTriggerRegex.hash:
            return .init(type: .room, text: suggestionText, range: NSRange(match.range, in: text))
        case SuggestionTriggerRegex.colon:
            // Only at the start of a word so that e.g. times (10:30) aren't treated as shortcodes.
            guard match.range.lowerBound == text.startIndex || text[text.index(before: match.range.lowerBound)].isWhitespace else {
                return nil
            }
            return .init(type: .emoji, text: suggestionText, range: NSRange(match.range, in: text))
        default:
            return nil
        }
    }
    
    private static func shouldIncludeMember(userID: String, displayName: String?, searchText: String) -> Bool {
        // If the search text is empty give back all the results
        guard !searchText.isEmpty else {
            return true
        }
        let containedInUserID = userID.localizedStandardContains(searchText)
        
        let containedInDisplayName: Bool
        if let displayName {
            containedInDisplayName = displayName.localizedStandardContains(searchText)
        } else {
            containedInDisplayName = false
        }
        
        return containedInUserID || containedInDisplayName
    }
    
    private static func shouldIncludeRoom(roomName: String, roomAlias: String, searchText: String) -> Bool {
        // If the search text is empty give back all the results
        guard !searchText.isEmpty else {
            return true
        }
        return roomName.localizedStandardContains(searchText) || roomAlias.localizedStandardContains(searchText)
    }
}

extension PillUtilities {
    static var everyone: String {
        L10n.commonEveryone
    }
}

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation
import WysiwygComposer

struct SuggestionTrigger: Equatable {
    enum SuggestionType: Equatable {
        case user
        case room
        case emoji
    }
    
    let type: SuggestionType
    let text: String
    let range: NSRange
}

struct SuggestionItem: Identifiable, Equatable {
    enum SuggestionType: Equatable {
        case user(User)
        case allUsers(RoomAvatar)
        case room(Room)
        case emoji(Emoji)
        case emoticon(ImagePack.Image)
    }
    
    struct User: Equatable {
        let id: String
        let displayName: String?
        let avatarURL: URL?
        var status = UserStatus()
    }
    
    struct Room: Equatable {
        let id: String
        let canonicalAlias: String
        let name: String
        let avatar: RoomAvatar
    }
    
    struct Emoji: Equatable {
        let unicode: String
        let shortcode: String
    }
    
    let suggestionType: SuggestionType
    let range: NSRange
    let rawSuggestionText: String
    
    var id: String {
        switch suggestionType {
        case .user(let user):
            user.id
        case .allUsers:
            PillUtilities.atRoom
        case .room(let room):
            room.id
        case .emoji(let emoji):
            emoji.unicode
        case .emoticon(let emoticon):
            "\(emoticon.shortcode)-\(String(describing: emoticon.mediaSource.url))"
        }
    }
    
    var displayName: String {
        switch suggestionType {
        case .allUsers:
            PillUtilities.everyone
        case .user(let user):
            user.displayName ?? user.id
        case .room(let room):
            room.name
        case .emoji(let emoji):
            ":\(emoji.shortcode):"
        case .emoticon(let emoticon):
            ":\(emoticon.shortcode):"
        }
    }
    
    var statusEmoji: Character? {
        switch suggestionType {
        case .user(let user):
            user.status.displayed?.emoji
        case .allUsers, .room, .emoji, .emoticon:
            nil
        }
    }
    
    var subtitle: String? {
        switch suggestionType {
        case .allUsers:
            PillUtilities.atRoom
        case .user(let user):
            user.displayName == nil ? nil : user.id
        case .room(let room):
            room.canonicalAlias
        case .emoji, .emoticon:
            nil
        }
    }
}

// sourcery: AutoMockable
protocol CompletionSuggestionServiceProtocol {
    var suggestionsPublisher: AnyPublisher<[SuggestionItem], Never> { get }
    
    func processTextMessage(_ textMessage: String, selectedRange: NSRange)
    
    func setSuggestionTrigger(_ suggestionTrigger: SuggestionTrigger?)
}

extension WysiwygComposer.SuggestionPattern {
    var toElementPattern: SuggestionTrigger? {
        switch key {
        case .at:
            return SuggestionTrigger(type: .user, text: text, range: .init(location: Int(start), length: Int(end)))
        case .hash:
            return SuggestionTrigger(type: .room, text: text, range: .init(location: Int(start), length: Int(end)))
        default:
            return nil
        }
    }
}

extension CompletionSuggestionServiceMock {
    struct CompletionSuggestionServiceMockConfiguration {
        var suggestions: [SuggestionItem] = []
    }
    
    convenience init(configuration: CompletionSuggestionServiceMockConfiguration) {
        self.init()
        underlyingSuggestionsPublisher = Just(configuration.suggestions).eraseToAnyPublisher()
    }
}

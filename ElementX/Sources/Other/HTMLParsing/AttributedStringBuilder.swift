//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import LRUCache
import MatrixRustSDK
import SwiftSoup
import Synchronization
import UIKit

nonisolated protocol MentionBuilderProtocol: Sendable {
    func handleUserMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, userID: String, userDisplayName: String?)
    func handleRoomIDMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, roomID: String)
    func handleRoomAliasMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, roomAlias: String, roomDisplayName: String?)
    func handleEventOnRoomAliasMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, eventID: String, roomAlias: String)
    func handleEventOnRoomIDMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, eventID: String, roomID: String)
    func handleAllUsersMention(for attributedString: NSMutableAttributedString, in range: NSRange)
}

nonisolated extension NSAttributedString.Key {
    static let MatrixBlockquote: NSAttributedString.Key = .init(rawValue: BlockquoteAttribute.name)
    static let MatrixDetails: NSAttributedString.Key = .init(rawValue: DetailsAttribute.name)
    static let MatrixTable: NSAttributedString.Key = .init(rawValue: TableAttribute.name)
    static let MatrixTableCell: NSAttributedString.Key = .init(rawValue: TableCellAttribute.name)
    static let MatrixUserID: NSAttributedString.Key = .init(rawValue: UserIDAttribute.name)
    static let MatrixUserDisplayName: NSAttributedString.Key = .init(rawValue: UserDisplayNameAttribute.name)
    static let MatrixRoomDisplayName: NSAttributedString.Key = .init(rawValue: RoomDisplayNameAttribute.name)
    static let MatrixRoomID: NSAttributedString.Key = .init(rawValue: RoomIDAttribute.name)
    static let MatrixRoomAlias: NSAttributedString.Key = .init(rawValue: RoomAliasAttribute.name)
    static let MatrixEventOnRoomID: NSAttributedString.Key = .init(rawValue: EventOnRoomIDAttribute.name)
    static let MatrixEventOnRoomAlias: NSAttributedString.Key = .init(rawValue: EventOnRoomAliasAttribute.name)
    static let MatrixAllUsersMention: NSAttributedString.Key = .init(rawValue: AllUsersMentionAttribute.name)
    static let CodeBlock: NSAttributedString.Key = .init(rawValue: CodeBlockAttribute.name)
    static let InlineCode: NSAttributedString.Key = .init(rawValue: InlineCodeAttribute.name)
    static let MatrixEmoticon: NSAttributedString.Key = .init(rawValue: EmoticonAttribute.name)
}

nonisolated struct AttributedStringBuilder: AttributedStringBuilderProtocol {
    private static let defaultKey = "default"
    
    private let cacheKey: String
    private let mentionBuilder: MentionBuilderProtocol
    private let permalinkBuilder: PermalinkBuilder
    /// Whether custom emoticons are rendered as images, which requires a text view that supports
    /// attachments. When `false` they are shown using their fallback text instead (e.g. `:wave:`).
    private let rendersEmoticonsAsImages: Bool
    
    private static let attributeMSC4286 = "msc4286-external-payment-details"
    /// Tags whose content already ends in a newline.
    private static let lineTerminatingTags: Set = ["p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "ul", "ol", "li", "table"]
    private static let caches = Mutex<[String: LRUCache<String, AttributedString>]>([:])
    
    static func invalidateCaches() {
        caches.withLock { $0.removeAll() }
    }
    
    init(cacheKey: String = defaultKey, mentionBuilder: MentionBuilderProtocol, permalinkBuilder: PermalinkBuilder, rendersEmoticonsAsImages: Bool = true) {
        // Emoticons are baked into the cached strings so builders that differ only by this flag mustn't share them.
        self.cacheKey = rendersEmoticonsAsImages ? cacheKey : "\(cacheKey)-plainEmoticons"
        self.mentionBuilder = mentionBuilder
        self.permalinkBuilder = permalinkBuilder
        self.rendersEmoticonsAsImages = rendersEmoticonsAsImages
    }
    
    func fromPlain(_ string: String?) -> AttributedString? {
        guard let string else {
            return nil
        }
        
        if let cached = Self.cachedValue(forKey: string, cacheKey: cacheKey) {
            return cached
        }
        
        let mutableAttributedString = NSMutableAttributedString(string: string)
        addLinksAndMentions(mutableAttributedString)
        addMatrixEntityPermalinkAttributesTo(mutableAttributedString)
        
        let result = try? AttributedString(mutableAttributedString, including: \.elementX)
        Self.cacheValue(result, forKey: string, cacheKey: cacheKey)
        
        return result
    }
    
    /// Do not use the default HTML renderer of NSAttributedString because this method
    /// runs on the UI thread which we want to avoid because renderHTMLString is called
    /// most of the time from a background thread.
    func fromHTML(_ htmlString: String?) -> AttributedString? {
        guard let originalHTMLString = htmlString else {
            return nil
        }
        
        if let cached = Self.cachedValue(forKey: originalHTMLString, cacheKey: cacheKey) {
            return cached
        }
        
        let htmlString = originalHTMLString.replacingHtmlBreaksOccurrences()
        
        let doc = try? SwiftSoup.parseBodyFragment(htmlString)
        
        guard let body = doc?.body() else {
            return nil
        }
        
        var listIndex = 1
        let mutableAttributedString = attributedString(element: body, documentBody: body, preserveFormatting: false, listTag: nil, listIndex: &listIndex, indentLevel: 0)
        detectPhishingAttempts(mutableAttributedString)
        addLinksAndMentions(mutableAttributedString)
        addMatrixEntityPermalinkAttributesTo(mutableAttributedString)
        removeParsingArtefacts(mutableAttributedString)
        addEmoticons(mutableAttributedString)
        
        let result = try? AttributedString(mutableAttributedString, including: \.elementX)
        Self.cacheValue(result, forKey: originalHTMLString, cacheKey: cacheKey)
        
        return result
    }
    
    // MARK: - Private
    
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func attributedString(element: Element,
                          documentBody: Element,
                          preserveFormatting: Bool,
                          listTag: String?,
                          listIndex: inout Int,
                          indentLevel: Int) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        
        for node in element.getChildNodes() {
            if let textNode = node as? TextNode {
                // Markdown generated HTML separates block elements and list items with newlines.
                // SwiftSoup normalises those whitespace only nodes into stray spaces which misindent
                // the following line, whereas HTML rendering collapses them away entirely.
                if !preserveFormatting, textNode.isBlank(),
                   Self.isLineTerminating(node.previousSibling()) || Self.isLineTerminating(node.nextSibling()) {
                    continue
                }
                
                // If this node is plain text append the whitespace normalised version
                if node.parent() == documentBody {
                    result.append(NSAttributedString(string: textNode.text()))
                    continue
                }
                
                var text = preserveFormatting ? textNode.getWholeText() : textNode.text()
                
                // There seem to be sibling TextNodes following every </br> tag that
                // contain one single space character which we don't want as it
                // breaks line head indents.
                if (node.previousSibling() as? Element)?.tagName() == "br" {
                    text.trimPrefix(" ")
                }
                
                result.append(NSAttributedString(string: text))
                continue
            }
            
            guard let childElement = node as? Element else {
                continue
            }
            
            let tag = childElement.tagName().lowercased()
            var content = NSMutableAttributedString()
            var childIndex = 1
            
            let fontPointSize = UIFont.preferredFont(forTextStyle: .body).pointSize
            
            switch tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = max(3, Int(String(tag.dropFirst())) ?? 1)
                let size: CGFloat = fontPointSize + CGFloat(6 - level) * 2
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.append(NSAttributedString(string: "\n"))
                content.setFontPreservingSymbolicTraits(UIFont.boldSystemFont(ofSize: size))
                
            case "p", "div":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.append(NSAttributedString(string: "\n"))
                
            case "br":
                content = NSMutableAttributedString(string: "\n")
                
            case "b", "strong":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.setFontPreservingSymbolicTraits(UIFont.boldSystemFont(ofSize: fontPointSize))
                
            case "i", "em":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.setFontPreservingSymbolicTraits(UIFont.italicSystemFont(ofSize: fontPointSize))
                
            case "u":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: content.length))
                
            case "s", "del", "strike":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: content.length))
                
            case "sup":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.baselineOffset, value: 6, range: NSRange(location: 0, length: content.length))
                content.setFontPreservingSymbolicTraits(UIFont.systemFont(ofSize: fontPointSize * 0.7))
                
            case "sub":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.baselineOffset, value: -4, range: NSRange(location: 0, length: content.length))
                content.setFontPreservingSymbolicTraits(UIFont.systemFont(ofSize: fontPointSize * 0.7))
                
            case "blockquote":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.MatrixBlockquote, value: true, range: NSRange(location: 0, length: content.length))
                // Nested tables are flattened into the blockquote's text.
                content.removeAttribute(.MatrixTable, range: NSRange(location: 0, length: content.length))
                
            case "details":
                // Pull the summary out of the tree so that it isn't rendered inline with the content,
                // it is used as the title of the collapsed component instead.
                let summaryElement = childElement.getChildNodes()
                    .lazy
                    .compactMap { $0 as? Element }
                    .first { $0.tagName().lowercased() == "summary" }
                let summary = summaryElement.flatMap { try? $0.text() } ?? ""
                try? summaryElement?.remove()
                
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                
                // Browsers fall back to a default title when the summary is missing, match them.
                let title = summary.isEmpty ? L10n.a11yViewDetails : summary
                content.addAttribute(.MatrixDetails, value: title, range: NSRange(location: 0, length: content.length))
                // Nested tables are flattened into the details' text.
                content.removeAttribute(.MatrixTable, range: NSRange(location: 0, length: content.length))
                
            case "code", "pre":
                let isCodeBlock = tag == "pre"
                
                let preserveFormatting = preserveFormatting || isCodeBlock
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                
                let fontPointSize = fontPointSize * 0.9 // Intentionally shrink code blocks by 10%
                content.setFontPreservingSymbolicTraits(UIFont.monospacedSystemFont(ofSize: fontPointSize, weight: .regular))
                
                if isCodeBlock {
                    content.addAttribute(.CodeBlock, value: true, range: NSRange(location: 0, length: content.length))
                    // The scroll view provides the background colour for code blocks.
                } else {
                    content.addAttribute(.InlineCode, value: true, range: NSRange(location: 0, length: content.length))
                    // But inline code is (obviously) inline so it's much easier to set the background colour here.
                    content.addAttribute(.backgroundColor, value: UIColor.compound._bgCodeBlock as Any, range: NSRange(location: 0, length: content.length))
                }
                
                // Don't allow identifiers or links in code.
                content.removeAttribute(.MatrixRoomID, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixRoomAlias, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixUserID, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixEventOnRoomID, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixEventOnRoomAlias, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixAllUsersMention, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.link, range: NSRange(location: 0, length: content.length))
                
            case "hr":
                content = NSMutableAttributedString(string: "\n")
                
            case "a":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                if let href = try? childElement.attr("href"), let url = URL(string: href) {
                    content.addAttribute(.link, value: url, range: NSRange(location: 0, length: content.length))
                }
                
            case "span":
                if childElement.dataset()[Self.attributeMSC4286] == nil {
                    content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                }
                
            case "ul", "ol":
                var listIndex = 1
                if let startAttribute = try? childElement.attr("start"), let startIndex = Int(startAttribute) {
                    listIndex = startIndex
                }
                
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: tag, listIndex: &listIndex, indentLevel: indentLevel + 1)
                
                if indentLevel > 0 || !element.ownText().isEmpty {
                    content.insert(NSAttributedString("\n"), at: 0)
                }
                
            case "li":
                var bullet = String(repeating: "  ", count: indentLevel)
                if listTag == "ol" {
                    bullet += "\(listIndex). "
                    listIndex += 1
                } else {
                    bullet += "• "
                }
                
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel + 1)
                content.insert(NSAttributedString(string: bullet), at: 0)
                if !(content.string.last?.isNewline ?? false) {
                    content.append(NSAttributedString(string: "\n"))
                }
                
            case "table":
                content = NSMutableAttributedString(tableElement: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, builder: self)
                if !(result.string.last?.isNewline ?? true) {
                    content.insert(NSAttributedString(string: "\n"), at: 0)
                }
                
            case "img":
                let alt = (try? childElement.attr("alt")).flatMap { $0.isEmpty ? nil : $0 }
                if childElement.hasAttr("data-mx-emoticon"),
                   let source = try? childElement.attr("src"),
                   source.hasPrefix("mxc://"),
                   let url = URL(string: source) {
                    content = NSMutableAttributedString(string: alt ?? "[img]", attributes: [.MatrixEmoticon: EmoticonAttribute.Value(url: url)])
                } else {
                    content = NSMutableAttributedString(string: alt.map { "[img: \($0)]" } ?? "[img]")
                }
                
            default:
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
            }
            
            result.append(content)
        }
        
        return result
    }
    
    private static func isLineTerminating(_ node: Node?) -> Bool {
        guard let element = node as? Element else {
            return false
        }
        
        return lineTerminatingTags.contains(element.tagName().lowercased())
    }
    
    private static func cacheValue(_ value: AttributedString?, forKey key: String, cacheKey: String) {
        caches.withLock { caches in
            if caches[cacheKey] == nil {
                caches[cacheKey] = LRUCache<String, AttributedString>(countLimit: 1000)
            }
            
            caches[cacheKey]?.setValue(value, forKey: key)
        }
    }
    
    private static func cachedValue(forKey key: String, cacheKey: String) -> AttributedString? {
        caches.withLock { $0[cacheKey]?.value(forKey: key) }
    }
    
    // swiftlint:disable:next cyclomatic_complexity
    private func addLinksAndMentions(_ attributedString: NSMutableAttributedString) {
        let string = attributedString.string
        
        // Event identifiers and room aliases and identifiers detected in plain text are techincally incomplete
        // without via parameters and we won't bother detecting them
        
        var matches: [TextParsingMatch] = MatrixEntityRegex.userIdentifierRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string) else {
                return nil
            }
            
            let identifier = String(string[matchRange])
            
            return TextParsingMatch(type: .userID(identifier: identifier), range: match.range)
        }
        
        matches.append(contentsOf: MatrixEntityRegex.roomAliasRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string) else {
                return nil
            }
            
            let alias = String(string[matchRange])
            
            return TextParsingMatch(type: .roomAlias(alias: alias), range: match.range)
        })
        
        matches.append(contentsOf: MatrixEntityRegex.uriRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string) else {
                return nil
            }
            
            let uri = String(string[matchRange])
            
            return TextParsingMatch(type: .matrixURI(uri: uri), range: match.range)
        })
        
        matches.append(contentsOf: MatrixEntityRegex.linkRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string), let url = match.url else {
                return nil
            }
            
            // If the NSDataDetector found a hyperlink then sanitise it
            if url.scheme?.contains("http") ?? false {
                // Use the underlying string so it gets an `https` scheme if it didn't have any
                return TextParsingMatch(type: .link(urlString: String(string[matchRange]).asSanitizedLink), range: match.range)
            } else { // otherwise use it as it is e.g. mailto: (https://github.com/element-hq/element-x-ios/issues/4913)
                return TextParsingMatch(type: .link(urlString: url.absoluteString), range: match.range)
            }
        })
        
        matches.append(contentsOf: MatrixEntityRegex.allUsersRegex.matches(in: attributedString.string).map { match in
            TextParsingMatch(type: .atRoom, range: match.range)
        })
        
        guard !matches.isEmpty else {
            return
        }
        
        // Sort the links by length so the longest one always takes priority
        matches.sorted { $0.range.length > $1.range.length }.forEach { [attributedString] match in
            // Don't highlight links within codeblocks
            let isCode = attributedString.attribute(.CodeBlock, at: match.range.location, effectiveRange: nil) != nil
                || attributedString.attribute(.InlineCode, at: match.range.location, effectiveRange: nil) != nil
            if isCode {
                return
            }
            
            var hasLink = false
            attributedString.enumerateAttribute(.link, in: match.range, options: []) { value, _, stop in
                if value != nil, !isCode {
                    hasLink = true
                    stop.pointee = true
                }
            }
            
            if hasLink {
                return
            }
            
            switch match.type {
            case .atRoom:
                attributedString.addAttribute(.MatrixAllUsersMention, value: true, range: match.range)
            case .userID(let userID):
                if let url = permalinkBuilder.fromUserID(userID) {
                    attributedString.addAttribute(.link, value: url, range: match.range)
                }
            case .roomAlias(let alias):
                if let url = permalinkBuilder.fromRoomAlias(alias) {
                    attributedString.addAttribute(.link, value: url, range: match.range)
                }
            case .matrixURI(let uri):
                if let url = URL(string: uri) {
                    attributedString.addAttribute(.link, value: url, range: match.range)
                }
            case .link(let urlString):
                if let url = URL(string: urlString) {
                    attributedString.addAttribute(.link, value: url, range: match.range)
                }
            }
        }
    }
    
    func addMatrixEntityPermalinkAttributesTo(_ attributedString: NSMutableAttributedString) {
        attributedString.enumerateAttribute(.link, in: .init(location: 0, length: attributedString.length), options: []) { value, range, _ in
            // Table cells are rendered with `Text` which doesn't support pill attachments, keep the plain links.
            if value != nil,
               !attributedString.containsTable(at: range),
               let url = value as? URL,
               let matrixEntity = parseMatrixEntityFrom(uri: url.absoluteString) {
                switch matrixEntity.id {
                case .user(let userID):
                    mentionBuilder.handleUserMention(for: attributedString, in: range, url: url, userID: userID, userDisplayName: nil)
                case .room(let roomID):
                    mentionBuilder.handleRoomIDMention(for: attributedString, in: range, url: url, roomID: roomID)
                case .roomAlias(let alias):
                    mentionBuilder.handleRoomAliasMention(for: attributedString, in: range, url: url, roomAlias: alias, roomDisplayName: nil)
                case .eventOnRoomId(let roomID, let eventID):
                    mentionBuilder.handleEventOnRoomIDMention(for: attributedString, in: range, url: url, eventID: eventID, roomID: roomID)
                case .eventOnRoomAlias(let alias, let eventID):
                    mentionBuilder.handleEventOnRoomAliasMention(for: attributedString, in: range, url: url, eventID: eventID, roomAlias: alias)
                }
            }
        }
        
        attributedString.enumerateAttribute(.MatrixAllUsersMention, in: .init(location: 0, length: attributedString.length), options: []) { value, range, _ in
            if let value = value as? Bool,
               value,
               !attributedString.containsTable(at: range) {
                mentionBuilder.handleAllUsersMention(for: attributedString, in: range)
            }
        }
    }
    
    private func detectPhishingAttempts(_ attributedString: NSMutableAttributedString) {
        attributedString.enumerateAttribute(.link, in: .init(location: 0, length: attributedString.length), options: []) { value, range, _ in
            guard value != nil, let internalURL = value as? URL else {
                return
            }
            let displayString = attributedString.attributedSubstring(from: range).string
            
            guard PhishingDetector.isPhishingAttempt(displayString: displayString, internalURL: internalURL) else {
                return
            }
            handlePhishingAttempt(for: attributedString, in: range, internalURL: internalURL, displayString: displayString)
        }
    }
    
    private func handlePhishingAttempt(for attributedString: NSMutableAttributedString,
                                       in range: NSRange,
                                       internalURL: URL,
                                       displayString: String) {
        // Let's remove the existing link attribute
        attributedString.removeAttribute(.link, range: range)
        
        var urlComponents = URLComponents()
        urlComponents.scheme = URL.confirmationScheme
        urlComponents.host = ""
        let parameters = ConfirmURLParameters(internalURL: internalURL, displayString: displayString)
        urlComponents.queryItems = parameters.urlQueryItems
        
        guard let finalURL = urlComponents.url else {
            return
        }
        
        attributedString.addAttribute(.link, value: finalURL, range: range)
    }
    
    /// Replaces the fallback text of custom emoticons with image attachments.
    ///
    /// Must be called after the fonts are applied, as the images are sized to match the surrounding text.
    private func addEmoticons(_ attributedString: NSMutableAttributedString) {
        attributedString.enumerateAttribute(.MatrixEmoticon,
                                            in: NSRange(location: 0, length: attributedString.length),
                                            options: .reverse) { value, range, _ in
            guard let emoticon = value as? EmoticonAttribute.Value else { return }
            attributedString.removeAttribute(.MatrixEmoticon, range: range)
            
            guard rendersEmoticonsAsImages,
                  // Table cells are rendered with `Text` which doesn't support image attachments.
                  !attributedString.containsTable(at: range) else {
                return
            }
            
            let attributes = attributedString.attributes(at: range.location, effectiveRange: nil)
            let font = attributes[.font] as? UIFont ?? .preferredFont(forTextStyle: .body)
            let fallbackText = attributedString.attributedSubstring(from: range).string
            let emoticonString = NSMutableAttributedString(attachment: EmoticonTextAttachment(url: emoticon.url, fallbackText: fallbackText, font: font))
            emoticonString.addAttributes(attributes, range: NSRange(location: 0, length: emoticonString.length))
            attributedString.replaceCharacters(in: range, with: emoticonString)
        }
    }
    
    private func removeParsingArtefacts(_ attributedString: NSMutableAttributedString) {
        guard attributedString.length > 0 else {
            return
        }
        
        // Ruma's markdown parsing sometimes inserts extra trailing new lines
        // https://github.com/ruma/ruma/blob/c3dc6de3e03b2ca131eab889a9d310ef160b95ac/crates/ruma-events/src/room/message.rs#L962
        while (attributedString.string as NSString).hasSuffixCharacter(from: .whitespacesAndNewlines) {
            attributedString.deleteCharacters(in: .init(location: attributedString.length - 1, length: 1))
        }
    }
}

private nonisolated struct TextParsingMatch {
    enum MatchType {
        case userID(identifier: String)
        case roomAlias(alias: String)
        case matrixURI(uri: String)
        case link(urlString: String)
        case atRoom
    }
    
    let type: MatchType
    let range: NSRange
}

private nonisolated extension NSMutableAttributedString {
    func setFontPreservingSymbolicTraits(_ newFont: UIFont) {
        enumerateAttribute(.font, in: NSRange(location: 0, length: length)) { value, range, _ in
            if let oldFont = value as? UIFont {
                // keep the traits (bold, italic, etc.)
                let traits = oldFont.fontDescriptor.symbolicTraits
                if let descriptor = newFont.fontDescriptor.withSymbolicTraits(traits) {
                    let updatedFont = UIFont(descriptor: descriptor, size: newFont.pointSize)
                    addAttribute(.font, value: updatedFont, range: range)
                } else {
                    // fallback if traits can't be applied
                    addAttribute(.font, value: newFont, range: range)
                }
            } else {
                addAttribute(.font, value: newFont, range: range)
            }
        }
    }
}

private nonisolated extension NSAttributedString {
    func containsTable(at range: NSRange) -> Bool {
        attribute(.MatrixTable, at: range.location, effectiveRange: nil) != nil
    }
}

private nonisolated extension NSString {
    func hasSuffixCharacter(from characterSet: CharacterSet) -> Bool {
        if length == 0 {
            return false
        }
        
        let lastChar = character(at: length - 1)
        
        return (characterSet as NSCharacterSet).characterIsMember(lastChar)
    }
}

// MARK: - Tables

private nonisolated extension NSMutableAttributedString {
    /// Every slot in a table's grid is rendered as a cell, so tables with more rows or columns are left as plain text.
    static let maximumTableRows = 32
    static let maximumTableColumns = 32
    
    /// Builds the cells of a table row by row, separating cells with tabs and rows with new lines so the
    /// table still reads sensibly anywhere it is rendered as plain text. Any caption goes on its own line first.
    convenience init(tableElement element: Element, documentBody: Element, preserveFormatting: Bool, builder: AttributedStringBuilder) {
        self.init()
        let children = element.children().array()
        
        if let caption = children.first(where: { $0.tagName().lowercased() == "caption" }) {
            append(NSMutableAttributedString(tableCellElement: caption, documentBody: documentBody, preserveFormatting: preserveFormatting, builder: builder))
            append(NSAttributedString(string: "\n"))
        }
        let tableStart = length
        
        let sectionTags: Set = ["thead", "tbody", "tfoot"]
        let rows = Array(children.lazy
            .flatMap { sectionTags.contains($0.tagName().lowercased()) ? $0.children().array() : [$0] }
            .filter { $0.tagName().lowercased() == "tr" }
            .map { $0.children().array().filter { ["td", "th"].contains($0.tagName().lowercased()) } }
            // Like browsers, rows without any cells take up no space.
            .filter { !$0.isEmpty })
        
        let grid = Self.makeTableGrid(rows: rows)
        var emptyCells = [TableCellAttribute.Value]()
        
        for (rowIndex, cells) in rows.enumerated() {
            for (cellIndex, cell) in cells.enumerated() {
                let content = NSMutableAttributedString(tableCellElement: cell, documentBody: documentBody, preserveFormatting: preserveFormatting, builder: builder)
                if cell.tagName().lowercased() == "th" {
                    content.setFontPreservingSymbolicTraits(UIFont.boldSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize))
                }
                
                if let position = grid?.positions[rowIndex][cellIndex] {
                    if content.length == 0 {
                        emptyCells.append(position)
                    } else {
                        content.addAttribute(.MatrixTableCell, value: position, range: NSRange(location: 0, length: content.length))
                    }
                }
                
                append(content)
                append(NSAttributedString(string: cellIndex < cells.count - 1 ? "\t" : "\n"))
            }
        }
        
        // Tables too big to lay out as a grid are left as plain text.
        guard let grid else { return }
        emptyCells += grid.gaps
        
        let index = (try? documentBody.getElementsByTag("table").array().firstIndex { $0 === element }) ?? 0
        addAttribute(.MatrixTable,
                     value: TableAttribute.Value(index: index, emptyCells: emptyCells),
                     range: NSRange(location: tableStart, length: length - tableStart))
    }
    
    /// The position of every cell in the grid, taking spans into account like a browser does, along with the gaps
    /// left by rows that are shorter than the table. `nil` when the grid is bigger than ``maximumTableRows`` by ``maximumTableColumns``.
    private static func makeTableGrid(rows: [[Element]]) -> (positions: [[TableCellAttribute.Value]], gaps: [TableCellAttribute.Value])? {
        guard rows.count <= maximumTableRows else { return nil }
        
        var positions = [[TableCellAttribute.Value]]()
        var occupiedSlots = Set<[Int]>()
        var columnCount = 0
        
        for (rowIndex, cells) in rows.enumerated() {
            var rowPositions = [TableCellAttribute.Value]()
            var columnIndex = 0
            
            for cell in cells {
                // Skip the slots taken by cells spanning down from the previous rows.
                while occupiedSlots.contains([rowIndex, columnIndex]) {
                    columnIndex += 1
                }
                
                // Clamped like browsers, where a row span of 0 reaches the last row.
                let columnSpan = min(max(Int((try? cell.attr("colspan")) ?? "") ?? 1, 1), 1000)
                let rowSpan = Int((try? cell.attr("rowspan")) ?? "") ?? 1
                let position = TableCellAttribute.Value(row: rowIndex,
                                                        column: columnIndex,
                                                        rowSpan: min(rowSpan == 0 ? .max : max(rowSpan, 1), rows.count - rowIndex),
                                                        columnSpan: columnSpan)
                
                // Checked before filling the slots so a huge span can't do much work either.
                columnCount = max(columnCount, columnIndex + columnSpan)
                guard columnCount <= Self.maximumTableColumns else { return nil }
                
                for row in rowIndex..<rowIndex + position.rowSpan {
                    for column in columnIndex..<columnIndex + columnSpan {
                        occupiedSlots.insert([row, column])
                    }
                }
                
                rowPositions.append(position)
                columnIndex += columnSpan
            }
            
            positions.append(rowPositions)
        }
        
        let gaps = rows.indices.flatMap { row in
            (0..<columnCount).compactMap { occupiedSlots.contains([row, $0]) ? nil : TableCellAttribute.Value(row: row, column: $0) }
        }
        return (positions, gaps)
    }
    
    /// Builds the content of a table cell or caption, which is rendered as plain text so can't contain any other block components.
    convenience init(tableCellElement element: Element, documentBody: Element, preserveFormatting: Bool, builder: AttributedStringBuilder) {
        var listIndex = 1
        self.init(attributedString: builder.attributedString(element: element, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: nil, listIndex: &listIndex, indentLevel: 0))
        
        // Details can't be expanded here so their summary is shown before their content.
        enumerateAttribute(.MatrixDetails, in: NSRange(location: 0, length: length), options: .reverse) { value, range, _ in
            guard let summary = value as? String else { return }
            insert(NSAttributedString(string: "\(summary)\n"), at: range.location)
        }
        
        let range = NSRange(location: 0, length: length)
        removeAttribute(.MatrixBlockquote, range: range)
        removeAttribute(.MatrixDetails, range: range)
        removeAttribute(.CodeBlock, range: range)
        removeAttribute(.MatrixTable, range: range)
        
        // Like browsers, ignore any whitespace around the content.
        let text = string
        let end = text.lastIndex { !$0.isWhitespace }.map(text.index(after:)) ?? text.startIndex
        let start = text[..<end].firstIndex { !$0.isWhitespace } ?? end
        deleteCharacters(in: NSRange(end..., in: text))
        deleteCharacters(in: NSRange(..<start, in: text))
    }
}

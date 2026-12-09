//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import SwiftUI

// MARK: - TimelineStyler

struct TimelineStyler<Content: View>: View {
    let timelineItem: EventBasedTimelineItemProtocol
    @ViewBuilder let content: () -> Content
    
    @State private var adjustedDeliveryStatus: TimelineItemDeliveryStatus?
    @State private var task: Task<Void, Never>?
    
    init(timelineItem: EventBasedTimelineItemProtocol, @ViewBuilder content: @escaping () -> Content) {
        self.timelineItem = timelineItem
        self.content = content
        _adjustedDeliveryStatus = State(initialValue: timelineItem.properties.deliveryStatus)
    }
    
    var body: some View {
        mainContent
            .onChange(of: timelineItem.properties.deliveryStatus) { _, newStatus in
                if case .sendingFailed = newStatus {
                    guard task == nil else {
                        return
                    }
                    task = Task {
                        // Add a short delay so that an immediate failure when retrying
                        // shows as sending for long enough to be visible to the user.
                        try? await Task.sleep(for: .milliseconds(700))
                        if !Task.isCancelled {
                            adjustedDeliveryStatus = newStatus
                        }
                        task = nil
                    }
                } else {
                    task?.cancel()
                    task = nil
                    adjustedDeliveryStatus = newStatus
                }
            }
            .animation(.elementDefault, value: adjustedDeliveryStatus)
    }
    
    var mainContent: some View {
        TimelineItemBubbledStylerView(timelineItem: timelineItem, adjustedDeliveryStatus: adjustedDeliveryStatus, content: content)
    }
}

struct TimelineItemStyler_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    
    static let base = TextRoomTimelineItem(id: .randomEvent,
                                           timestamp: .mock,
                                           isOutgoing: true,
                                           isEditable: false,
                                           canBeRepliedTo: true,
                                           sender: .test,
                                           content: .init(body: "Test"))
    
    static let sentNonLast: TextRoomTimelineItem = {
        var result = base
        result.properties.deliveryStatus = .sent
        return result
    }()
    
    static let sendingNonLast: TextRoomTimelineItem = {
        var result = base
        result.properties.deliveryStatus = .sending
        return result
    }()
    
    static let sendingLast: TextRoomTimelineItem = {
        let id = viewModel.state.timelineState.uniqueIDs.last ?? .init(UUID().uuidString)
        var result = TextRoomTimelineItem(id: .event(uniqueID: id, eventOrTransactionID: .eventID(UUID().uuidString)),
                                          timestamp: .mock,
                                          isOutgoing: true,
                                          isEditable: false,
                                          canBeRepliedTo: true,
                                          sender: .test,
                                          content: .init(body: "Test"))
        result.properties.deliveryStatus = .sending
        return result
    }()
    
    static let failed: TextRoomTimelineItem = {
        var result = base
        result.properties.deliveryStatus = .sendingFailed(.unknown(reason: nil))
        return result
    }()
    
    static let sentLast: TextRoomTimelineItem = {
        let id = viewModel.state.timelineState.uniqueIDs.last ?? .init(UUID().uuidString)
        return TextRoomTimelineItem(id: .event(uniqueID: id, eventOrTransactionID: .eventID(UUID().uuidString)),
                                    timestamp: .mock,
                                    isOutgoing: true,
                                    isEditable: false,
                                    canBeRepliedTo: true,
                                    sender: .test,
                                    content: .init(body: "Test"))
    }()
    
    static let ltrString = TextRoomTimelineItem(id: .randomEvent,
                                                timestamp: .mock,
                                                isOutgoing: true,
                                                isEditable: false,
                                                canBeRepliedTo: true,
                                                sender: .test, content: .init(body: "house!"))
    
    static let rtlString = TextRoomTimelineItem(id: .randomEvent,
                                                timestamp: .mock,
                                                isOutgoing: true,
                                                isEditable: false,
                                                canBeRepliedTo: true,
                                                sender: .test, content: .init(body: "באמת!"))
    
    static let ltrStringThatContainsRtl = TextRoomTimelineItem(id: .randomEvent,
                                                               timestamp: .mock,
                                                               isOutgoing: true,
                                                               isEditable: false,
                                                               canBeRepliedTo: true,
                                                               sender: .test,
                                                               content: .init(body: "house! -- באמת! -- house!"))
    
    static let rtlStringThatContainsLtr = TextRoomTimelineItem(id: .randomEvent,
                                                               timestamp: .mock,
                                                               isOutgoing: true,
                                                               isEditable: false,
                                                               canBeRepliedTo: true,
                                                               sender: .test,
                                                               content: .init(body: "באמת! -- house! -- באמת!"))
    
    static let ltrStringThatFinishesInRtl = TextRoomTimelineItem(id: .randomEvent,
                                                                 timestamp: .mock,
                                                                 isOutgoing: true,
                                                                 isEditable: false,
                                                                 canBeRepliedTo: true,
                                                                 sender: .test,
                                                                 content: .init(body: "house! -- באמת!"))
    
    static let rtlStringThatFinishesInLtr = TextRoomTimelineItem(id: .randomEvent,
                                                                 timestamp: .mock,
                                                                 isOutgoing: true,
                                                                 isEditable: false,
                                                                 canBeRepliedTo: true,
                                                                 sender: .test,
                                                                 content: .init(body: "באמת! -- house!"))
    
    static let bigEmoji = TextRoomTimelineItem(id: .randomEvent,
                                               timestamp: .mock,
                                               isOutgoing: true,
                                               isEditable: false,
                                               canBeRepliedTo: true,
                                               shouldBoost: true,
                                               sender: .test,
                                               content: .init(body: "😮"))
    
    static let endingWithBlockquote: TextRoomTimelineItem = {
        let builder = AttributedStringBuilder(cacheKey: "preview", mentionBuilder: MentionBuilder(), permalinkBuilder: PermalinkBuilder(userSettings: .mock()))
        let attributedString = builder.fromHTML("<p>Some text before</p><blockquote>A quoted line at the end</blockquote>")
        return TextRoomTimelineItem(id: .randomEvent,
                                    timestamp: .mock,
                                    isOutgoing: true,
                                    isEditable: false,
                                    canBeRepliedTo: true,
                                    sender: .test,
                                    content: .init(body: "", formattedBody: attributedString))
    }()
    
    static let endingWithCodeblock: TextRoomTimelineItem = {
        let builder = AttributedStringBuilder(cacheKey: "preview", mentionBuilder: MentionBuilder(), permalinkBuilder: PermalinkBuilder(userSettings: .mock()))
        let attributedString = builder.fromHTML("<p>Some text before</p><pre><code>let x = 42</code></pre>")
        return TextRoomTimelineItem(id: .randomEvent,
                                    timestamp: .mock,
                                    isOutgoing: true,
                                    isEditable: false,
                                    canBeRepliedTo: true,
                                    sender: .test,
                                    content: .init(body: "", formattedBody: attributedString))
    }()
    
    static var testView: some View {
        VStack(spacing: 0) {
            TextRoomTimelineView(timelineItem: base)
            TextRoomTimelineView(timelineItem: sentNonLast)
            TextRoomTimelineView(timelineItem: sentLast)
            TextRoomTimelineView(timelineItem: sendingNonLast)
            TextRoomTimelineView(timelineItem: sendingLast)
            TextRoomTimelineView(timelineItem: failed)
            TextRoomTimelineView(timelineItem: endingWithBlockquote)
            TextRoomTimelineView(timelineItem: endingWithCodeblock)
        }
    }
    
    static var languagesTestView: some View {
        VStack(spacing: 0) {
            TextRoomTimelineView(timelineItem: ltrString)
            TextRoomTimelineView(timelineItem: rtlString)
            TextRoomTimelineView(timelineItem: ltrStringThatContainsRtl)
            TextRoomTimelineView(timelineItem: rtlStringThatContainsLtr)
            TextRoomTimelineView(timelineItem: ltrStringThatFinishesInRtl)
            TextRoomTimelineView(timelineItem: rtlStringThatFinishesInLtr)
            TextRoomTimelineView(timelineItem: bigEmoji)
        }
    }
    
    static var previews: some View {
        testView
            .environmentObject(viewModel.context)
            .previewDisplayName("Bubbles")
        
        languagesTestView
            .environmentObject(viewModel.context)
            .previewDisplayName("Bubbles LTR with different layout languages")
        
        languagesTestView
            .environmentObject(viewModel.context)
            .environment(\.layoutDirection, .rightToLeft)
            .previewDisplayName("Bubbles RTL with different layout languages")
    }
}

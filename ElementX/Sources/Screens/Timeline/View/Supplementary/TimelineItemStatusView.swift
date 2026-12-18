//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import MatrixRustSDK
import SwiftUI

struct TimelineItemStatusView: View {
    let timelineItem: EventBasedTimelineItemProtocol
    let adjustedDeliveryStatus: TimelineItemDeliveryStatus?
    @EnvironmentObject private var context: TimelineViewModel.Context
    
    private var isLastOutgoingMessage: Bool {
        timelineItem.isOutgoing && context.viewState.timelineState.uniqueIDs.last == timelineItem.id.uniqueID
    }
    
    private var delivery: PhotonDelivery? {
        DirectRoute.shared.delivery(of: timelineItem.id.eventID)
    }
    
    private var hasReadReceipts: Bool {
        context.viewState.showReadReceipts && !timelineItem.properties.orderedReadReceipts.isEmpty
    }
    
    var body: some View {
        mainContent
    }
    
    @ViewBuilder
    private var mainContent: some View {
        if context.viewState.timelineKind == .pinned {
            // Do not display any status when is a pinned events timeline
            EmptyView()
        } else if let delivery, adjustedDeliveryStatus == nil || adjustedDeliveryStatus == .sent,
                  !delivery.pending.isEmpty || (isLastOutgoingMessage && !hasReadReceipts) {
            // An invisible chat's message that has not reached everyone says so, whichever message it is and
            // whoever has read it, and says where it has got to when tapped.
            HStack(spacing: 4) {
                TimelineDeliveryStatusView(deliveryStatus: delivery.pending.isEmpty ? .sent : .pending)
                    .contentShape(.rect)
                    .onTapGesture { context.send(viewAction: .displayReadReceipts(itemID: timelineItem.id)) }
                    .accessibilityAddTraits(.isButton)
                if hasReadReceipts {
                    readReceipts
                }
            }
        } else if hasReadReceipts {
            readReceipts
        } else {
            deliveryStatusBadge
        }
    }
    
    @ViewBuilder
    var deliveryStatusBadge: some View {
        switch adjustedDeliveryStatus {
        case .sending:
            TimelineDeliveryStatusView(deliveryStatus: .sending)
        case .sent, .none:
            if isLastOutgoingMessage {
                // We only display the sent icon for the latest outgoing message
                TimelineDeliveryStatusView(deliveryStatus: .sent)
            }
        case .sendingFailed:
            // Bubbles handle the case internally
            EmptyView()
        }
    }
    
    var readReceipts: some View {
        TimelineReadReceiptsView(timelineItem: timelineItem)
            .environmentObject(context)
    }
}

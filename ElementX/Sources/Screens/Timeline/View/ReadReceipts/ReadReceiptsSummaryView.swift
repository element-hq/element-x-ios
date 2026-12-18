//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import MatrixRustSDK
import SwiftUI

struct ReadReceiptsSummaryView: View {
    let orderedReadReceipts: [ReadReceipt]
    /// Where a message of ours in an invisible chat has got to, if it is one.
    var delivery: PhotonDelivery?
    @EnvironmentObject private var context: TimelineViewModel.Context
    
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let delivery {
                    let nobody = delivery.direct.isEmpty && delivery.server.isEmpty && delivery.relayed.isEmpty
                    header(nobody ? "Not delivered to anyone yet" : "Delivered to")
                    users(delivery.direct, how: "Directly")
                    users(delivery.relayed, how: "Via another member")
                    if !delivery.server.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(DirectRoute.shared.serverName)
                                .font(.compound.bodyMDSemibold)
                                .foregroundColor(.compound.textPrimary)
                            Text("Server, for " + delivery.server.formatted(.list(type: .and)))
                                .font(.compound.bodySM)
                                .foregroundColor(.compound.textSecondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                    }
                }
                if delivery == nil || !orderedReadReceipts.isEmpty {
                    header(L10n.commonSeenBy)
                }
                ForEach(orderedReadReceipts) { receipt in
                    ReadReceiptCell(readReceipt: receipt,
                                    memberState: context.viewState.members[receipt.userID],
                                    mediaProvider: context.mediaProvider)
                }
            }
        }
        .padding(.top, 24)
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.compound.bgCanvasDefault)
        .presentationDragIndicator(.visible)
    }
    
    private func header(_ title: String) -> some View {
        Text(title)
            .font(.compound.bodyLGSemibold)
            .foregroundColor(.compound.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .accessibilityAddTraits(.isHeader)
    }
    
    private func users(_ userIDs: [String], how: String) -> some View {
        ForEach(userIDs, id: \.self) { userID in
            ReadReceiptCell(readReceipt: .init(userID: userID, formattedTimestamp: how),
                            memberState: context.viewState.members[userID],
                            mediaProvider: context.mediaProvider)
        }
    }
}

struct ReadReceiptsSummaryView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = {
        let members: [RoomMemberProxyMock] = [
            .mockAlice,
            .mockBob,
            .mockCharlie,
            .mockDan
        ]
        let roomProxyMock = JoinedRoomProxyMock(.init(name: "Room", members: members))
        
        return TimelineViewModel(roomProxy: roomProxyMock,
                                 timelineController: TimelineControllerMock(.init()),
                                 userSession: UserSessionMock(.init()),
                                 mediaPlayerProvider: MediaPlayerProviderMock(),
                                 userIndicatorController: UserIndicatorControllerMock(),
                                 appMediator: AppMediatorMock(.init()),
                                 analyticsService: AnalyticsServiceMock(.init()),
                                 emojiProvider: EmojiProvider(userSettings: .mock()),
                                 linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                 timelineControllerFactory: TimelineControllerFactoryMock(.init()))
    }()
    
    static let orderedReadReceipts: [ReadReceipt] = [
        .init(userID: "@alice:matrix.org", formattedTimestamp: "10:00"),
        .init(userID: "@bob:matrix.org", formattedTimestamp: "9:30"),
        .init(userID: "@charlie:matrix.org", formattedTimestamp: "9:00"),
        .init(userID: "@dan:matrix.org", formattedTimestamp: "8:30"),
        .init(userID: "@loading:matrix.org", formattedTimestamp: "Long time ago")
    ]
    
    static var previews: some View {
        ReadReceiptsSummaryView(orderedReadReceipts: orderedReadReceipts)
            .environmentObject(viewModel.context)
    }
}

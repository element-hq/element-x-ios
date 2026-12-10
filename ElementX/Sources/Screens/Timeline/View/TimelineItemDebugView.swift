//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct TimelineItemDebugView: View {
    @Environment(\.dismiss) private var dismiss
    
    let info: TimelineItemDebugInfo
    
    var body: some View {
        ElementNavigationStack {
            Form {
                DebugSection(title: "Room ID", text: info.roomID)
                
                if let eventID = info.eventID {
                    DebugSection(title: "Event ID", text: eventID)
                }
                
                if let latestEditJSON = info.latestEditJSON {
                    DebugSection(title: "JSON", text: latestEditJSON)
                    
                    if let originalJSON = info.originalJSON {
                        DebugSection(title: "Original JSON", text: originalJSON)
                    }
                } else if let originalJSON = info.originalJSON {
                    DebugSection(title: "JSON", text: originalJSON)
                }
                
                DebugSection(title: "Model", text: info.model)
            }
            .environment(\.defaultMinListRowHeight, 0)
            .listSectionSpacing(0)
            .compoundList(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("Timeline item")
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.actionCopy) {
                        UIPasteboard.general.string = info.description
                    }
                }
            }
        }
    }
    
    // MARK: - Private
    
    private struct DebugSection: View {
        let title: String
        let text: String
        
        var body: some View {
            Section {
                ListRow(kind: .custom {
                    ScrollView(.horizontal) {
                        Text(text)
                            .font(.compound.bodySM.monospaced())
                            .foregroundStyle(.compound.textPrimary)
                            .fixedSize()
                            .textSelection(.enabled)
                            .padding(.horizontal, ListRowPadding.horizontal)
                            .padding(.bottom, 8)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                })
            } header: {
                HStack(spacing: 8) {
                    Text(title)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    
                    Button {
                        UIPasteboard.general.string = text
                    } label: {
                        CompoundIcon(\.copy, size: .small, relativeTo: .compound.bodyMDSemibold)
                    }
                    .accessibilityLabel(L10n.actionCopy)
                }
                .compoundListSectionHeader()
            }
        }
    }
}

struct TimelineItemDebugView_Previews: PreviewProvider, TestablePreview {
    static let smallContent = """
    {
        SomeItem(
            event_id: "$1234546634535",
            sender: "@user:server.com",
            timestamp: 42354534534
            content: Message(
                Message {
                    …
                }
            )
        )
    }
    """
    
    static var previews: some View {
        TimelineItemDebugView(info: .init(roomID: "!room:server.com",
                                          eventID: "$1234546634535",
                                          model: smallContent,
                                          originalJSON: "{\"Hi\": \"Alice\"}",
                                          latestEditJSON: "{\"Hi\": \"Bob\"}"))
    }
}

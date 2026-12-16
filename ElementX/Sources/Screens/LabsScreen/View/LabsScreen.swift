//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct LabsScreen: View {
    @Bindable var context: LabsScreenViewModel.Context
    
    var body: some View {
        Form {
            header
            nativeCallsSection
            threadsSection
            gallerySection
            knockingSection
            p2pDiscoverableSection
        }
        .compoundList()
        .navigationTitle(L10n.screenLabsTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
    
    private var header: some View {
        Section {
            EmptyView()
        } header: {
            VStack(spacing: 16) {
                BigIcon(icon: \.labs, style: .default)
                
                VStack(spacing: 8) {
                    Text(L10n.screenLabsHeaderTitle)
                        .foregroundColor(.compound.textPrimary)
                        .font(.compound.headingMDBold)
                        .multilineTextAlignment(.center)
                    
                    Text(L10n.screenLabsHeaderDescription)
                        .font(.compound.bodyMD)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.compound.textSecondary)
                }
                .compoundListSectionHeader()
            }
            .frame(maxWidth: .infinity)
        }
    }
    
    private var nativeCallsSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenLabsEnableNativeCalls,
                                    description: L10n.screenLabsEnableNativeCallsDescriptionIos,
                                    icon: \.videoCall),
                    kind: .toggle($context.nativeCallEnabled))
        }
    }
    
    private var threadsSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenLabsEnableThreads,
                                    description: L10n.screenLabsEnableThreadsDescription,
                                    icon: \.threads),
                    kind: .toggle($context.threadsEnabled))
        }
        .onChange(of: context.threadsEnabled) { _, _ in
            context.send(viewAction: .clearCache)
        }
    }
    
    private var gallerySection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenLabsEnableGallery,
                                    description: L10n.screenLabsEnableGalleryDescription,
                                    icon: \.image),
                    kind: .toggle($context.galleryEnabled))
        }
    }
    
    private var knockingSection: some View {
        Section {
            ListRow(label: .default(title: L10n.screenLabsEnableKnocking,
                                    description: L10n.screenLabsEnableKnockingDescription,
                                    icon: \.askToJoin),
                    kind: .toggle($context.knockingEnabled))
        }
    }
    
    private var p2pDiscoverableSection: some View {
        Section {
            ListRow(label: .default(title: "P2P discoverable",
                                    description: "While on, this device announces your user ID on the local network, so people nearby can start an invisible chat with you with no server. Anyone on the network can see it.",
                                    icon: \.share),
                    kind: .toggle($context.p2pDiscoverable))
        }
    }
}

// MARK: - Previews

struct LabsScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = LabsScreenViewModel(labsOptions: AppSettings.volatile())
    
    static var previews: some View {
        ElementNavigationStack {
            LabsScreen(context: viewModel.context)
        }
    }
}

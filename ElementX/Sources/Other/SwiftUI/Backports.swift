//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

// MARK: iOS 26

extension View {
    @ViewBuilder func backportTabBarMinimizeBehaviorOnScrollDown() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
    
    @ViewBuilder
    func backportSafeAreaBar(edge: VerticalEdge,
                             alignment: HorizontalAlignment = .center,
                             spacing: CGFloat? = nil,
                             fallbackBackground: Color = .compound.bgCanvasDefault,
                             content: () -> some View) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: edge, alignment: alignment, spacing: spacing, content: content)
        } else {
            safeAreaInset(edge: edge, alignment: alignment, spacing: spacing) { content().background(fallbackBackground.ignoresSafeArea()) }
        }
    }
    
    @ViewBuilder func backportContainerCornerOffset(_ edges: Edge.Set, sizeToFit: Bool = false) -> some View {
        if #available(iOS 26, *) {
            containerCornerOffset(edges, sizeToFit: sizeToFit)
        } else {
            self
        }
    }
    
    @ViewBuilder func backportScrollEdgeEffectHidden() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectHidden()
        } else {
            self
        }
    }
    
    @ViewBuilder func backportButtonStyleGlass() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass)
        } else {
            self
        }
    }
    
    @ViewBuilder func backportButtonStyleGlassProminent() -> some View {
        if #available(iOS 26, *) {
            // `.glassProminent` breaks our preview tests so we need to disable it when running tests.
            // https://github.com/pointfreeco/swift-snapshot-testing/issues/1029#issuecomment-3366942138
            if ProcessInfo.isRunningUnitTests {
                self
            } else {
                buttonStyle(.glassProminent)
            }
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder func backportSharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(visibility)
        } else {
            self
        }
    }
}

// MARK: iOS 27

extension View {
    /// iOS 27 only detaches the search tab and docks its field at the bottom when selecting the tab activates search.
    @ViewBuilder func backportTabViewSearchActivationOnSearchTabSelection() -> some View {
        if #available(iOS 27.0, *) {
            tabViewSearchActivation(.searchTabSelection)
        } else {
            self
        }
    }
}

// MARK: iOS 27.1

extension EnvironmentValues {
    var backportToolbarVerticalEdge: HorizontalEdge? {
        if #available(iOS 27.1, *) {
            toolbarVerticalEdge
        } else {
            nil
        }
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct AvatarSettingsButton: View {
    @Environment(\.isInSidebar) private var isInSidebar
    
    let userProfile: UserProfile
    var availableSessions: [UserSessionDetails] = []
    let mediaProvider: MediaProviderProtocol?
    
    enum Action { case showSettings, switchAccount(userID: String) }
    let action: (Action) -> Void
    
    @State private var avatarScrollPosition = ScrollPosition(idType: ScrollID.self)
    @State private var isScrolling = false
    /// A vertical offset that eases out the rubber banding at the scroll view's edges.
    @State private var overscrollCorrection: CGFloat = 0
    
    var isCompact: Bool {
        guard #available(iOS 26, *) else { return true }
        return isInSidebar // iPad doesn't use glass buttons in the sidebar.
    }
    
    private var avatarSize: Avatars.Size {
        .user(on: isCompact ? .chatsCompact : .chats)
    }
    
    /// The padding above and below each avatar in the switcher, so a page is exactly one avatar.
    private var avatarPadding: CGFloat {
        avatarSize.value / 6
    }
    
    /// The available sessions in a stable order, so swiping always moves between the same neighbours.
    private var sortedSessions: [UserSessionDetails] {
        availableSessions.sorted { $0.userID < $1.userID }
    }
    
    /// The session above the current one in the switcher.
    private var previousSession: UserSessionDetails? {
        adjacentSession(offset: -1)
    }
    
    /// The session below the current one in the switcher.
    private var nextSession: UserSessionDetails? {
        adjacentSession(offset: 1)
    }
    
    private var isStatusBlurred: Bool {
        guard !isScrolling else { return true }
        guard let scrollID = avatarScrollPosition.viewID(type: ScrollID.self) else { return false }
        return scrollID.userID != userProfile.id
    }
    
    var body: some View {
        HStack(spacing: 4) {
            if availableSessions.count > 1, !ProcessInfo.processInfo.isiOSAppOnMac {
                sessionSwitcher
            } else {
                currentSessionButton
                    .accessibilityLabel(L10n.commonSettings)
                    .accessibilityIdentifier(A11yIdentifiers.homeScreen.userAvatar)
            }
            
            if let statusEmoji = userProfile.status.displayed?.emoji {
                Text(String(statusEmoji))
                    .font(isCompact ? .compound.bodyXSSemibold : .compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .blur(radius: isStatusBlurred ? 3 : 0)
                    .animation(.elementDefault, value: isStatusBlurred)
                    .accessibilityLabel(L10n.a11yStatus)
                    .accessibilityValue(String(statusEmoji))
            }
        }
        .geometryGroup()
    }
    
    private var currentSessionButton: some View {
        AvatarButton(avatarURL: userProfile.avatarURL,
                     displayName: userProfile.displayName,
                     userID: userProfile.id,
                     avatarSize: avatarSize,
                     mediaProvider: mediaProvider) {
            action(.showSettings)
        }
    }
    
    private var sessionSwitcher: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                if let previousSession {
                    AvatarButton(session: previousSession, avatarSize: avatarSize) { action(.showSettings) }
                        .avatarScrollTransition(zoomEdges: .top)
                        .padding(.vertical, avatarPadding)
                        .id(ScrollID(position: .above, userID: previousSession.userID))
                }
                
                currentSessionButton
                    .avatarScrollTransition()
                    .padding(.vertical, avatarPadding)
                    .id(ScrollID(position: .current, userID: userProfile.id))
                
                if let nextSession {
                    AvatarButton(session: nextSession, avatarSize: avatarSize) { action(.showSettings) }
                        .avatarScrollTransition(zoomEdges: .bottom)
                        .padding(.vertical, avatarPadding)
                        .id(ScrollID(position: .below, userID: nextSession.userID))
                }
            }
            .scrollTargetLayout()
            .offset(y: overscrollCorrection)
        }
        .onScrollGeometryChange(for: CGFloat.self) { [avatarHeight = avatarSize.value] geometry in
            geometry.overscrollCorrection(avatarHeight: avatarHeight)
        } action: { _, correction in
            overscrollCorrection = correction
        }
        .scrollIndicators(.hidden)
        .introspect(.scrollView, on: .supportedVersions) { $0.scrollsToTop = false } // Ignore status bar taps.
        .scrollClipDisabled() // The scroll transition fades the avatars out instead.
        .scrollTargetBehavior(.paging)
        .scrollPosition($avatarScrollPosition)
        .sensoryFeedback(.selection, trigger: avatarScrollPosition.viewID(type: ScrollID.self))
        .defaultScrollAnchor(.center, for: .initialOffset) // Start on the current session in the middle.
        .frame(width: avatarSize.value, height: avatarSize.value + 2 * avatarPadding)
        .padding(.vertical, -avatarPadding) // Remove the avatar spacing from this view's frame.
        .onScrollPhaseChange { _, newPhase in
            isScrolling = newPhase.isScrolling
            if newPhase == .idle {
                selectScrolledSession()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(L10n.commonSettings)
        .accessibilityIdentifier(A11yIdentifiers.homeScreen.userAvatar)
        .accessibilityAction { action(.showSettings) }
    }
    
    /// The session `offset` places from the current one, wrapping around so both directions are always available.
    private func adjacentSession(offset: Int) -> UserSessionDetails? {
        let sessions = sortedSessions
        guard sessions.count > 1, let index = sessions.firstIndex(where: { $0.userID == userProfile.id }) else { return nil }
        return sessions[(index + offset + sessions.count) % sessions.count]
    }
    
    private func selectScrolledSession() {
        guard let scrollID = avatarScrollPosition.viewID(type: ScrollID.self),
              scrollID.userID != userProfile.id else {
            return
        }
        
        action(.switchAccount(userID: scrollID.userID))
    }
    
    /// Identifies each avatar in the switcher, as with two sessions the other one is both above and below.
    private nonisolated struct ScrollID: Hashable {
        nonisolated enum Position { case above, current, below }
        
        // periphery:ignore - used via the synthesized Hashable conformance
        /// Keeps the IDs unique when the same session is both above and below.
        let position: Position
        let userID: String
    }
}

private struct AvatarButton: View {
    let avatarURL: URL?
    let displayName: String?
    let userID: String
    let avatarSize: Avatars.Size
    let mediaProvider: MediaProviderProtocol?
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            LoadableAvatarImage(url: avatarURL,
                                name: displayName,
                                contentID: userID,
                                avatarSize: avatarSize,
                                mediaProvider: mediaProvider)
        }
    }
}

private extension AvatarButton {
    init(session: UserSessionDetails, avatarSize: Avatars.Size, action: @escaping () -> Void) {
        self.init(avatarURL: session.userProfile.avatarURL,
                  displayName: session.userProfile.displayName,
                  userID: session.userID,
                  avatarSize: avatarSize,
                  mediaProvider: session.mediaProvider,
                  action: action)
    }
}

private extension View {
    /// Applies the session switcher's scroll transition to an avatar.
    func avatarScrollTransition(zoomEdges: Edge.Set = [.top, .bottom]) -> some View {
        scrollTransition { content, phase in
            // Only zoom between avatars, not when overscrolling past the first or last one.
            let isZooming = phase.value < 0 ? zoomEdges.contains(.top) : zoomEdges.contains(.bottom)
            let zoomProgress = isZooming ? abs(phase.value) : 0
            
            return content
                .scaleEffect(1 - zoomProgress * 0.5, anchor: phase.value < 0 ? .bottom : .top)
                .opacity(1 - (isZooming ? abs(phase.value) : min(abs(phase.value), 0.2)))
                .blur(radius: abs(phase.value) * 3)
        }
    }
}

private extension ScrollGeometry {
    /// The offset that eases out rubber banding beyond a quarter of an avatar.
    nonisolated func overscrollCorrection(avatarHeight: CGFloat) -> CGFloat {
        // How far the content is pulled past either end: negative at the top, positive at the bottom.
        let minOffset = -contentInsets.top
        let maxOffset = contentSize.height - containerSize.height + contentInsets.bottom
        let overscroll = contentOffset.y - min(max(contentOffset.y, minOffset), maxOffset)
        
        // Ease out any movement beyond a quarter of an avatar to constrain the rubber banding offset.
        let excess = max(0, abs(overscroll) / avatarHeight - 0.25)
        let correction = (excess - excess / (1 + 4 * excess)) * avatarHeight
        return overscroll < 0 ? -correction : correction
    }
}

struct AvatarSettingsButton_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        VStack(spacing: 24) {
            states
                .environment(\.isInSidebar, false)
            
            states
                .environment(\.isInSidebar, true)
        }
        .padding(16)
        .previewLayout(.sizeThatFits)
    }
    
    static var states: some View {
        HStack(spacing: 16) {
            AvatarSettingsButton(userProfile: .mockAlice,
                                 mediaProvider: MediaProviderMock(.init())) { _ in }
            
            AvatarSettingsButton(userProfile: .init(userID: "",
                                                    avatarURL: .mockMXCUserAvatar,
                                                    status: .mock(text: "", emoji: "🌴")),
                                 mediaProvider: MediaProviderMock(.init())) { _ in }
            
            AvatarSettingsButton(userProfile: .mockErin,
                                 availableSessions: [.init(userProfile: .mockAlice, unreadCount: 0, mediaProvider: MediaProviderMock(.init())),
                                                     .init(userProfile: .mockBob, unreadCount: 0, mediaProvider: MediaProviderMock(.init())),
                                                     .init(userProfile: .mockCharlie, unreadCount: 0, mediaProvider: MediaProviderMock(.init())),
                                                     .init(userProfile: .mockDan, unreadCount: 0, mediaProvider: MediaProviderMock(.init())),
                                                     .init(userProfile: .mockErin, unreadCount: 0, mediaProvider: MediaProviderMock(.init()))],
                                 mediaProvider: MediaProviderMock(.init())) { _ in }
        }
    }
}

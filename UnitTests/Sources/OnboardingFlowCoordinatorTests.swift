//
// Copyright 2025 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Testing

// TODO: Rebuild as a UI test, unit tests can't interact with the presented screens.
@MainActor
struct OnboardingFlowCoordinatorTests {
    private let sessionSecurityStateSubject = CurrentValueSubject<SessionSecurityState, Never>(.init(verificationState: .unknown, recoveryState: .unknown))
    private let navigationStackCoordinator = NavigationStackCoordinator()
    private var onboardingFlowCoordinator: OnboardingFlowCoordinator!
    
    init() {
        setup(recoveryState: .enabled)
    }
    
    private mutating func setup(recoveryState: SecureBackupRecoveryState) {
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(recoveryState: recoveryState))))
        userSession.sessionSecurityStatePublisher = sessionSecurityStateSubject.asCurrentValuePublisher()
        
        let flowParameters = CommonFlowParameters(userSession: userSession,
                                                  availableSessionsPublisher: .init([.init(userSession: userSession)]),
                                                  bugReportService: BugReportServiceMock(.init()),
                                                  timelineControllerFactory: TimelineControllerFactoryMock(.init()),
                                                  emojiProvider: EmojiProvider(userSettings: userSession.userSettings),
                                                  linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                                  appMediator: AppMediatorMock(.init()),
                                                  analytics: AnalyticsServiceMock(.init()),
                                                  userIndicatorController: UserIndicatorControllerMock(),
                                                  stateMachineFactory: PublishedStateMachineFactory())
        
        onboardingFlowCoordinator = OnboardingFlowCoordinator(isNewLogin: true,
                                                              appLockService: AppLockServiceMock(),
                                                              navigationStackCoordinator: navigationStackCoordinator,
                                                              flowParameters: flowParameters)
    }
    
    @Test
    func newAccountBecomingVerifiedSkipsIdentityConfirmation() async throws {
        onboardingFlowCoordinator.start()
        #expect(navigationStackCoordinator.rootCoordinator is IdentityConfirmationScreenCoordinator)
        
        let deferred = deferFulfillment(navigationStackCoordinator.observe(\.stackCoordinators.count)) { $0 == 1 }
        sessionSecurityStateSubject.send(.init(verificationState: .verified, recoveryState: .unknown))
        try await deferred.fulfill()
        
        #expect(navigationStackCoordinator.stackCoordinators.last is NotificationPermissionsScreenCoordinator)
    }
    
    @Test
    mutating func missingRecoveryHasToBeSetUp() async throws {
        setup(recoveryState: .disabled)
        onboardingFlowCoordinator.start()
        #expect(navigationStackCoordinator.rootCoordinator is IdentityConfirmationScreenCoordinator)
        
        sessionSecurityStateSubject.send(.init(verificationState: .verified, recoveryState: .disabled))
        // The root coordinator is not Sendable, so it cannot be observed: wait for the main queue's hop instead.
        for _ in 0..<50 where !(navigationStackCoordinator.rootCoordinator is SecureBackupRecoveryKeyScreenCoordinator) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(navigationStackCoordinator.rootCoordinator is SecureBackupRecoveryKeyScreenCoordinator)
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct ClientProxyTests {
    @Test("The session verification delegate stays set when two verification state updates overlap")
    func overlappingVerificationStateUpdates() async throws {
        // Given a client whose SDK takes a moment to hand out its verification controller.
        let client = ClientSDKMock(.init(userID: "@alice:matrix.org"))
        let verificationController = SessionVerificationControllerSDKMock()
        client.getSessionVerificationControllerClosure = {
            try await Task.sleep(for: .milliseconds(100))
            return verificationController
        }
        
        let clientProxy = try await ClientProxy(client: client,
                                                networkMonitor: NetworkMonitorMock(.init()),
                                                userSettings: .mock(),
                                                analyticsService: AnalyticsServiceMock(.init()))
        #expect(clientProxy.sessionVerificationController == nil)
        
        // When the verification state is updated twice in quick succession.
        let encryption = try #require(client.encryptionReturnValue as? EncryptionSDKMock)
        let listener = try #require(encryption.verificationStateListenerListenerReceivedListener)
        let deferred = deferFulfillment(clientProxy.verificationStatePublisher.collect(3)) { _ in true } // The current value and both updates.
        listener.onUpdate(status: .unverified)
        listener.onUpdate(status: .verified)
        try await deferred.fulfill()
        
        // Then the SDK can still call back into the app.
        #expect(clientProxy.sessionVerificationController != nil)
        #expect(verificationController.setDelegateDelegateReceivedDelegate != nil)
    }
}

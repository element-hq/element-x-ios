//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

struct AppSettingsTests {
    @Test
    func defaultAccountProvider() {
        let appSettings = AppSettings.volatile()
        #expect(appSettings.defaultAccountProvider == appSettings.accountProviders[0])
        
        appSettings.previousServers = ["example.com"]
        #expect(appSettings.defaultAccountProvider == .generic("example.com"))
        
        appSettings.override(allowOtherAccountProviders: false)
        #expect(appSettings.defaultAccountProvider == appSettings.accountProviders[0])
    }
    
    @Test("Native calls turned on in the developer options are on in Labs, once")
    func developerNativeCallsOptionMovesToLabs() {
        let store = VolatileUserDefaults()
        store.set(true, forKey: "nativeCallEnabled")
        
        let appSettings = AppSettings(store: store)
        #expect(appSettings.labsNativeCallsEnabled)
        #expect(store.object(forKey: "nativeCallEnabled") == nil)
        
        // Turned off in Labs, it stays off at the next launch.
        appSettings.labsNativeCallsEnabled = false
        #expect(!AppSettings(store: store).labsNativeCallsEnabled)
    }
    
    @Test("Native calls left off in the developer options stay off in Labs")
    func developerNativeCallsOptionOffStaysOff() {
        let store = VolatileUserDefaults()
        store.set(false, forKey: "nativeCallEnabled")
        
        let appSettings = AppSettings(store: store)
        #expect(!appSettings.labsNativeCallsEnabled)
        #expect(store.object(forKey: "nativeCallEnabled") == nil)
    }
}

// MARK: - Helpers

private extension AppSettings {
    func override(allowOtherAccountProviders: Bool) {
        override(accountProviders: accountProviders,
                 allowOtherAccountProviders: allowOtherAccountProviders,
                 hideBrandChrome: hideBrandChrome,
                 pushGatewayBaseURL: pushGatewayBaseURL,
                 oAuthRedirectURL: oAuthRedirectURL,
                 oAuthClientURIPath: oAuthClientURIPath,
                 websiteURL: websiteURL,
                 logoURL: logoURL,
                 copyrightURL: copyrightURL,
                 acceptableUseURL: acceptableUseURL,
                 privacyURL: privacyURL,
                 encryptionURL: encryptionURL,
                 deviceVerificationURL: deviceVerificationURL,
                 chatBackupDetailsURL: chatBackupDetailsURL,
                 identityPinningViolationDetailsURL: identityPinningViolationDetailsURL,
                 historySharingDetailsURL: historySharingDetailsURL,
                 elementWebHosts: elementWebHosts,
                 accountProvisioningHost: accountProvisioningHost,
                 bugReportApplicationID: bugReportApplicationID,
                 analyticsTermsURL: analyticsTermsURL,
                 bundledMapTilerConfiguration: bundledMapTilerConfiguration)
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

extension AuthenticationServiceFactoryMock {
    struct Configuration { }
    
    convenience init(_ configuration: Configuration) {
        self.init()
        
        makeAuthenticationServiceUserSessionManagerEncryptionKeyProviderClassicAppManagerAppSettingsAppHooksTargetContextClosure = { userSessionManager, encryptionKeyProvider, classicAppManager, appSettings, appHooks, targetContext in
            AuthenticationService(userSessionManager: userSessionManager,
                                  encryptionKeyProvider: encryptionKeyProvider,
                                  classicAppManager: classicAppManager,
                                  clientFactory: ClientFactoryMock(.init()),
                                  appSettings: appSettings,
                                  appHooks: appHooks,
                                  targetContext: targetContext)
        }
    }
}

//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum LabsScreenViewAction {
    case clearCache
}

enum LabsScreenViewModelAction {
    case clearCache
}

struct LabsScreenViewState: BindableState {
    var bindings: LabsScreenViewStateBindings
}

@dynamicMemberLookup
struct LabsScreenViewStateBindings {
    private let labsOptions: LabsOptionsProtocol
    /// Kept per account, unlike the other labs options.
    private let accountSettings: AccountSettings?
    
    init(labsOptions: LabsOptionsProtocol, accountSettings: AccountSettings? = nil) {
        self.labsOptions = labsOptions
        self.accountSettings = accountSettings
    }
    
    var p2pDiscoverable: Bool {
        get { accountSettings?.p2pDiscoverable ?? false }
        set { accountSettings?.p2pDiscoverable = newValue }
    }
    
    subscript<Setting>(dynamicMember keyPath: ReferenceWritableKeyPath<LabsOptionsProtocol, Setting>) -> Setting {
        get { labsOptions[keyPath: keyPath] }
        set { labsOptions[keyPath: keyPath] = newValue }
    }
}

protocol LabsOptionsProtocol: AnyObject {
    var threadsEnabled: Bool { get set }
    var galleryEnabled: Bool { get set }
    var knockingEnabled: Bool { get set }
    var nativeCallEnabled: Bool { get set }
}

extension AppSettings: LabsOptionsProtocol { }

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

/// The type of a permalink.
nonisolated enum PermalinkType: Codable {
    /// An `https://matrix.to` link.
    /// https://spec.matrix.org/latest/appendices/#matrixto-navigation
    case matrixTo
    /// A `matrix:` URI.
    /// https://spec.matrix.org/latest/appendices/#matrix-uri-scheme
    case uri
    
    /// The type configured in the settings, falling back to the default when the feature flag isn't set.
    init(userSettings: UserSettings) {
        self = userSettings.app.permalinkType ?? userSettings.app.defaultPermalinkType
    }
}

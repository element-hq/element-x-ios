//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import MatrixRustSDK
import SwiftUI

/// Shown wherever an invisible chat is created.
let invisibleChatWarning = "Experimental. An invisible chat exists only on its members' devices: nothing is kept on a server, so it cannot be restored if every member signs out or loses their device, and it may stop working or be lost as Element Tachyon changes."

/// What went wrong with an invisible chat, in words the user can act on: the SDK's own account of it,
/// reworded where we know the remedy.
func invisibleChatFailure(_ error: Error) -> String {
    let text: String
    switch error {
    case ClientProxyError.sdkError(let inner), RoomProxyError.sdkError(let inner):
        return invisibleChatFailure(inner)
    case ClientError.Generic(let message, _):
        text = message
    default:
        text = String(describing: error)
    }
    if text.contains("no succession key") {
        return "Recovery has to be set up on this account before it can use invisible chats."
    }
    if text.contains("no key package") || text.contains("no cross-signing identity") {
        return "This person can't be invited to an invisible chat yet. They need to be signed in to an app that supports them with the same encryption, such as Element Tachyon, with recovery set up."
    }
    if text.contains("could not be resolved") || text.contains("unknown room") {
        return "This device no longer holds that invisible chat. Ask to be invited again."
    }
    return "The invisible chat could not do that: \(text)"
}

/// Marks an invisible chat (Hadron): a room held by its members' devices, which no server sees.
struct InvisibleBadge: View {
    let relativeTo: Font
    
    var body: some View {
        CompoundIcon(customImage: Asset.Images.invisible.swiftUIImage, size: .xSmall, relativeTo: relativeTo)
            .foregroundStyle(.compound.iconSecondary)
            .accessibilityLabel("Invisible chat")
    }
}

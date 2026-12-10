//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import UIKit

enum MediaUploadPreviewScreenViewModelAction {
    /// The screen is done, with how many rooms got at least one of the files, or `nil` when nothing was sent.
    case dismiss(sentRoomCount: Int?)
}

struct MediaUploadPreviewScreenViewState: BindableState {
    let mediaURLs: [URL]
    let title: String?
    let shouldShowCaptionWarning: Bool
    /// The indices of the pictures that can be drawn on. Empty when drawing is disabled.
    let drawableMediaIndices: Set<Int>
    var shouldDisableInteraction = false
    
    var mediaEditVersion = 0
    
    var bindings: MediaUploadPreviewScreenBindings
}

struct MediaUploadPreviewScreenBindings: BindableState {
    var caption: NSAttributedString
    var presendCallback: (() -> Void)?
    var selectedRange = NSRange(location: 0, length: 0)
    
    var isPresentingMediaCaptionWarning = false
    var presentedEditor: MediaUploadPreviewEditor?
    var alertInfo: AlertInfo<MediaUploadPreviewAlertType>?
}

enum MediaUploadPreviewEditor: Hashable, Identifiable {
    case crop(index: Int)
    case draw(index: Int)
    
    var id: Self {
        self
    }
}

enum MediaUploadPreviewAlertType: Hashable {
    case maxUploadSizeUnknown
    case maxUploadSizeExceeded(limit: UInt)
}

enum MediaUploadPreviewScreenViewAction {
    case send
    case cancel
    case editedMedia(image: UIImage, index: Int)
    case savingDrawing
    case savedDrawing(index: Int, didDraw: Bool)
}

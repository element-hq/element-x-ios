//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import LinkPresentation
import SwiftUI

enum LinkMetadataProviderError: Error {
    case previouslyFailed
}

class LinkMetadataProvider: LinkMetadataProviderProtocol {
    private let userSession: UserSessionProtocol
    private(set) var metadataItems = [URL: LinkMetadataProviderItem]()
    private(set) var failedURLs = Set<URL>()
    
    init(userSession: UserSessionProtocol) {
        self.userSession = userSession
    }
    
    func fetchMetadataFor(url: URL, mode: LinkPreviewMode) async -> Result<LinkMetadataProviderItem, Error> {
        if let item = metadataItems[url] {
            return .success(item)
        }
        
        if failedURLs.contains(url) {
            return .failure(LinkMetadataProviderError.previouslyFailed)
        }
        
        do {
            let metadata = if mode == .homeserver {
                try await homeserverMetadata(for: url)
            } else {
                try await deviceMetadata(for: url)
            }
            // A cancelled fetch can still return, for example without the image it was downloading.
            try Task.checkCancellation()
            let item = LinkMetadataProviderItem(metadata: metadata)
            metadataItems[url] = item
            return .success(item)
        } catch {
            // Cancelled fetches are retried when the message is shown again.
            if !Task.isCancelled {
                failedURLs.insert(url)
            }
            return .failure(error)
        }
    }
    
    // MARK: - Private
    
    private func homeserverMetadata(for url: URL) async throws -> LinkMetadata {
        let preview = try await userSession.clientProxy.urlPreview(for: url).get()
        
        var image: UIImage?
        if let imageURL = preview.imageURL,
           let source = try? MediaSourceProxy(url: imageURL, mimeType: nil),
           case let .success(data) = await userSession.mediaProvider.loadImageDataFromSource(source) {
            image = UIImage(data: data)
        }
        
        return LinkMetadata(siteName: preview.siteName, title: preview.title, description: preview.description, image: image)
    }
    
    private func deviceMetadata(for url: URL) async throws -> LinkMetadata {
        let metadata = try await LPMetadataProvider().startFetchingMetadata(for: url)
        return await LinkMetadata(title: metadata.title,
                                  image: metadata.imageProvider?.loadImage(),
                                  icon: metadata.iconProvider?.loadImage())
    }
}

private extension NSItemProvider {
    func loadImage() async -> UIImage? {
        await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: UIImage.self) { image, _ in
                continuation.resume(returning: image as? UIImage)
            }
        }
    }
}

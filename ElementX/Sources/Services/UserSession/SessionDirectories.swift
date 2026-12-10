//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

nonisolated struct SessionDirectories: Hashable, Codable {
    let dataDirectory: URL
    let cacheDirectory: URL
    
    var dataPath: String {
        dataDirectory.path(percentEncoded: false)
    }
    
    var cachePath: String {
        cacheDirectory.path(percentEncoded: false)
    }
    
    // MARK: Data Management
    
    /// Removes the directories from disk if they have been created.
    func delete() throws {
        do {
            if FileManager.default.directoryExists(at: dataDirectory) {
                try FileManager.default.removeItem(at: dataDirectory)
            }
        } catch {
            MXLog.error("Failed deleting the session data: \(error)")
            throw error
        }
        
        do {
            if FileManager.default.directoryExists(at: cacheDirectory) {
                try FileManager.default.removeItem(at: cacheDirectory)
            }
        } catch {
            MXLog.error("Failed deleting the session caches: \(error)")
            throw error
        }
    }
    
    /// Deletes the Rust state store and event cache data, leaving the crypto store and both
    /// session directories in place along with any other data that may have been written in them.
    func deleteTransientUserData() throws {
        do {
            let prefix = "matrix-sdk-state"
            try deleteFiles(at: dataDirectory, with: prefix)
        } catch {
            MXLog.failure("Failed clearing state store: \(error)")
            throw error
        }
        do {
            let prefix = "matrix-sdk-event-cache"
            try deleteFiles(at: cacheDirectory, with: prefix)
        } catch {
            MXLog.failure("Failed clearing event cache store: \(error)")
            throw error
        }
    }
    
    /// Check that mission critical files (the crypto db) are still in the right place when restoring a session
    /// iOS might decide to move the app with its user defaults and keychain but without
    /// some of the files stored in the shared container e.g. after a device transfer, offloading etc.
    /// If that happens we should fail the session restoration.
    func isNonTransientUserDataValid() -> Bool {
        FileManager.default.fileExists(atPath: dataPath.appending("/matrix-sdk-crypto.sqlite3"))
    }
    
    /// A personal build stores sessions in its application container, whose path can change on update.
    func rebasedToCurrentContainer() -> Self {
        guard !isNonTransientUserDataValid(),
              let applicationDirectoryIndex = dataDirectory.pathComponents.firstIndex(of: "Application"),
              dataDirectory.pathComponents.prefix(applicationDirectoryIndex).suffix(2) == ["Containers", "Data"],
              let oldContainerID = dataDirectory.pathComponents.dropFirst(applicationDirectoryIndex + 1).first,
              UUID(uuidString: oldContainerID) != nil else {
            return self
        }
        
        let sessionDirectoryName = dataDirectory.lastPathComponent
        let rebased = Self(dataDirectory: .sessionsBaseDirectory.appending(component: sessionDirectoryName),
                           cacheDirectory: .sessionCachesBaseDirectory.appending(component: sessionDirectoryName))
        return rebased.isNonTransientUserDataValid() ? rebased : self
    }
    
    private func deleteFiles(at url: URL, with prefix: String) throws {
        let sessionDirectoryContents = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        for url in sessionDirectoryContents where url.lastPathComponent.hasPrefix(prefix) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

nonisolated extension SessionDirectories {
    /// Creates a fresh set of session directories for a new user.
    init() {
        let sessionDirectoryName = UUID().uuidString
        dataDirectory = .sessionsBaseDirectory.appending(component: sessionDirectoryName)
        cacheDirectory = .sessionCachesBaseDirectory.appending(component: sessionDirectoryName)
    }
    
    /// Creates the session directories for a user who has a single session directory stored without a separate caches directory.
    init(dataDirectory: URL) {
        self.dataDirectory = dataDirectory
        cacheDirectory = .sessionCachesBaseDirectory.appending(component: dataDirectory.lastPathComponent)
    }
}

nonisolated extension SessionDirectories: CustomStringConvertible {
    var description: String {
        "Data: \(dataPath) Caches: \(cachePath)"
    }
}

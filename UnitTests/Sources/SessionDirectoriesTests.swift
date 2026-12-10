//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SessionDirectoriesTests {
    let fileManager = FileManager.default
    
    @Test("A session moved by an app update is rebased only when its current data exists")
    func rebaseSessionMovedByAppUpdate() throws {
        let name = UUID().uuidString
        let oldContainer = URL(filePath: "/var/mobile/Containers/Data/Application/\(UUID().uuidString)")
        let oldData = oldContainer.appending(path: "Library/Application Support/ElementX/Sessions/\(name)")
        let oldCache = oldContainer.appending(path: "Library/Caches/ElementX/Sessions/\(name)")
        let saved = SessionDirectories(dataDirectory: oldData, cacheDirectory: oldCache)
        let current = SessionDirectories(dataDirectory: .sessionsBaseDirectory.appending(component: name))
        defer { try? current.delete() }
        
        #expect(saved.rebasedToCurrentContainer() == saved)
        
        try fileManager.createDirectory(at: current.dataDirectory, withIntermediateDirectories: true)
        try Data().write(to: current.dataDirectory.appending(component: "matrix-sdk-crypto.sqlite3"))
        
        #expect(saved.rebasedToCurrentContainer() == current)
    }
    
    @Test("A data directory determines the matching session cache directory")
    func initWithDataDirectory() {
        // Given only a session directory without a caches directory.
        let sessionDirectoryName = UUID().uuidString
        let sessionDirectory = URL.applicationSupportBaseDirectory.appending(component: sessionDirectoryName)
        
        // When creating the session directories using this.
        let sessionDirectories = SessionDirectories(dataDirectory: sessionDirectory)
        
        // Then the data directory should remain unchanged and the caches directory should be generated.
        #expect(sessionDirectories.dataDirectory == sessionDirectory)
        #expect(sessionDirectories.cacheDirectory == .sessionCachesBaseDirectory.appending(component: sessionDirectoryName))
    }
    
    @Test("Directory paths preserve spaces without percent encoding")
    func pathOutput() {
        // Given session directories created from paths with spaces in them.
        let originalDataPath = "/Users/John Smith/Data"
        let originalCachePath = "/Users/John Smith/Caches"
        let dataDirectory = URL(filePath: originalDataPath)
        let cacheDirectory = URL(filePath: originalCachePath)
        let sessionDirectories = SessionDirectories(dataDirectory: dataDirectory, cacheDirectory: cacheDirectory)
        
        // When getting the paths from the session directories struct.
        let returnedDataPath = sessionDirectories.dataPath
        let returnedCachePath = sessionDirectories.cachePath
        
        // Then the paths should not be escaped.
        #expect(returnedDataPath == originalDataPath)
        #expect(returnedCachePath == originalCachePath)
    }
    
    @Test("Deleting session directories removes both data and cache directories")
    func deleteDirectories() throws {
        // Given a new set of session directories.
        let sessionDirectories = SessionDirectories()
        try fileManager.createDirectory(at: sessionDirectories.dataDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: sessionDirectories.cacheDirectory, withIntermediateDirectories: true)
        #expect(fileManager.directoryExists(at: sessionDirectories.dataDirectory))
        #expect(fileManager.directoryExists(at: sessionDirectories.cacheDirectory))
        
        // When deleting the directories.
        try? sessionDirectories.delete()
        
        // Then neither directory should exist on disk.
        #expect(!fileManager.directoryExists(at: sessionDirectories.dataDirectory))
        #expect(!fileManager.directoryExists(at: sessionDirectories.cacheDirectory))
    }
    
    @Test("Deleting transient user data preserves the crypto store")
    func deleteTransientUserData() throws {
        // Given a set of session directories with some databases.
        let sessionDirectories = SessionDirectories()
        try fileManager.createDirectory(at: sessionDirectories.dataDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: sessionDirectories.cacheDirectory, withIntermediateDirectories: true)
        #expect(fileManager.directoryExists(at: sessionDirectories.dataDirectory))
        #expect(fileManager.directoryExists(at: sessionDirectories.cacheDirectory))
        
        sessionDirectories.generateMockData()
        #expect(fileManager.fileExists(atPath: sessionDirectories.mockStateStorePath))
        #expect(fileManager.fileExists(atPath: sessionDirectories.mockCryptoStorePath))
        #expect(fileManager.fileExists(atPath: sessionDirectories.mockEventCachePath))
        #expect(try fileManager.numberOfItems(at: sessionDirectories.dataDirectory) == 6)
        #expect(try fileManager.numberOfItems(at: sessionDirectories.cacheDirectory) == 3)
        
        // When deleting transient user data.
        try? sessionDirectories.deleteTransientUserData()
        
        // Then the data directory should only contain the crypto store and the cache directory should remain but be empty.
        #expect(fileManager.directoryExists(at: sessionDirectories.dataDirectory))
        #expect(try fileManager.numberOfItems(at: sessionDirectories.dataDirectory) == 3)
        #expect(!fileManager.fileExists(atPath: sessionDirectories.mockStateStorePath))
        #expect(fileManager.fileExists(atPath: sessionDirectories.mockCryptoStorePath))
        
        #expect(fileManager.directoryExists(at: sessionDirectories.cacheDirectory))
        #expect(try fileManager.numberOfItems(at: sessionDirectories.cacheDirectory) == 0)
        #expect(!fileManager.fileExists(atPath: sessionDirectories.mockEventCachePath))
        
        // The tests are done, tidy up these useless directories 🧹
        try? sessionDirectories.delete()
    }
}

//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import XCTest

@MainActor
class RootFlowCoordinatorUITests: XCTestCase {
    func testSignIn() {
        let app = Application.launch(.rootFlow)
        
        app.buttons[A11yIdentifiers.authenticationStartScreen.signIn].tap()
        
        // The \n confirms the server, navigating to the login screen.
        app.textFields[A11yIdentifiers.changeServerScreen.server].clearAndTypeText("example.com\n", app: app)
        
        let continueButton = app.buttons[A11yIdentifiers.loginScreen.continue]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 2.0))
        
        app.textFields[A11yIdentifiers.loginScreen.emailUsername].clearAndTypeText("alice\n", app: app)
        app.secureTextFields[A11yIdentifiers.loginScreen.password].clearAndTypeText("12345678", app: app)
        continueButton.tap()
        
        XCTAssertTrue(app.buttons[A11yIdentifiers.homeScreen.userAvatar].waitForExistence(timeout: 5.0),
                      "Signing in should replace the authentication flow with the user session flow.")
    }
    
    func testSignOut() {
        let app = Application.launch(.rootFlowSignedIn)
        
        // `Failed to scroll to visible (by AX action) Button` https://stackoverflow.com/a/33534187/730924
        app.buttons[A11yIdentifiers.homeScreen.userAvatar].tap(.center)
        XCTAssertTrue(app.staticTexts["@mock:client.com"].waitForExistence(timeout: 2.0))
        signOut(app)
        
        let userAvatar = app.buttons[A11yIdentifiers.homeScreen.userAvatar]
        XCTAssertTrue(userAvatar.waitForExistence(timeout: 5.0))
        userAvatar.tap(.center)
        XCTAssertTrue(app.staticTexts["@bob:client.com"].waitForExistence(timeout: 2.0),
                      "Signing out should replace the user session flow with the next account's.")
        signOut(app)
        
        XCTAssertTrue(app.buttons[A11yIdentifiers.authenticationStartScreen.signIn].waitForExistence(timeout: 5.0),
                      "Signing out of the last account should replace the user session flow with the authentication flow.")
    }
    
    func testCancelAddingAccount() {
        let app = Application.launch(.rootFlowSignedIn)
        
        // `Failed to scroll to visible (by AX action) Button` https://stackoverflow.com/a/33534187/730924
        app.buttons[A11yIdentifiers.homeScreen.userAvatar].tap(.center)
        
        let addAccountButton = app.buttons[A11yIdentifiers.settingsScreen.addAccount]
        XCTAssertTrue(addAccountButton.waitForExistence(timeout: 2.0))
        addAccountButton.tap()
        
        let cancelButton = app.buttons[A11yIdentifiers.authenticationStartScreen.cancel]
        XCTAssertTrue(cancelButton.waitForExistence(timeout: 2.0))
        cancelButton.tap()
        
        XCTAssertTrue(addAccountButton.waitForExistence(timeout: 5.0),
                      "Cancelling adding an account should return to the settings screen.")
    }
    
    func testMultiAccountLimit() {
        let app = Application.launch(.rootFlowMultiAccountLimit)
        
        let doneButton = app.buttons[A11yIdentifiers.multiAccountLimitScreen.done]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5.0),
                      "Adding an account over the limit should show the multi-account limit screen.")
        XCTAssertFalse(app.buttons[A11yIdentifiers.authenticationStartScreen.signIn].exists)
        doneButton.tap()
        
        XCTAssertTrue(app.staticTexts["@mock:client.com"].waitForExistence(timeout: 5.0),
                      "Dismissing the multi-account limit screen should return to the settings screen.")
        XCTAssertFalse(doneButton.exists)
    }
    
    func testSwitchAccount() {
        let app = Application.launch(.rootFlowSignedIn)
        
        // `Failed to scroll to visible (by AX action) Button` https://stackoverflow.com/a/33534187/730924
        app.buttons[A11yIdentifiers.homeScreen.userAvatar].tap(.center)
        XCTAssertTrue(app.staticTexts["@mock:client.com"].waitForExistence(timeout: 2.0))
        
        // The account picker is expanded by default.
        let bobAccount = app.buttons[A11yIdentifiers.settingsScreen.otherAccount("@bob:client.com")]
        XCTAssertTrue(bobAccount.waitForExistence(timeout: 2.0))
        bobAccount.tap()
        
        let userAvatar = app.buttons[A11yIdentifiers.homeScreen.userAvatar]
        XCTAssertTrue(userAvatar.waitForExistence(timeout: 5.0))
        userAvatar.tap(.center)
        XCTAssertTrue(app.staticTexts["@bob:client.com"].waitForExistence(timeout: 2.0),
                      "Switching account should replace the user session flow with the selected account's.")
        XCTAssertTrue(app.buttons[A11yIdentifiers.settingsScreen.otherAccount("@mock:client.com")].exists)
        XCTAssertFalse(app.buttons[A11yIdentifiers.settingsScreen.otherAccount("@bob:client.com")].exists)
    }
    
    func testRemoteLogout() {
        let app = Application.launch(.rootFlowRemoteLogout)
        
        let doneButton = app.buttons[A11yIdentifiers.remoteLogoutScreen.done]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5.0))
        XCTAssertTrue(app.staticTexts[A11yIdentifiers.remoteLogoutScreen.account("@mock:client.com")].exists)
        doneButton.tap()
        
        XCTAssertTrue(app.staticTexts[A11yIdentifiers.remoteLogoutScreen.account("@bob:client.com")].waitForExistence(timeout: 2.0),
                      "The next account logged out by the server should be shown once the first is done.")
        doneButton.tap()
        
        XCTAssertTrue(app.buttons[A11yIdentifiers.authenticationStartScreen.signIn].waitForExistence(timeout: 5.0),
                      "Authentication should be shown once every logged out account is done.")
        XCTAssertFalse(doneButton.exists)
    }
    
    func testElementCall() {
        let app = Application.launch(.rootFlowSignedIn)
        
        let roomName = "Foundation 🔭🪐🌌"
        app.buttons[A11yIdentifiers.homeScreen.roomName(roomName)].tap()
        XCTAssert(app.buttons[A11yIdentifiers.roomScreen.name].waitForExistence(timeout: 5.0))
        
        app.buttons[A11yIdentifiers.roomScreen.joinCall].tap()
        
        let textField = app.textFields["Display name"]
        XCTAssert(textField.waitForExistence(timeout: 10))
        
        let joinButton = app.buttons["Continue"]
        XCTAssert(joinButton.waitForExistence(timeout: 10))
    }
    
    func testShare() {
        let app = Application.launch(.rootFlowShare)
        
        let roomName = "Foundation 🔭🪐🌌"
        let room = app.descendants(matching: .any).matching(identifier: A11yIdentifiers.roomSelectionScreen.roomName(roomName)).firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 5.0), "Sharing without a room should show the share sheet.")
        room.tap()
        app.buttons[A11yIdentifiers.roomSelectionScreen.share].tap()
        
        XCTAssertTrue(app.buttons[A11yIdentifiers.roomScreen.name].waitForExistence(timeout: 5.0), "Picking a room should open it.")
        let composer = app.textViews.matching(NSPredicate(format: "value CONTAINS 'Shared from another app'")).firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 5.0), "The shared text should be in the room's composer.")
    }
    
    func testShareToSeveralRooms() {
        let app = Application.launch(.rootFlowShare)
        
        let roomNames = ["Foundation 🔭🪐🌌", "Foundation and Empire"]
        let rooms = roomNames.map { app.descendants(matching: .any).matching(identifier: A11yIdentifiers.roomSelectionScreen.roomName($0)).firstMatch }
        for room in rooms {
            XCTAssertTrue(room.waitForExistence(timeout: 5.0), "Sharing without a room should show the share sheet.")
            room.tap()
        }
        app.buttons[A11yIdentifiers.roomSelectionScreen.share].tap()
        
        XCTAssertTrue(rooms[0].waitForNonExistence(timeout: 5.0), "Sending to several rooms should close the share sheet.")
        XCTAssertFalse(app.buttons[A11yIdentifiers.roomScreen.name].exists, "Sending to several rooms shouldn't open any of them.")
    }
    
    func testShareMediaToSeveralRooms() {
        let app = Application.launch(.rootFlowShareMedia)
        
        let rooms = ["Foundation 🔭🪐🌌", "Foundation and Empire"].map { app.descendants(matching: .any).matching(identifier: A11yIdentifiers.roomSelectionScreen.roomName($0)).firstMatch }
        for room in rooms {
            XCTAssertTrue(room.waitForExistence(timeout: 5.0), "Sharing without a room should show the share sheet.")
            room.tap()
        }
        app.buttons[A11yIdentifiers.roomSelectionScreen.share].tap()
        
        let sendButton = app.buttons[A11yIdentifiers.mediaUploadPreviewScreen.send]
        XCTAssertTrue(sendButton.waitForExistence(timeout: 5.0), "Sharing media should preview it before sending.")
        
        app.buttons[A11yIdentifiers.mediaUploadPreviewScreen.cancel].tap()
        XCTAssertTrue(sendButton.waitForNonExistence(timeout: 5.0), "Cancelling the preview should go back to the share sheet.")
        XCTAssertTrue(rooms[0].exists, "Cancelling the preview shouldn't close the share sheet.")
    }
    
    func testPermalinkWithAnotherAccount() {
        let app = Application.launch(.rootFlowPermalink)
        
        let continueButton = app.buttons[A11yIdentifiers.permalinkAccountSelectionScreen.continue]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5.0), "A permalink no account has joined should ask which account to open it with.")
        app.buttons[A11yIdentifiers.accountPicker.otherAccount("@bob:client.com")].tap()
        continueButton.tap()
        
        XCTAssertTrue(app.buttons[A11yIdentifiers.roomScreen.name].waitForExistence(timeout: 5.0), "Continuing should open the permalink's room.")
        XCTAssertFalse(continueButton.exists, "Opening the permalink should close the account selection.")
        
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.navigationBars.buttons["Chats"].firstMatch.tap(.center)
        }
        let userAvatar = app.buttons[A11yIdentifiers.homeScreen.userAvatar]
        XCTAssertTrue(userAvatar.waitForExistence(timeout: 5.0))
        userAvatar.tap(.center)
        XCTAssertTrue(app.staticTexts["@bob:client.com"].waitForExistence(timeout: 2.0), "The permalink should open with the chosen account.")
    }
    
    func testPermalinkCancelled() {
        let app = Application.launch(.rootFlowPermalink)
        
        let continueButton = app.buttons[A11yIdentifiers.permalinkAccountSelectionScreen.continue]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5.0), "A permalink no account has joined should ask which account to open it with.")
        app.buttons[A11yIdentifiers.permalinkAccountSelectionScreen.close].tap()
        
        XCTAssertTrue(continueButton.waitForNonExistence(timeout: 5.0), "Closing should dismiss the account selection.")
        XCTAssertTrue(app.buttons[A11yIdentifiers.homeScreen.userAvatar].exists, "Closing should return to the shown account's screens.")
        XCTAssertFalse(app.buttons[A11yIdentifiers.roomScreen.name].exists, "Closing shouldn't open the permalink's room.")
    }
    
    func testSessionVerificationRequestFromAnotherAccount() async throws {
        let client = try UITestsSignalling.Client(mode: .tests)
        let app = Application.launch(.rootFlowSessionVerification)
        await client.waitForApp()
        defer { try? client.stop() }
        
        XCTAssertTrue(app.buttons[A11yIdentifiers.settingsScreen.addAccount].waitForExistence(timeout: 5.0))
        try client.send(.sessionVerification(.incomingRequest))
        var signals = client.signals.values.makeAsyncIterator()
        while let signal = await signals.next(isolation: #isolation), signal != .success { }
        
        let ignoreButton = app.buttons[A11yIdentifiers.sessionVerificationScreen.ignoreVerificationRequest]
        XCTAssertTrue(ignoreButton.waitForExistence(timeout: 5.0),
                      "Another account's verification request should show, even with Settings open.")
        XCTAssertFalse(app.buttons[A11yIdentifiers.settingsScreen.addAccount].exists, "Settings should be closed for the request.")
        ignoreButton.tap()
        
        XCTAssertTrue(app.buttons[A11yIdentifiers.homeScreen.userAvatar].waitForExistence(timeout: 5.0),
                      "Ignoring the request should return to the shown account's screens.")
        XCTAssertFalse(ignoreButton.exists)
    }
    
    // MARK: - Helpers
    
    /// Signs out of the account whose settings are shown.
    private func signOut(_ app: XCUIApplication) {
        app.swipeUp() // Make sure the sign out button is visible.
        app.buttons[A11yIdentifiers.settingsScreen.logout].tap()
        
        let confirmLogoutButton = app.buttons[A11yIdentifiers.secureBackupLogoutConfirmationScreen.logout]
        XCTAssertTrue(confirmLogoutButton.waitForExistence(timeout: 2.0))
        confirmLogoutButton.tap()
    }
}

# CarPlay and Siri

Element X is a CarPlay communication app: it lists the active account's rooms on the car's screen,
hands them over to Siri to read and reply to, and, with native calling enabled, calls them.

What each part does is specified in `specs/`, one spec per feature, each with permanent, numbered
rules. Specs cite each other as `001 R4`. This file is the other half: how it's built and
configured, and why.

| Spec | What it covers |
| ---- | -------------- |
| [001](specs/001.reading_messages.md) | Siri reading messages and marking them as read |
| [002](specs/002.sending_a_message.md) | Siri sending a reply |
| [003](specs/003.registration_and_launch.md) | Appearing in CarPlay and launching from it |
| [004](specs/004.chats_tab.md) | The room list Siri works from |
| [005](specs/005.room_avatars.md) | Room avatars in every list |
| [006](specs/006.tab_bar.md) | Which tabs exist, and when |
| [007](specs/007.calls_tab.md) | Starting calls from the car |
| [008](specs/008.incoming_calls.md) | Calls ringing and being answered in the car |
| [009](specs/009.accounts_tab.md) | Switching accounts |

## Architecture

### Siri

The intents are handled in the app rather than in an Intents extension: `AppDelegate.application(_:handlerFor:)`
returns the `MessagingIntentHandler` or `CallIntentHandler` (`ElementX/Sources/Services/Siri/`), both
built by `AppCoordinator`. Their handlers are `nonisolated async` and hop to the main actor for the work.

- Rooms are identified by the conversation identifier, i.e. the room picked on CarPlay.
- Messages read out are identified by their room ID and event ID. Marking messages as read only
  gives those identifiers back, and the room is what gets marked.
- Unread messages come from the room's live timeline, paginating backwards until there are as many
  messages from others as the room's unread count, with a timeout.
- Everything acts on `activeSession`, which is the account CarPlay shows.
- Calls are matched by room ID (from the call history) or by name, then continue in the app: the
  intent's user activity reaches `AppCoordinator.handleUserActivity` through the phone's window or
  the CarPlay scene, whichever the system picks.

### The CarPlay scene

CarPlay runs as its own scene next to the phone's. It's declared in the Info.plist under
`UIApplicationSceneManifest.UISceneConfigurations`, with the `CPTemplateApplicationSceneSessionRoleApplication`
role and `CarPlaySceneDelegate` as its delegate, and `AppDelegate` returns the matching `CarPlay`
configuration for that role. Without the declaration CarPlay refuses to connect ("Application does
not implement CarPlay template application lifecycle methods").

`CarPlaySceneDelegate` (`ElementX/Sources/Application/Windowing/`) can't be injected, as the system
creates it. It's given what it needs through static properties, the same way `SceneDelegate` gets
its window manager:

- `userSessionManager` and `appSettings`, set by `AppCoordinator`.
- `appCoordinator`, set by `Application`.

When CarPlay launches the app on its own, the phone's `WindowGroup` task that normally calls
`AppCoordinator.start()` never runs, so no session is restored and the lists stay empty. The
delegate calls `start()` itself on connect; it's idempotent.

### Lists

The tab bar's root templates are `CPListTemplate`s. Chats and Calls follow the first session of
`sessionsPublisher`, which is ordered most recently active first, through its
`staticRoomSummaryProvider.roomListPublisher`, throttled to once a second and capped at
`CPListTemplate.maximumItemCount`.

Chats rows are `CPMessageListItem`s with the room ID as their conversation identifier. They have no
handler: picking one hands over to Siri, who reads the room when its `unread` flag is set and starts
a reply otherwise. Calls rows are plain `CPListItem`s whose handler routes to `AppRoute.call`.

Root templates of a tab bar never show navigation bar buttons, which is why switching accounts is a
tab rather than a button.

### Avatars

Avatars are rendered from the app's own `RoomAvatarImage` with `ImageRenderer`, at CarPlay's maximum
image size and the car screen's scale, so they can't drift from the room list. Apps may only read the
display scale from the car's trait collection, so both appearances are rendered and combined in a
`UIImageAsset`, and CarPlay picks the car's. The view picks up
images already in the media provider's cache when rendered, so missing images are loaded first and
the avatar is rendered again. Fully loaded renders are cached, as the lists rebuild every second.

### Calls

The Calls tab goes through the same `AppRoute.call` as the rest of the app. With native calling on,
`ElementCallService` runs it on `NativeCallStack`, which reports it to CallKit, and CallKit is what
puts it on CarPlay's call screen. `NativeCallStack` skips the lobby whenever a CarPlay scene is
connected.

Calls through the web view are deliberately never reported to CallKit, as CallKit gives media access
to the app's process while the web view runs in another. That's why the Calls tab needs native
calling.

### Accounts

Picking an account calls `UserSessionManager.selectAccount`, which moves it to the front of
`sessionsPublisher`. CarPlay's lists, Siri's `activeSession` and the phone all follow from that one
change.

## Configuration

All of it lives in `ElementX/SupportingFiles/target.yml`; run `xcodegen` after changing it.

| Setting | Why |
| ------- | --- |
| `com.apple.developer.siri` entitlement | Siri hands the intents to the app. |
| `INIntentsSupported`: `INSendMessageIntent`, `INSearchForMessagesIntent`, `INSetMessageAttributeIntent`, `INStartCallIntent` | iOS only registers a CarPlay communication app that supports all three messaging intents. Calling apps must also support starting calls through Siri. With send alone, the app shows up after a run from Xcode and disappears on the next reconnect. The key is `INIntentsSupported`; `IntentsSupported` is for extensions and leaves Siri saying the app hasn't added support. |
| `NSSiriUsageDescription` | Shown when the app asks for Siri authorization, which the CarPlay scene does on connect. |
| `com.apple.developer.carplay-communication` entitlement | Makes it a CarPlay communication app. The team's profile carries it as a managed capability, so automatic signing works. |
| `UIApplicationSceneManifest.UISceneConfigurations` | Declares the CarPlay scene (see above). |

## Testing

- The iOS simulator's Siri never passes dictated text to the app. Test sending on a real device.
- Xcode's Device Hub CarPlay simulator mirrors the connected phone. The app disappears from it when
  the phone disconnects; that's expected.
- If the app is missing from CarPlay, check the three intents and the scene declaration before
  anything else.

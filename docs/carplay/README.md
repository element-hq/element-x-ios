# CarPlay and Siri

Element X hands its rooms over to Siri to read and reply to, which is what a CarPlay communication
app is built on.

What each part does is specified in `specs/`, one spec per feature, each with permanent, numbered
rules. Specs cite each other as `001 R4`. This file is the other half: how it's built and
configured, and why.

| Spec | What it covers |
| ---- | -------------- |
| [001](specs/001.reading_messages.md) | Siri reading messages and marking them as read |
| [002](specs/002.sending_a_message.md) | Siri sending a reply |

## Architecture

### Siri

The intents are handled in the app rather than in an Intents extension: `AppDelegate.application(_:handlerFor:)`
returns the `MessagingIntentHandler` (`ElementX/Sources/Services/Siri/`), built by `AppCoordinator`.
Its handlers are `nonisolated async` and hop to the main actor for the work.

- Rooms are identified by the conversation identifier, i.e. the room picked on CarPlay.
- Messages read out are identified by their room ID and event ID. Marking messages as read only
  gives those identifiers back, and the room is what gets marked.
- Unread messages come from the room's live timeline, paginating backwards until there are as many
  messages from others as the room's unread count, with a timeout.
- Everything acts on `activeSession`, which is the account CarPlay shows.

## Configuration

All of it lives in `ElementX/SupportingFiles/target.yml`; run `xcodegen` after changing it.

| Setting | Why |
| ------- | --- |
| `com.apple.developer.siri` entitlement | Siri hands the intents to the app. |
| `INIntentsSupported`: `INSendMessageIntent`, `INSearchForMessagesIntent`, `INSetMessageAttributeIntent` | iOS only registers a CarPlay communication app that supports all three messaging intents. With send alone, the app shows up after a run from Xcode and disappears on the next reconnect. The key is `INIntentsSupported`; `IntentsSupported` is for extensions and leaves Siri saying the app hasn't added support. |
| `NSSiriUsageDescription` | Shown when the app asks for Siri authorization. |

## Testing

- The iOS simulator's Siri never passes dictated text to the app. Test sending on a real device.

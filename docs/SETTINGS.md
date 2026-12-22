# Settings

Open **Settings** with the settings icon at the top of the **Chats** screen, from **More**, or from **Tools**.

## Defaults

Chat settings are off by default:

| Setting | Default |
| --- | --- |
| Safety guidelines | Not accepted. The app shows the guidelines until they are accepted. |
| Relay chat for joined rooms | Off |
| Bluetooth relay | Off |
| Selected transport | Bluetooth |
| Carrier permits the selected local transport | Off |
| Device radio already enabled | Off |
| Crew permits local communication | On |
| Airplane mode is on | Off |
| Region | India |
| Message notifications | On |
| Notification sound | Chime |
| Show message text in notifications | Off |

Accepting a scanned QR code or a chat request turns on the chat settings for local Wi-Fi: it selects **Wi-Fi local**, confirms carrier permission for Wi-Fi local, confirms that Wi-Fi is already enabled, and turns on **Relay chat for joined rooms**. Crew permission that was turned off stays off.

After the app is updated or restarted, relay chat that was on is restored as off. Turn it on again if needed.

## Settings required to enable chat

### Chat over local Wi-Fi

1. Accept the safety guidelines.
2. Connect the devices to the same local Wi-Fi network.
3. Join the same conversation with its QR code, or with its name and code.
4. **Settings**, **Region**: India, United States, or European Union.
5. **Settings**, **Communication**: **Use Wi-Fi local**.
6. **Carrier permits Wi-Fi local send**: on, only if the carrier permits it for this flight.
7. **Wi-Fi is already enabled on this device**: on, only if Wi-Fi is already on.
8. **Crew permits local communication**: on.
9. **Tools**, **Nearby relay**, **Relay chat for joined rooms**: on.
10. For an individual conversation, approve the other person after comparing key fingerprints.

### Chat over Bluetooth

1. Accept the safety guidelines.
2. Turn on Bluetooth in the device settings on each phone.
3. Join the same conversation on each phone.
4. **Settings**, **Region**: India, United States, or European Union.
5. **Tools**, **Nearby relay**, **Bluetooth relay**: on, and allow the nearby devices permission. Turning it on confirms carrier permission and the device setting for Bluetooth.
6. **Crew permits local communication**: on.
7. **Tools**, **Nearby relay**, **Relay chat for joined rooms**: on.
8. Optionally, **Settings**, **Communication**: **Use Bluetooth**, so the send status names Bluetooth.

## All settings

### Profile

| Setting | Purpose |
| --- | --- |
| Profile and user cards | Name, bio, cabin status, languages, interests, home city, travel purpose, meal preference, seat number, flight number, airports, private note, profile photo, personal QR code, QR scanning, and sharing your card with a joined room |

### Notifications

| Setting | Purpose |
| --- | --- |
| Message notifications | Show a notification when a new message arrives |
| Notification sound | Chime, Bell, Soft, or Off. Choosing a sound plays it. |
| Show message text in notifications | When off, the notification shows who sent the message without its text |
| Allow notifications | Appears when Android notifications are off for AeroVerse |

### Region

Choose **Use India**, **Use United States**, **Use European Union**, or **Use other region**. Changing the region clears carrier confirmations. **Use other region** denies every transport. The allowed transports for each region are listed in [Communication channels](CHANNELS.md#which-transports-the-radio-policy-allows).

### Communication

| Setting | Purpose |
| --- | --- |
| Selected transport | **Use Bluetooth**, **Use Wi-Fi local**, **Use infrared**, **Use Wi-Fi Aware**, or **Use Nearby Connections**. The send status names this transport. |
| Carrier permits Bluetooth local send, or the matching label for the selected transport | Confirm that the carrier permits the selected local transport for this flight |
| Bluetooth is already enabled on this device, or the matching label for the selected transport | Confirm that the selected radio is already enabled. AeroVerse does not enable it. |
| Crew permits local communication | Crew permission for local communication |
| Airplane mode is on | Records airplane mode. With airplane mode on and crew permission off, transports are denied. |
| Crew stop | Stops nearby discovery and sessions. Drafts stay on this device. |

AeroVerse does not enable, switch, or probe radios.

### Discovery

**Age in years** is used for stranger discovery. Stranger discovery is closed when the age is missing or under 18. AeroVerse does not offer messaging with strangers.

### Chats and relay

| Setting | Purpose |
| --- | --- |
| Nearby relay | Opens the Nearby relay page |
| Conversation options | Pin, mute, archive, block, and auto-delete are in each conversation under **Info** |

The Nearby relay page has:

| Setting | Purpose |
| --- | --- |
| Relay chat for joined rooms | Sends, receives, and forwards encrypted messages for rooms joined on this device |
| Bluetooth relay | Carries encrypted messages and chat requests for joined conversations over Bluetooth. Android only. |
| Name shown with your relay messages | The name other participants see with your messages |
| Join a conversation | **Group chat** or **Individual conversation**, name, **Room code**, **Create room code**, **Scan QR code**, and **Flight group chat** |
| Flight group chat | **Flight number**, **Flight date**, **Room code**, **Create room code**, **Join flight group chat**, and **Scan QR code**. Joining turns on the chat settings for local Wi-Fi. |
| Joined rooms | Open a conversation, show its QR code, leave it, and approve or decline people in individual conversations |
| Check current network | Shows the Wi-Fi network, this device's address, the gateway, and participants who sent signed messages |

### Privacy and safety

**Safety and reports** opens the guidelines, **Withdraw acceptance**, **Decline the safety guidelines**, **Export all chats and reports**, reports, blocked senders, muted senders, and blocked conversations.

### About

**AeroVerse 0.1.4** opens information about the app.

## Settings for other features

| Feature | Required setting |
| --- | --- |
| All features | Accepted safety guidelines |
| Message notifications on Android 13 and later | Android notification permission |
| QR scanning | Camera permission |
| What's below with **Follow position** | Location permission and a location provider that is already on |
| Noise level | Microphone permission |
| Profile photo, QR code from an image, attachments, export | File access through the Android picker |
| Flight tracker, current weather, currency rates | Internet connection |
| What's below map and places | None. The map and places are stored in the app and work without Wi-Fi or mobile data. |

# Communication channels

AeroVerse carries encrypted messages between devices that joined the same conversation. It supports two channels: Wi-Fi local relay and Bluetooth relay. Both carry the same encrypted and signed relay frames.

AeroVerse never turns on, switches, or probes a radio. Turn on Wi-Fi or Bluetooth yourself in the device settings, and only when the airline and crew allow it.

## Which transports the radio policy allows

| Region | Bluetooth | Wi-Fi local | Wi-Fi Aware | Infrared | Nearby Connections |
| --- | --- | --- | --- | --- | --- |
| India | Allowed | Allowed | Allowed | Allowed | Denied |
| United States | Allowed | Allowed | Denied | Denied | Denied |
| European Union | Allowed | Allowed | Allowed | Allowed | Denied |
| Other region | Denied | Denied | Denied | Denied | Denied |

Allowed means the region permits the transport. Sending still requires carrier confirmation, the confirmation that the device radio is already enabled, and crew permission. See [Settings](SETTINGS.md#communication).

The relay channels implemented in the app are Bluetooth and Wi-Fi local. Wi-Fi Aware and infrared can be selected in Settings where the region allows them, but the app has no relay link for them. Nearby Connections is denied in every region.

## Wi-Fi local relay

Wi-Fi local relay sends encrypted frames by UDP broadcast on port 47831, on the local Wi-Fi network the devices have already joined.

Requirements:

- All devices are connected to the same local Wi-Fi network, such as the same hotspot or router.
- The network allows devices to reach each other and allows broadcast traffic. Some networks isolate connected devices from each other, which prevents delivery.
- **Relay chat for joined rooms** is on.
- The Wi-Fi local settings in the radio policy allow sending: carrier confirmation, Wi-Fi already enabled, and crew permission.
- The devices joined the same conversation with the same name and code or QR code.

Each device that joined a conversation forwards that conversation's stored messages to other participants in range. Stored messages are repeated about every 20 seconds until they are 30 minutes old. Messages for conversations the device has not joined are ignored and are not forwarded.

Wi-Fi local relay was observed between two Android phones on the same hotspot.

### Create a local Wi-Fi network

AeroVerse does not create a network. Use the phone's hotspot when the airline and crew allow it.

On Android:

1. Open the phone **Settings**.
2. Open **Network & internet**, **Connections**, or the matching section, then **Hotspot & tethering** or **Mobile Hotspot**.
3. Open **Wi-Fi hotspot**, set a name and a password, and turn it on.
4. On each other device, open Wi-Fi settings and connect to that hotspot with its password.

On iPhone:

1. Open **Settings**, then **Personal Hotspot**.
2. Turn on **Allow Others to Join** and set a password.
3. Connect the other devices to that hotspot.

Share the hotspot password only with people who should join the network. Use **Check current network** on the **Nearby relay** page to see the Wi-Fi network name, this device's address, and the gateway address.

### Groups or families on different networks

Wi-Fi local relay reaches only devices on the same local Wi-Fi network. Members on a different hotspot or network cannot receive these messages directly. To talk together, connect every member to the same Wi-Fi network and join the same conversation. A participant who joined the conversation may carry some of its stored messages to another network by connecting to that network soon after each message, while the messages are less than 30 minutes old. Delivery on the other network is not guaranteed.

## Bluetooth relay

Bluetooth relay uses Bluetooth Low Energy. Each device advertises the AeroVerse Bluetooth service, and it scans for and connects to nearby AeroVerse devices that advertise the same service. Frames are split into chunks that fit the connection and are joined again on the other device. Frames stay encrypted and signed.

Requirements:

- Android phones. Bluetooth relay is not available on iOS in this release.
- Bluetooth is already on in the device settings on each phone.
- **Bluetooth relay** is on under **Tools**, then **Nearby relay**, on each phone.
- The nearby devices permission is allowed when Android asks.
- Bluetooth is allowed by the radio policy: carrier confirmation, Bluetooth already enabled, and crew permission. Turning on Bluetooth relay confirms the Bluetooth carrier and device settings for the session.
- The devices joined the same conversation.

When Bluetooth relay is connected, the Nearby relay page says: "Bluetooth relay is on. Connected to 1 nearby AeroVerse device over Bluetooth."

Bluetooth delivery was observed in both directions between two Android phones while Wi-Fi was disabled on both.

If Bluetooth is turned off and on again in the device settings while Bluetooth relay is on, Bluetooth relay may stop. Turn **Bluetooth relay** off and on again on the Nearby relay page.

## Chat requests

When someone scans a QR code and accepts it, AeroVerse sends a chat request for that conversation. The other device shows a dialog, "<name> wants to chat", with the conversation name, the key fingerprint, and **Accept** and **Decline**. On Android, a notification with the same choices also appears when notifications are allowed.

On Android, a device listens for chat requests over local Wi-Fi after the guidelines are accepted, even while relay chat is off. With Bluetooth relay on, chat requests are also carried over Bluetooth.

## Individual conversations and group chats

| | Individual conversation | Group chat |
| --- | --- | --- |
| Participants | You and one other person | Everyone who joined with the room name and code |
| Approval | Messages from the other person stay hidden until you approve their key fingerprint. Messages from anyone else are ignored. | Participants who joined with the name and code can take part |
| Starting | Personal QR code, individual conversation QR code, or name and code with **Individual conversation** selected | Room QR code, name and code with **Group chat** selected, or **Flight group chat** with the flight number, flight date, and shared room code |

Compare the key fingerprint shown in the request with the fingerprint on the other person's phone before approving.

## Protection and limits

- Message text, sender names, message ids, and sender ids are encrypted. Each frame is signed by the sending device, and changed frames are rejected.
- Anyone on the same Wi-Fi network, including the person running a hotspot, can capture packets. Without the room code they cannot read the message content. Captured packets still show the room id, hop count, and times, and packets can be dropped or delayed.
- Anyone who knows the room name and code can read that conversation.
- Sending is limited to 30 messages per minute on a device, and incoming messages are rate limited.
- Only participants of joined conversations forward messages. There is no forwarding by strangers for conversations they have not joined.
- **Crew stop** in Settings stops nearby discovery and sessions. Drafts stay on the device.
- Message status is local. "Message sent over Bluetooth" or "Message sent over Wi-Fi local" means the message was handed to that channel. It says "Delivery is not confirmed."

The status after sending names the transport selected in **Settings**, under **Communication**.

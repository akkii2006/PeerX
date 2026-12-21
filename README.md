# PeerX

A device-to-device encrypted messaging application for iOS and Android. No accounts, no phone numbers, no server-side message storage.

## Overview

PeerX uses device identifiers instead of personal information to establish identity. Users share their device ID out-of-band to connect with each other. All messages are end-to-end encrypted on the device before transmission and can only be decrypted by the intended recipient.

## Cryptography

- **Key exchange:** X25519 Diffie-Hellman
- **Encryption:** AES-256-GCM with a unique nonce per message
- **Key storage:** Private keys stored in iOS Keychain / Android Keystore
- **Server visibility:** The relay server handles only ciphertext. Plaintext is never transmitted or stored outside the device.

## Architecture

The relay server acts as a message broker, not a message store. When a recipient is online, messages are delivered directly over WebSocket. When offline, messages are queued server-side for up to 24 hours and delivered on reconnection. Push notifications are sent via Firebase Cloud Messaging to alert offline recipients.

The relay server has no access to message content, user identities, or contact relationships beyond the device IDs required for routing.

## Stack

**Mobile**
- Flutter (iOS and Android)
- Drift (local SQLite database)
- flutter_secure_storage (key persistence)
- firebase_messaging (push notifications)

**Server**
- Node.js with TypeScript
- WebSocket (ws package)
- Firebase Cloud Messaging HTTP v1 API
- Deployed on Render

## Limitations

- No out-of-band key verification (safety numbers). Contact keys are pinned on first use, so a changed key is ignored rather than trusted, but a malicious relay could still substitute a key at the moment a contact is first added.
- iOS notifications show a generic "New message" while the app is closed: showing the real text would need a Notification Service Extension to decrypt it on the device. On Android the notification shows the sender and the decrypted message.
- The relay's offline queue is saved to a JSON file on the server (24 hour expiry), so it survives restarts, but it is not replicated.
- Device identity is meant to survive deleting and reinstalling the app: Android keeps it in Google's Block Store (needs Google Play Services), and iOS keeps it in the keychain. It stays on that device and is not copied to other phones. Contacts and messages are stored inside the app and are not restored.
- No message backup or restore.

## Privacy

- No user accounts or registration
- No phone numbers or email addresses collected
- No analytics or tracking
- Messages stored locally on device only
- Reactions, deleting a message for everyone, read receipts and group changes all travel inside normal encrypted messages, so the relay learns nothing new
- Group chats work without the relay knowing about them: a message to a group is sent to each member separately, encrypted for that member
- Message text is stored encrypted in the phone's database, with a key kept in the keychain / Android Keystore (this device only). Contact names, timestamps and saved attachment files are not encrypted by the app; they rely on the phone's own storage protection
- Safety numbers let two people confirm they hold each other's real keys, and the app warns if a contact's key ever changes
- Server logs contain only device IDs and connection metadata
- Handshakes are authenticated: a device proves it owns its private key, and a device ID is bound to the first key it presents
- A display name you choose in Settings is sent in plaintext with peer requests, so the relay can see it

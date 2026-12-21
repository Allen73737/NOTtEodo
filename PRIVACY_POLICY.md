# NOTtEodo Privacy Policy

_Last updated: 21 December 2026_

NOTtEodo is a personal notes, tasks, habits, money and journal app. This policy explains what the app stores, where, and what control you have. It is written to match how the app actually works.

## Without an account

Everything you write stays on your phone. It is encrypted on the device (AES-256-GCM, with the key held in the phone's secure keystore). Uninstalling the app deletes your local notes and records; there is no cloud copy of them unless you sign in.

If the app encounters an unexpected crash in a release build, it queues a short technical diagnostic report (error type, scrubbed error message with emails and long numbers masked, stack trace, OS version, locale, CPU core count, app version, and a random per-install identifier) and sends it to our backend (Supabase) so we can fix bugs. No notes, tasks, or personal content are included.

## With an account (optional)

If you sign in, your data is copied to our cloud database (Supabase) so it survives a reinstall and appears on your other devices:

- **What is stored:** your notes, tasks, habits, expenses, journal entries, wardrobe, travel plans, moodboard, shopping list and app preferences; your email address; and any photos or voice notes you add (stored with Cloudinary, in a folder only your account can use).
- **End-to-end encryption:** if you turn on an encryption passphrase in Settings → Account & sync, your items are encrypted on your phone before upload, and we cannot read them.
- **Access:** database rules ensure each account can only read and change its own rows.

## AI features

When cloud AI is on and you ask the assistant something, your question and the items it needs to answer are sent to our server and then to the AI provider (Groq) to generate the answer. They are not used to train models. You can turn cloud AI off in Settings → Assistant; the app then answers from on-device search only.

## Feedback

Feedback you send is stored with your account so we can reply and track fixes. Only you and the app's administrators can read it.

## Location & place reminders (optional)

If you choose to use **Places**, NOTtEodo asks for foreground and (optionally) background location access so Android geofencing can trigger reminders when you arrive at, leave, or stay at a saved place — even when the app is closed or not in use.

- **On-device geofencing:** Your movements and geofence checks run on your phone via Android Location Services and are not sent to our servers.
- **Place search:** When you search for a place by name or nearby category, your search words and a rounded area (about 1 km) are sent to OpenStreetMap services (`photon.komoot.io` and `overpass-api.de`).
- **Control:** Location is never accessed unless you enable Places. You can revoke location permissions at any time in Android Settings.

## What we do not do

- No advertising, no ad identifiers, no selling or sharing of data with brokers.
- No third-party analytics or behavioral tracking SDKs.
- No bulk access to your contacts (`ACTION_PICK` only shares a single contact you tap) or files (only files or photos you explicitly choose to import).

## Permissions the app asks for

- **Notifications and optional exact alarms:** to deliver the reminders and timers you set (`SCHEDULE_EXACT_ALARM`).
- **Microphone:** only while you record a voice note or use dictation.
- **Biometrics:** to unlock the app, if you turn that on.
- **Location (foreground and optional background):** only if you enable Places reminders and geofencing.
- **Internet:** for optional sign-in, sync, cloud AI, media upload, place search, and crash diagnostics.

## Deleting your data

- **Everything in the cloud:** Settings → Account & sync → **Delete my account**. This permanently deletes your account, all synced items, uploaded photos and voice notes, and your feedback.
- **Requesting deletion without the app:** Open a deletion request issue at `https://github.com/Allen73737/NOTtEodo/issues` with your account email or contact details, and we will verify and remove your cloud account and associated data.
- **Everything on the phone:** Settings → Privacy & data → erase, or uninstall the app.
- Backups you exported yourself are files you control.

## Children

NOTtEodo is not directed at children under 13 and we do not knowingly collect their data.

## Security

Data is encrypted in transit (HTTPS only) and at rest. Report security issues as described in [SECURITY.md](SECURITY.md).

## Changes and contact

We will update this page when the app's handling of data changes, and note the date above. Questions: open an issue at `https://github.com/Allen73737/NOTtEodo/issues`, or use Settings → Send feedback in the app.

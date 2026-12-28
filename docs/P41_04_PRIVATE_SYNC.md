# P41-04 · Private sync and recovery decision

**Decision** — Proceed with offline prototypes only. No cloud writes, subscriptions or settings switch. The checked-in device and simulator entitlements lack iCloud containers, CloudKit services and push. The development signing attempt below was rejected by Xcode. The share extension remains local.

## Transport and exposure

Use an opt-in custom zone in the user's private database. [CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5) can schedule sends, fetches and retries. Its delegate must supply local changes, reconcile results and persist serialized state separately per container, environment, account and library. Keep pending edits durable independently of engine state. Quota errors and delayed delivery must remain visible. Never promise immediate replication.

Allow only versioned saved receipt data, revisions and encrypted original assets initially. Use explicit transfer fields. Exclude credentials, local database and keys, reminders, temporary imports, inbox, diagnostics and backups. Encrypt before staging. Use opaque record IDs and keep filenames, merchant, totals, receipt dates and content digests inside encrypted data. Assume the service can observe account association, record types, IDs, zone, sizes, timing, changes and deletions. An observer may infer activity volume.

## Proposed recovery contract, pending review

- Generate an independent random 256-bit library key and a separate random 256-bit recovery secret. Require the user to save and confirm the recovery code outside Sliplet before first upload. Store only the wrapped library key remotely. Keep enrolled library keys local in device-only Keychain entries. Never reuse the SQLite key or backup password.
- A new device verifies the active account and selected library, obtains the wrapped key and asks for the code. Authenticate version, account scope, library, key generation, object kind and ID. Production must also bind revision and asset ownership. Validate decoded data and references before atomic import under the new local key. Fail closed without overwriting local data. A signed-in account alone cannot recover the payload.
- Lost code with an unlocked enrolled device requires explicit rekey and a new confirmed code. With neither, keep unreadable data intact. Offer independent manual archive restore into a separate library. Never silently initialize over a missing key.
- For a lost device, remove its account access first. Pause writes, rotate both secrets and re-encrypt into a new generation before resuming on explicitly enrolled devices. Reject old writers. Rotation cannot erase previously downloaded data. Durable generation checks, rollback protection and interrupted rotation recovery remain unresolved.
- On sign-out or account change stop transfers, discard late callbacks, isolate staged files, queues, key references and engine state. Keep local receipts available. Require explicit library selection and re-enrollment before transfer. Never seed another account automatically.

## Evidence and gates

PrivateSyncRecoveryTests exercises a memory-only zone with fictional fields and image bytes. A fresh reader uses the recovery secret and zone alone, then seals the result under a new device key. Wrong secrets, account, library, generation, substituted IDs and corrupted bytes fail. This tests cryptographic context binding only. It does not exercise actual account discovery, persistent enrollment, database import, revocation or network delivery.

Before real writes require independent recovery design review, stable account binding, a tested rotation and rollback policy, [CloudKit provisioning](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app), and a fresh-install drill from a seeded offline fixture through actual enrollment and local import without the source device. Live account and two-device validation require separate approval. Manual encrypted backups stay independent of sync and synced deletions.

## Development signing follow-up

The app's Debug device build accepts an explicit entitlements override. Default Debug, simulator, Release and extension signing stay local. The authorized attempt to provision iCloud.com.mobyyyc.RcpLens failed because Xcode reported the configured Personal Team does not support iCloud and Push Notifications. No container registration was confirmed. The normal signed Debug build succeeded afterwards and retained its app group. No device install or cloud data operation was performed.

After an eligible Apple Developer Program team is selected and authorized for this app and its app group, run the following in the project directory to repeat the development signing check. Verify the development container assignment in Xcode and the signed app entitlements before testing. Do not deploy a production schema.

```sh
xcodebuild -scheme Sliplet -configuration Debug -destination 'generic/platform=iOS' -allowProvisioningUpdates SLIPLET_APP_ENTITLEMENTS=Configuration/CloudDevelopment.entitlements build
```

OfflineReplicaTests now also exercises a fresh database with a separate local key. The simulated writer closes and the reader receives encrypted events, encrypted asset references, deletion markers, the encrypted linked snapshot and a wrapped library key. It supplies a separate recovery secret, checks the expected scope, imports and reopens without the source key. Wrong account, generation, confirmation and recovery secret are rejected. This does not verify online enrollment, keychain enrollment, generation rotation or server rollback on a fresh client.

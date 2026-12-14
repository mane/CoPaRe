# How CoPaRe 1.7 protects your data

The GitHub and Mac App Store editions use the same local storage and backup code. This inventory covers the 1.7 source tree. For transfer instructions, see [Back up and restore snippets](../README.md#back-up-and-restore-snippets).

## What goes where

| Data | Lifetime and location | Protection in 1.7 |
|---|---|---|
| Captured clipboard payloads | Current session in memory | AES-256-GCM with a random session key |
| Locked session | Memory until unlock, wipe or quit | AES-256-GCM with a key derived for this snapshot |
| Saved snippets | Local vault when persistence is enabled | AES-256-GCM with a key derived from a vault key in the macOS Keychain |
| Pending snippet changes and deletion markers | Local recovery file when persistence and unlock protection are enabled | AES-256-GCM with a key derived for pending changes |
| Encrypted snippet backup | File you choose, for as long as you keep it | AES-256-GCM with a fresh file key, protected by a password and optionally by a separate recovery key |
| Readable JSON export | File you choose, for as long as you keep it | Plaintext. Anyone with access can read the contents |

During ordinary use the app needs readable previews, tags and search terms in memory. It decrypts payloads when operations such as copying or exporting require them. Ordinary captures do not access the Keychain. CoPaRe uses SHA-256 digests to identify duplicate items. AES-GCM provides authentication of encrypted content.

Both editions use Apple CryptoKit for AES-GCM and HKDF, Security for Keychain access and random bytes, and LocalAuthentication for unlock prompts. The app links the Clibsodium library for Argon2id. CommonCrypto provides PBKDF2 for older backups.

The app's protection ends at the system clipboard and any copies held by other apps. A compromised Mac can expose data during use. Secure Wipe cannot remove exported files, system backups or copies held by a file provider.

## Local keys and upgrades

The [Keychain provider](../CoPaRe/KeychainKeyProvider.swift) creates random 256-bit keys with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` protection. Enabling **Require unlock to view history** adds a macOS user-presence requirement for the protected vault. A successful unlock lets CoPaRe reuse the authenticated context during the unlocked session. Locking invalidates that context and pauses capture.

The [v3 key derivation code](../CoPaRe/SnippetCheckpointStore.swift) uses HKDF-SHA-512 with a distinct versioned label for each purpose. Each encryption uses a fresh 96-bit AES-GCM nonce that also serves as the derivation salt. Each derived key is 256 bits. The locked session and the local recovery file can share a protected root key while using separate derived keys. The saved-snippet vault has its own Keychain service.

Before upgrading, create a portable encrypted backup in the version you might need to return to. Keep its password. A local vault requires the matching keys on the original Mac, and older versions cannot open a migrated v3 vault.

1. When you load an older vault, CoPaRe authenticates it with its existing key. It supports the original v1 vault and the HKDF-SHA-256 format from 1.6. A failed read does not create a replacement key.
2. CoPaRe schedules a save using the v3 Keychain service, which holds a separate vault key. The [vault writer](../CoPaRe/SnippetStore.swift) checks the previous vault again, encrypts the saved records, then authenticates and decodes the replacement before committing it. The authenticated data includes the version, algorithm, Keychain service and save timestamp.
3. CoPaRe writes the replacement to a private temporary file, synchronizes it and reads it back through the same file handle. If the read fails or the bytes differ, the old vault, its protection settings and any pending recovery file remain available.
4. An atomic rename commits the verified file. CoPaRe checks the destination again before retiring previous vault keys. If this last check fails, it keeps the old keys. Key cleanup can fail independently of a successful save.

The [local recovery file](../CoPaRe/SnippetCheckpointStore.swift) protects unsaved snippet edits and deletion markers. It excludes captured history. CoPaRe can also read earlier recovery files and merge them after an authenticated unlock. If you see a recovery warning, unlock the app and save or export a backup before quitting. **A portable backup recovery key cannot unlock this local file.**

## Portable encrypted backups

The [backup reader](../CoPaRe/EncryptedSnippetBackup.swift) checks format and cost parameters before key derivation. All three versions use AES-256-GCM. A restore keeps the source file intact. To upgrade a backup, restore it, check the snippets, then create a separate backup with 1.7.

| File version | Created by | Password processing | Key protection |
|---|---|---|---|
| v1 | 1.5 | Original UTF-8 bytes, followed by distinct NFC and NFD spellings when applicable | PBKDF2-HMAC-SHA-256 with a 32-byte salt. The reader accepts 600,000 to 2,000,000 iterations |
| v2 | 1.6 | NFC-normalized UTF-8 | Argon2id v1.3, 64 MiB, three passes, one lane, 16-byte salt |
| v3 | 1.7 | NFC-normalized UTF-8 | Argon2id v1.3, 128 MiB, three passes, one lane, 16-byte salt. The resulting key protects a separate random file key |

In v3, CoPaRe generates a 256-bit file key and wraps it with the password-derived key using AES-256-GCM. If you generate a recovery key, CoPaRe also wraps the same file key under a separate key derived with HKDF-SHA-512 from that secret, the file salt and a recovery-specific label. Each wrap and the snippet payload use separate random nonces and distinct authenticated data. The payload binds the header and both wrapped keys, including whether the optional recovery key exists. Removing or replacing either wrap invalidates the file.

The backup exposes its format, cost parameters, salt, encrypted lengths and whether recovery was enabled. Snippet titles, bodies, tags, dates and pin status are encrypted. The file contains neither the password nor the recovery secret. CoPaRe verifies the wrapped keys and encrypted payload before writing, then reads the file back and compares its bytes.

### Keeping credentials safe

- Choose a unique, long passphrase. Anyone with the file can attempt guesses offline. Argon2id increases the cost per guess. It cannot make a predictable password strong.
- The optional generator uses macOS randomness to choose 52 symbols from a 32-character alphabet, giving 260 random bits before key derivation. It displays 13 groups of four. **Keep the hyphens in a generated password.** Recovery key input accepts the same uppercase symbols with or without separators.
- Adding a recovery key gives the file a second independent way to open. Anyone holding either credential and the backup can read it. Store the recovery key separately. CoPaRe has no service that can retrieve lost credentials.
- Before discarding an earlier backup, try restoring the new file with the password you recorded. If you also saved a recovery key, test it separately. The automatic file check cannot detect a transcription mistake.
- Changing the password or recovery key on a new export leaves existing files accessible with their original credentials. Keep track of which credentials belong to which file.

### Limits

| Item | Limit |
|---|---|
| New backup password | At least 12 characters, at most 4,096 UTF-8 bytes before and after NFC normalization |
| Portable encrypted file | 14,000,000 bytes |
| Snippet data inside a backup or readable JSON export | 10,000,000 bytes |
| Local vault and pending-change file | 64,000,000 bytes each, including their encoded envelopes |

These are separate limits. A local vault can contain more data than fits in one portable backup.

## Verification

The [backup tests](../CoPaReTests/EncryptedSnippetBackupTests.swift) cover files created by 1.5.1 and 1.6.0, an independently generated v3 file, Unicode passwords, cost limits and tampering with either wrapped key. The [transfer tests](../CoPaReTests/EncryptedSnippetTransferTests.swift) check cancellation and failed restores. The [vault tests](../CoPaReTests/SnippetStoreTests.swift) and [pending-edit tests](../CoPaReTests/SnippetCheckpointStoreTests.swift) exercise local storage compatibility using isolated data.

## Post-quantum scope

The [NSA CNSA 2.0 FAQ](https://media.defense.gov/2022/Sep/07/2003071836/-1/-1/1/CSI_CNSA_2.0_FAQ_.PDF) describes AES-256 and ML-DSA-87 among the choices for US National Security Systems. CoPaRe uses AES-256 for local data. The [GitHub updater](../scripts/update-signatures/README.md) adds ML-DSA-87 for future ZIP updates. Local backups have no remote peer or public-key exchange. Their confidentiality still depends on the password and any recovery secret.

The use of individual algorithms does not establish post-quantum protection for the full application or certification under any government security profile. The [validation report](VALIDATION_1.7.0.md) distinguishes local tests from release checks.

# Vendored code

## Pinned versions

| What | Version | Where it comes from |
|---|---|---|
| GRDB | 7.12.1 (commit `ba709ef3c4976c5bde0eea7e997d6a7e31ac1c8d`) | [groue/GRDB.swift](https://github.com/groue/GRDB.swift), copied into `GRDB.swift/` |
| SQLCipher | 4.22.0 community (commit `356aa093b6b29a66b015f6adb11cf08663504a48`) | [sqlcipher/SQLCipher.swift](https://github.com/sqlcipher/SQLCipher.swift), downloaded by Swift Package Manager |

SQLCipher is a prebuilt framework published by its makers. Its package file lists the download's checksum, and Swift Package Manager refuses a file that doesn't match. The download happens when building, never in the app.

## Checked in M0 (2026-12-19)

- `PRAGMA cipher_version` returns `4.22.0 community`, on SQLite 3.55.0, using Apple's CommonCrypto.
- **FTS5 is available.** `PRAGMA compile_options` lists `ENABLE_FTS5`, and a RosterKit test creates and searches an FTS5 table.
- `TEMP_STORE=2`: temporary tables and sorts stay in memory, so they aren't written to disk unencrypted.
- The system `libsqlite3` isn't linked.

## What was changed in GRDB

`GRDB.swift/` has only `Package.swift`, `LICENSE`, `GRDB/` and `Sources/GRDBSQLCipher/`. The tests, documentation and Xcode projects are left out.

Only `Package.swift` was edited:
1. The steps in its "GRDB+SQLCipher" comments were followed.
2. SQLCipher is pinned with `exact: "4.22.0"` instead of `from: "4.11.0"`.
3. The `GRDBTests` target was removed, because `Tests/` isn't here.

Don't change anything else in `GRDB.swift/`.

## Updating

Ask Drew first. Then:
1. Clone the new GRDB release tag somewhere outside this repo, and note its commit.
2. Replace `Package.swift`, `LICENSE`, `GRDB/` and `Sources/GRDBSQLCipher/` with the new copies.
3. Make the three `Package.swift` edits above. To move SQLCipher, change its `exact:` version.
4. Run `scripts/test.sh`, `scripts/build.sh` and `scripts/check-entitlements.sh`.
5. Check the release notes for changes to the file format. Try the new version on a copy of a backup before it opens the real database.
6. Update this file and commit `Packages/RosterKit/Package.resolved`.

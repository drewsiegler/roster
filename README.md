# Roster

Roster is my personal CRM for community organizing. It's a Mac app that works like a spreadsheet of people, orgs, campaigns, events, places and issues, where any row can link to any other. It runs on one Mac for one person, with no accounts, no sync and no server.

I built it for my own organizing, so it isn't a shared tool, and I'm not taking contributions or offering support. You're welcome to read the code, fork it and build a copy of your own.

## What it does

- **Tables you edit in place**, with sorting, filters, tags and columns of your own.
- **Links between records** that read correctly from either side ("member of" from a person, "members" from the org).
- **A log of interactions and follow-ups**, plus lists of what's due and who's going cold.
- **Engagement ladders** for people and orgs, including an adversarial ladder for orgs.
- **Stances on issues**, with their history, and a Spectrum view that sorts everyone on an issue from active ally to active opponent.
- **Merging duplicates** when the same person comes in from several lists. Only you start a merge; nothing is ever merged automatically.
- **Importing** spreadsheets (CSV) and contact cards (vCard), and **exporting** both, or everything as JSON.
- **Logging an email** you saved as a file. Roster fills in the date, the subject and the people it knows, and never reads the message.
- **Links to your Obsidian notes**, which open in Obsidian. Roster only reads the names of the notes, and never changes them.
- **Encrypted backups**, made every time it locks if anything changed.

## Your data stays on your Mac

Roster holds information about real people, so privacy is built into how it works:

- **Encrypted at rest.** The database is SQLCipher (AES-256), and every backup is an encrypted copy.
- **Touch ID to unlock.** A random key lives in the Mac's Keychain, behind Touch ID or your Mac password, and never syncs to iCloud. A recovery key, shown once during setup, is the only way back in if the Keychain is lost.
- **No network access at all.** The app has no network entitlement, and a script checks every build to make sure it stays that way.
- **It locks itself** after 5 minutes idle (you can change that), and whenever the screen locks or the Mac sleeps.
- **Hidden from screen sharing.** Its windows show up blank in screen shares, recordings and screenshots.
- **Nothing leaks through macOS.** No Spotlight, no Handoff, no widgets, no analytics, and no logs with your data in them.

The full security model, including what it doesn't protect against, is in [docs/SPEC.md](docs/SPEC.md#3-security-and-privacy-model). Encryption can only do so much, though. As the spec puts it, the safest note is the one that was never written.

## Status

This is version 1.0, and it does everything I planned for it. The milestone checklist is in [docs/SPEC.md](docs/SPEC.md#9-milestones). There won't be an iPhone app or syncing.

## Building it

You'll need:

- macOS 26 or later
- Xcode 26 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- An Apple Development team to sign with. Roster keeps its key in the data-protection Keychain, which needs real signing, so "Sign to Run Locally" won't work.

Before the first build, open `project.yml` and:

1. Set `DEVELOPMENT_TEAM` to your own team ID.
2. Replace `io.github.drewsiegler` in the bundle IDs with your own prefix.

Then:

```bash
scripts/build.sh                 # Debug build
scripts/test.sh                  # all the tests
scripts/check-entitlements.sh    # checks that the sandbox is on and there's no network access
scripts/install.sh               # Release build, copied to /Applications
```

The scripts put build output in `~/Library/Developer/Roster`, outside the repo. The Debug build keeps its data apart from the real app, and its Debug menu can generate 10,000 made-up records, so you can try everything without putting real people in.

## License

Copyright © 2026 Drew Siegler. Licensed under the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

If you distribute a modified version, or run one as a service other people use over a network, you have to publish your source under this same license. It comes with no warranty, as the license spells out.

Roster includes [GRDB](https://github.com/groue/GRDB.swift) by Gwendal Roué, under the MIT license (`Vendor/GRDB.swift/LICENSE`), and builds with [SQLCipher](https://github.com/sqlcipher/SQLCipher.swift) Community Edition by Zetetic, under a BSD-style license. [Vendor/README.md](Vendor/README.md) lists the versions.

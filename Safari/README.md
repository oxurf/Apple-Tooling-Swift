# safari-utils

Backs up Safari's tab groups. `backup` copies the database that holds them, `SafariTabs.db`, to a folder, by default in
iCloud Drive. It only writes if something changed, so you can run it as often as you like.

Safari's data is never changed. The tool does not use the network; if the folder is in iCloud Drive, macOS uploads it.

## Install

```sh
./install.sh Safari     # from the repository root
```

It goes into `~/.local/bin`. See [Install](../README.md#install) for requirements, other locations and completion in
zsh. During development, run it from this folder with `swift run safari-utils`.

The former name, `safari-tabs-backup`, is installed too. It runs `safari-utils backup` and takes the same options.

## Where the data is

| What | Option | Default |
| --- | --- | --- |
| Safari's database | `--db` | `~/Library/Containers/com.apple.Safari/Data/Library/Safari/SafariTabs.db` |
| The backup | `--backup-dir` | `~/Library/Mobile Documents/com~apple~CloudDocs/SafariTabGroupsBackups` |
| Local copy and hash | `--snapshot-dir` | `~/Library/Caches/safaritabsbackup` |
| Logs | `--log-dir` | `~/Library/Logs` |

macOS protects this data: if you get `Operation not permitted`, give your terminal
[Full Disk Access](../README.md#full-disk-access).

## Quick start

```sh
safari-utils backup                                       # back up if anything changed
safari-utils backup --backup-dir ~/Backups/SafariTabs     # to another folder
safari-utils backup --force                               # even if nothing changed
tail ~/Library/Logs/safaritabsbackup.log                  # what happened?
```

## Command-line reference

`safari-utils backup --help` shows the same. What the tools have in common is in
[Conventions](../README.md#conventions).

| Option | Meaning |
| --- | --- |
| `--db <path>` | Safari's database. `--database` works too. |
| `--backup-dir <dir>` | Where the backup goes. |
| `--snapshot-dir <dir>` | Where the local copy and the hash of the last backup go. |
| `--log-dir <dir>` | Where `safaritabsbackup.log` and `safaritabsbackup.err` go. |
| `--force` | Back up even if nothing changed. |

Folders are created if needed.

## Backup

1. **Copy.** The database is opened read-only and copied with SQLite's backup function, so the copy is consistent even
   while Safari is open. If it is locked, the tool tries again every 0.1 seconds.
2. **Compare.** A hash of the copy is compared with that of the last backup. The first 100 bytes are left out, because
   they hold counters that change even if no tab does.
3. **Stop if nothing changed.** The run ends with `No changes since last backup` if the hash is the same, the last backup
   went to the same folder, and it is still there.
4. **Sync.** Otherwise `rsync` updates the backup in place, writing only what differs.
5. **Remember.** The hash and the folder are saved in `content.sha` only after that worked, so a failed backup is tried
   again next time.

Progress goes to stdout and to `safaritabsbackup.log`, and errors to stderr and `safaritabsbackup.err`. Times are local.
A log of more than 1000 lines is cut to the last 500.

To run it regularly, let `launchd` start `~/.local/bin/safari-utils` with the argument `backup`, using the full path.

## Privacy

- **Read-only.** Safari's database is opened read-only.
- **Local.** The tool does not use the network, but a backup folder in iCloud Drive is uploaded by macOS.
- **Sensitive output.** The backup and the local copy contain the titles and addresses of your tabs. Store them
  accordingly.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `database not found: … (missing Full Disk Access?)` | Check `--db`, and give your terminal [Full Disk Access](../README.md#full-disk-access). A scheduled job needs it for the program it starts. |
| `could not launch rsync` / `rsync failed (exit code N)` | `/usr/bin/rsync` is missing or the backup directory isn't writable. The `rsync:` lines in the log show the details. |
| `unable to write log …` | `--log-dir` isn't writable. Pick another directory. |
| `No changes since last backup` | Normal: nothing in the tabs database changed since the last successful sync. |
| No new backup, and nothing in the log | The scheduled job does not start the tool. Look at its own error output, for example with `launchctl print gui/$(id -u)/<label>`, and check that it runs a file that exists. |

## Internals

```
Safari/
├── Sources/
│   ├── CSQLite/                  makes sqlite3 available to Swift
│   └── SafariUtils/
│       ├── SafariUtils.swift     entry point and options
│       └── Backup.swift          copy, hash, rsync and logs
└── Tests/SafariUtilsTests/       tests on a database made for the purpose
```

`rsync` must be at `/usr/bin/rsync`, where macOS has it. Run the tests with `swift test`.

## Known limitations

- **One copy, no history.** Each backup replaces the previous one.
- **A database, not a list.** The tabs are not exported in a readable form.
- **Safari's files are private to Apple** and can move in a future version of macOS. Then pass `--db`.

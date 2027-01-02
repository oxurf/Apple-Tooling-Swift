# Apple Tooling (Swift)

Standalone Swift Package Manager command-line tools for exporting, searching or
backing up Apple app data. Each executable has its own package manifest and can
be built, installed, archived, and released independently.

| Tool | Package | What it does |
| --- | --- | --- |
| `whatsapp-utils` | [WhatsApp](./WhatsApp/README.md) | Lists and exports WhatsApp chats; message statistics, topics and LLM analysis. |
| `messages-utils` | [Messages](./Messages/README.md) | Lists and exports Messages conversations; message statistics, topics and LLM analysis. |
| `safari-tabs-backup` | [Safari](./Safari) | Incremental backup of Safari's tabs database. |
| `voice-memos-utils` | [VoiceMemos](./VoiceMemos/README.md) | Finds Voice Memos by date and title; start-time statistics and histogram. |
| `mail-utils` | [Mail](./Mail/README.md) | Lists and exports Mail conversations as Markdown or HTML; email statistics, topics and LLM analysis. |
| `pdf-utils` | [PdfUtils](./PdfUtils/README.md) | Topics and LLM analysis for the PDFs in a folder, with OCR for scans. |

`Shared/AnalysisKit` is the shared local Swift package for conversation context, provider selection,
anonymisation and LLM adapters. `whatsapp-utils`, `messages-utils`, `mail-utils` and `pdf-utils` use it for
their `analyse` commands, with OpenAI or Anthropic (`--provider`). All four mask the question as well as the transcript, and accept `--subject`,
`--subjects-file`, `--redact` and `--keep` to control pseudonyms and `--dry-run` to see what would be sent.
A selection is sent whole if it fits in the model's input limit, and is split otherwise; `--max-input-tokens`
and `--no-chunking` control that.

## Requirements

- macOS
- Swift 5.9 or newer (the Voice Memos package needs the Swift 6.0 toolchain, Xcode 16 or later)
- Full Disk Access for the terminal or process reading the app databases
- `rsync` for incremental Safari snapshot synchronization

## Install

`install.sh` in the repository root builds every package in release mode and installs
the executables into `~/.local/bin`: `whatsapp-utils`, `messages-utils`,
`safari-tabs-backup`, `voice-memos-utils`, `mail-utils` and `pdf-utils`.

```sh
./install.sh                  # build everything and copy the binaries to ~/.local/bin
./install.sh Mail VoiceMemos  # only these packages
./install.sh --link           # symlink to the .build folders instead of copying
./install.sh --uninstall      # remove the binaries again
```

| Option | Meaning |
| --- | --- |
| `--bin-dir DIR` | Install into `DIR` instead of `~/.local/bin`. The `INSTALL_BIN_DIR` environment variable does the same. |
| `--copy` | Copy the binaries (default). They keep working if you delete `.build`. |
| `--link` | Symlink to each package's `.build` folder, so a rebuild is picked up immediately. The links break if `.build` is deleted. |
| `--no-build` | Install what is already built; don't run `swift build`. |
| `--uninstall` | Remove the executables from the bin directory. |
| `--color WHEN` | `auto` (default: colour only on a terminal), `always` or `never`. |
| `--no-color` | Same as `--color never`. The [`NO_COLOR`](https://no-color.org) environment variable is honoured too. |
| `-h`, `--help` | Show the built-in help. |

Illustrative output (build times will differ):

```
Installing into ~/.local/bin (copies)

▸ Mail (mail-utils)
  swift build -c release
  ✔ built    in 41s
  ✔ copied   ~/.local/bin/mail-utils

▸ Messages (messages-utils)
  swift build -c release
  ✔ built    in 12s
  ✔ copied   ~/.local/bin/messages-utils

...

Summary
  ✔ Mail
  ✔ Messages
  ✔ Safari
  ✔ VoiceMemos
  ✔ WhatsApp

✔ Done: installed 5 executable(s) into ~/.local/bin.
```

Things worth knowing:

- **`~/.local/bin` is not on the macOS default `PATH`.** If it isn't on yours, the script says
  so and prints the `export PATH=...` line to add to `~/.zshrc`. It also warns when another copy
  of a tool earlier on your `PATH` would shadow the one it just installed (for example an older
  one in `/usr/local/bin`); `hash -r` clears your shell's cached lookup.
- **Other locations.** `./install.sh --bin-dir /usr/local/bin` works too, but may need `sudo`.
- **Tools are discovered, not listed.** The script processes every folder that contains a
  `Package.swift` and installs the products declared there as `.executable(name: "...")`, so a
  new tool is picked up automatically. Keep that declaration on one line.
- **Copies are replaced atomically** (written to a temporary file, then renamed). Overwriting a
  signed binary in place can get it killed on Apple silicon, and the rename also replaces a symlink
  left by an earlier `--link` run instead of writing through it.
- **Failures don't stop the run.** A package that fails to build is reported at the end and the
  exit status is 1; the other packages are still installed.
- **Colour** is used for headings, status symbols and warnings, and only when the output goes to a
  terminal. Piped or redirected output is plain text.

## WhatsApp utils

Exports WhatsApp chats to one UTF-8 text file per chat. If no database path is
given, the executable checks the standard WhatsApp Desktop locations and then
`./ChatStorage.sqlite`. It can also count messages per sender per day, week and
month (`stats`), extract the most-discussed topics of a chat (`topics`) and list chats
(`list`).

More in its [README.md](./WhatsApp/README.md).

## Messages utils

Exports macOS Messages conversations from `chat.db`, merging threads with the
same identifier. If no database path is given, the executable checks
`~/Library/Messages/chat.db` and then `./chat.db`. It accepts exactly the same
subcommands as `whatsapp-utils`: `export` (default), `list`, `stats` and `topics`.

More in its [README.md](./Messages/README.md).

## Safari tabs backup

Creates a consistent SQLite snapshot of Safari's tabs database, compares its
content (excluding volatile SQLite header counters) with the last successful
snapshot, and uses `rsync` to incrementally synchronize changed snapshots.
Defaults match the original script's locations under `~/Library`.

```sh
cd Safari
swift build -c release
.build/release/safari-tabs-backup --help
.build/release/safari-tabs-backup
```

Use `--database`, `--backup-dir`, `--snapshot-dir`, and `--log-dir` to override
the default paths. Each package is versioned independently in its own
`Package.swift`; release only the package you intend to distribute.

## Voice Memos utils

A small macOS command-line tool, `voice-memos-utils`, that finds Voice Memos
recordings by **date**, **date range** and a **boolean search over the title**,
and prints the paths of the matching audio files, one per line, which makes it
easy to script.

```console
$ voice-memos-utils --from 2026-10-01 --search 'meeting and (budget or roadmap)'
/Users/me/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/20261003 091500-A1B2C3D4.m4a
/Users/me/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/20261017 140200-E5F6A7B8.m4a
```

Add `--describe` to see each recording's description (the title you see, and can
edit, in Voice Memos) before its path:

```console
$ voice-memos-utils --from 2026-10-01 --search 'meeting and (budget or roadmap)' --describe
Description: Q4 budget meeting
Path: /Users/me/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/20261003 091500-A1B2C3D4.m4a

Description: Roadmap meeting
Path: /Users/me/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/20261017 140200-E5F6A7B8.m4a
```

Add `--stats` to find out at what time of day the matching recordings were
started (earliest, mean, P75, P95 and latest), and `--histogram` to plot all
start times as a text histogram:

```console
$ voice-memos-utils --search 'meeting' --stats --histogram --bin-minutes 60
Recordings:  137
Day starts:  00:00 (CET)

earliest     06:42
mean         13:17
P75          17:05
P95          21:48
latest       23:12

Start times, 60-minute bins (n=137)
06:00   3 | ███
07:00   9 | █████████████
08:00  26 | ████████████████████████████████████████
...
```

If you record around midnight, add `--day-start 04:00` (or another quiet hour)
so that late-evening and after-midnight recordings are not averaged into a
meaningless midday.

More in its [README.md](./VoiceMemos/README.md).

## Mail utils

A small macOS command-line tool, `mail-utils`, to slice and dice Mail
conversations for easy exporting to Markdown or HTML. `list` previews the
threads that would be exported, and `export` writes one file per thread. `stats`
counts emails per sender per day, week and month, and `topics` extracts the
most-discussed topics with a given address.

```console
# Statistics and topics
mail-utils stats --party alice@example.com
mail-utils topics --party alice@example.com

# Which threads exist?
mail-utils list --party alice@example.com --sort last

# Every thread you exchanged with alice@example.com in 2024
mail-utils export --party alice@example.com --from 2024-01-01 --to 2024-12-31 -o ~/Desktop/mail-2024

# Threads involving both addresses
mail-utils export --party alice@example.com --party bob@example.org
```

More in its [README.md](./Mail/README.md).

## PDF utils

`pdf-utils` works on every PDF under a folder, reading scanned pages with on-device OCR.
`topics` lists the most-discussed nouns and `analyse` asks an LLM a question about the text.

```console
pdf-utils topics --path ~/Documents/contracts
pdf-utils analyse --path ~/Documents/contracts -q 'When does each agreement end?'
```

More in its [README.md](./PdfUtils/README.md).

## Development

`scripts/ci.sh` builds and tests every package, one package per top-level folder:

```sh
scripts/ci.sh                    # build (release) and test every package
scripts/ci.sh test VoiceMemos    # only run the tests of one package
scripts/ci.sh build Mail Safari  # only build these two
```

It keeps going after a failure and prints a summary at the end, so one broken package doesn't
hide the others. The GitHub Actions workflow in `.github/workflows/swift.yml` builds every
package in release mode on macOS; running the tests in CI is currently commented out.

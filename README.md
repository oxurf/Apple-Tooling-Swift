# Apple Tooling (Swift)

Command-line tools for macOS that list, export, search, analyse and back up the data of Apple apps and WhatsApp.
They only read that data and never change it.

| Tool | What it does |
| --- | --- |
| [`whatsapp-utils`](./WhatsApp/README.md) | WhatsApp chats and their media |
| [`messages-utils`](./Messages/README.md) | Messages conversations (iMessage and SMS) |
| [`mail-utils`](./Mail/README.md) | Mail threads, as Markdown or HTML |
| [`pdf-utils`](./PdfUtils/README.md) | The text of PDFs, with OCR for scans |
| [`voice-memos-utils`](./VoiceMemos/README.md) | Voice Memos recordings, by date and title |
| [`safari-utils`](./Safari/README.md) | Backup of Safari's tab groups |

## Commands

| | whatsapp | messages | mail | pdf | voice-memos | safari |
| --- | :-: | :-: | :-: | :-: | :-: | :-: |
| `list`: what is there | ✓ | ✓ | ✓ | | ✓ (default) | |
| `export`: write it to files | ✓ | ✓ | ✓ | | | |
| [`stats`](./docs/reports.md#stats): counts per sender, day, week and month | ✓ | ✓ | ✓ | | time of day | |
| [`topics`](./docs/reports.md#topics): most-discussed nouns, on-device | ✓ | ✓ | ✓ | ✓ | | |
| [`analyse`](./docs/analyse.md): ask an LLM a question | ✓ | ✓ | ✓ | ✓ | | |
| `backup`: copy it if it changed | | | | | | ✓ |

```sh
whatsapp-utils list                                              # which chats are there?
messages-utils export --party '+39 333 123 4567' --from 2026-01-01
mail-utils stats --party ana@example.com --date 2026-03-02
pdf-utils topics ~/Documents/contracts
voice-memos-utils --search 'meeting and (budget or roadmap)'
mail-utils analyse --party ana@example.com -q 'What deadlines did we agree on?'
```

Only `analyse` uses the network. It sends the selected text to OpenAI or Anthropic, with names masked where
possible; `--dry-run` shows what would be sent. See [Asking an LLM](./docs/analyse.md).

## Install

You need macOS 13 or later and Swift 5.9 or later (Xcode or the Command Line Tools). The tests of `VoiceMemos` need
Swift 6.0 (Xcode 16).

```sh
./install.sh                  # build everything and copy the tools to ~/.local/bin
./install.sh Mail VoiceMemos  # only these packages
./install.sh --link           # link to the .build folders instead, so that a rebuild is picked up
./install.sh --uninstall      # remove the tools again
```

`./install.sh --help` lists the other options, such as `--bin-dir`.

- `~/.local/bin` is not on macOS's default `PATH`. The script tells you if it is missing, with the line to add to
  `~/.zshrc`. It also warns if another copy of a tool comes first on your `PATH`.
- If a package fails to build, the others are still installed, and the script exits with status 1.

### Full Disk Access

macOS protects the data these tools read. Allow your terminal app under **System Settings > Privacy & Security >
Full Disk Access**, then restart it. Without this you get `Operation not permitted`, or a database that is "not
found". A scheduler such as `launchd` needs the permission for the program it starts. `pdf-utils` only needs it for
PDFs in protected folders.

### Completion in zsh

Every tool can complete its commands and options when you press Tab:

```zsh
mkdir -p ~/.zfunc
for tool in whatsapp messages mail pdf voice-memos safari; do
    $tool-utils --generate-completion-script zsh > ~/.zfunc/_$tool-utils
done
```

Add this to `~/.zshrc`, before any other line that runs `compinit`, and open a new terminal:

```zsh
fpath=(~/.zfunc $fpath)
autoload -Uz compinit && compinit
```

`bash` and `fish` work too, in place of `zsh` in the first command. Run it again after an update.

## Conventions

What you learn in one tool works in the others.

**Options**

| Option | Meaning |
| --- | --- |
| `--db <path>` | Another database file than the default one. Mail has `--mail-directory`, because its data is a folder. |
| `--party <who>` | Only this chat (name, number or ID), or only threads with this address. |
| `--from <date>`, `--to <date>` | Only this period. Both ends are included. |
| `--date <day>` | Only this day. |
| `--utc` | UTC instead of local time, for the dates you give and for the output. |
| `--me <label>` | How your own messages are labelled. |
| `-o`, `--output <dir>` | `export`: where to write. The default is `<app>-export` in the current folder. |
| `--newest-first` | `export`: reverse the order. The default is oldest first. |
| `--format`, `--sort` | `list`: see below. |
| `-n`, `--limit <n>` | `topics`: how many. |
| `-q`, `--question <text>` | `analyse`: the question. |
| `--version`, `-h`, `--help` | Work on every tool and every command. |

Dates are `YYYY-MM-DD`, `"YYYY-MM-DD HH:MM"` or ISO 8601 such as `2026-03-02T09:15:00Z`. A day given to `--to`
includes the whole day. When you select by date, items without a date are left out.

**`list`** prints a `table`, or `tsv` or `json` for scripts. `voice-memos-utils` prints bare `paths` by default, and
lists recordings oldest first. The others put the latest activity first; `--sort` takes `last`, `first`, `count` or
`title`. They share these JSON keys and TSV columns:

| Key | Meaning |
| --- | --- |
| `id` | Identifier of the chat or thread |
| `title` | Chat name or subject |
| `count` | Messages or emails |
| `first`, `last` | Oldest and latest, in ISO 8601 |

**Output.** Results go to stdout. Progress, warnings and errors go to stderr, so `… list --format json | jq` works.

**Exit status**

| Status | Meaning |
| --- | --- |
| 0 | Success. Finding nothing counts: a message goes to stderr, and JSON output is `[]`. |
| 1 | Something failed, such as a missing database. |
| 64 | The command was not understood. |

## Coming from an earlier version

Version 1.0.0 made the tools consistent. These old forms still work:

| Before | Now |
| --- | --- |
| `whatsapp-utils --party Ana`, `messages-utils --party …` | `whatsapp-utils export --party Ana` |
| `voice-memos-utils --stats`, `--histogram` | `voice-memos-utils stats`, `stats --histogram --no-summary` |
| `safari-tabs-backup --database …` | `safari-utils backup --db …` |
| `mail-utils list --sort subject`, `… list --sort name` | `--sort title` |
| `pdf-utils topics --path …` | `pdf-utils topics …` |

These changed, so check your scripts:

- `whatsapp-utils` and `messages-utils` without arguments print help. They used to export everything.
- Chats are exported oldest first. Use `--newest-first` for the former order.
- The default export folders are `whatsapp-export` and `messages-export`, with a hyphen.
- `mail-utils` uses local time everywhere. `export` and `list` always used UTC, so exported file names can differ;
  `--utc` gives the former names.
- `list` has the JSON keys above instead of `name`, `subject`, `messages`, `emails` and `conversationId`. TSV has a
  header line, and the columns are in a new order. `mail-utils list` sorts by latest activity.
- `analyse` takes the question only with `-q`.
- Giving `--party` twice to `whatsapp-utils` or `messages-utils` is an error. The last one used to win.
- `messages-utils` calls a chat with one person `individual`, as `whatsapp-utils` does.

## Development

Each tool is a Swift package in its own folder. They share three local packages:

| Package | Contents |
| --- | --- |
| [`Shared/CLIKit`](./Shared/CLIKit/README.md) | The conventions above: date options, `list` formats, `stats` and `topics` reports, version |
| [`Shared/ChatKit`](./Shared/ChatKit/README.md) | The commands `whatsapp-utils` and `messages-utils` have in common |
| [`Shared/AnalysisKit`](./Shared/AnalysisKit/README.md) | `analyse`: masking, providers, splitting |

```sh
scripts/ci.sh                         # build (release) and test every package
scripts/ci.sh test                    # only test
scripts/ci.sh test VoiceMemos         # only one package
scripts/ci.sh test Shared/AnalysisKit
```

The script keeps going after a failure and sums up at the end. GitHub Actions runs it for every package
(`.github/workflows/swift.yml`). If you installed with `--link`, a release build replaces the tools you use.

All tools have the same version number, `Tool.version` in `CLIKit`.

To add a tool, create a folder with a `Package.swift` that declares `.executable(name: "…")` on one line.
`install.sh` and `scripts/ci.sh` find it by themselves; add it to the workflow and to this README.

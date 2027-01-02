# whatsapp-utils

Lists, exports and analyses the chats of WhatsApp for Mac:

- `list` shows which chats there are
- `export` writes each chat to a text file, and can copy its photos and other media
- `stats` counts messages per sender, day, week and month
- `topics` finds the most-discussed topics, on your Mac
- `analyse` asks an LLM a question about the messages

Your WhatsApp data is never changed. Only `analyse` sends anything over the network.

## Install

```sh
./install.sh WhatsApp     # from the repository root
```

It goes into `~/.local/bin`. See [Install](../README.md#install) for requirements, other locations and completion in
zsh. During development, run it from this folder with `swift run whatsapp-utils`.

## Where the data is

Without `--db`, the first of these is used:

1. `~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite`
2. `~/Library/Group Containers/group.net.whatsapp.WhatsApp/ChatStorage.sqlite`
3. `./ChatStorage.sqlite`, in the current folder

Any other `ChatStorage.sqlite` with the same structure works too, such as one extracted from a backup. Photos and other
media are next to the database, in `Message/Media/`.

macOS protects this data: if you get `Operation not permitted`, give your terminal
[Full Disk Access](../README.md#full-disk-access).

## Quick start

```sh
whatsapp-utils list                                     # which chats are there?
whatsapp-utils export                                   # every chat, into ./whatsapp-export
whatsapp-utils export --party "Ana" --from 2026-01-01   # one chat, this year
whatsapp-utils export --party "Family" --media images   # with its photos
whatsapp-utils stats --party "Ana"                      # who writes how much, and when?
whatsapp-utils topics --party "Ana" -n 20               # what do we talk about?
```

## Command-line reference

Every command has `--help`. What the options have in common with the other tools, such as how to write dates, is in
[Conventions](../README.md#conventions).

| Option, for every command | Meaning |
| --- | --- |
| `--db <path>` | Path to `ChatStorage.sqlite`. Found automatically if omitted. |
| `--include-status` | Include status and broadcast chats. |
| `--party <name>` | Only one chat. See [Choosing a chat](#choosing-a-chat-with---party). |
| `--from <date>`, `--to <date>`, `--date <day>` | Only messages in this period. |
| `--utc` | UTC instead of local time. |
| `--me <label>` | Label for your own messages (default `Me`). |

| Option | Command | Meaning |
| --- | --- | --- |
| `--format <format>` | `list` | `table` (default), `tsv` or `json`. |
| `--sort <sort>` | `list` | `last` (default), `first`, `count` or `title`. |
| `-o`, `--output <dir>` | `export` | Output folder (default `whatsapp-export`). |
| `--newest-first` | `export` | Newest first. The default is oldest first. |
| `--media <kind>` | `export` | Copy media: `images` or `all`. See [Media](#media---media). |
| `--media-root <dir>` | `export` | Folder that contains `Media/`. Needs `--media`. |
| `-n`, `--limit <n>` | `topics` | Number of topics (default 15). |
| `--lang <code>` | `topics` | Language, such as `it` (default: detected). |
| `--ignore <words>` | `topics` | Nouns to skip, separated by commas. Repeatable. |
| `-q`, `--question <text>` | `analyse` | The question. Required. All other options are in [Asking an LLM](../docs/analyse.md#options). |

## Choosing a chat with `--party`

`--party NAME` always resolves to **exactly one** chat:

1. Matching ignores case, accents and width differences (`ana lopez` matches `Ana López`).
2. A chat matches if `NAME` equals (or, in the fallback step, is contained in) its **title**, its
   **JID** (e.g. `34600111222@s.whatsapp.net`, or a group's `120363...@g.us`) or the **phone
   number** part of the JID. Phone numbers can be typed with spaces, `+`, dashes or parentheses:
   `"+34 600 11 22 33"` works.
3. An **exact** match wins. If there is none, a **partial** match is accepted only if it is unique.
4. If several chats match, the tool lists them (with their JIDs) and asks you to be more specific:

   ```
   Error: 'Ana' matches 2 chats:
     - Ana López  [34600111222@s.whatsapp.net]
     - Ana Ruiz  [34600333444@s.whatsapp.net]
   Use a longer name, the phone number, or the full JID to pick one.
   ```

Two chats with the same title can always be told apart by JID or phone number. To work on several chats, run the
command once for each.

## List

```sh
whatsapp-utils list
whatsapp-utils list --from 2026-01-01 --sort count
whatsapp-utils list --format json
```

```
MESSAGES  FIRST       LAST        CHAT
       6  2026-02-01  2026-02-06  Family
       8  2026-01-02  2026-01-09  Ana López
```

Chats without messages in the period are left out. TSV and JSON also have the `id`, which you can pass to `--party`,
and the `type`: `individual`, `group` and so on.

## Export

Writes one UTF-8 text file per chat:

```sh
whatsapp-utils export
whatsapp-utils export --db ~/ChatStorage.sqlite -o ~/Desktop/chats --utc
whatsapp-utils export --party "Family" --newest-first
```

```
   1234 msgs  Ana López [34600111222].txt
    876 msgs  Family [120363111].txt

Exported 2110 message(s) in 2 chat(s) to /Users/you/whatsapp-export
```

### File naming

`<chat title> [<JID user part>].txt`. Characters illegal in filenames are replaced with `_`,
names are capped in length, and a numeric suffix (`(2)`, `(3)`, ...) resolves any collision.
With `--media`, the copied files go into a sibling folder with the same name plus `_media`.

### Transcript format

```
Chat:      Ana López
JID:       34600111222@s.whatsapp.net
Type:      individual
Messages:  1234
Range:     2025-01-03 09:12:44 -> 2026-11-08 08:01:10 (CET)
Order:     oldest first
Exported:  2026-11-08 12:00:00
========================================================================

--- 2025-01-03 ---
[2025-01-03 09:12:44] Me: Hello!
[2025-01-03 09:13:02] Ana López: Hi, how are you?
[2025-01-03 09:13:40] Me: [Image: 1.2 MB] Look at this (file: Media/...jpg) *
[2025-01-03 09:14:00] [System message] Messages and calls are end-to-end encrypted.

--- 2025-01-04 ---
[2025-01-04 08:02:11] Ana López: Good morning!
```

- Messages are listed oldest first; `--newest-first` reverses this.
- A date separator is written whenever the day changes.
- A trailing ` *` marks a **starred** message.
- Multi-line messages are indented under their first line.
- System events (group changes, notices) are written without a sender, prefixed by their type label.
- Media is shown as a placeholder with details, followed by any caption and the local file path.
  Without `--media` that path is WhatsApp's own relative path (`Media/...`); with `--media` it is
  the path of the copy next to the transcript (see [Media](#media---media)).

Media type labels: Image, Video (with duration), Audio (with duration), Contact (with name),
Location (as a Google Maps link), Document, Link, GIF, Sticker, Deleted message, System message,
System/group event. Unknown types appear as `[Type N]`.

Sender names are resolved in this order: the saved contact / partner name, the message's push
name (the name the person set for themselves), the profile push-name table, and finally the phone
number (`+34...`). Your own messages are labelled `Me`, or whatever you pass to `--me`.

## Media (`--media`)

By default the transcript only mentions where WhatsApp keeps a media file. With `--media` the tool
also **copies** those files out of WhatsApp's container, so the export is self-contained.

```bash
whatsapp-utils export --party "Family" --media images            # photos only
whatsapp-utils export --media all -o ~/Desktop/chats      # everything, every chat
whatsapp-utils export --db ~/backup/ChatStorage.sqlite --media images --media-root ~/backup/Message
```

### What is copied

| Mode | Message types copied |
| --- | --- |
| `--media images` | Image |
| `--media all` | Image, Video, Audio, Document, GIF, Sticker |

Contacts, locations, links and system events have no file, so they are never copied. Each file is
copied once per message that references it.

### Where the files are found

WhatsApp stores a relative path for every media item, such as
`Media/14933668405282@lid/9/1/91163d17-2a1c-4556-8901-a3ec67c66df8.jpg`. The tool resolves it
against these folders, in order, and uses the first match:

1. `--media-root DIR`, if given. `DIR` is the folder that **contains** `Media/`.
2. Otherwise `Message/` next to the database, e.g.
   `~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/Message`.
3. Otherwise the database's own folder.

The lookup is based on the **original** database location, not on the temporary snapshot the tool
reads from. If you pass a copy of `ChatStorage.sqlite` taken from somewhere else, the media is
usually not beside it, so add `--media-root` pointing at the matching copy of the `Message` folder.
If none of the folders contains a `Media` directory, the tool warns on stderr and every file is
reported as missing.

### Output layout

```
whatsapp-export/
├── Ana López [34600111222].txt
├── Ana López [34600111222]_media/
│   ├── 2025-01-03_091340_48213.jpg
│   └── 2025-01-17_203015_49977.jpg
├── Family [120363111].txt
└── Family [120363111]_media/
    └── ...
```

- The folder name is the transcript's file name without `.txt`, plus `_media`. It is created only
  when the first file is actually copied.
- Files are named `<date>_<time>_<message id>.<extension>`. The timestamp is the message's, in local
  time (or UTC with `--utc`), so a directory listing is chronological. The message id keeps names
  unique. Messages without a valid date use `undated`.
- Each copy's creation and modification dates are set to the message's date.
- Re-running the export reuses files that are already there instead of copying them again. The
  output folder is not cleaned; delete it first if you want a fresh export.
- Originals are only read, never moved or changed.

### What the transcript shows

The `(file: ...)` text of a media message is rewritten to point at the copy, relative to the
transcript:

```
[2025-01-03 09:13:40] Me: [Image: 1.2 MB] Look at this (file: Ana López [34600111222]_media/2025-01-03_091340_48213.jpg) *
```

When there is nothing to copy, the transcript says why instead:

| Transcript text | Meaning |
| --- | --- |
| `(file not downloaded)` | The database has no local path: the media was never downloaded to this Mac. |
| `(file not on disk: Media/...)` | The path is known but the file isn't in any of the folders searched. |
| `(file copy failed: Media/...)` | The file exists but could not be copied (permissions, disk full, ...). |

### Summary line

After the usual last line:

```
Media: 312 copied, 0 already present, 41 not on disk
```

`not on disk` counts every wanted file that could not be found, including media that was never
downloaded. A `, N failed` part is added only when some copies failed.

### Things to know

- **Not everything is on disk.** WhatsApp Desktop doesn't download all media, and disappearing,
  expired or deleted media is gone. The tool never tries to re-download anything: that would
  need the network and WhatsApp's encryption keys, and it is deliberately out of scope.
- **Videos are big.** `--media all` can need a lot of space. Copies on the same APFS volume are
  usually cheap clones; copies to an external drive are full copies.
- **Formats are kept as they are.** Nothing is converted, so stickers stay `.webp`, voice notes
  stay in their original audio format, and so on.
- **The media folders are as sensitive as the transcripts.** See
  [Privacy](#privacy).

## Statistics

```sh
whatsapp-utils stats --party "Family"
```

Messages per sender per day, ISO week and month, with one report per chat. How to read it:
[`stats`](../docs/reports.md#stats). System events are not counted,
because nobody sent them. Deleted messages are.

## Topics

```sh
whatsapp-utils topics --party "Family"
whatsapp-utils topics --from 2026-01-01 -n 30 --lang it --ignore cosa,volta,giorno
```

The nouns found in the most messages, across all the selected chats. How they are found and how to improve them:
[`topics`](../docs/reports.md#topics). Only text counts: media, messages with only a link and system events are skipped.

## Ask an LLM

```sh
whatsapp-utils analyse --party "Ana" --from 2026-01-01 -q 'What plans did we make?' --dry-run
```

Sends the text of the selected messages to OpenAI or Anthropic with your question. Without `--party` that is every
chat. Take `--dry-run` away to send it. Read [Asking an LLM](../docs/analyse.md) first: it covers API keys, what is
sent, and how to mask people.

## Privacy

- **Read-only.** The database is copied to a temporary folder, together with its `-wal` and `-shm` files so that recent
  messages are included. The copy is opened read-only, and deleted at the end. Media files are only read.
- **Local.** Only `analyse` uses the network. `--media` never downloads anything.
- **Sensitive output.** Exports and reports contain private conversations, including what other people wrote and their
  photos and voice notes. Store and share them accordingly.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `Operation not permitted` | Give your terminal [Full Disk Access](../README.md#full-disk-access) and restart it. |
| `could not auto-detect ChatStorage.sqlite` | Pass the database path with `--db`. |
| `no chat matches '...'` | Check the spelling, or try the phone number. `whatsapp-utils list` shows every chat. |
| `table ZWACHATSESSION not found - is this a WhatsApp ChatStorage.sqlite?` | The file isn't a WhatsApp database, or the schema differs from the one this tool targets. |
| `'...' matches N chats` | Be more specific: use the full name, the phone number or the JID. |
| `--media-root needs --media` | `--media-root` only makes sense together with `--media`. |
| `warning: no 'Media' folder found under ...` | The media isn't where the tool looked. Pass `--media-root` with the folder that contains `Media/` (by default `.../group.net.whatsapp.WhatsApp.shared/Message`). |
| Many `(file not on disk: ...)` lines | The files were never downloaded, were deleted, or live somewhere else (e.g. when exporting a copied database). Check one path by hand: `ls "<media root>/Media/..."`. |
| `(file not downloaded)` | The database has no local path for that media: it was never downloaded to this Mac. |
| `(file copy failed: ...)` | The copy itself failed: check free disk space and that the output folder is writable. |
| Counts differ from the WhatsApp app | System events, undated messages and (for `topics`) all non-text messages are excluded. |

For messages from `topics`, see [its guide](../docs/reports.md#messages-you-may-see).

## Internals

```
WhatsApp/
├── Sources/
│   ├── CSQLite/                  makes sqlite3 available to Swift
│   └── WhatsAppUtils/
│       ├── WhatsAppUtils.swift   entry point and list of commands
│       ├── ChatStore.swift       database copy, queries, --party matching
│       └── ExportCommand.swift   `export`, with media
└── Tests/WhatsAppUtilsTests/     tests on a database made for the purpose
```

The other commands come from [ChatKit](../Shared/ChatKit/README.md), which `messages-utils` uses too. Run the tests with
`swift test`.

### Database tables and fields used

| Table | Used for |
| --- | --- |
| `ZWACHATSESSION` | Chats: JID, partner name, type (0 individual, 1 group, 2 broadcast, 3 status, 4 community), archived flag. |
| `ZWAMESSAGE` | Messages: date, sender flag, type, text, push name, starred flag, links to media/group member. |
| `ZWAGROUPMEMBER` | Sender JID and contact name of a group message. |
| `ZWAMEDIAITEM` | Media path (`ZMEDIALOCALPATH`, relative to the `Message` folder), title, vCard name, coordinates, file size, duration. |
| `ZWAPROFILEPUSHNAME` | JID to push-name fallback (optional table). |

Dates are Core Data timestamps: seconds since **2001-01-01 UTC**.

## Known limitations

- **Sender names can collide.** Two group members with the same display name are counted as one
  sender, and a contact literally named "Me" would merge with your own messages.
- **Schema dependence.** The tool targets the Core Data schema used by current WhatsApp versions.
  A future schema change may require updating the SQL.
- **Media is only copied if it is on disk.** Deleted/expired media is exported as a placeholder
  only, and media that was never downloaded is not fetched (see [Media](#media---media)).
- **No media in `stats` / `topics`.** `--media` only applies to `export`.

## Ideas for future work

- Rank topics by **distinctiveness** against all other chats, so generic words drop out
  automatically instead of needing `--ignore`.
- Merge near-duplicate topics with word embeddings (`NLEmbedding`).
- Support multi-word (noun-phrase) topics.
- Topic **timelines** (topic mentions per month per sender).
- Optional local-LLM backend (for example through a local server) for richer topic and tone
  analysis, kept strictly opt-in and on-device.
- CSV/JSON output for `stats` and `topics`.
- `--media` / `--media-root` for `messages-utils`.
- An HTML export that shows the copied images inline next to the messages.

# messages-utils

Lists, exports and analyses the conversations of Apple's Messages app (iMessage and SMS):

- `list` shows which chats there are
- `export` writes each chat to a text file
- `stats` counts messages per sender, day, week and month
- `topics` finds the most-discussed topics, on your Mac
- `analyse` asks an LLM a question about the messages

Your Messages data is never changed. Only `analyse` sends anything over the network.

## Install

```sh
./install.sh Messages     # from the repository root
```

It goes into `~/.local/bin`. See [Install](../README.md#install) for requirements, other locations and completion in
zsh. During development, run it from this folder with `swift run messages-utils`.

## Where the data is

Without `--db`, the first of these is used:

1. `~/Library/Messages/chat.db`
2. `./chat.db`, in the current folder

You can also pass a copy from another Mac.

macOS protects this data: if you get `Operation not permitted`, give your terminal
[Full Disk Access](../README.md#full-disk-access).

## Quick start

```sh
messages-utils list                                                   # which chats are there?
messages-utils export                                                 # every chat, into ./messages-export
messages-utils export --party "+39 333 123 4567" --from 2026-01-01    # one chat, this year
messages-utils stats --party "Weekend Trip"                           # who writes how much, and when?
messages-utils topics --party "+39 333 123 4567" -n 20                # what do we talk about?
```

## Command-line reference

Every command has `--help`. What the options have in common with the other tools, such as how to write dates, is in
[Conventions](../README.md#conventions).

| Option, for every command | Meaning |
| --- | --- |
| `--db <path>` | Path to `chat.db`. Found automatically if omitted. |
| `--party <name>` | Only one chat. See [Choosing a chat](#choosing-a-chat-with---party). |
| `--from <date>`, `--to <date>`, `--date <day>` | Only messages in this period. |
| `--utc` | UTC instead of local time. |
| `--me <label>` | Label for your own messages (default `Me`). |

| Option | Command | Meaning |
| --- | --- | --- |
| `--format <format>` | `list` | `table` (default), `tsv` or `json`. |
| `--sort <sort>` | `list` | `last` (default), `first`, `count` or `title`. |
| `-o`, `--output <dir>` | `export` | Output folder (default `messages-export`). |
| `--newest-first` | `export` | Newest first. The default is oldest first. |
| `-n`, `--limit <n>` | `topics` | Number of topics (default 15). |
| `--lang <code>` | `topics` | Language, such as `it` (default: detected). |
| `--ignore <words>` | `topics` | Nouns to skip, separated by commas. Repeatable. |
| `-q`, `--question <text>` | `analyse` | The question. Required. All other options are in [Asking an LLM](../docs/analyse.md#options). |

[`whatsapp-utils`](../WhatsApp/README.md) has the same commands and options, plus `--include-status`, `--media` and
`--media-root`.

## Choosing a chat with `--party`

`--party NAME` always resolves to **exactly one** conversation. A conversation is everything that
shares one chat identifier, so the iMessage thread and the SMS thread with the same number are one
conversation.

1. Matching ignores case, accents and width differences.
2. A conversation matches if `NAME` equals (or, in the fallback step, is contained in) its **title**
   (the group name, or the number/e-mail for individual chats), its **chat identifier**
   (`+393331234567`, `ana@example.com`, or `chat123456789` for groups), or the **phone number**
   written with any separators: `"+39 333 123 4567"` works.
3. An **exact** match wins. If there is none, a **partial** match is accepted only if it is unique.
   The partial step also looks at the **participants** of group chats, so a number that has no
   individual conversation can still find the single group it belongs to.
4. If several conversations match, the tool lists them (with their identifiers) and asks you to be
   more specific:

   ```
   Error: '+393339998888' matches 2 chats:
     - chat999  [chat999]
     - Weekend Trip  [chat555]
   Use a longer name, the phone number, the e-mail address or the full chat identifier to pick one.
   ```

Messages' database does not store contact names (they live in the Contacts app), so you select by
number, e-mail address or group name. Groups without a name are known by their `chatNNN...`
identifier; matching on a participant's number is usually the easier way to find them. To
work on several chats, run the command once for each.

## List

```sh
messages-utils list
messages-utils list --from 2026-01-01 --sort count
messages-utils list --format json
```

```
MESSAGES  FIRST       LAST        CHAT
       7  2026-02-02  2026-02-08  Weekend Trip
       7  2026-01-02  2026-01-08  +34600111222
```

Chats without messages in the period are left out. TSV and JSON also have the `id`, which you can pass to `--party`,
and the `type`: `individual` or `group`.

## Export

Writes one UTF-8 text file per chat:

```sh
messages-utils export
messages-utils export --db ~/chat.db -o ~/Desktop/chats --utc
messages-utils export --party "Weekend Trip" --newest-first
```

```
Exported 8120 message(s) in 14 chat(s) to /Users/you/messages-export
```

### File naming

- Individual chats: `<identifier>.txt`, e.g. `+393331234567.txt`.
- Groups: `group_<group name or chat identifier>.txt`.
- Characters outside letters, digits and `. + @ -` become `_`; a numeric suffix (`_2`, `_3`, ...)
  resolves any collision.

### Transcript format

```
Conversation: +393331234567
Type:         individual
Participants: Me, +393331234567
Messages:     5
Order:        oldest first
========================================================================

[2026-10-05 09:00:00] Me: Ciao Ana

[2026-10-05 10:00:00] +393331234567: Ciao! come va?

[2026-10-05 11:00:00] +393331234567: Ci vediamo alle 8

[2026-10-11 23:30:00] Me: [attachment: IMG_0001.heic]

[2026-10-12 00:05:00] +393331234567: Domani lavoro tutto il giorno
```

- Messages are listed oldest first; `--newest-first` reverses this.
- Each message is `[timestamp] sender: text`; continuation lines of a multi-line message are
  indented under the first line.
- Attachments appear as `[attachment: name1; name2]`, after any text of the same message.
- Your own messages are labelled `Me`, or whatever you pass to `--me`. Other senders are shown by
  their number or e-mail address.

### What is included and what is not

- **Included:** messages with text and/or attachments. Text that macOS stores only inside the
  `attributedBody` blob (common on recent macOS versions) is decoded.
- **Left out:** tapbacks/reactions (`associated_message_type`), group events such as people
  joining or leaving (`item_type`), and messages that have neither text nor attachments.
- **Merged:** all `chat` rows with the same identifier (iMessage + SMS threads), with messages
  de-duplicated by their row id.

## Statistics

```sh
messages-utils stats --party "Weekend Trip"
```

Messages per sender per day, ISO week and month, with one report per chat. How to read it:
[`stats`](../docs/reports.md#stats). Messages with text or attachments are
counted; reactions and group events are not.

## Topics

```sh
messages-utils topics --party "Weekend Trip"
messages-utils topics --from 2026-01-01 -n 30 --lang it --ignore cosa,volta,giorno
```

The nouns found in the most messages, across all the selected chats. How they are found and how to improve them:
[`topics`](../docs/reports.md#topics). Only text counts: attachments, messages with only a link, reactions and group events are skipped.

## Ask an LLM

```sh
messages-utils analyse --party "+39 333 123 4567" --from 2026-01-01 -q 'What plans did we make?' --dry-run
```

Sends the text of the selected messages to OpenAI or Anthropic with your question. Without `--party` that is every
chat. Take `--dry-run` away to send it. Read [Asking an LLM](../docs/analyse.md) first: it covers API keys, what is
sent, and how to mask people.

## Privacy

- **Read-only.** The database is copied to a temporary folder, together with its `-wal` and `-shm` files so that recent
  messages are included. The copy is opened read-only, and deleted at the end.
- **Local.** Only `analyse` uses the network.
- **Sensitive output.** Exports and reports contain private conversations, including what other people wrote. Store and
  share them accordingly.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `Operation not permitted` | Give your terminal [Full Disk Access](../README.md#full-disk-access) and restart it. |
| `could not auto-detect chat.db` | Pass the database path with `--db`. |
| `no chat matches '...'` | Check the spelling, or try the phone number or email address. Contact names are not available. `messages-utils list` shows every chat. |
| `table chat not found - is this a Messages chat.db?` | The file isn't a Messages database, or its schema differs from the one this tool targets. |
| `'...' matches N chats` | Be more specific: use the full number, e-mail or chat identifier. |
| Message text missing in an export | The text is only in `attributedBody` and could not be decoded; the decoder is best-effort (see limitations). |
| Counts differ from the Messages app | Tapbacks, group events and empty messages are excluded; for `topics` all non-text messages are too. |

For messages from `topics`, see [its guide](../docs/reports.md#messages-you-may-see).

## Internals

```
Messages/
├── Sources/
│   ├── CSQLite/                  makes sqlite3 available to Swift
│   └── MessagesUtils/
│       ├── MessagesUtils.swift   entry point and list of commands
│       ├── ChatStore.swift       database copy, queries, --party matching
│       └── ExportCommand.swift   `export`
└── Tests/MessagesUtilsTests/     tests on a database made for the purpose
```

The other commands come from [ChatKit](../Shared/ChatKit/README.md), which `whatsapp-utils` uses too. Run the tests with
`swift test`.

### Database tables used

| Table | Used for |
| --- | --- |
| `chat` | Conversations: `chat_identifier`, `style` (43 = group), `display_name`. Rows sharing an identifier are merged. |
| `handle` | Sender and participant ids (numbers / e-mails). |
| `message` | Text, `attributedBody`, date, `is_from_me`, sender handle, tapback/event markers. |
| `chat_message_join`, `chat_handle_join` | Which messages and participants belong to which chat. |
| `attachment`, `message_attachment_join` | Attachment names. |

Dates are Core Data timestamps (since **2001-01-01 UTC**). Recent macOS versions store
**nanoseconds**, older ones seconds; values above 1e11 are treated as nanoseconds.

## Known limitations

- **No contact names.** `chat.db` only has numbers and e-mail addresses; there is no Contacts
  lookup, so reports show numbers and `--party` cannot match a person's name.
- **Unnamed groups** are known by their `chatNNN...` identifier.
- **`attributedBody` decoding is best-effort.** Edited or heavily formatted messages may lose text.
- **Edits, unsent messages and reactions** are not reconstructed; reactions are excluded.
- **Sender names can collide.** Two senders with the same label count as one, and a participant
  literally labelled like your `--me` value would merge with your own messages.
- **Schema dependence.** The tool targets the `chat.db` schema of current macOS versions; a future
  change may require updating the SQL.

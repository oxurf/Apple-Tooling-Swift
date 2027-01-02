# whatsapp-utils

A small, macOS command-line tool (Swift) that reads the local WhatsApp
`ChatStorage.sqlite` database and can:

1. **Export** every chat to a readable, one-file-per-chat text transcript.
2. **Copy the media** (photos, and optionally video, audio and more) of those chats next to the transcripts (`--media`).
3. **Count messages** per sender per day, ISO week and month (`stats`).
4. **Extract the main topics** of a conversation, with who talks about them and when (`topics`).
5. **Ask an LLM questions** about selected conversation text (`analyse`, with OpenAI or Anthropic).

Exports, statistics and topic extraction run locally. `analyse` sends the selected text messages to
the configured LLM provider. The tool never modifies your WhatsApp data.

---

## Contents

- [Requirements](#requirements)
- [Build and install](#build-and-install)
- [Where the database lives](#where-the-database-lives)
- [Quick start](#quick-start)
- [Command-line reference](#command-line-reference)
- [Shared CLI with messages-utils](#shared-cli-with-messages-utils)
- [Selecting a chat with `--party`](#selecting-a-chat-with---party)
- [Export mode](#export-mode)
- [Media export (`--media`)](#media-export---media)
- [Statistics mode (`stats`)](#statistics-mode-stats)
- [Topic mode (`topics`)](#topic-mode-topics)
- [LLM analysis (`analyse`)](#llm-analysis-analyse)
- [Time zones](#time-zones)
- [Privacy and safety](#privacy-and-safety)
- [Troubleshooting](#troubleshooting)
- [Project layout and internals](#project-layout-and-internals)
- [Known limitations](#known-limitations)
- [Ideas for future work](#ideas-for-future-work)

---

## Requirements

| Item | Requirement |
| --- | --- |
| OS | macOS 13 (Ventura) or later |
| Hardware | Intel **and** Apple silicon Macs |
| Toolchain | Swift 5.9+ (Xcode or the Command Line Tools) |
| Libraries | System `sqlite3` and the built-in `NaturalLanguage` framework. Plus `swift-argument-parser`, fetched on the first build. |

`topics` relies on NaturalLanguage language models that ship with macOS. Which languages have
part-of-speech and lemmatization models depends on your macOS version; the tool checks this at
runtime and prints a warning on stderr when something is missing (see [Troubleshooting](#troubleshooting)).

## Build and install

```bash
cd WhatsApp
swift build -c release
```

The binary is produced at `.build/release/whatsapp-utils`. To use it from anywhere:

```bash
sudo cp .build/release/whatsapp-utils /usr/local/bin/
whatsapp-utils --help
```

Or run it without installing: `swift run whatsapp-utils stats --party "Ana"`.

## Where the database lives

If you don't pass a database path, the tool looks, in order, for:

1. `~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite`
2. `~/Library/Group Containers/group.net.whatsapp.WhatsApp/ChatStorage.sqlite`
3. `./ChatStorage.sqlite` (current directory)

You can also pass any `ChatStorage.sqlite` path explicitly, for example a copy extracted from a
backup that uses the same Core Data schema.

The media files (used by [`--media`](#media-export---media)) live in the same container, under
`Message/Media/`, e.g.
`~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/Message/Media/<jid>/9/1/<uuid>.jpg`.

**macOS privacy protection:** the WhatsApp group container is protected. If you see
`Operation not permitted`, grant your terminal app **Full Disk Access**
(System Settings > Privacy & Security > Full Disk Access), then restart the terminal.

## Quick start

```bash
whatsapp-utils                                   # export every chat (export is the default)
whatsapp-utils list --sort count                 # which chats exist?
whatsapp-utils --party "Ana" --from 2026-01-01 # export one chat, this year
whatsapp-utils stats --party "Ana"             # messages per sender per day, week and month
whatsapp-utils topics --party "Ana" -n 20      # the 20 most-discussed topics
whatsapp-utils analyse --party "Ana" --question 'What plans did we make?' # set the key securely first; see below
```

## Command-line reference

```
whatsapp-utils [export] [SELECTION] [-o|--output DIR] [--oldest-first] [--media images|all] [--media-root DIR]
whatsapp-utils list    [SELECTION] [--format table|tsv|json] [--sort first|last|count|name]
whatsapp-utils stats   [SELECTION]
whatsapp-utils topics  [SELECTION] --party NAME [-n|--limit N] [--lang CODE] [--ignore W1,W2]...
whatsapp-utils analyse [SELECTION] [--provider openai|anthropic] [--model MODEL] [--subject 'Name=alias,alias']... [--subjects-file PATH...]... [--redact TERM]... [--keep NAME]... [--max-input-tokens N] [--no-chunking] [--dry-run] [-q|--question QUESTION]
whatsapp-utils analyse [SELECTION] [--provider openai|anthropic] [--model MODEL] [--subject 'Name=alias,alias']... [--subjects-file PATH...]... [--redact TERM]... [--keep NAME]... [--max-input-tokens N] [--no-chunking] [--dry-run] QUESTION  # legacy form

SELECTION: [--db PATH] [--include-status] [--party NAME] [--from DATE] [--to DATE] [--me NAME] [--utc]
```

| Option | Description |
| --- | --- |
| `--db PATH` | Path to `ChatStorage.sqlite`. Auto-detected if omitted. |
| `--party NAME` | Only one chat. See [below](#selecting-a-chat-with---party). |
| `--from DATE`, `--to DATE` | Only messages in this window: `YYYY-MM-DD` (`--to` includes the whole day) or a date-time. Local time, or UTC with `--utc`. Undated messages are left out when either is given. |
| `--me NAME` | Label for your own messages (default `Me`). |
| `--utc` | Use UTC for dates, timestamps and day/week/month boundaries. |
| `--include-status` | Include status/broadcast pseudo-chats. |
| `-o`, `--output DIR` | `export`: output directory (default `./whatsapp_export`). |
| `--oldest-first` | `export`: oldest to newest. The default is newest first. |
| `--media images\|all` | `export`: copy media files (see [Media export](#media-export---media)). |
| `--media-root DIR` | `export`: folder containing `Media/`. Needs `--media`. |
| `--format`, `--sort` | `list`: output format, and order (`last` by default). |
| `-q`, `--question <text>` | `analyse`: question to ask about selected chats. Required unless supplied as the legacy positional question. Do not use both forms. |
| `-n`, `--limit N` | `topics`: number of topics (default 15). |
| `--lang`, `--ignore` | `topics`: language override, and nouns to skip. |
| `--provider`, `--model` | `analyse`: LLM and model: `openai` (default, with `gpt-5.4-mini`) or `anthropic` (with `claude-opus-5-6`). See [Providers](#providers). |
| `--subject 'Name=alias,alias'` | `analyse`: Give all of a person's identifiers one pseudonym. Repeatable. |
| `--subjects-file PATH` | `analyse`: JSON files of people and entities to mask or keep. Takes several, such as `./*.json`. Repeatable. See [Subjects file](#subjects-file). |
| `--redact TERM` | `analyse`: Mask a term in this run. Repeatable. See [Overrides](#overrides-for-one-run). |
| `--keep NAME` | `analyse`: Send a name in the clear in this run. Repeatable. |
| `--max-input-tokens N` | `analyse`: Most input tokens per request, instead of the model's own limit. See [Large selections](#large-selections). |
| `--no-chunking` | `analyse`: Stop with an error if the selection does not fit in one request, instead of splitting it. |
| `--dry-run` | `analyse`: Print the mapping, estimated size, notes, masked question and masked transcript. No API call or key. |

`list` leaves out chats with no messages in the window. Its report goes to stdout and `Reading: ...` to stderr.

## LLM analysis (`analyse`)

`analyse` sends all selected non-empty text messages, in chronological order, to an LLM and prints
its answer. The normal selection options apply: use `--party` for one chat, `--from` and `--to` for
a date window, or omit `--party` to include all chats. Pass exactly one question with `-q` /
`--question` (recommended) or as a positional argument for compatibility with existing commands.
For example:

```zsh
read -s "OPENAI_API_KEY?Paste OpenAI API key: "
printf '\n'
export OPENAI_API_KEY
whatsapp-utils analyse --party "Ana" --from 2026-01-01 --question 'What decisions did we make?'
whatsapp-utils analyse --db ~/ChatStorage.sqlite --model gpt-4.1 --question 'Summarize the main disagreements.'
unset OPENAI_API_KEY
```

The silent prompt keeps the key out of shell history and does not echo it while you type. The key is
read from `OPENAI_API_KEY`; it is never stored in the package or passed as a CLI argument. Unset the
variable when finished. Before sending, `analyse` replaces chat titles and participant labels with
stable pseudonyms
(`Conversation 1`, `Participant 1`) and replaces occurrences of those labels, email addresses, phone
numbers and URLs in message text and in the question with placeholders. Dates remain so the model can answer questions
about timing. The pseudonym mapping stays in memory for the duration of the command, and matching
conversation and participant pseudonyms in the answer are restored locally before printing. Redacted
email, phone and URL placeholders remain placeholders in the answer. Attachments without text are
not included. This reduces direct identifiers, but it is not a guarantee of anonymity: message
content may still identify people through context or details the basic recognizers do not catch.
The resulting text leaves the machine and is handled under the provider's data policies. Narrow
the selection with `--from`, `--to` or `--party` to reduce the amount sent.

### Providers

| `--provider` | API key | Default model |
|---|---|---|
| `openai` (default) | `OPENAI_API_KEY` | `gpt-5.4-mini` |
| `anthropic` | `ANTHROPIC_API_KEY` | `claude-opus-5-6` |

Create an Anthropic key in the [Claude Console](https://platform.claude.com/keys/api-keys). API use is
billed there, separately from a claude.ai plan. `claude-sonnet-5-6` and `claude-haiku-5-5` cost less.
`claude-opus-5-6` requires Anthropic to retain requests for 30 days.

```zsh
read -s "ANTHROPIC_API_KEY?Paste Anthropic API key: "
printf '\n'
export ANTHROPIC_API_KEY
whatsapp-utils analyse --party "Ana" --provider anthropic -q 'What was agreed?'
unset ANTHROPIC_API_KEY
```

If Claude's safety filter declines a request to an Opus, Fable or recent Sonnet model, the API may pass
it to another Claude model. If that does not help, the command says that Claude declined.

### Large selections

The whole selection is sent in one request if it fits in the model's input limit, which is known for
current models (272,000 tokens for `gpt-5.4-mini`, 936,000 for `claude-opus-5-6`). For any other model
50,000 tokens are assumed; set the real limit with `--max-input-tokens`.

A larger selection is split between conversations or days where possible. The model extracts dated evidence with
short quotes from each part, and then answers from that evidence. A warning says so, because details
can be lost: the answer is no longer based on the full text.

- To avoid splitting, narrow the selection with `--from`, `--to` or `--party`, or choose a model with a larger limit.
- `--no-chunking` stops with an error instead of splitting.
- A lower `--max-input-tokens` forces smaller parts. Try it for questions that need a complete list,
  as models can overlook details in very long inputs. It also helps if a request exceeds your
  account's tokens per minute.
- `--dry-run` shows the estimated size and the number of parts.

Some models charge more for the whole request once it exceeds a certain size: many OpenAI models above
272,000 tokens, and `claude-haiku-5-5` above 100,000. Set `--max-input-tokens` to that size to stay
below it.

```zsh
whatsapp-utils analyse --party "Ana" --no-chunking --dry-run -q 'What was agreed?'
```

### Masking people and checking what is sent

The question is masked with the same mapping as the transcript. Part of a name is
enough if it fits one person: "Ana" resolves to "Ana López". If it fits several, the command stops
and lists them. Partial names must be capitalised, because "will" or "rose" may be ordinary words;
a lowercase one is sent as it is, with a warning. In message text only full labels are
replaced, so add `--subject 'Ana López=Ana'` to mask "Ana" there too.

Use `--subject 'Name=alias,alias'` (repeatable) to give one person's names, email addresses and phone
numbers a single pseudonym, `Person 1`, in both the transcript and the question. The answer shows `Name`.
Phone numbers match by their digits, with or without the country code. The person need not be
in the chat, and `--subject 'Name'` works without aliases. Aliases cannot contain commas, and two
subjects cannot share one.

`Name` is the real name and is never sent, unless a [subjects file](#subjects-file) or `--keep` says
so: the LLM only sees `Person 1`, `Person 2` and so on, in the order of the `--subject` options. For
example, with `--subject 'Ana López=Ana,ana@example.com,+39 333 123 4567'`:

| Stage | Text |
|---|---|
| You ask | What did Ana promise? |
| LLM receives | What did Person 1 promise? |
| LLM answers | Person 1 promised to pay. |
| You see | Ana López promised to pay. |

`--dry-run` prints the mapping, the estimated size, the notes, the masked question and the masked transcript, then
stops. It calls no API and needs no API key. The mapping contains real names, so take care
where you save it.

```sh
whatsapp-utils analyse --party "Ana" --dry-run \
  --subject 'Ana López=Ana,ana@example.com,+39 333 123 4567' --question 'What did Ana promise?'
```

If the question contains a personal name that nothing masks, a warning goes to stderr. The name is
still sent. Mask it with `--subject`, or use `--keep` to send it without the warning. Detection is
on-device and best-effort: it misses many names, especially lowercase ones, so check with
`--dry-run` when it matters.

The command uses a provider-neutral `ConversationContext` and
`ConversationAnalysisProvider` interface. `AnalysisProviderRegistry` creates the OpenAI or
Anthropic adapter; other providers can implement the same small interface.

### Subjects file

`--subjects-file PATH` reads the people and entities to mask from a JSON file, so that one list can serve
`mail-utils`, `messages-utils`, `whatsapp-utils` and `pdf-utils`. It is used only when you pass it.

```json
[
  {"name": "Ana López", "aliases": ["Ana", "+34600111222", "ana@example.com"], "role": "my landlord"},
  {"name": "Project Falcon", "aliases": ["Falcon"], "type": "entity"},
  {"name": "Acme Ltd", "aliases": ["Acme"], "type": "entity", "keep": true}
]
```

| Key | Meaning |
|---|---|
| `name` | Required. Shown in the answer. Sent only if `keep` is true. |
| `aliases` | Other identifiers, as in `--subject`, but commas are allowed. |
| `type` | `person` (default) becomes `Person N`; `entity` becomes `Entity N`. |
| `role` | Who the subject is to you. Sent to the provider, after masking. See [Notes](#notes-sent-with-the-question). |
| `keep` | `true` sends `name` in the clear and replaces every alias with it. Default `false`. |

- An entity matches only in full: "Project" does not stand for "Project Falcon".
  The exception is an entity that is also a sender, which then counts like any other sender.
- To combine several files, list them after `--subjects-file`, use a wildcard without quotes
  (`--subjects-file ~/Private/*.json`), or repeat the option. Every matching file must be a subjects file,
  and listing a subject in two of them is an error.
- `--subjects-file` takes everything up to the next option, so ask with `--question`. A question without it,
  right after the file names, would be read as another file and stop the command.
- `--subject` adds to the files. With the `name` of a file entry, it adds aliases to that entry.
- Numbers follow the order of the files, then `--subject`, then `--redact`. They can change between runs.
- Unknown keys, wrong types and empty names or aliases are errors.
- With `--dry-run`, kept names are listed under "Sent in the clear", and subjects that match nothing
  under "Not found in this selection", which also reveals typos.

The file identifies everyone in it. Store it outside any repository and make it readable only by you:

```sh
chmod 600 ~/Private/people.json
whatsapp-utils analyse --party "Ana" --subjects-file ~/Private/people.json --dry-run \
  -q 'What did Ana say about Falcon?'
```

### When someone shows up as `Participant N`

A sender who matches nobody you listed is a `Participant N`, numbered by first appearance. To make them
one of your people, add their label to that person's `aliases`:

1. Run with `--dry-run` and find the label in the mapping, such as `Participant 1 = Ana L.`.
2. Add it to the person: `{"name": "Ana López", "aliases": ["Ana", "Ana L."]}`. For one run, use
   `--subject 'Ana López=Ana L.'`.

The sender is now `Person N`. Labels must match in full, ignoring case; phone numbers match by their
digits. A sender called "Ana" is not taken for "Ana López" unless you list "Ana", because it could be
another Ana.

### Notes sent with the question

Before the transcript, the model gets short notes:

```
Notes from the user (first person means the user):
- Participant 2 is the user who is asking the question.
- Person 1: my landlord
```

- The first line tells the model which participant is you, so that "What did I promise?" works. It is left
  out if you sent nothing in the selection.
- A `role` is sent only if its subject appears in the selection or in the question.
- Names in a role are masked like those in the question, so "Ana's sister" does not reveal Ana.

**Roles are sent to the provider, and a role can identify someone by itself** ("the mayor of Siena"). Keep
them general, and check the notes with `--dry-run`.

### Overrides for one run

| Option | Effect |
|---|---|
| `--redact TERM` | Masks a term as `Entity N` and restores it in the answer. If it identifies a kept subject, that subject is masked in this run. If a subject already masks it, nothing changes. |
| `--keep NAME` | Sends a name in the clear. If a subject has that name, it is kept in this run, and its aliases are replaced by the name. |

```sh
whatsapp-utils analyse --party "Ana" --subjects-file ~/Private/people.json \
  --redact 'Via Roma 12' --keep 'Project Falcon' --dry-run -q 'What did Ana say about Falcon?'
```

- Both are repeatable and take one term each. They match whole words and ignore case, so "Falcon" does
  not cover "Falcons".
- `--keep` needs the full name. With a subject's alias it stops and tells you the name to use.
- Redacting a term that is part of a name sent in the clear is an error. So is "Me" in either option.

## Shared CLI with messages-utils

Both tools have the same subcommands and options. The differences: WhatsApp's `export` also has
`--media` and `--media-root`, and only WhatsApp has `--include-status`.

## Selecting a chat with `--party`

`--party NAME` always resolves to **exactly one** chat:

1. Matching ignores case, accents and width differences (`ana lopez` matches `Ana López`).
2. A chat matches if `NAME` equals (or, in the fallback step, is contained in) its **title**, its
   **JID** (e.g. `34600111222@s.whatsapp.net`, or a group's `120363...@g.us`) or the **phone
   number** part of the JID. Phone numbers can be typed with spaces, `+`, dashes or parentheses:
   `"+34 600 11 22 33"` works.
3. An **exact** match wins. If there is none, a **partial** match is accepted only if it is unique.
4. If several chats match, the tool lists them (with their JIDs) and asks you to be more specific:

   ```
   error: 'Ana' matches 2 chats:
     - Ana López  [34600111222@s.whatsapp.net]
     - Ana Ruiz  [34600333444@s.whatsapp.net]
   Use a longer name, the phone number, or the full JID to pick one.
   ```

Two chats with the same title can always be told apart by JID or phone number.

## Export mode

Run `export` (or no subcommand) to write one UTF-8 text file per chat:

```bash
whatsapp-utils                       # auto-detect DB, write to ./whatsapp_export, newest first
whatsapp-utils --db ~/ChatStorage.sqlite -o ~/Desktop/chats --utc
whatsapp-utils --party "Family"      # export just one chat
whatsapp-utils --oldest-first        # chronological transcripts
whatsapp-utils --party "Family" --media images   # transcript plus the chat's photos
```

Console output lists each file with its message count, then a summary:

```
   1234 msgs  Ana López [34600111222].txt
    876 msgs  Family [120363111].txt

Done: 2 chats, 2110 messages -> /Users/you/whatsapp_export
```

With `--media`, one more line follows the summary (see [Media export](#media-export---media)).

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
Order:     newest first
Exported:  2026-11-08 12:00:00
========================================================================

--- 2025-01-04 ---
[2025-01-04 08:02:11] Ana López: Good morning!

--- 2025-01-03 ---
[2025-01-03 09:14:00] [System message] Messages and calls are end-to-end encrypted.
[2025-01-03 09:13:40] Me: [Image: 1.2 MB] Look at this (file: Media/...jpg) *
[2025-01-03 09:13:02] Ana López: Hi, how are you?
[2025-01-03 09:12:44] Me: Hello!
```

- Messages are listed **newest first** by default (as in the sample above); `--oldest-first`
  reverses this. The `Order:` header line says which one was used.
- A date separator is written whenever the day changes.
- A trailing ` *` marks a **starred** message.
- Multi-line messages are indented under their first line.
- System events (group changes, notices) are written without a sender, prefixed by their type label.
- Media is shown as a placeholder with details, followed by any caption and the local file path.
  Without `--media` that path is WhatsApp's own relative path (`Media/...`); with `--media` it is
  the path of the copy next to the transcript (see [Media export](#media-export---media)).

Media type labels: Image, Video (with duration), Audio (with duration), Contact (with name),
Location (as a Google Maps link), Document, Link, GIF, Sticker, Deleted message, System message,
System/group event. Unknown types appear as `[Type N]`.

Sender names are resolved in this order: the saved contact / partner name, the message's push
name (the name the person set for themselves), the profile push-name table, and finally the phone
number (`+34...`). Your own messages are labelled `Me`, or whatever you pass to `--me`.

## Media export (`--media`)

By default the transcript only mentions where WhatsApp keeps a media file. With `--media` the tool
also **copies** those files out of WhatsApp's container, so the export is self-contained.

```bash
whatsapp-utils --party "Family" --media images            # photos only
whatsapp-utils --media all -o ~/Desktop/chats      # everything, every chat
whatsapp-utils --db ~/backup/ChatStorage.sqlite --media images --media-root ~/backup/Message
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
whatsapp_export/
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

After the usual `Done:` line:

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
  [Privacy and safety](#privacy-and-safety).

## Statistics mode (`stats`)

Counts how many messages each sender wrote per **day**, per **ISO week** (Monday to Sunday,
labelled like `2026-W41 (2026-10-05)` with the Monday date) and per **month**.

```bash
whatsapp-utils stats --party "Family"
```

Illustrative output (names and numbers are made up):

```
Chat:      Family
JID:       120363-111@g.us
Type:      group
Messages:  412 from 4 senders (system events excluded)
Range:     2026-09-01 07:55:10 -> 2026-11-07 22:03:31 (CET)
========================================================================

Total per sender
----------------
Me          190   46.1%
Marta       122   29.6%
Paolo        70   17.0%
Luca         30    7.3%

Messages per month
------------------
Month    Me  Marta  Paolo  Luca  Total
2026-09  80     55     30    12    177
2026-10  95     60     32    15    202
2026-11  15      7      8     3     33
```

Behaviour worth knowing:

- Each section is a **table** (one row per period, one column per sender, `-` for zero) when the
  chat has up to **6 senders**. Larger groups would make the table too wide, so each period is
  printed as a short **list** of senders instead.
- Only periods with at least one message are listed.
- **Not counted:** system/group events (message types 6 and 10, which have no sender) and messages
  with no valid date (their number is reported in a `Note:` line).
- Deleted messages **are** counted (they were sent by someone).
- Without `--party`, every chat gets its own report, separated by blank lines. For long-lived chats
  the daily section can be long; redirect to a file or pipe through `less`.

## Topic mode (`topics`)

Lists the topics most discussed in **one** chat, found entirely on-device.

```bash
whatsapp-utils topics --party "Ana"
whatsapp-utils topics -n 30 --party "Ana" --lang it --ignore cosa,volta,giorno,roba
```

### How topics are found

1. Only plain **text messages** are used (media, stickers, link-only messages and system events
   have no usable text). URLs are stripped and newlines collapsed.
2. The chat language is auto-detected from a sample of the messages (override with `--lang`).
3. Apple's `NLTagger` marks the **nouns** in every message and reduces them to their **base form**
   (lemma), so singular/plural or inflected forms count together.
4. Words shorter than 3 letters, words containing digits and anything in `--ignore` are dropped.
5. A noun becomes a topic if it appears in at least **5 messages**; a message counts **once** per
   noun. Topics are ranked by the number of messages that mention them.

### What each topic shows

Illustrative output:

```
Topics:    NaturalLanguage noun extraction, on-device | language: Italian (auto-detected)
Messages:  1180 text messages analysed (media, link-only and system messages skipped)
Range:     2025-01-03 -> 2026-11-07 (CET)
========================================================================
Top 15 topics: nouns found in the most messages (a message counts once per topic)

 1. lavoro  -  87 messages  |  2025-02-11 -> 2026-10-28  |  peak 2026-05 (14)
      Ana López 47 (54%), Me 40 (46%)
      e.g. [2026-05-12] Me: "Domani riunione con il cliente, devo preparare la presentazione e..."

 2. vacanza  -  41 messages  |  2025-06-02 -> 2026-08-20  |  peak 2025-07 (12)
      ...
```

- **Messages:** how many messages mention the topic.
- **Dates:** first and last mention.
- **Peak:** the month with the most mentions (count in brackets).
- **Parties:** who mentions it, with counts and share. Big groups show the top 5 senders and `+N more`.
- **Example:** the longest message mentioning the topic, truncated, so you can sanity-check it.

### Tuning the results

- **Generic words** ("cosa", "volta", "thing", "time") are the main source of noise. Hide them with
  `--ignore word1,word2,...`.
- **Length:** `-n 40` for more, `-n 8` for fewer.
- **Language:** if auto-detection picks the wrong language (chats mixing two languages are
  common), force it with `--lang`.
- The thresholds (minimum 5 messages per topic, 5 parties shown, 110-character examples) are
  constants in `TopicSettings` in `main.swift`.

## Time zones

By default all timestamps and day/week/month boundaries use your **local time zone**; the zone
abbreviation is printed in each report header. `--utc` switches everything to UTC, which is useful
for reproducible results across machines or when comparing chats from people in other zones.
Weeks follow the **ISO 8601** calendar (Monday-Sunday, week 1 contains the first Thursday), so a
week can belong to a different ISO year than its calendar year near January 1.

With `--media`, the same setting decides the timestamp in the copied files' names.

## Privacy and safety

- **Read-only.** The tool copies `ChatStorage.sqlite` (plus its `-wal` and `-shm` side files, if
  present, so recent messages are included) into a temporary directory, opens the **copy**
  read-only, and deletes the temporary directory when it exits. Your original database is only
  ever read by the file copy.
- **Media is copied, never moved.** With `--media`, files in WhatsApp's `Message/Media` folder are
  only read; the copies are written to the output directory.
- **Local by default.** Only `analyse` uses the network; it sends pseudonymised text, the masked
  question and any roles from a subjects file to the selected provider, and nothing with `--dry-run`. `topics` uses on-device
  NaturalLanguage models, and `--media` never downloads anything.
- **Sensitive output.** Transcripts, stats and topic reports contain private conversations
  (including other people's messages), and the `_media` folders contain their photos, videos and
  voice notes. Store and share them accordingly.
- **Close WhatsApp for the most consistent snapshot** if you are exporting while it is syncing,
  although the WAL-aware copy normally handles an open app fine.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `Operation not permitted` | Grant your terminal **Full Disk Access** and restart it. |
| `could not auto-detect ChatStorage.sqlite` | Pass the database path with `--db`. |
| `table ZWACHATSESSION not found - is this a WhatsApp ChatStorage.sqlite?` | The file isn't a WhatsApp database, or the schema differs from the one this tool targets. |
| `no chat matches '...'` | Check the spelling, or try the phone number. A plain export (no `--party`) prints every chat title on the console. |
| `'...' matches N chats` | Be more specific: use the full name, the phone number or the JID. |
| `topics needs --party NAME` | `topics` needs exactly one chat. |
| `--media-root needs --media` | `--media-root` only makes sense together with `--media`. |
| `warning: no 'Media' folder found under ...` | The media isn't where the tool looked. Pass `--media-root` with the folder that contains `Media/` (by default `.../group.net.whatsapp.WhatsApp.shared/Message`). |
| Many `(file not on disk: ...)` lines | The files were never downloaded, were deleted, or live somewhere else (e.g. when exporting a copied database). Check one path by hand: `ls "<media root>/Media/..."`. |
| `(file not downloaded)` | The database has no local path for that media: it was never downloaded to this Mac. |
| `(file copy failed: ...)` | The copy itself failed: check free disk space and that the output folder is writable. |
| `could not detect the chat language` | Pass `--lang`, e.g. `--lang it`. |
| `warning: no part-of-speech model for 'xx'` | macOS has no noun tagger for that language. The tool falls back to all words of 5+ letters, which gives weak topics. Try another `--lang` or add many `--ignore` words. |
| `no analysable text messages in this chat` | The chat has no plain text messages with a valid date. |
| Many generic topics | Use `--ignore`. |
| Counts differ from the WhatsApp app | System events, undated messages and (for `topics`) all non-text messages are excluded. |

## Project layout and internals

```
WhatsApp/
├── Package.swift                     Swift package manifest (macOS 13+)
├── Sources/
│   ├── CSQLite/                      system-library target exposing sqlite3 to Swift
│   └── WhatsAppUtils/
│       ├── WhatsAppUtils.swift           entry point and subcommands
│       ├── ChatSelection.swift       shared options, date window, report helpers
│       ├── ChatStore.swift           database snapshot, queries, --party matching
│       ├── ExportCommand.swift       `export`
│       ├── ListCommand.swift         `list`
│       ├── StatsCommand.swift        `stats`
│       ├── TopicsCommand.swift       `topics`
│       └── AnalyseCommand.swift      `analyse` (uses AnalysisKit)
└── Tests/WhatsAppUtilsTests/         date window and fixture-database tests (`swift test`)

../Shared/AnalysisKit/                  reusable conversation analysis library
└── Sources/AnalysisKit/                provider interface, anonymisation, OpenAI and Anthropic adapters
```

`ChatSelection`, `ListCommand`, `StatsCommand` and `TopicsCommand` are identical in `WhatsApp` and
`Messages`: change both together. `Shared/AnalysisKit` is a local package dependency used for LLM
request handling and privacy processing; `Messages` and `Mail` can use the same library by adding
the same relative package dependency. The only third-party dependency in this package is
`swift-argument-parser`.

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

- **Text only for topics.** Voice notes, images and other media are invisible to `topics`.
- **Single-word topics.** Topics are single nouns; multi-word concepts are split, and near-synonyms
  ("job", "office") are separate topics.
- **Generic nouns** rank high in some languages until you add them to `--ignore`.
- **Language mixing.** Chats that mix languages are analysed with one language model.
- **Sender names can collide.** Two group members with the same display name are counted as one
  sender, and a contact literally named "Me" would merge with your own messages.
- **Schema dependence.** The tool targets the Core Data schema used by current WhatsApp versions.
  A future schema change may require updating the SQL.
- **Media is only copied if it is on disk.** Deleted/expired media is exported as a placeholder
  only, and media that was never downloaded is not fetched (see [Media export](#media-export---media)).
- **No media in `stats` / `topics`.** `--media` only applies to the export mode.

## Ideas for future work

- Rank topics by **distinctiveness** against all other chats, so generic words drop out
  automatically instead of needing `--ignore`.
- Merge near-duplicate topics with word embeddings (`NLEmbedding`).
- Support multi-word (noun-phrase) topics.
- Topic **timelines** (topic mentions per month per sender).
- Optional local-LLM backend (for example through a local server) for richer topic and tone
  analysis, kept strictly opt-in and on-device.
- CSV/JSON output for `stats` and `topics`.
- `--media` / `--media-root` for `messages-utils`, to restore the identical CLI.
- An HTML export that shows the copied images inline next to the messages.

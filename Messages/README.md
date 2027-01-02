# messages-utils

A small, macOS command-line tool (Swift) that reads the local Apple Messages
database (`chat.db`, iMessage and SMS) and can:

1. **Export** every conversation to a readable, one-file-per-conversation text transcript.
2. **Count messages** per sender per day, ISO week and month (`stats`).
3. **Extract the main topics** of a conversation, with who talks about them and when (`topics`).
4. **Ask an LLM questions** about selected conversation text (`analyse`, with OpenAI or Anthropic).

Exports, statistics and topic extraction run locally. `analyse` sends selected text messages to the
configured LLM provider. The tool never modifies your Messages data.

> `messages-utils` has **exactly the same command-line options** as its sibling
> `whatsapp-utils`, so the commands you know from one work unchanged on the other.
> See [Shared CLI with whatsapp-utils](#shared-cli-with-whatsapp-utils).

---

## Contents

- [Requirements](#requirements)
- [Build and install](#build-and-install)
- [Where the database lives](#where-the-database-lives)
- [Quick start](#quick-start)
- [Command-line reference](#command-line-reference)
- [Shared CLI with whatsapp-utils](#shared-cli-with-whatsapp-utils)
- [Selecting a chat with `--party`](#selecting-a-chat-with---party)
- [Export mode](#export-mode)
- [Statistics mode (`stats`)](#statistics-mode-stats)
- [Topic mode (`topics`)](#topic-mode-topics)
- [LLM analysis (`analyse`)](#llm-analysis-analyse)
- [Time zones](#time-zones)
- [Privacy and safety](#privacy-and-safety)
- [Troubleshooting](#troubleshooting)
- [Project layout and internals](#project-layout-and-internals)
- [Known limitations](#known-limitations)
- [Changes from earlier versions](#changes-from-earlier-versions)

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
cd Messages
swift build -c release
```

The binary is produced at `.build/release/messages-utils`. To use it from anywhere:

```bash
sudo cp .build/release/messages-utils /usr/local/bin/
messages-utils --help
```

Or run it without installing: `swift run messages-utils stats --party "+39 333 123 4567"`.

## Where the database lives

If you don't pass a database path, the tool looks, in order, for:

1. `~/Library/Messages/chat.db`
2. `./chat.db` (current directory)

You can also pass any `chat.db` path explicitly, for example a copy from another Mac.

**macOS privacy protection:** `~/Library/Messages` is protected. If you see
`Operation not permitted`, grant your terminal app **Full Disk Access**
(System Settings > Privacy & Security > Full Disk Access), then restart the terminal.

## Quick start

```bash
messages-utils                                   # export every chat (export is the default)
messages-utils list --sort count                 # which chats exist?
messages-utils --party "+39 333 123 4567" --from 2026-01-01 # export one chat, this year
messages-utils stats --party "+39 333 123 4567"             # messages per sender per day, week and month
messages-utils topics --party "+39 333 123 4567" -n 20      # the 20 most-discussed topics
messages-utils analyse --party "+39 333 123 4567" --question 'What plans did we make?'
```

## Command-line reference

```
messages-utils [export] [SELECTION] [-o|--output DIR] [--oldest-first]
messages-utils list    [SELECTION] [--format table|tsv|json] [--sort first|last|count|name]
messages-utils stats   [SELECTION]
messages-utils topics  [SELECTION] --party NAME [-n|--limit N] [--lang CODE] [--ignore W1,W2]...
messages-utils analyse [SELECTION] [--provider openai|anthropic] [--model MODEL] [--subject 'Name=alias,alias']... [--subjects-file PATH...]... [--redact TERM]... [--keep NAME]... [--max-input-tokens N] [--no-chunking] [--dry-run] [-q|--question QUESTION]
messages-utils analyse [SELECTION] [--provider openai|anthropic] [--model MODEL] [--subject 'Name=alias,alias']... [--subjects-file PATH...]... [--redact TERM]... [--keep NAME]... [--max-input-tokens N] [--no-chunking] [--dry-run] QUESTION  # legacy form

SELECTION: [--db PATH] [--party NAME] [--from DATE] [--to DATE] [--me NAME] [--utc]
```

| Option | Description |
| --- | --- |
| `--db PATH` | Path to `chat.db`. Auto-detected if omitted. |
| `--party NAME` | Only one chat. See [below](#selecting-a-chat-with---party). |
| `--from DATE`, `--to DATE` | Only messages in this window: `YYYY-MM-DD` (`--to` includes the whole day) or a date-time. Local time, or UTC with `--utc`. Undated messages are left out when either is given. |
| `--me NAME` | Label for your own messages (default `Me`). |
| `--utc` | Use UTC for dates, timestamps and day/week/month boundaries. |
| `-o`, `--output DIR` | `export`: output directory (default `./messages_export`). |
| `--oldest-first` | `export`: oldest to newest. The default is newest first. |
| `--format`, `--sort` | `list`: output format, and order (`last` by default). |
| `-q`, `--question <text>` | `analyse`: question to ask about selected conversations. Required unless supplied as the legacy positional question. Do not use both forms. |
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

## Shared CLI with whatsapp-utils

Both tools have the same subcommands and options. The differences: WhatsApp's `export` also has
`--media` and `--media-root`, and only WhatsApp has `--include-status`.

## Selecting a chat with `--party`

`--party NAME` always resolves to **exactly one** conversation. A conversation is everything that
shares one chat identifier, so the iMessage thread and the SMS thread with the same number are one
conversation.

1. Matching ignores case, accents and width differences.
2. A conversation matches if `NAME` equals (or, in the fallback step, is contained in) its **title**
   (the group name, or the number/e-mail for one-to-one chats), its **chat identifier**
   (`+393331234567`, `ana@example.com`, or `chat123456789` for groups), or the **phone number**
   written with any separators: `"+39 333 123 4567"` works.
3. An **exact** match wins. If there is none, a **partial** match is accepted only if it is unique.
   The partial step also looks at the **participants** of group chats, so a number that has no
   one-to-one conversation can still find the single group it belongs to.
4. If several conversations match, the tool lists them (with their identifiers) and asks you to be
   more specific:

   ```
   error: '+393339998888' matches 2 chats:
     - chat999  [chat999]
     - Weekend Trip  [chat555]
   Use a longer name, the phone number, the e-mail address or the full chat identifier to pick one.
   ```

Messages' database does not store contact names (they live in the Contacts app), so you select by
number, e-mail address or group name. Groups without a name are known by their `chatNNN...`
identifier; matching on a participant's number is usually the easier way to find them.

## Export mode

Run `export` (or no subcommand) to write one UTF-8 text file per conversation:

```bash
messages-utils                          # auto-detect DB, write to ./messages_export, newest first
messages-utils --db ~/chat.db -o ~/Desktop/chats --utc
messages-utils --party "Weekend Trip"   # export just one conversation
messages-utils --oldest-first           # chronological transcripts
```

The final line summarises the run:

```
Wrote 14 conversation file(s), 8120 messages -> /Users/you/messages_export
```

### File naming

- One-to-one: `<identifier>.txt`, e.g. `+393331234567.txt`.
- Groups: `group_<group name or chat identifier>.txt`.
- Characters outside letters, digits and `. + @ -` become `_`; a numeric suffix (`_2`, `_3`, ...)
  resolves any collision.

### Transcript format

```
Conversation: +393331234567
Type:         one-to-one
Participants: Me, +393331234567
Messages:     5
Order:        most recent first
========================================================================

[2026-10-12 00:05:00] +393331234567: Domani lavoro tutto il giorno

[2026-10-11 23:30:00] Me: [attachment: IMG_0001.heic]

[2026-10-05 11:00:00] +393331234567: Hello via blob

[2026-10-05 10:00:00] +393331234567: Ciao! come va?

[2026-10-05 09:00:00] Me: Ciao Ana
```

- Messages are listed **newest first** by default; `--oldest-first` reverses this. The `Order:`
  header line says which one was used.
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

## Statistics mode (`stats`)

Counts how many messages each sender wrote per **day**, per **ISO week** (Monday to Sunday,
labelled like `2026-W41 (2026-10-05)` with the Monday date) and per **month**.

```bash
messages-utils stats --party "Weekend Trip"
```

Illustrative output (names and numbers are made up):

```
Chat:      Weekend Trip
ID:        chat555
Type:      group
Messages:  412 from 3 senders (tapbacks and system events excluded)
Range:     2026-09-01 07:55:10 -> 2026-11-07 22:03:31 (CET)
========================================================================

Total per sender
----------------
Me                190   46.1%
+393339998888     142   34.5%
+393331234567      80   19.4%

Messages per month
------------------
Month    Me  +393339998888  +393331234567  Total
2026-09  80             60             37    177
2026-10  95             70             37    202
2026-11  15             12              6     33
```

Behaviour worth knowing:

- Each section is a **table** (one row per period, one column per sender, `-` for zero) when the
  conversation has up to **6 senders**. Larger groups would make the table too wide, so each
  period is printed as a short **list** of senders instead.
- Only periods with at least one message are listed.
- **Counted:** messages with text and/or attachments. **Not counted:** tapbacks, group events,
  empty messages, and messages with no valid date (their number is reported in a `Note:` line).
- Without `--party`, every conversation gets its own report, separated by blank lines. For
  long-lived chats the daily section can be long; redirect to a file or pipe through `less`.

## Topic mode (`topics`)

Lists the topics most discussed in **one** conversation, found entirely on-device.

```bash
messages-utils topics --party "Weekend Trip"
messages-utils topics -n 30 --party "+39 333 123 4567" --lang it --ignore cosa,volta,giorno,roba
```

### How topics are found

1. Only **text messages** are used (attachment-only messages, link-only messages, tapbacks and
   group events have no usable text). URLs are stripped and newlines collapsed.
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
Messages:  1180 text messages analysed (attachments, link-only messages, tapbacks and system events skipped)
Range:     2025-01-03 -> 2026-11-07 (CET)
========================================================================
Top 15 topics: nouns found in the most messages (a message counts once per topic)

 1. lavoro  -  87 messages  |  2025-02-11 -> 2026-10-28  |  peak 2026-05 (14)
      +393331234567 47 (54%), Me 40 (46%)
      e.g. [2026-05-12] Me: "Domani riunione con il cliente, devo preparare la presentazione e..."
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

## LLM analysis (`analyse`)

`analyse` sends selected non-empty text messages, in chronological order, to an LLM and prints its
answer. The normal selection options apply: use `--party` for one conversation, `--from` and `--to`
for a date window, or omit `--party` to include every conversation.
Pass exactly one question with `-q` / `--question` (recommended) or as a positional argument for
compatibility with existing commands.

```zsh
read -s "OPENAI_API_KEY?Paste OpenAI API key: "
printf '\n'
export OPENAI_API_KEY
messages-utils analyse --party "+39 333 123 4567" --from 2026-01-01 --question 'What decisions did we make?'
messages-utils analyse --db ~/chat.db --model gpt-4.1 --question 'Summarize the main disagreements.'
unset OPENAI_API_KEY
```

The silent prompt keeps the key out of shell history and does not echo it while you type. The key is
read from `OPENAI_API_KEY` and is not stored or passed as a CLI argument. Unset the variable when
finished. Before sending, `AnalysisKit` pseudonymises conversation and participant labels and
replaces matching labels, emails, phone numbers and URLs in message text and in the question. Narrow the selection with `--from`, `--to` or `--party` to
reduce the amount sent. The pseudonyms in the answer are restored locally;
email, phone and URL placeholders remain redacted. Dates remain available. This reduces direct
identifiers but cannot guarantee anonymity, because content and context can still identify people.
Attachments without text are not included.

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
messages-utils analyse --party "+39 333 123 4567" --provider anthropic -q 'What was agreed?'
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
messages-utils analyse --party "+39 333 123 4567" --no-chunking --dry-run -q 'What was agreed?'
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
in the conversation, and `--subject 'Name'` works without aliases. Aliases cannot contain commas, and two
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
messages-utils analyse --party "+39 333 123 4567" --dry-run \
  --subject 'Ana López=Ana,+39 333 123 4567' --question 'What did Ana promise?'
```

If the question contains a personal name that nothing masks, a warning goes to stderr. The name is
still sent. Mask it with `--subject`, or use `--keep` to send it without the warning. Detection is
on-device and best-effort: it misses many names, especially lowercase ones, so check with
`--dry-run` when it matters.

Messages labels people by number or email address, so `--subject` or a subjects file is how to ask
about them by name.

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
messages-utils analyse --party "+39 333 123 4567" --subjects-file ~/Private/people.json --dry-run \
  -q 'What did Ana say about Falcon?'
```

### When someone shows up as `Participant N`

A sender who matches nobody you listed is a `Participant N`, numbered by first appearance. To make them
one of your people, add their label to that person's `aliases`:

1. Run with `--dry-run` and find the label in the mapping, such as `Participant 1 = +39 333 123 4567`.
2. Add it to the person: `{"name": "Ana López", "aliases": ["Ana", "+39 333 123 4567"]}`. For one run, use
   `--subject 'Ana López=+39 333 123 4567'`.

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
messages-utils analyse --party "+39 333 123 4567" --subjects-file ~/Private/people.json \
  --redact 'Via Roma 12' --keep 'Project Falcon' --dry-run -q 'What did Ana say about Falcon?'
```

- Both are repeatable and take one term each. They match whole words and ignore case, so "Falcon" does
  not cover "Falcons".
- `--keep` needs the full name. With a subject's alias it stops and tells you the name to use.
- Redacting a term that is part of a name sent in the clear is an error. So is "Me" in either option.

## Time zones

By default all timestamps and day/week/month boundaries use your **local time zone**; the zone
abbreviation is printed in each report header. `--utc` switches everything to UTC, which is useful
for reproducible results across machines. Weeks follow the **ISO 8601** calendar (Monday-Sunday,
week 1 contains the first Thursday), so a week can belong to a different ISO year than its
calendar year near January 1.

## Privacy and safety

- **Read-only.** The tool copies `chat.db` (plus its `-wal` and `-shm` side files, if present, so
  recent messages are included) into a temporary directory, opens the **copy** read-only, and
  deletes the temporary directory when it exits. Your original database is only ever read by the
  file copy.
- **Local by default.** Only `analyse` uses the network; it sends pseudonymised text, and any roles from
  a subjects file, to the selected provider. `topics` uses on-device NaturalLanguage models.
- **Sensitive output.** Transcripts, stats and topic reports contain private conversations
  (including other people's messages). Store and share them accordingly.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `Operation not permitted` / `Unable to copy chat.db` | Grant your terminal **Full Disk Access** and restart it. |
| `could not auto-detect chat.db` | Pass the database path with `--db`. |
| `table chat not found - is this a Messages chat.db?` | The file isn't a Messages database, or its schema differs from the one this tool targets. |
| `no chat matches '...'` | Check the spelling or try the phone number / e-mail. Contact names are not available (see above). A plain export (no `--party`) writes one file per conversation, named after its identifier. |
| `'...' matches N chats` | Be more specific: use the full number, e-mail or chat identifier. |
| `topics needs --party NAME` | `topics` needs exactly one conversation. |
| `could not detect the chat language` | Pass `--lang`, e.g. `--lang it`. |
| `warning: no part-of-speech model for 'xx'` | macOS has no noun tagger for that language. The tool falls back to all words of 5+ letters, which gives weak topics. Try another `--lang` or add many `--ignore` words. |
| `no analysable text messages in this chat` | The conversation has no plain text messages with a valid date. |
| Message text missing in an export | The text is only in `attributedBody` and could not be decoded; the decoder is best-effort (see limitations). |
| Counts differ from the Messages app | Tapbacks, group events and empty messages are excluded; for `topics` all non-text messages are too. |

## Project layout and internals

```
Messages/
├── Package.swift                     Swift package manifest (macOS 13+)
├── Sources/
│   ├── CSQLite/                      system-library target exposing sqlite3 to Swift
│   └── MessagesUtils/
│       ├── MessagesUtils.swift           entry point and subcommands
│       ├── ChatSelection.swift       shared options, date window, report helpers
│       ├── ChatStore.swift           database snapshot, queries, --party matching
│       ├── ExportCommand.swift       `export`
│       ├── ListCommand.swift         `list`
│       ├── StatsCommand.swift        `stats`
│       ├── TopicsCommand.swift       `topics`
│       └── AnalyseCommand.swift      `analyse` via `Shared/AnalysisKit`
└── Tests/MessagesUtilsTests/         date window and fixture-database tests (`swift test`)
```

`ChatSelection`, `ListCommand`, `StatsCommand` and `TopicsCommand` are identical in `WhatsApp` and
`Messages`: change both together. The only third-party dependency is `swift-argument-parser`.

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
- **Text only for topics.** Photos, audio and other attachments are invisible to `topics`.
- **Single-word topics.** Topics are single nouns; multi-word concepts are split and near-synonyms
  are separate topics. Generic nouns rank high until you add them to `--ignore`.
- **Sender names can collide.** Two senders with the same label count as one, and a participant
  literally labelled like your `--me` value would merge with your own messages.
- **Schema dependence.** The tool targets the `chat.db` schema of current macOS versions; a future
  change may require updating the SQL.

## Changes from earlier versions

A clean break: the executable is now `messages-utils`, with `export`, `list`, `stats` and `topics`
subcommands. `--stats` and `--topics N` became `stats` and `topics -n N`, the database path moved to
`--db`, and `--out` and `--include-status` were removed. `--from` and `--to` are new.

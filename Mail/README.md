# mail-utils

Command-line utilities for Apple Mail (Swift). Five subcommands:

1. **Export** email threads as Markdown and/or HTML, one file per thread (`export`).
2. **List** the threads found in Mail, with email counts, participants and date ranges, without writing anything (`list`).
3. **Count emails** per sender per day, ISO week and month (`stats`).
4. **Extract the main topics** of the threads of an address (`topics`).
5. **Ask an LLM questions** about selected email threads (`analyse`, with OpenAI or Anthropic).

Exports, lists, statistics and topic extraction run locally. `analyse` sends selected email text to
the configured LLM provider. The tool never modifies your Mail data.

---

## Contents

- [Requirements](#requirements)
- [Build and install](#build-and-install)
- [Where the data lives](#where-the-data-lives)
- [Quick start](#quick-start)
- [Command-line reference](#command-line-reference)
- [Selecting Mail mailboxes with `--mailbox`](#selecting-mail-mailboxes-with---mailbox)
- [Selecting threads with `--party` and `--only`](#selecting-threads-with---party-and---only)
- [Export mode](#export-mode)
- [List mode](#list-mode)
- [Statistics mode (`stats`)](#statistics-mode-stats)
- [Topic mode (`topics`)](#topic-mode-topics)
- [LLM analysis (`analyse`)](#llm-analysis-analyse)
- [Time zones](#time-zones)
- [Privacy and safety](#privacy-and-safety)
- [Troubleshooting](#troubleshooting)
- [Project layout and internals](#project-layout-and-internals)
- [Known limitations](#known-limitations)

---

## Requirements

| Item | Requirement |
| --- | --- |
| OS | macOS 13 (Ventura) or later |
| Toolchain | Swift 5.9+ (Xcode or the Command Line Tools) |
| Libraries | System `sqlite3` and [swift-argument-parser](https://github.com/apple/swift-argument-parser), which SwiftPM fetches on the first build. |
| Permissions | **Full Disk Access** for your terminal (see [Where the data lives](#where-the-data-lives)) |

## Build and install

```sh
swift build -c release
.build/release/mail-utils --help
.build/release/mail-utils export --help
```

To use it from anywhere, copy the binary to a directory on your `PATH`:

```sh
cp .build/release/mail-utils ~/.local/bin/
```

## Where the data lives

If you don't pass `--mail-directory`, the tool uses the newest `~/Library/Mail/V*` folder (for example `~/Library/Mail/V10`). This folder contains the local data for your Mail accounts and mailboxes. Inside it:

- `MailData/Envelope Index` is the SQLite database with the metadata (people, dates, subjects, conversations).
- The `.emlx` files next to it hold the message bodies.

`--mail-directory` accepts a version folder or its parent, so a backup such as `/Volumes/Backup/Library/Mail/V10` works too.

**macOS privacy protection:** `~/Library/Mail` is protected. Your terminal needs **Full Disk Access** (System Settings → Privacy & Security → Full Disk Access) to read it. Restart the terminal after enabling it.

## Quick start

```sh
# Emails per sender per day, week and month
mail-utils stats --party alice@example.com --my-address me@example.com

# The 20 most-discussed topics with alice
mail-utils topics --party alice@example.com --limit 20

# Ask a question about selected threads
mail-utils analyse --party alice@example.com --question 'What deadlines did we agree on?'

# Run each command against the Case mailbox, with optional address and date filters
mail-utils export --mailbox Case --party alice@example.com --from 2025-01-01
mail-utils list --mailbox Case --to 2025-12-31
mail-utils stats --mailbox Case --party alice@example.com
mail-utils topics --mailbox Case --from 2025-01-01 --to 2025-12-31
mail-utils analyse --mailbox Case --party alice@example.com --question 'What deadlines did we agree on?'

# Which threads exist?
mail-utils list
mail-utils list --party alice@example.com --sort last

# Every thread alice@example.com took part in (as From, To, Cc or Bcc), in 2024
mail-utils export --party alice@example.com --from 2024-01-01 --to 2024-12-31 -o ~/Desktop/alice-2024

# Same threads as browsable HTML pages (or --format both for .md and .html side by side)
mail-utils export --party alice@example.com --format html -o ~/Desktop/alice-html

# Within those threads, keep only the emails that actually involve alice
mail-utils export --party alice@example.com --only

# Threads involving both addresses
mail-utils export --party alice@example.com --party bob@example.org

# Mail data somewhere other than the default (e.g. a backup)
mail-utils export --mail-directory /Volumes/Backup/Library/Mail/V10
```

## Command-line reference

```
mail-utils export [SELECTION OPTIONS] [-o|--output DIR] [--format markdown|html|both] [-v|--verbose]
mail-utils list   [SELECTION OPTIONS] [--format table|tsv|json] [--sort first|last|count|subject]
mail-utils stats  [SELECTION OPTIONS] [REPORT OPTIONS]
mail-utils topics [SELECTION OPTIONS] [REPORT OPTIONS] [-n|--limit N] [--lang CODE] [--ignore WORD,WORD]...
mail-utils analyse [SELECTION OPTIONS] [REPORT OPTIONS] [--provider openai|anthropic] [--model MODEL] [--subject 'Name=alias,alias']... [--subjects-file PATH...]... [--redact TERM]... [--keep NAME]... [--max-input-tokens N] [--no-chunking] [--dry-run] [-q|--question QUESTION]
mail-utils analyse [SELECTION OPTIONS] [REPORT OPTIONS] [--provider openai|anthropic] [--model MODEL] [--subject 'Name=alias,alias']... [--subjects-file PATH...]... [--redact TERM]... [--keep NAME]... [--max-input-tokens N] [--no-chunking] [--dry-run] QUESTION  # legacy form

REPORT OPTIONS:
  [--my-address ADDRESS]... [--me NAME] [--utc]

SELECTION OPTIONS:
  [-m|--mail-directory PATH] [--mailbox NAME_OR_PATH]... [--from DATE] [--to DATE] [--party ADDRESS]...
  [--only] [--min-messages N] [--include-deleted]
```

### Selection options (all subcommands)

The selected `--mail-directory` is a complete Mail data store (`V*` folder). Commands include
messages from all of its mailboxes unless narrowed with `--mailbox`, `--party`, `--from` or `--to`.

| Option | Meaning |
|---|---|
| `-m, --mail-directory <path>` | A `V*` folder (e.g. `~/Library/Mail/V10`) or its parent. Default: newest `~/Library/Mail/V*`. |
| `--mailbox <name-or-path>` | Only messages filed in a mailbox. Repeat for a union of mailboxes. Accepts a mailbox name such as `Case`, a nested path such as `INBOX/Case`, or a full Mail mailbox URL to disambiguate matching names. See [Selecting Mail mailboxes](#selecting-mail-mailboxes-with---mailbox). |
| `--from <date>` / `--to <date>` | Date window on email timestamps. `YYYY-MM-DD` (local time; `--to` includes the whole day) or ISO 8601 date-time. A thread keeps only its emails inside the window, and its counts and timestamps describe that window. |
| `--party <address>` | Only threads in which this address took part, as sender, To, Cc or Bcc of an email in the selected mailbox(es) and date window. The whole matching thread is kept, including emails between other people that also match the other filters. Repeat the option to require all of the addresses. |
| `--only` | Needs `--party`. Within each thread, keeps only the emails that feature the party address in From, To, Cc or Bcc; emails of the same thread between other people are left out. With several `--party` options an email must feature all of them. Emails, timestamps, participants and per-participant counts then describe just the emails kept. |
| `--min-messages <n>` | Skip threads with fewer than *n* emails. |
| `--include-deleted` | Include emails Mail has flagged as deleted. |

### `analyse` options

| Option | Meaning |
|---|---|
| `-q, --question <text>` | Question to ask about the selected threads. Required unless supplied as the legacy positional question. Do not use both forms. |
| `--my-address <address>` | One of your own addresses, so that the model knows who "I" is. Repeatable. See [Notes](#notes-sent-with-the-question). |
| `--me <name>` | Label for your own emails (default `Me`). Needs `--my-address`. |
| `--provider` | LLM provider: `openai` (default) or `anthropic`. See [Providers](#providers). |
| `--model` | Model name. Default: `gpt-5.4-mini`, or `claude-opus-5-6` with `--provider anthropic`. |
| `--subject 'Name=alias,alias'` | Give all of a person's identifiers one pseudonym. Repeatable. |
| `--subjects-file <path>` | JSON files of people and entities to mask or keep. Takes several, such as `./*.json`. Repeatable. See [Subjects file](#subjects-file). |
| `--redact <term>` | Mask a term in this run. Repeatable. See [Overrides](#overrides-for-one-run). |
| `--keep <name>` | Send a name in the clear in this run. Repeatable. |
| `--max-input-tokens <number>` | Most input tokens per request, instead of the model's own limit. See [Large selections](#large-selections). |
| `--no-chunking` | Stop with an error if the selection does not fit in one request, instead of splitting it. |
| `--dry-run` | Print the mapping, estimated size, notes, masked question and masked transcript. No API call or key. |

### `export` options

| Option | Meaning |
|---|---|
| `-o, --output <path>` | Output directory. Default: `./mail-export`. Files go into a subfolder named after the `--party` address (or `all`). |
| `--format markdown\|html\|both` | File format. Default `markdown`. `both` writes the `.md` and `.html` files side by side, with `index.md` and `index.html`. |
| `-v, --verbose` | Print every thread written and list emails whose body could not be found. |

### `list` options

| Option | Meaning |
|---|---|
| `--format table\|tsv\|json` | Default `table`. Table and TSV include the participant email addresses after the subject. TSV fields are emails, participant count, first, last, conversation id, subject and participant email addresses. `json` lists every participant with address, display name and emails sent. |
| `--sort first\|last\|count\|subject` | `first` (default): oldest first email first. `last`: most recent latest email first. `count`: most emails first. `subject`: alphabetical. |

Notes:

- `export` and `list` accept the same selection options, so `list` shows exactly the threads `export` would write.
- Progress and diagnostics go to **stderr**; the `list` result goes to **stdout**, so it can be piped or redirected.

## Selecting Mail mailboxes with `--mailbox`

In Apple Mail, a mailbox is the item shown in the sidebar under an account. `--mail-directory` chooses the local Mail data store; `--mailbox` narrows a command to messages filed in one or more of those mailboxes. The option works with `export`, `list`, `stats`, `topics` and `analyse`. It can be combined with `--party`, `--from`, `--to`, `--only` and the other selection options.

```sh
# Messages filed in the Case mailbox
mail-utils list --mailbox Case

# Combine a mailbox with an address and date window
mail-utils export --mailbox Case --party alice@example.com --from 2025-01-01 --to 2025-12-31

# Select the union of two mailboxes
mail-utils stats --mailbox Case --mailbox Projects

# Analyse only the selected mailbox and address
mail-utils analyse --mailbox Case --party alice@example.com --question 'What deadlines did we agree on?'
```

Mailbox matching ignores case and accents. A name matches only when it identifies one mailbox. If a name is ambiguous, the command lists the matching paths and Mail URLs. Use a nested path such as `INBOX/Case` to be more specific, or pass the full Mail mailbox URL shown in the error. Repeating `--mailbox` combines the selected mailboxes. An email filed in more than one selected mailbox is still included once.

Without `--mailbox`, commands search all mailboxes in the selected Mail data store. The mailbox's account is part of its Mail URL, so a duplicate name under another account can be disambiguated with the full URL.

## Selecting threads with `--party` and `--only`

`--party` keeps every thread in which the address took part, with all of its emails. Adding `--only` narrows each thread to the emails that feature the address. The two modes give different results on the same data.

### What `--only` does

Take a thread with four emails: alice writes to bob, bob writes to carol, carol writes to alice and bob (Cc), and bob writes to carol again.

| | Emails kept | Participants |
|---|---|---|
| `--party alice` | all 4 | alice, bob, carol |
| `--party alice --only` | the 1st and the 3rd, the two that list alice | alice, bob, carol |
| `--party alice --party bob --only` | the 1st and the 3rd, the two that list both | alice, bob, carol |

With `--only` the thread file, the index and `list` all describe the emails kept: the email count, the earliest and latest timestamp, the participants and the "emails sent" table. A thread in which the address appears on no email at all disappears from the result, as it does without `--only`. `--min-messages` is applied after the narrowing.

## Export mode

`export` reads Mail's `Envelope Index` (from a private temporary copy) and the `.emlx` message files next to it, groups the emails into threads and writes one file per thread.

### Output folders

Exports go into a subfolder of the output directory named after the `--party` address, so several people can share one output folder without mixing. Inside it is one flat list of thread files, plus an index:

```
mail-export/
└── alice@example.com/
    ├── index.md
    ├── 2024-03-02_091500_project-kickoff_thread1234.md
    └── 2024-03-05_142210_invoice-march_thread1260.md
```

The subfolder is the address as given (lowercased); with `--only` it gets an `__only` suffix (`alice@example.com__only`) so a filtered export never mixes with a full export of the same person. With several `--party` options the addresses are joined with `__` (`alice@example.com__bob@example.org`), and without `--party` the folder is called `all`. Each folder has its own `index` listing only its threads. Re-running with the same party overwrites files with the same names; delete the folder first if you changed the filters and want a clean result.

### Thread file format

Each thread file starts with a summary, then the emails in chronological order:

```
# Project kickoff

- **Earliest email:** 2024-03-02T09:15:00Z
- **Latest email:** 2024-03-09T16:40:12Z
- **Emails:** 7
- **Participants:** 3
- **Mail conversation id:** 1234

| Participant | Emails sent |
|---|---:|
| Alice (alice@example.com) | 4 |
| Bob (bob@example.org) | 3 |
| Carol (carol@example.net) | 0 |

---

## 1. 2024-03-02T09:15:00Z — Alice (alice@example.com)
- **To:** Bob (bob@example.org), Carol (carol@example.net)
...
```

- Participants are everyone who sent or received at least one email in the thread (From, To, Cc, Bcc). "Emails sent" is 0 for people who only received.
- File names are `<first email's UTC timestamp>_<subject slug>_thread<id>.md`, so alphabetical order is chronological. All times are UTC. A file's creation date is its first email and its modification date its last.
- Emails are grouped by Mail's `conversation_id`. An email Mail did not assign to a conversation becomes a one-email thread (file name ends in `msg<id>`).
- The body is in a fenced `text` block so quoting and line wraps survive intact. HTML-only emails are converted to plain text. The subject is repeated under an email's heading only when it differs from the thread's beyond a `Re:`/`Fwd:` prefix.
- The same email filed in several mailboxes is exported once.

### HTML output

`--format html` writes each thread as a self-contained page for people who would rather not read Markdown:

- Same content as the Markdown file: timestamps, email count, participants table with emails sent, then the emails in order. `index.html` links to every thread with relative links, so the folder can be moved, zipped or shared as is.
- One file, inline styles, no JavaScript, no remote content. It follows the system light/dark setting and prints cleanly.
- Email bodies are always shown as escaped plain text with wrapping lines. The sender's own HTML is never rendered, so opening an export can't load tracking pixels, remote images or scripts. HTML-only emails are converted to plain text first, so newsletters lose their layout.
- Quoted replies are folded: a run of three or more lines starting with `>` becomes a "Show quoted text (N lines)" toggle, using the browser's built-in `<details>` element. The "On … wrote:" line stays visible above it. This only recognises `>`-style quoting; Outlook-style quoting (a "From: … Sent: …" block with no `>` marks) is left as is. If an email consists only of quoted lines, nothing is folded.
- Printing: folded quotes stay folded (the printout is shorter); open the toggles first if you want them in the printout.

## List mode

`list` shows which threads exist, with email counts, participant counts, date ranges, subjects and participant email addresses, without writing anything. It accepts the same selection options as `export`:

```sh
mail-utils list
mail-utils list --party alice@example.com --sort last
mail-utils list --mailbox Case --from 2025-01-01 --party alice@example.com
```

Choose the output with `--format table|tsv|json` and the order with `--sort first|last|count|subject` (see [`list` options](#list-options)). The number of threads is printed to stderr when the list is done.

## Statistics mode (`stats`)

Counts the emails each sender wrote per day, ISO week (Monday to Sunday) and month, as one combined report over all selected threads.

```sh
mail-utils stats --party alice@example.com --only --my-address me@example.com --me Marco
```

- With `--party`, whole threads are counted, including emails between other people. Add `--only` to count only emails featuring the address.
- Senders are told apart by address. `--my-address` (repeatable) merges your own addresses under `--me` (default `Me`).
- Up to 6 senders are shown as a table, more as a list per period.
- The report goes to stdout and progress to stderr, so it can be redirected to a file.

## Topic mode (`topics`)

Lists the nouns found in the most emails, with dates, peak month, who mentions them and an example.
It runs on-device with Apple's NaturalLanguage framework. Without `--party`, it analyzes every
selected thread in the Mail data store; `--mailbox`, `--from`, `--to`, `--min-messages` and
`--include-deleted` still apply.

```sh
mail-utils topics --party alice@example.com --lang it --ignore cosa,grazie,saluti
mail-utils topics --mailbox Case --from 2025-01-01 --to 2025-12-31 --lang en
mail-utils topics --from 2025-01-01 --to 2025-12-31 --lang en
```

- Only the newly written text of each email is analysed, plus each thread's subject once.
- A noun becomes a topic if it appears in at least 5 emails; an email counts once per noun.
- `-n, --limit` sets the number of topics (default 15). `--lang` overrides language detection.
- The report says how many emails had no `.emlx` file; for those, only a thread's subject can contribute.
- Removing quotes is best-effort: `>` lines, HTML blockquotes, "On … wrote:", Outlook "From: / Sent:" blocks, forwarded-message markers and `--` signatures are recognised. Forwarded content after a marker is not analysed. Disclaimers and unmarked signatures remain; use `--ignore` for the noise they add.

## LLM analysis (`analyse`)

`analyse` sends text from selected emails, in chronological order within their threads, to an LLM
and prints its answer. It applies the same `--mailbox`, `--party`, `--only`, date, minimum-message and
deleted-message filters as other Mail commands. Without `--party`, it includes all selected threads.
Pass exactly one question with `-q` / `--question` (recommended) or as a positional argument for
compatibility with existing commands.

```zsh
read -s "OPENAI_API_KEY?Paste OpenAI API key: "
printf '\n'
export OPENAI_API_KEY
mail-utils analyse --party alice@example.com --from 2025-01-01 --question 'What deadlines did we agree on?'
mail-utils analyse --mail-directory /Volumes/Backup/Library/Mail/V10 --model gpt-4.1 --question 'Summarize these threads.'
unset OPENAI_API_KEY
```

The silent prompt keeps the key out of shell history and does not echo it while you type. The key is
read from `OPENAI_API_KEY`; unset the variable when finished. It is not stored in the package or
passed as a CLI argument.

Before sending, `AnalysisKit` pseudonymises thread subjects and participant labels, then replaces
matching labels, email addresses, phone numbers and URLs in email bodies and in the question. The pseudonym mapping stays in
memory for this command, and matching thread and participant pseudonyms in the answer are restored
locally. Email, phone and URL placeholders remain redacted, and dates are retained. This reduces
direct identifiers but cannot guarantee anonymity because message content can still identify people.
Attachments are not included. If an `.emlx` body is unavailable, the Mail database snippet is used
when present.

Narrow the selection with `--mailbox`, `--party`, `--from` or `--to` to reduce the amount sent. The
resulting pseudonymised text is handled under the provider's data policies.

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
mail-utils analyse --party alice@example.com --provider anthropic -q 'What was agreed?'
unset ANTHROPIC_API_KEY
```

If Claude's safety filter declines a request to an Opus, Fable or recent Sonnet model, the API may pass
it to another Claude model. If that does not help, the command says that Claude declined.

### Large selections

The whole selection is sent in one request if it fits in the model's input limit, which is known for
current models (272,000 tokens for `gpt-5.4-mini`, 936,000 for `claude-opus-5-6`). For any other model
50,000 tokens are assumed; set the real limit with `--max-input-tokens`.

A larger selection is split between threads or days where possible. The model extracts dated evidence with
short quotes from each part, and then answers from that evidence. A warning says so, because details
can be lost: the answer is no longer based on the full text.

- To avoid splitting, narrow the selection with `--mailbox`, `--party`, `--from` or `--to`, or choose a model with a larger limit.
- `--no-chunking` stops with an error instead of splitting.
- A lower `--max-input-tokens` forces smaller parts. Try it for questions that need a complete list,
  as models can overlook details in very long inputs. It also helps if a request exceeds your
  account's tokens per minute.
- `--dry-run` shows the estimated size and the number of parts.

Some models charge more for the whole request once it exceeds a certain size: many OpenAI models above
272,000 tokens, and `claude-haiku-5-5` above 100,000. Set `--max-input-tokens` to that size to stay
below it.

```zsh
mail-utils analyse --party alice@example.com --no-chunking --dry-run -q 'What was agreed?'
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
a sender, and `--subject 'Name'` works without aliases. Aliases cannot contain commas, and two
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
mail-utils analyse --party alice@example.com --dry-run \
  --subject 'Alice Rossi=Alice,alice@example.com,+39 333 123 4567' \
  --question 'What did Alice agree to?'
```

If the question contains a personal name that nothing masks, a warning goes to stderr. The name is
still sent. Mask it with `--subject`, or use `--keep` to send it without the warning. Detection is
on-device and best-effort: it misses many names, especially lowercase ones, so check with
`--dry-run` when it matters.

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
mail-utils analyse --party alice@example.com --subjects-file ~/Private/people.json --dry-run \
  -q 'What did Ana say about Falcon?'
```

### When someone shows up as `Participant N`

A sender who matches nobody you listed is a `Participant N`, numbered by first appearance. To make them
one of your people, add their label to that person's `aliases`:

1. Run with `--dry-run` and find the label in the mapping, such as `Participant 1 = ana@example.com`.
2. Add it to the person: `{"name": "Ana López", "aliases": ["Ana", "ana@example.com"]}`. For one run, use
   `--subject 'Ana López=ana@example.com'`.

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

- The first line tells the model which participant is you. It needs `--my-address`: without it, a question
  like "What did I promise?" has no clear answer. It is left out if you sent nothing in the selection.
- A `role` is sent only if its subject appears in the selection or in the question.
- Names in a role are masked like those in the question, so "Ana's sister" does not reveal Ana.

```sh
mail-utils analyse --party alice@example.com --my-address me@example.com \
  --subjects-file ~/Private/people.json --dry-run -q 'What did I promise Ana?'
```

**Roles are sent to the provider, and a role can identify someone by itself** ("the mayor of Siena"). Keep
them general, and check the notes with `--dry-run`.

### Overrides for one run

| Option | Effect |
|---|---|
| `--redact TERM` | Masks a term as `Entity N` and restores it in the answer. If it identifies a kept subject, that subject is masked in this run. If a subject already masks it, nothing changes. |
| `--keep NAME` | Sends a name in the clear. If a subject has that name, it is kept in this run, and its aliases are replaced by the name. |

```sh
mail-utils analyse --party alice@example.com --subjects-file ~/Private/people.json \
  --redact 'Via Roma 12' --keep 'Project Falcon' --dry-run -q 'What did Ana say about Falcon?'
```

- Both are repeatable and take one term each. They match whole words and ignore case, so "Falcon" does
  not cover "Falcons".
- `--keep` needs the full name. With a subject's alias it stops and tells you the name to use.
- Redacting a term that is part of a name sent in the clear is an error. So is "Me" in either option.

## Time zones

- `--from` and `--to` written as a bare `YYYY-MM-DD` are interpreted in your **local time zone**, and `--to` includes the whole day. An ISO 8601 date-time (for example `2024-03-02T09:15:00Z`) is taken as written.
- `stats` and `topics` group and print dates in **local time**, or UTC with `--utc`.
- **All times in `export` and `list` output are UTC**: the timestamps inside thread files, the index, `list` output and the timestamp at the start of each file name.

## Privacy and safety

- **Read-only.** The `Envelope Index` database (plus its `-wal` / `-shm` files) is copied to a temporary folder and read from there. Mail's live database is never opened, locked or checkpointed. The copy is deleted afterwards.
- **Local by default.** Only `analyse` uses the network; it sends pseudonymised text, and any roles from
  a subjects file, to the selected provider.
- **Analysis privacy.** Pseudonymisation reduces direct identifiers but does not guarantee anonymity; message content and context can still identify people.
- **Safe to open.** HTML exports contain no scripts or remote content, and the sender's own HTML is never rendered.
- **Sensitive output.** Exports contain private correspondence (including other people's emails). Store and share them accordingly.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `Could not find Mail's "MailData/Envelope Index" under …` | Your terminal probably lacks Full Disk Access (see [Where the data lives](#where-the-data-lives)). Otherwise point `--mail-directory` at the right folder. |
| `Could not copy … Envelope Index` | A permissions error: grant Full Disk Access to your terminal and try again. |
| `No matching threads found.` | Nothing matches the selection. Loosen `--from` / `--to` / `--party` / `--min-messages`, or preview with `mail-utils list`. |
| `--only needs at least one --party.` | `--only` only works together with `--party`. |
| `--from must not be later than --to.` | Swap the dates. |
| `--min-messages must be at least 1.` | Use 1 or more. |
| `Body not found for N emails (headers and snippet were written instead)` | No matching `.emlx` was found (not downloaded, or only a partial copy). Use `--verbose` to list them. |
| Quoted replies aren't folded in HTML | Only `>`-style quoting is recognised (see [HTML output](#html-output)). |
| Threads look wrong | Threads are built on `messages.conversation_id`; that column is where to look (see [Assumptions to verify on your data](#assumptions-to-verify-on-your-data)). |

## Project layout and internals

```
Mail/
├── Package.swift                     Swift package manifest (macOS 13+)
├── README.md                         this file
├── Sources/
│   └── MailUtils/
│       ├── MailUtils.swift           entry point: `mail-utils` and its subcommands
│       ├── SelectionOptions.swift    shared selection options, date parsing, loading
│       ├── MailboxSelection.swift    resolves mailbox names and paths to Mail URLs
│       ├── ExportCommand.swift       `export`
│       ├── ListCommand.swift         `list`
│       ├── StatsCommand.swift        `stats`
│       ├── TopicsCommand.swift       `topics`
│       ├── AnalyseCommand.swift      `analyse` via `Shared/AnalysisKit`
│       ├── ReportOptions.swift       options and layout shared by `stats` and `topics`
│       ├── QuoteStripper.swift       removes quoted history and signatures
│       ├── Models.swift              errors, logging, Mail location, message and thread model
│       ├── SQLite.swift              read-only SQLite wrapper, database snapshot
│       ├── MailStore.swift           the Envelope Index queries
│       ├── EmlxIndex.swift           .emlx index and matching emails to files
│       ├── MIME.swift                MIME parsing and .emlx reader
│       ├── ThreadDocument.swift      per-thread data, text helpers, name formatting
│       ├── Exporter.swift            writes thread files and indexes
│       ├── MarkdownRenderer.swift    Markdown output
│       └── HTMLRenderer.swift        HTML output
└── Tests/
    ├── MailUtilsTests.swift          XCTest suites (text helpers, MIME/.emlx parsing, threading, file matching)
    └── ReportTests.swift             date buckets and quote stripping
```

### How it works

- The `Envelope Index` SQLite database (plus its `-wal`/`-shm` files) is copied to a temp folder and read from there. Mail's live database is never opened.
- Metadata (people, dates, subject, conversation) comes from the database. **Message bodies are not stored in it**, so they are read from the `.emlx` files. The tool scans the Mail folder once, matches files to emails by numeric file name, and confirms a match against the Message-ID header when it can.
- If no `.emlx` is found (not downloaded, or only a partial copy), the email still appears with its headers and the database snippet, and says the body is unavailable.

### Database tables used

| Table | Used for |
| --- | --- |
| `messages` | Emails: timestamps (`date_sent`, falling back to `date_received` and `display_date`), `deleted` flag, `global_message_id`, `remote_id`, `subject_prefix`, `conversation_id`, and links to the tables below. |
| `subjects`, `summaries` | Subject text and the snippet shown when a body is unavailable. |
| `mailboxes` | Mailbox URLs, used for `--mailbox` filtering and to prefer the `.emlx` file in the right folder. |
| `addresses` | Email addresses and display names of senders and recipients. |
| `recipients` | To / Cc / Bcc per email, with their order. |
| `message_global_data` | The Message-ID header, shared by copies of the same email in several mailboxes. |

### Assumptions to verify on your data

- Timestamps are Unix-epoch seconds (`date_sent`, falling back to `date_received`).
- Recipient `type` 0 / 1 / 2 is To / Cc / Bcc. Check with `SELECT DISTINCT type FROM recipients`; anything else is labelled "Other recipients".
- `.emlx` file names correspond to `messages.ROWID` (or `remote_id`). The Mail folder layout has changed between macOS versions.
- `messages.conversation_id` groups related emails, and 0 means "no conversation". The whole export is built on this; if threads look wrong, that column is where to look.

### Testing

```sh
swift test
```

The tests cover the logic that doesn't need a real mailbox: subject and file-name helpers, RFC 2047 / quoted-printable / RFC 2231 decoding, HTML-to-text conversion, `.emlx` and multipart parsing, thread building and participant counts, the HTML quote folding, date-option parsing, locating the Mail folder, and matching emails to `.emlx` files. They build their fixtures in temporary folders and never touch your real Mail data.

### Adding a new subcommand

1. Create a `ParsableCommand` in its own file and add it to `subcommands` in `MailUtils.swift`.
2. Add `@OptionGroup var selection: SelectionOptions` and call `selection.load()`, so the command applies the same selection rules and gets the same threads as `export` and `list`.
3. Document the new options in this README.

## Known limitations

- **Plain text bodies.** HTML-only emails are converted to plain text, so newsletters lose their layout.
- **Quote folding.** Only `>`-style quoting is folded in HTML output; Outlook-style quoting is left as is.
- **Missing bodies.** Emails that are not downloaded (or only partially) are exported with headers and snippet only.
- **Schema and layout dependence.** The tool relies on Mail's private database schema and folder layout, which have changed between macOS versions (see [Assumptions to verify on your data](#assumptions-to-verify-on-your-data)).

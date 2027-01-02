# mail-utils

Lists, exports and analyses the email threads in Apple Mail:

- `list` shows which threads there are
- `export` writes each thread to a Markdown or HTML file
- `stats` counts emails per sender, day, week and month
- `topics` finds the most-discussed topics, on your Mac
- `analyse` asks an LLM a question about the emails

Your Mail data is never changed. Only `analyse` sends anything over the network.

## Install

```sh
./install.sh Mail     # from the repository root
```

It goes into `~/.local/bin`. See [Install](../README.md#install) for requirements, other locations and completion in
zsh. During development, run it from this folder with `swift run mail-utils`.

## Where the data is

Without `--mail-directory`, the newest `~/Library/Mail/V*` folder is used, such as `~/Library/Mail/V10`. It holds the
mail of all your accounts:

- `MailData/Envelope Index` is a database with people, dates, subjects and conversations.
- The `.emlx` files hold the text of the messages.

`--mail-directory` takes such a folder or its parent, so a backup like `/Volumes/Backup/Library/Mail/V10` works too.

macOS protects this data: if you get `Operation not permitted`, give your terminal
[Full Disk Access](../README.md#full-disk-access).

## Quick start

```sh
mail-utils list                                                  # which threads are there?
mail-utils list --party alice@example.com                        # those with alice
mail-utils export --party alice@example.com --from 2026-01-01    # into ./mail-export
mail-utils export --mailbox Case --format html                   # one mailbox, as web pages
mail-utils stats --party alice@example.com --my-address me@example.com
mail-utils topics --party alice@example.com -n 20                # what do we write about?
```

## Command-line reference

Every command has `--help`. What the options have in common with the other tools, such as how to write dates, is in
[Conventions](../README.md#conventions).

| Option, for every command | Meaning |
| --- | --- |
| `-m`, `--mail-directory <dir>` | Folder with the mail data. See [Where the data is](#where-the-data-is). |
| `--mailbox <name>` | Only emails in this mailbox. Repeat for several. See [Choosing mailboxes](#choosing-mailboxes-with---mailbox). |
| `--party <address>` | Only threads in which this address is a sender or recipient. Repeat to require all of them. See [Choosing threads](#choosing-threads-with---party-and---only). |
| `--only` | With `--party`: only the emails that have the address, not the rest of the thread. |
| `--from <date>`, `--to <date>`, `--date <day>` | Only emails in this period. A thread then counts only those. |
| `--utc` | UTC instead of local time. |
| `--min-messages <n>` | Skip threads with fewer emails. |
| `--include-deleted` | Include emails that Mail marks as deleted. |

| Option | Command | Meaning |
| --- | --- | --- |
| `--format <format>` | `list` | `table` (default), `tsv` or `json`. |
| `--sort <sort>` | `list` | `last` (default), `first`, `count` or `title`. |
| `-o`, `--output <dir>` | `export` | Output folder (default `mail-export`). See [Output folders](#output-folders). |
| `--format <format>` | `export` | `markdown` (default), `html` or `both`. |
| `--newest-first` | `export` | Newest email first in each file. The default is oldest first. |
| `-v`, `--verbose` | `export` | Print every thread written and every email without a body. |
| `--my-address <address>` | `stats`, `topics`, `analyse` | One of your own addresses. Repeatable. |
| `--me <label>` | `stats`, `topics`, `analyse` | Label for your own emails (default `Me`). Needs `--my-address`. |
| `-n`, `--limit <n>` | `topics` | Number of topics (default 15). |
| `--lang <code>` | `topics` | Language, such as `it` (default: detected). |
| `--ignore <words>` | `topics` | Nouns to skip, separated by commas. Repeatable. |
| `-q`, `--question <text>` | `analyse` | The question. Required. All other options are in [Asking an LLM](../docs/analyse.md#options). |

## Choosing mailboxes with `--mailbox`

In Apple Mail, a mailbox is the item shown in the sidebar under an account. `--mail-directory` chooses the local Mail data store; `--mailbox` narrows a command to messages filed in one or more of those mailboxes. It works with every command, and can be combined with `--party`, `--from`, `--to`, `--only` and the other selection options.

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

## Choosing threads with `--party` and `--only`

`--party` keeps every thread in which the address took part, with all of its emails. Adding `--only` narrows each thread to the emails that feature the address. The two modes give different results on the same data.

### What `--only` does

Take a thread with four emails: alice writes to bob, bob writes to carol, carol writes to alice and bob (Cc), and bob writes to carol again.

| | Emails kept | Participants |
|---|---|---|
| `--party alice` | all 4 | alice, bob, carol |
| `--party alice --only` | the 1st and the 3rd, the two that list alice | alice, bob, carol |
| `--party alice --party bob --only` | the 1st and the 3rd, the two that list both | alice, bob, carol |

With `--only` the thread file, the index and `list` all describe the emails kept: the email count, the earliest and latest timestamp, the participants and the "emails sent" table. A thread in which the address appears on no email at all disappears from the result, as it does without `--only`. `--min-messages` is applied after the narrowing.

## List

```sh
mail-utils list --mailbox Case --from 2026-01-01
mail-utils list --party alice@example.com --sort count
mail-utils list --format json
```

```
EMAILS  PEOPLE  FIRST       LAST        SUBJECT          PARTY EMAILS
     1       2  2026-03-08  2026-03-08  Invoice          alice@example.com, me@example.com
     6       2  2026-03-02  2026-03-07  Project kickoff  alice@example.com, me@example.com
```

With the same selection options, `export` writes exactly these threads. TSV adds the `id`, such as `thread1234`, which is
also in the exported file's name. JSON lists every participant with name, address and number of emails sent.

## Export

```sh
mail-utils export --party alice@example.com --from 2024-01-01 --to 2024-12-31 -o ~/Desktop/alice-2024
mail-utils export --party alice@example.com --format html -o ~/Desktop/alice-html
mail-utils export --party alice@example.com --only
```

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

The subfolder is the address as given (lowercased); with `--only` it gets an `__only` suffix (`alice@example.com__only`) so a filtered export never mixes with a full export of the same person. With several `--party` options the addresses are joined with `__` (`alice@example.com__bob@example.org`), and without `--party` the folder is called `all`. Each folder has its own `index` listing only its threads. Re-running with the same party overwrites files with the same names; delete the folder first if you changed the filters or `--utc` and want a clean result.

### Thread file format

Each thread file starts with a summary, then the emails, oldest first unless you pass `--newest-first`:

```
# Project kickoff

- **Earliest email:** 2024-03-02T09:15:00+01:00
- **Latest email:** 2024-03-09T16:40:12+01:00
- **Emails:** 7
- **Participants:** 3
- **Mail conversation id:** 1234

| Participant | Emails sent |
|---|---:|
| Alice (alice@example.com) | 4 |
| Bob (bob@example.org) | 3 |
| Carol (carol@example.net) | 0 |

---

## 1. 2024-03-02T09:15:00+01:00 — Alice (alice@example.com)
- **To:** Bob (bob@example.org), Carol (carol@example.net)
...
```

- Participants are everyone who sent or received at least one email in the thread (From, To, Cc, Bcc). "Emails sent" is 0 for people who only received.
- File names are `<time of the first email>_<subject>_thread<id>.md`, so alphabetical order is chronological. Times are local, or UTC with `--utc`; the same export made in another time zone gets other names. A file's creation date is its first email and its modification date its last.
- Emails are grouped by Mail's `conversation_id`. An email Mail did not assign to a conversation becomes a one-email thread (file name ends in `msg<id>`).
- The body is in a fenced `text` block so quoting and line wraps survive intact. HTML-only emails are converted to plain text. The subject is repeated under an email's heading only when it differs from the thread's beyond a `Re:`/`Fwd:` prefix.
- The same email filed in several mailboxes is exported once.

### HTML output

`--format html` writes each thread as a self-contained page for people who would rather not read Markdown:

- Same content as the Markdown file: timestamps, email count, participants table with emails sent, then the emails. `index.html` links to every thread with relative links, so the folder can be moved, zipped or shared as is.
- One file, inline styles, no JavaScript, no remote content. It follows the system light/dark setting and prints cleanly.
- Email bodies are always shown as escaped plain text with wrapping lines. The sender's own HTML is never rendered, so opening an export can't load tracking pixels, remote images or scripts. HTML-only emails are converted to plain text first, so newsletters lose their layout.
- Quoted replies are folded: a run of three or more lines starting with `>` becomes a "Show quoted text (N lines)" toggle, using the browser's built-in `<details>` element. The "On … wrote:" line stays visible above it. This only recognises `>`-style quoting; Outlook-style quoting (a "From: … Sent: …" block with no `>` marks) is left as is. If an email consists only of quoted lines, nothing is folded.
- Printing: folded quotes stay folded (the printout is shorter); open the toggles first if you want them in the printout.

## Statistics

```sh
mail-utils stats --party alice@example.com --only --my-address me@example.com --me Marco
```

Emails per sender per day, ISO week and month, in one report for all the selected threads. How to read it:
[`stats`](../docs/reports.md#stats).

- With `--party`, whole threads count, including emails between other people. Add `--only` to leave those out.
- Senders are told apart by address. `--my-address` groups your own addresses under one label.

## Topics

```sh
mail-utils topics --party alice@example.com --lang it --ignore cosa,grazie,saluti
mail-utils topics --mailbox Case --from 2026-01-01
```

The nouns found in the most emails. How they are found and how to improve them: [`topics`](../docs/reports.md#topics).

- Only the newly written text of an email counts, plus the subject once per thread. Quoted replies, forwarded messages
  and signatures after `--` are left out as far as they can be recognised. Disclaimers stay; hide their words with
  `--ignore`.
- The report says how many emails had no body on disk. Those add nothing but their subject.

## Ask an LLM

```sh
mail-utils analyse --party alice@example.com --my-address me@example.com \
  -q 'What deadlines did we agree on?' --dry-run
```

Sends the text of the selected emails to OpenAI or Anthropic with your question. Without a selection that is all your
mail. Take `--dry-run` away to send it. `--my-address` lets the model know who "I" is. Read
[Asking an LLM](../docs/analyse.md) first: it covers API keys, what is sent, and how to mask people.

## Privacy

- **Read-only.** The database is copied to a temporary folder, together with its `-wal` and `-shm` files, and read from
  there. The copy is deleted at the end. Mail's own database is never opened or locked.
- **Local.** Only `analyse` uses the network.
- **Safe to open.** HTML exports contain no scripts or remote content, and the sender's own HTML is never shown.
- **Sensitive output.** Exports and reports contain private correspondence, including what other people wrote. Store and
  share them accordingly.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `Could not find Mail's "MailData/Envelope Index" under …` | Your terminal probably lacks Full Disk Access (see [Full Disk Access](../README.md#full-disk-access)). Otherwise point `--mail-directory` at the right folder. |
| `Could not copy … Envelope Index` | Give your terminal [Full Disk Access](../README.md#full-disk-access) and restart it. |
| `No threads match.` | Loosen `--from`, `--to`, `--party`, `--mailbox` or `--min-messages`. `mail-utils list` shows what is there. |
| `--only needs at least one --party.` | `--only` only works together with `--party`. |
| `Body not found for N emails (headers and snippet were written instead)` | No matching `.emlx` was found (not downloaded, or only a partial copy). Use `--verbose` to list them. |
| Quoted replies aren't folded in HTML | Only `>`-style quoting is recognised (see [HTML output](#html-output)). |
| Threads look wrong | Threads are built on `messages.conversation_id`; that column is where to look (see [Assumptions to verify on your data](#assumptions-to-verify-on-your-data)). |

For messages from `topics`, see [its guide](../docs/reports.md#messages-you-may-see).

## Internals

```
Mail/
├── Sources/MailUtils/
│   ├── MailUtils.swift           entry point and list of commands
│   ├── *Command.swift            one file per command
│   ├── SelectionOptions.swift    options that select threads, and loading them
│   ├── MailboxSelection.swift    finds mailboxes by name, path or URL
│   ├── ReportOptions.swift       --my-address and --me
│   ├── Models.swift              where Mail's data is; messages and threads
│   ├── SQLite.swift              read-only SQLite access, database copy
│   ├── MailStore.swift           the Envelope Index queries
│   ├── EmlxIndex.swift           finds the .emlx file of an email
│   ├── MIME.swift                reads .emlx files
│   ├── QuoteStripper.swift       removes quoted history and signatures
│   ├── ThreadDocument.swift      the content of a thread file
│   ├── Exporter.swift            writes thread files and indexes
│   ├── MarkdownRenderer.swift    Markdown output
│   └── HTMLRenderer.swift        HTML output
└── Tests/                        text, MIME, threading, file matching, quotes
```

Options and reports come from [CLIKit](../Shared/CLIKit/README.md), and `analyse` from
[AnalysisKit](../Shared/AnalysisKit/README.md). Run the tests with `swift test`. They never touch your mail.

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

### Adding a command

1. Create a `ParsableCommand` in its own file and add it to `subcommands` in `MailUtils.swift`.
2. Add `@OptionGroup var selection: SelectionOptions` and call `selection.load()`, so the command applies the same selection rules and gets the same threads as `export` and `list`.
3. Document the new options in this README.

## Known limitations

- **Plain text bodies.** HTML-only emails are converted to plain text, so newsletters lose their layout.
- **Quote folding.** Only `>`-style quoting is folded in HTML output; Outlook-style quoting is left as is.
- **Missing bodies.** Emails that are not downloaded (or only partially) are exported with headers and snippet only.
- **Schema and layout dependence.** The tool relies on Mail's private database schema and folder layout, which have changed between macOS versions (see [Assumptions to verify on your data](#assumptions-to-verify-on-your-data)).

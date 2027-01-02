# pdf-utils

Analyses the text of PDFs, and reads scanned pages with OCR:

- `topics` finds the most-discussed topics and the documents that mention them, on your Mac
- `analyse` asks an LLM a question about the text

Your PDFs are never changed. Only `analyse` sends anything over the network.

## Install

```sh
./install.sh PdfUtils     # from the repository root
```

It goes into `~/.local/bin`. See [Install](../README.md#install) for requirements, other locations and completion in
zsh. During development, run it from this folder with `swift run pdf-utils`.

## Quick start

```sh
pdf-utils topics ~/Documents/contracts
pdf-utils topics ~/Documents/contracts ~/Documents/invoices --ignore page,section
pdf-utils analyse ~/Documents/contracts -q 'When does each agreement end?' --dry-run
```

## Command-line reference

Every command has `--help`. What the options have in common with the other tools, such as how to write dates, is in
[Conventions](../README.md#conventions).

| Option | Command | Meaning |
| --- | --- | --- |
| `<path>` | both | A PDF or a folder. Give at least one. |
| `--path <path>` | both | The same, as an option. Repeatable. |
| `-n`, `--limit <n>` | `topics` | Number of topics (default 15). |
| `--lang <code>` | `topics` | Language, such as `it` (default: detected). Also used for OCR. |
| `--ignore <words>` | `topics` | Nouns to skip, separated by commas. Repeatable. |
| `-q`, `--question <text>` | `analyse` | The question. Required. All other options are in [Asking an LLM](../docs/analyse.md#options). |

## Which files are read

```sh
pdf-utils topics ~/Documents/contracts              # a folder, with its subfolders
pdf-utils topics contract.pdf ~/Documents/*.pdf     # files
```

- Each path is a `.pdf` file or a folder, and a folder is searched at any depth. Hidden
  files and folders inside it are skipped, and symlinked folders inside it are not followed.
- A path that doesn't exist, or a file that isn't a PDF, stops the run before anything is read.
- A file reached through two paths is read once. Separate copies of a file are each counted.
- Reports name a file by its path inside the folder, preceded by the folder's name when there
  are several paths. Names that would clash get more of their parent folders.
- Password-protected and unreadable PDFs are skipped with a warning.
- A page with fewer than 50 characters of real text is also read with on-device OCR (Apple Vision),
  and the longer of the two results is used. OCR results are not cached, so large scans take a
  while on every run.

## Topics

```sh
pdf-utils topics ~/Documents/contracts -n 20 --lang it
```

The nouns found on the most pages, in one report for all the PDFs. Each topic shows how many documents mention it and an
example with its page. How topics are found and how to improve them: [`topics`](../docs/reports.md#topics).

## Ask an LLM

```sh
pdf-utils analyse ~/Documents/contracts -q 'When does each agreement end?' --dry-run
```

Sends the text of every page, with its page number, to OpenAI or Anthropic with your question. Take `--dry-run` away to
send it. Read [Asking an LLM](../docs/analyse.md) first: it covers API keys, what is sent, and how to mask people.

With `--subjects-file`, put the PDFs first: that option takes every file up to the next option.

## Privacy

- **Read-only.** PDFs are only read. Nothing is stored, not even the result of OCR.
- **Local.** Only `analyse` uses the network. OCR and `topics` run on your Mac.
- **Names inside documents are sent** by `analyse` as they are, unless you
  [mask them](../docs/analyse.md#masking-people-and-checking-what-is-sent). File names, email addresses, phone numbers
  and URLs are always replaced.

## Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `not found: …` | The path is wrong. If it contains spaces, put it in quotes. |
| `not a PDF file or a folder: …` | Only files ending in `.pdf` are read. |
| `No PDFs found.` | The folders contain no PDFs. Hidden files and linked folders are skipped. |
| It takes long | Scanned pages are read with OCR on every run. Try it on fewer files first. |
| Headers or footers show up as topics | They repeat on every page. Use `--ignore`. |

For messages from `topics`, see [its guide](../docs/reports.md#messages-you-may-see).

## Internals

```
PdfUtils/
├── Sources/PdfUtils/
│   ├── PdfUtils.swift            entry point and list of commands
│   ├── *Command.swift            one file per command
│   ├── PathOptions.swift         paths as arguments or with --path
│   ├── PdfFinder.swift           finds PDFs and names them in reports
│   ├── PdfReader.swift           text of each page, with OCR (Apple Vision)
│   └── TextCleaner.swift         rejoins lines and hyphenated words
└── Tests/PdfUtilsTests/
```

Options and reports come from [CLIKit](../Shared/CLIKit/README.md), and `analyse` from
[AnalysisKit](../Shared/AnalysisKit/README.md). Run the tests with `swift test`.

## Known limitations

- One language is used for all the PDFs.
- A page with 50 or more characters of real text is not read with OCR, so text inside its images is missed.
- Words hyphenated across lines are rejoined, which also joins some real compounds.

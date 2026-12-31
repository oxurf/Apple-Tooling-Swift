# pdf-utils

A small macOS command-line tool (Swift) that works on the PDFs in a folder:

1. **Extract the main topics**, with the documents that mention them (`topics`).
2. **Ask an LLM questions** about their text (`analyse`, currently OpenAI).

`topics` runs locally. `analyse` sends the text of the PDFs to the configured LLM provider.
The PDFs are never modified.

## Requirements

- macOS 13 (Ventura) or later
- Swift 5.9 or later
- `OPENAI_API_KEY` for `analyse`

## Build

```sh
cd PdfUtils
swift build -c release
.build/release/pdf-utils --help
swift test
```

`./install.sh PdfUtils` from the repository root installs it into `~/.local/bin`.

## Command-line reference

```
pdf-utils topics  FOLDER [-n|--limit N] [--lang CODE] [--ignore WORD,WORD]...
pdf-utils analyse FOLDER [--provider openai] [--model MODEL] [-q|--question QUESTION]
pdf-utils analyse FOLDER [--provider openai] [--model MODEL] QUESTION
```

| Option | Meaning |
| --- | --- |
| `-n`, `--limit` | `topics`: number of topics (default 15). |
| `--lang` | `topics`: language of the documents (default: auto-detect). Also guides OCR. |
| `--ignore` | `topics`: nouns to skip. |
| `-q`, `--question` | `analyse`: the question. |
| `--provider`, `--model` | `analyse`: defaults are `openai` and `gpt-5.4-mini`. |

## Which files are read

- Every `.pdf` under `FOLDER`, at any depth. Hidden files and folders are skipped, and
  symlinked folders are not followed.
- Password-protected and unreadable PDFs are skipped with a warning.
- A page with fewer than 50 characters of real text is also read with on-device OCR (Apple Vision),
  and the longer of the two results is used. OCR results are not cached, so large scans take a
  while on every run.

## Topics

Topics are the nouns found on the most **pages**, in one report across all the PDFs. A noun needs
to appear on at least 5 pages, and a page counts once per topic. Each topic lists the documents
that mention it and an example with its page number.

```sh
pdf-utils topics ~/Documents/contracts --ignore page,section
```

## Analyse

```zsh
read -s "OPENAI_API_KEY?Paste OpenAI API key: "
printf '\n'
export OPENAI_API_KEY
pdf-utils analyse ~/Documents/contracts -q 'When does each agreement end?'
unset OPENAI_API_KEY
```

One entry per page is sent, with its page number. `Shared/AnalysisKit` replaces file paths, email
addresses, phone numbers and URLs with placeholders, and splits large folders into several
requests. Page numbers may be lost in that case, as each part is summarised first.

## Privacy and limitations

- Names, postal addresses and other details **inside** the documents are sent to the provider as
  they are.
- Dates, year ranges and common amount formats are sent as they are. Other long numbers, such as
  invoice numbers, can still be replaced with `<PHONE>`.
- Running headers and footers repeat on every page and can show up as topics; use `--ignore`.
- One language is used for the whole folder.
- A page with 50 or more characters of real text is not OCRed, so text inside its images is missed.
- Words hyphenated across lines are rejoined, which also joins some real compounds.

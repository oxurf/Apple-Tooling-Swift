# pdf-utils

A small macOS command-line tool (Swift) that works on PDFs:

1. **Extract the main topics**, with the documents that mention them (`topics`).
2. **Ask an LLM questions** about their text (`analyse`, with OpenAI or Anthropic).

`topics` runs locally. `analyse` sends the text of the PDFs to the configured LLM provider.
The PDFs are never modified.

## Requirements

- macOS 13 (Ventura) or later
- Swift 5.9 or later
- `OPENAI_API_KEY`, or `ANTHROPIC_API_KEY` with `--provider anthropic`, for `analyse`, except with `--dry-run`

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
pdf-utils topics  --path PATH [--path PATH]... [-n|--limit N] [--lang CODE] [--ignore WORD,WORD]...
pdf-utils analyse --path PATH [--path PATH]... [--provider openai|anthropic] [--model MODEL] [--subject 'Name=alias,alias']... [--subjects-file PATH...]... [--redact TERM]... [--keep NAME]... [--max-input-tokens N] [--no-chunking] [--dry-run] -q|--question QUESTION
```

| Option | Meaning |
| --- | --- |
| `--path` | A PDF or a folder. Required; repeat to read several. |
| `-n`, `--limit` | `topics`: number of topics (default 15). |
| `--lang` | `topics`: language of the documents (default: auto-detect). Also guides OCR. |
| `--ignore` | `topics`: nouns to skip. |
| `-q`, `--question` | `analyse`: the question. |
| `--provider`, `--model` | `analyse`: LLM and model: `openai` (default, with `gpt-5.4-mini`) or `anthropic` (with `claude-opus-5-6`). See [Providers](#providers). |
| `--subject 'Name=alias,alias'` | `analyse`: Give all of a person's identifiers one pseudonym. Repeatable. |
| `--subjects-file PATH` | `analyse`: JSON files of people and entities to mask or keep. Takes several, such as `./*.json`. Repeatable. See [Subjects file](#subjects-file). |
| `--redact TERM` | `analyse`: Mask a term in this run. Repeatable. See [Overrides](#overrides-for-one-run). |
| `--keep NAME` | `analyse`: Send a name in the clear in this run. Repeatable. |
| `--max-input-tokens N` | `analyse`: Most input tokens per request, instead of the model's own limit. See [Large selections](#large-selections). |
| `--no-chunking` | `analyse`: Stop with an error if the selection does not fit in one request, instead of splitting it. |
| `--dry-run` | `analyse`: Print the mapping, estimated size, notes, masked question and masked transcript. No API call or key. |

## Which files are read

- Each `--path` is a `.pdf` file or a folder, and a folder is searched at any depth. Hidden
  files and folders inside it are skipped, and symlinked folders inside it are not followed.
- A path that doesn't exist, or a file that isn't a PDF, stops the run before anything is read.
- A file reached through two paths is read once. Separate copies of a file are each counted.
- Reports name a file by its path inside the folder, preceded by the folder's name when there
  are several paths. Names that would clash get more of their parent folders.
- Each `--path` takes one value. With a wildcard such as `--path ~/x/*.pdf` the shell expands
  it to several arguments and the command fails: pass the folder, or repeat `--path`.
- Password-protected and unreadable PDFs are skipped with a warning.
- A page with fewer than 50 characters of real text is also read with on-device OCR (Apple Vision),
  and the longer of the two results is used. OCR results are not cached, so large scans take a
  while on every run.

## Topics

Topics are the nouns found on the most **pages**, in one report across all the PDFs. A noun needs
to appear on at least 5 pages, and a page counts once per topic. Each topic lists the documents
that mention it and an example with its page number.

```sh
pdf-utils topics --path ~/Documents/contracts --path ~/Documents/invoices --ignore page,section
```

## Analyse

```zsh
read -s "OPENAI_API_KEY?Paste OpenAI API key: "
printf '\n'
export OPENAI_API_KEY
pdf-utils analyse --path ~/Documents/contracts -q 'When does each agreement end?'
unset OPENAI_API_KEY
```

One entry per page is sent, with its page number. `Shared/AnalysisKit` replaces file paths, email
addresses, phone numbers and URLs with placeholders, in the text and in the question.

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
pdf-utils analyse --path ~/Documents/contracts --provider anthropic -q 'What was agreed?'
unset ANTHROPIC_API_KEY
```

If Claude's safety filter declines a request to an Opus, Fable or recent Sonnet model, the API may pass
it to another Claude model. If that does not help, the command says that Claude declined.

### Large selections

The whole selection is sent in one request if it fits in the model's input limit, which is known for
current models (272,000 tokens for `gpt-5.4-mini`, 936,000 for `claude-opus-5-6`). For any other model
50,000 tokens are assumed; set the real limit with `--max-input-tokens`.

A larger selection is split between documents or pages where possible. The model extracts dated evidence with
short quotes from each part, and then answers from that evidence. A warning says so, because details
can be lost: the answer is no longer based on the full text.

- To avoid splitting, narrow the selection with `--path`, or choose a model with a larger limit.
- `--no-chunking` stops with an error instead of splitting.
- A lower `--max-input-tokens` forces smaller parts. Try it for questions that need a complete list,
  as models can overlook details in very long inputs. It also helps if a request exceeds your
  account's tokens per minute.
- `--dry-run` shows the estimated size and the number of parts.

Some models charge more for the whole request once it exceeds a certain size: many OpenAI models above
272,000 tokens, and `claude-haiku-5-5` above 100,000. Set `--max-input-tokens` to that size to stay
below it.

```zsh
pdf-utils analyse --path ~/Documents/contracts --no-chunking --dry-run -q 'What was agreed?'
```

### Masking people and checking what is sent

The question is masked with the same mapping as the text. Part of a
person's name is enough there if it fits one subject and is capitalised; if it fits several, the
command stops and lists them. File names must be given in full.

Use `--subject 'Name=alias,alias'` (repeatable) to give one person's names, email addresses and phone
numbers a single pseudonym, `Person 1`, in both the text and the question. The answer shows `Name`.
Phone numbers match by their digits, with or without the country code. The person need not be
mentioned in every PDF, and `--subject 'Name'` works without aliases. Aliases cannot contain commas, and two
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

`--dry-run` prints the mapping, the estimated size, the notes, the masked question and the masked text, then stops. It
calls no API and needs no API key. The mapping contains real names, so take care where you
save it.

```sh
pdf-utils analyse --path ~/Documents/contracts --dry-run \
  --subject 'Ana López=Ana,A. López' -q 'When does the agreement with Ana end?'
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
- To combine several files, list them after `--subjects-file`, use a wildcard without quotes
  (`--subjects-file ~/Private/*.json`), or repeat the option. Every matching file must be a subjects file,
  and listing a subject in two of them is an error.
- `--subject` adds to the files. With the `name` of a file entry, it adds aliases to that entry.
- Numbers follow the order of the files, then `--subject`, then `--redact`. They can change between runs.
- Unknown keys, wrong types and empty names or aliases are errors.
- With `--dry-run`, kept names are listed under "Sent in the clear", and subjects that match nothing
  under "Not found in this selection", which also reveals typos.

The file identifies everyone in it. Store it outside any repository and make it readable only by you:

```sh
chmod 600 ~/Private/people.json
pdf-utils analyse --path ~/Documents/contracts --subjects-file ~/Private/people.json --dry-run \
  -q 'What did Ana say about Falcon?'
```

### Notes sent with the question

Before the text, the model gets the roles from your subjects file:

```
Notes from the user (first person means the user):
- Person 1: my landlord
```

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
pdf-utils analyse --path ~/Documents/contracts --subjects-file ~/Private/people.json \
  --redact 'Via Roma 12' --keep 'Project Falcon' --dry-run -q 'What did Ana say about Falcon?'
```

- Both are repeatable and take one term each. They match whole words and ignore case, so "Falcon" does
  not cover "Falcons".
- `--keep` needs the full name. With a subject's alias it stops and tells you the name to use.
- Redacting a term that is part of a name sent in the clear is an error. So is "Me" in either option.

## Privacy and limitations

- Names, postal addresses and other details **inside** the documents are sent to the provider as
  they are, except for those listed with `--subject`, `--redact` or in a
  subjects file.
- Dates, year ranges and common amount formats are sent as they are. Other long numbers, such as
  invoice numbers, can still be replaced with `<PHONE>`.
- Running headers and footers repeat on every page and can show up as topics; use `--ignore`.
- One language is used for all the PDFs.
- A page with 50 or more characters of real text is not OCRed, so text inside its images is missed.
- Words hyphenated across lines are rejoined, which also joins some real compounds.

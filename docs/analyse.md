# Asking an LLM with `analyse`

`whatsapp-utils`, `messages-utils`, `mail-utils` and `pdf-utils` have the same `analyse` command (also
spelled `analyze`). It sends the selected text to OpenAI or Anthropic with your question, and prints the answer.
Everything here applies to all four; the examples use one of them.

```zsh
read -s "OPENAI_API_KEY?Paste OpenAI API key: "
printf '\n'
export OPENAI_API_KEY
mail-utils analyse --party ana@example.com --from 2026-01-01 -q 'What deadlines did we agree on?'
unset OPENAI_API_KEY
```

The silent prompt keeps the key out of your shell history. The key is only read from the environment: it is
never stored, and there is no option for it.

- [Options](#options)
- [What is sent](#what-is-sent)
- [Providers](#providers)
- [Large selections](#large-selections)
- [Masking people and checking what is sent](#masking-people-and-checking-what-is-sent)
- [Subjects file](#subjects-file)
- [When someone shows up as `Participant N`](#when-someone-shows-up-as-participant-n)
- [Notes sent with the question](#notes-sent-with-the-question)
- [Overrides for one run](#overrides-for-one-run)

## Options

These come on top of the options that select chats, threads or PDFs, which are the same as for the tool's other
commands.

| Option | Meaning |
|---|---|
| `-q`, `--question <text>` | The question. Required. |
| `--provider <name>` | `openai` (default) or `anthropic`. See [Providers](#providers). |
| `--model <model>` | Model name. The default depends on the provider. |
| `--subject <Name=alias,alias>` | Give all of a person's identifiers one pseudonym. Repeatable. |
| `--subjects-file <path>` | JSON files of people and entities to mask or keep. Takes several. Repeatable. See [Subjects file](#subjects-file). |
| `--redact <term>` | Mask a term in this run. Repeatable. See [Overrides](#overrides-for-one-run). |
| `--keep <name>` | Send a name in the clear in this run. Repeatable. |
| `--max-input-tokens <tokens>` | Most input tokens per request, instead of the model's own limit. See [Large selections](#large-selections). |
| `--no-chunking` | Stop with an error if the selection does not fit in one request, instead of splitting it. |
| `--dry-run` | Print what would be sent, and the mapping. Calls no API and needs no key. |

## What is sent

| Tool | Text sent |
|---|---|
| `whatsapp-utils`, `messages-utils` | Every non-empty text message, in chronological order. Attachments are not sent. |
| `mail-utils` | The text of every email, in chronological order within its thread. Mail's own snippet stands in for a body that is not on disk. Attachments are not sent. |
| `pdf-utils` | The text of every page, with its page number. |

Before sending, these are replaced in the text and in the question:

- the names of senders, chats, threads and PDF files, by pseudonyms such as `Participant 1` and `Conversation 1`
- email addresses, phone numbers and URLs, by placeholders such as `<EMAIL>`

The mapping stays in memory, and pseudonyms in the answer are turned back into names before it is printed.
Placeholders such as `<EMAIL>` stay as they are. Dates are sent, so that the model can answer questions about time.

**This is not anonymity.** Other names, postal addresses and details inside the text are sent as they are, unless
you [list them](#masking-people-and-checking-what-is-sent), and context alone can identify people. The text is
handled under the provider's data policies. Select no more than you need, and check with `--dry-run` first.

Long numbers that are not phone numbers, such as invoice numbers, can also become `<PHONE>`. Dates, year ranges
and common amount formats are left alone.

## Providers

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
mail-utils analyse --party ana@example.com --provider anthropic -q 'What was agreed?'
unset ANTHROPIC_API_KEY
```

If Claude's safety filter declines a request to an Opus, Fable or recent Sonnet model, the API may pass
it to another Claude model. If that does not help, the command says that Claude declined.

## Large selections

The whole selection is sent in one request if it fits in the model's input limit, which is known for
current models (272,000 tokens for `gpt-5.4-mini`, 936,000 for `claude-opus-5-6`). For any other model
50,000 tokens are assumed; set the real limit with `--max-input-tokens`.

A larger selection is split between chats, threads or PDFs where possible, or else between days or pages.
The model extracts dated evidence with short quotes from each part, and then answers from that evidence.
A warning says so, because details can be lost: the answer is no longer based on the full text.

- To avoid splitting, select less, or choose a model with a larger limit.
- `--no-chunking` stops with an error instead of splitting.
- A lower `--max-input-tokens` forces smaller parts. Try it for questions that need a complete list,
  as models can overlook details in very long inputs. It also helps if a request exceeds your
  account's tokens per minute.
- `--dry-run` shows the estimated size and the number of parts.

Some models charge more for the whole request once it exceeds a certain size: many OpenAI models above
272,000 tokens, and `claude-haiku-5-5` above 100,000. Set `--max-input-tokens` to that size to stay
below it.

```zsh
mail-utils analyse --party ana@example.com --no-chunking --dry-run -q 'What was agreed?'
```

## Masking people and checking what is sent

The question is masked with the same mapping as the transcript. Part of a name is
enough if it fits one person: "Ana" resolves to "Ana López". If it fits several, the command stops
and lists them. Partial names must be capitalised, because "will" or "rose" may be ordinary words;
a lowercase one is sent as it is, with a warning. In the transcript only full labels are
replaced, so add `--subject 'Ana López=Ana'` to mask "Ana" there too. With
`pdf-utils`, part of a name is enough for your subjects, but file names must be given in full.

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

Messages knows people only by number or address, so `--subject` or a subjects file is how to
ask about them by name.

`--dry-run` prints the mapping, the estimated size, the notes, the masked question and the masked transcript, then
stops. It calls no API and needs no API key. The mapping contains real names, so take care
where you save it.

```sh
mail-utils analyse --party ana@example.com --dry-run \
  --subject 'Ana López=Ana,ana@example.com,+39 333 123 4567' --question 'What did Ana promise?'
```

If the question contains a personal name that nothing masks, a warning goes to stderr. The name is
still sent. Mask it with `--subject`, or use `--keep` to send it without the warning. Detection is
on-device and best-effort: it misses many names, especially lowercase ones, so check with
`--dry-run` when it matters.

## Subjects file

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
- `--subjects-file` takes everything up to the next option. With `pdf-utils`, put the PDFs before it, or they
  would be read as subjects files.
- `--subject` adds to the files. With the `name` of a file entry, it adds aliases to that entry.
- Numbers follow the order of the files, then `--subject`, then `--redact`. They can change between runs.
- Unknown keys, wrong types and empty names or aliases are errors.
- With `--dry-run`, kept names are listed under "Sent in the clear", and subjects that match nothing
  under "Not found in this selection", which also reveals typos.

The file identifies everyone in it. Store it outside any repository and make it readable only by you:

```sh
chmod 600 ~/Private/people.json
mail-utils analyse --party ana@example.com --subjects-file ~/Private/people.json --dry-run \
  -q 'What did Ana say about Falcon?'
```

## When someone shows up as `Participant N`

In chats and mail, a sender who matches nobody you listed is a `Participant N`, numbered by first
appearance. To make them one of your people, add their label to that person's `aliases`:

1. Run with `--dry-run` and find the label in the mapping, such as `Participant 1 = Ana L.`, an address or a
   phone number.
2. Add it to the person: `{"name": "Ana López", "aliases": ["Ana", "Ana L."]}`. For one run, use
   `--subject 'Ana López=Ana L.'`.

The sender is now `Person N`. Labels must match in full, ignoring case; phone numbers match by their
digits. A sender called "Ana" is not taken for "Ana López" unless you list "Ana", because it could be
another Ana.

## Notes sent with the question

Before the transcript, the model gets short notes:

```
Notes from the user (first person means the user):
- Participant 2 is the user who is asking the question.
- Person 1: my landlord
```

- The first line tells the model which participant is you, so that "What did I promise?" works. It is left
  out if you sent nothing in the selection. `mail-utils` needs `--my-address` for it, and `pdf-utils` never
  sends it, because pages have no sender.
- A `role` is sent only if its subject appears in the selection or in the question.
- Names in a role are masked like those in the question, so "Ana's sister" does not reveal Ana.

**Roles are sent to the provider, and a role can identify someone by itself** ("the mayor of Siena"). Keep
them general, and check the notes with `--dry-run`.

## Overrides for one run

| Option | Effect |
|---|---|
| `--redact TERM` | Masks a term as `Entity N` and restores it in the answer. If it identifies a kept subject, that subject is masked in this run. If a subject already masks it, nothing changes. |
| `--keep NAME` | Sends a name in the clear. If a subject has that name, it is kept in this run, and its aliases are replaced by the name. |

```sh
mail-utils analyse --party ana@example.com --subjects-file ~/Private/people.json \
  --redact 'Via Roma 12' --keep 'Project Falcon' --dry-run -q 'What did Ana say about Falcon?'
```

- Both are repeatable and take one term each. They match whole words and ignore case, so "Falcon" does
  not cover "Falcons".
- `--keep` needs the full name. With a subject's alias it stops and tells you the name to use.
- Redacting a term that is part of a name sent in the clear is an error. So is "Me" in either option.

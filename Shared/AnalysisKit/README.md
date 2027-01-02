# AnalysisKit

Shared conversation analysis components for `whatsapp-utils`, `messages-utils`, `mail-utils`
and `pdf-utils`.
How the commands work for users is described in [Asking an LLM](../../docs/analyse.md).

This package owns the provider-neutral conversation model, privacy processing, provider interface,
provider selection and the OpenAI and Anthropic adapters. Each CLI remains responsible for loading and selecting its
own source data, then adapts those records into `ConversationContext`.

## Use from a sibling utility package

Add the local package and product to that package's manifest:

```swift
.package(path: "../Shared/AnalysisKit")
```

```swift
.product(name: "AnalysisKit", package: "AnalysisKit")
```

Convert source messages to `ConversationEntry` values and pass them to `AnalysisRun`, which masks the
transcript and the question, asks the provider and restores the names in the answer:

```swift
let context = ConversationContext(
    sourceName: "Messages",
    conversationName: "selected conversation",
    entries: entries)
let run = AnalysisRun(
    question: question,
    subjects: try AnalysisSubject.parse(["Ana López=Ana,+39 333 123 4567"]),
    provider: "openai", model: "gpt-5.4-mini", dryRun: false)
print(try run.output(for: context))
```

Commands take `-q`, `--question` from `QuestionOptions`, so that every tool asks for it in the same way.

Commands take `--max-input-tokens` and `--no-chunking` from `InputLimitOptions`, and pass them as
`maxInputTokens:` and `chunking:`.

With `dryRun: true` the output is the mapping, the names sent in the clear, the subjects that were
not found, the estimated size, the notes, the masked question and the masked transcript, and nothing is sent. Pass
`partialNames: false` when senders are not people, as `pdf-utils` does for file names.

Commands take `--subject`, `--subjects-file`, `--redact`, `--keep` and `--dry-run` from `PseudonymOptions`:

```swift
@OptionGroup var pseudonyms: PseudonymOptions
// subjects: try pseudonyms.resolvedSubjects(), dryRun: pseudonyms.dryRun
```

Pass `me:`, the sender label of the user's own messages, so that the model knows who "I" is. That and
the roles of the subjects that occur in the transcript or question are sent as `ConversationContext.notes`,
before the transcript and with every request.

To call a provider yourself, use `ConversationAnonymizer.anonymize` and always send
`result.mask(question)`, never the original question: `ConversationAnalyzer` repeats it in every
evidence extraction prompt.

## Masking rules

Text is masked in this order, and masked text is never scanned again:

1. known email addresses and phone numbers (phones match by digits)
2. other email addresses (`<EMAIL>`) and URLs (`<URL>`)
3. full labels, longest first
4. in questions and roles only, capitalised partial names; an ambiguous one is an error
5. other phone numbers (`<PHONE>`)

If one label has several owners, a subject (`Person N`, `Entity N`, or its own name if kept) wins over a
participant (`Participant N`), and a participant over a conversation (`Conversation N`). A conversation
title that is an entity or a kept subject takes that subject's replacement. Entities have no partial
names, except one that is a sender. "Me" is never replaced in text.

## Providers

Commands take `--provider` and `--model` from `ProviderOptions`, and call its `checkCredentials()` before
loading anything.

| Provider | API key | Default model | API |
|---|---|---|---|
| `openai` | `OPENAI_API_KEY` | `gpt-5.4-mini` | Chat Completions |
| `anthropic` | `ANTHROPIC_API_KEY` | `claude-opus-5-6` | Messages, streamed |

The adapters read the key from the environment. In zsh, use a silent prompt so the
key does not echo or enter shell history:

```zsh
read -s "OPENAI_API_KEY?Paste OpenAI API key: "
printf '\n'
export OPENAI_API_KEY
# Run the utility's analyse command here.
unset OPENAI_API_KEY
```

New backends can conform to
`ConversationAnalysisProvider` and be added to `AnalysisProviderRegistry` without changing source
database adapters. Return the model's limit from `maxInputTokens`, adjust `estimatedTokens(in:)` if its
tokenizer needs more tokens than OpenAI's, and send `ConversationContext.prompt(question:)`.

## Large conversations

`ConversationAnalyzer` sends a conversation whole if its estimated size fits in the input limit:
`--max-input-tokens`, else the provider's `maxInputTokens`, else 50,000 tokens. Otherwise it:

1. splits between conversations, else between days, else between entries; only an entry too large on
   its own is cut, between words
2. extracts evidence for the question from each part (`.extract`), with dates, speakers and quotes
3. condenses the evidence only if it does not fit in one request (`.condense`)
4. answers from the evidence (`.answerFromEvidence`), and tells the model that it is not the transcript

`OpenAIModelLimits` and `AnthropicAnalysisProvider.Model` list the limits of the models; add new models there. `TokenEstimate` is a local
approximation that errs on the high side, so no tokenizer is needed.

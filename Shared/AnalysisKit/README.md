# AnalysisKit

Shared conversation analysis components for `whatsapp-utils`, `messages-utils`, `mail-utils`
and `pdf-utils`.
This package owns the provider-neutral conversation model, privacy processing, provider interface,
provider selection and OpenAI adapter. Each CLI remains responsible for loading and selecting its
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

With `dryRun: true` the output is the mapping, the names sent in the clear, the subjects that were
not found, the notes, the masked question and the masked transcript, and nothing is sent. Pass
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
chunk summary prompt.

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

The OpenAI adapter reads `OPENAI_API_KEY` from the environment. `ConversationAnalyzer` sends small
conversations in one request; it splits larger ones into bounded requests, summarizes each chunk
against the user's question, and asks for a final answer from those summaries. This avoids model
input limits at the cost of additional API calls for large selections. In zsh, use a silent prompt so the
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
database adapters.

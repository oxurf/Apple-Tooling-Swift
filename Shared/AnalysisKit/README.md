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

Convert source messages to `ConversationEntry` values, anonymise the context, call the selected
provider, then restore aliases in the answer locally:

```swift
let context = ConversationContext(
    sourceName: "Messages",
    conversationName: "selected conversation",
    entries: entries)
let anonymized = ConversationAnonymizer.anonymize(context)
let provider = try AnalysisProviderRegistry.make(provider: "openai", model: "gpt-5.4-mini")
let answer = try provider.answer(question: question, about: anonymized.context)
print(anonymized.restore(answer))
```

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

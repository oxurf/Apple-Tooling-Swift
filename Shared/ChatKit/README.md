# ChatKit

The commands that `whatsapp-utils` and `messages-utils` have in common: `list`, `stats`, `topics` and `analyse`, with
the options that select chats. Each tool brings its own database code and its own `export`.

A tool provides:

- a `ChatSourceOptions` type: `--db` and any options of its own, the app's name, and `open()`
- a `ChatDatabase` type, returned by `open()`, which finds chats and loads their messages as `ChatMessage` values

and then lists the commands for that source:

```swift
subcommands: [
    ExportCommand.self, ChatListCommand<StoreOptions>.self, ChatStatsCommand<StoreOptions>.self,
    ChatTopicsCommand<StoreOptions>.self, ChatAnalyseCommand<StoreOptions>.self,
]
```

`ChatMatch.one` picks the chat for `--party`, or explains why there is none or more than one. Options and reports come
from [CLIKit](../CLIKit/README.md), and `analyse` from [AnalysisKit](../AnalysisKit/README.md).

# CLIKit

What every tool in this repository has in common, so that options and output stay the same everywhere. The
[conventions](../../README.md#conventions) are described for users in the main README.

| File | Contents |
| --- | --- |
| `Tool.swift` | `Tool.version`, `Log` (stderr), `ToolError`, `noResults`, `LegacyArguments` |
| `DateOptions.swift` | `--date`, `--from`, `--to` and `--utc`, and the resulting `DateWindow` |
| `OrderOptions.swift` | `--newest-first` |
| `ListOutput.swift` | `--format` and `--sort` values, and table, TSV and JSON output |
| `SenderStats.swift` | The `stats` report |
| `Topics.swift` | `-n`, `--lang` and `--ignore`, and the `topics` report |
| `ReportText.swift` | Layout and date formatting for reports |

## Writing a command

- Add `@OptionGroup var dates: DateOptions`, and format dates with `DateFormat(timeZone: dates.timeZone)`, so that
  `--utc` applies to both the selection and the output.
- Print the result to stdout and everything else with `Log`.
- If nothing matches, `throw noResults("No chats match.")`: it prints the message to stderr and exits with status 0.
  Print the empty JSON or TSV first.
- Throw `ValidationError` for wrong options (exit status 64) and `ToolError` for anything else (1).
- Give every option a value name, such as `<path>`, `<dir>`, `<date>` or `<n>`.

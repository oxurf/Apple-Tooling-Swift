# voice-memos-utils

Finds Voice Memos recordings by date and title:

- `list` prints the files that match, or their titles and dates
- `stats` shows at what time of day you record

Voice Memos gives its files names like `20261003 091500-A1B2C3D4.m4a` and keeps the titles in a database. This tool
connects the two. Your recordings are never changed, and nothing is sent over the network.

## Install

```sh
./install.sh VoiceMemos     # from the repository root
```

It goes into `~/.local/bin`. See [Install](../README.md#install) for requirements, other locations and completion in
zsh. During development, run it from this folder with `swift run voice-memos-utils`. The tests need Swift 6.0 (Xcode 16).

## Where the data is

Without `--db`, this database is used (macOS 14 and later):

`~/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/CloudRecordings.db`

macOS protects this data: if you get `Operation not permitted`, give your terminal
[Full Disk Access](../README.md#full-disk-access).

## Quick start

`list` is the default command, so you can leave it out:

```console
$ voice-memos-utils --from 2026-10-01 --search 'meeting and (budget or roadmap)'
/Users/me/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/20261003 091500-A1B2C3D4.m4a
/Users/me/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/20261017 140200-E5F6A7B8.m4a
```

```sh
voice-memos-utils list --date 2026-10-23                       # everything from one day
voice-memos-utils list --search meeting --format table         # with dates and titles
voice-memos-utils stats --search meeting --histogram           # when in the day do I have meetings?
```

## Command-line reference

Every command has `--help`. What the options have in common with the other tools, such as how to write dates, is in
[Conventions](../README.md#conventions).

| Option, for every command | Meaning |
| --- | --- |
| `--db <path>` | Path to `CloudRecordings.db`. See [Where the data is](#where-the-data-is). |
| `--from <date>`, `--to <date>`, `--date <day>` | Only recordings in this period. |
| `--utc` | UTC instead of local time. |
| `-s`, `--search <expression>` | Only recordings whose title matches. See [Searching titles](#searching-titles-with---search). |

| Option | Command | Meaning |
| --- | --- | --- |
| `--format <format>` | `list` | `paths` (default), `table`, `tsv` or `json`. |
| `-d`, `--describe` | `list` | Print `Description:` and `Path:` lines for each recording. |
| `--include-missing` | `list` | Also list recordings whose audio is not on this Mac. |
| `--histogram` | `stats` | Add a histogram of the start times. |
| `--no-summary` | `stats` | Print only the histogram. |
| `--bin-minutes <minutes>` | `stats` | Width of a histogram bin (default 30). Must divide 1440. |
| `--skip-empty-bins` | `stats` | Leave empty bins out. |
| `--day-start <HH:MM>` | `stats` | When a day starts (default `00:00`). See [Recording around midnight](#recording-around-midnight---day-start). |

## Searching titles with `--search`

`--search` (short form `-s`) takes a boolean expression that is matched against the recording's title:

```sh
voice-memos-utils list --search '(foo and bar) or (alice and bob)'
```

| Element | Meaning |
| --- | --- |
| `word` | The title contains this text. Matching is a **case-insensitive and accent-insensitive substring** match, so `cafe` matches `Café notes` and `meet` matches `Team Meeting`. |
| `"two words"` | A phrase in double quotes, for terms that contain spaces. Use `\"` for a literal quote and `\\` for a literal backslash. |
| `and` | Both sides must match. |
| `or` | At least one side must match. |
| `( ... )` | Grouping. |

Rules worth knowing:

- **`and` binds tighter than `or`**, as in most query languages: `a or b and c` means `a or (b and c)`. Use parentheses whenever you mix them, so the intent is obvious.
- **Operators are explicit.** Two terms side by side (`foo bar`) are an error rather than a guess. Write `foo and bar`, or `"foo bar"` for the phrase.
- Operators are case-insensitive (`AND`, `Or`). To search for the literal word "and" or "or", quote it: `"and"`.
- **Quote the whole expression** with single quotes in your shell, so it isn't split or expanded.
- Mistakes are reported with the column where the problem is, for example `Missing 'and' or 'or' before 'bar' at column 5.`
- Recordings with no title never match a search.

## List

Recordings are listed oldest first, one path per line, ready for other commands. Paths contain spaces, so quote them:

```sh
mkdir -p ~/Desktop/export
voice-memos-utils list --search meeting | while IFS= read -r file; do
    cp "$file" ~/Desktop/export/
done
```

To read the results yourself, use `--format table` or `--describe`:

```console
$ voice-memos-utils list --search meeting --describe
Description: Q4 budget meeting
Path: /Users/me/Library/Group Containers/group.com.apple.VoiceMemos.shared/Recordings/20261003 091500-A1B2C3D4.m4a
```

`tsv` and `json` have the `title`, `date`, `path` and `available`, which is false if the audio is not on this Mac. A
recording without a title gets the name of its file.

## Start-time statistics

`stats` answers the question *"at what time of day do I start recording these?"* for the recordings selected by the date filters and the title search.

```console
$ voice-memos-utils stats --search 'meeting'
Recordings:  137
Day starts:  00:00 (CET)

earliest     06:42
mean         13:17
P75          17:05
P95          21:48
latest       23:12
```

### What is reported

| Line | Meaning |
| --- | --- |
| `Recordings` | How many recordings were counted. |
| `Day starts` | The `--day-start` value and the time zone. |
| `earliest` | The earliest **time of day** at which any matching recording was started. |
| `mean` | The arithmetic mean of all start times, rounded to the nearest minute. |
| `P75` | 75% of the recordings were started at or before this time of day. |
| `P95` | 95% of the recordings were started at or before this time of day. |
| `latest` | The latest time of day at which any matching recording was started. |

Details worth knowing:

- **`earliest` and `latest` are times of day, not dates.** They answer "what is the earliest hour I ever start one of these?", regardless of which day it was. If you also want to know on which day, narrow the population with `--date` or `--from` / `--to`, or use `list --format table`.
- **Percentiles use the nearest-rank method.** P75 and P95 are always a time at which a real recording was started, never an interpolated value. With 20 recordings, P95 is the 19th earliest start time.
- **Resolution is one minute.** Seconds are discarded (floored), and everything is reported as `HH:MM`, 24-hour.
- **The population is every match,** including recordings whose audio file isn't on disk (for example, evicted to iCloud). A start time is database metadata, so it is still known.
- **No matches:** `No recordings match.` goes to stderr, and the command exits with status 0.

### Time zone

Start times come from `ZDATE`, an absolute point in time, and are converted to your Mac's **current local time zone**, or to UTC with `--utc`. The zone is printed in the report (`CET` in the example above). A recording made while travelling is therefore shown in your current zone, not the zone you were in. Daylight-saving changes are handled by the system calendar.

### Recording around midnight (`--day-start`)

Time of day is circular, and that matters if you ever record close to midnight. Take two recordings, one at 23:30 and one at 00:30. Measured from midnight, their mean is a meaningless 12:00, and "earliest" and "latest" point at the wrong ends of your evening.

`--day-start HH:MM` moves the point at which a "day" begins. Every start time is measured from that point, and results are printed back as normal wall-clock times:

```console
$ voice-memos-utils stats --search idea
earliest     00:30
mean         12:00
...
latest       23:30

$ voice-memos-utils stats --search idea --day-start 04:00
earliest     23:30
mean         00:00
...
latest       00:30
```

Pick a time at which you are reliably *not* recording, such as 04:00 for night owls. With the default of `00:00` nothing changes. The header line `Day starts:` always reminds you which value was used, and `earliest` / `latest` mean "first / last in the day that starts at that time".

### Histogram

`--histogram` adds one row per time-of-day bin, with the number of recordings and a bar:

```console
$ voice-memos-utils stats --search meeting --histogram --no-summary --bin-minutes 60
Start times, 60-minute bins (n=137)
07:00   9 | █████████████
08:00  26 | ████████████████████████████████████████
09:00  22 | █████████████████████████████████
10:00  11 | ████████████████
11:00   0 |
12:00   4 | ██████
```

- `--bin-minutes` sets the bin width (default 30). It must divide 1440 evenly, so 5, 10, 15, 20, 30, 60, 120 and so on are fine, while 25 is rejected. Narrow bins give detail, wide bins give a clearer shape. One-minute bins are rarely useful, since most days have far fewer than 1440 recordings.
- The label is the bin's **start time**; the 08:00 row covers 08:00 to 08:59 above.
- Leading and trailing empty bins are trimmed. Empty bins *inside* the range are kept, so gaps stay visible, unless you pass `--skip-empty-bins`.
- Bars are scaled so the busiest bin is 40 characters wide. Any non-empty bin gets at least one block, so a single outlier never disappears.
- With `--day-start`, bins run from the day start onwards and wrap around midnight, so the rows stay in chronological order of the "day".
- The histogram is plain text, so it can be piped, saved or pasted anywhere. Add `--no-summary` to
  print only the histogram.

## Privacy

- **Read-only.** The database is copied to a temporary folder, together with its `-wal` and `-shm` files so that recent
  recordings are included. The copy is deleted at the end. Audio files are never opened or downloaded.
- **Local.** Nothing uses the network.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| `Couldn't read the Voice Memos database … Operation not permitted` | Give your terminal [Full Disk Access](../README.md#full-disk-access) and restart it. |
| "Database not found at …" | Wrong macOS version path. Use `--db`. |
| Titles are empty, look like dates, or don't match the app | The title column differs on your macOS version. Inspect the raw columns (see below) and open an issue or adjust the query in `VoiceMemosLibrary.swift`. |
| The mean is around midday although I record late at night | Your recordings straddle midnight. Use `--day-start`, for example `--day-start 04:00`. See [Recording around midnight](#recording-around-midnight---day-start). |
| "--bin-minutes must be a positive divisor of 1440" | Choose a bin width that divides a day evenly, such as 5, 10, 15, 30 or 60. |
| `Skipped N matching recording(s) …` | Their audio is not on this Mac. Open them in Voice Memos to download them, or list them with `--include-missing`. |
| A recording you expect is not listed | Look for its title with `list --format table`, without `--search`. Dates are in local time. |
| Start times are off by some hours | They are shown in your current time zone. Check the zone in the `Day starts:` line. |

To inspect the raw title columns for your most recent recordings:

```sh
sqlite3 ~/Library/Group\ Containers/group.com.apple.VoiceMemos.shared/Recordings/CloudRecordings.db \
  "SELECT ZCUSTOMLABEL, ZCUSTOMLABELFORSORTING, ZENCRYPTEDTITLE, ZPATH FROM ZCLOUDRECORDING ORDER BY ZDATE DESC LIMIT 5;"
```

## Internals

```
VoiceMemos/
├── Sources/
│   ├── VoiceMemosKit/                library, without command-line code
│   │   ├── VoiceMemosLibrary.swift   reads the database
│   │   ├── SearchCriteria.swift      date filter and search criteria
│   │   ├── SearchExpression.swift    parses and matches --search
│   │   └── StartTimeStats.swift      statistics and histogram
│   └── VoiceMemosUtils/
│       ├── VoiceMemosUtils.swift     entry point and list of commands
│       ├── SelectionOptions.swift    options that select recordings
│       ├── ListCommand.swift         `list`
│       └── StatsCommand.swift        `stats`
└── Tests/VoiceMemosUtilsTests/       tests on a database made for the purpose
```

Date options and list formats come from [CLIKit](../Shared/CLIKit/README.md). Run the tests with `swift test`.

### How it works

- **Where the data is:** Titles, dates and file paths are in the `ZCLOUDRECORDING` table of `CloudRecordings.db`:
  - `ZENCRYPTEDTITLE` is the title on macOS Sonoma and later. Despite the name, it holds the plaintext title in the local database ("encrypted" refers to how it's stored in iCloud).
  - `ZCUSTOMLABEL` is the older title column, used as a fallback when `ZENCRYPTEDTITLE` is empty.
  - `ZDATE` is the recording date **and time**: the moment the recording was started.
  - `ZPATH` is the audio file.
- **Dates:** `ZDATE` is a Core Data timestamp, in seconds since 2001-01-01 00:00:00 UTC. Date filters become a half-open interval `[start of first day, start of the day after the last day)` in local time (or UTC with `--utc`), so DST changes are handled by `Calendar`.
- **Read-only access:** The database and its `-wal` / `-shm` sidecar files are copied to a temporary directory and queried there. The live Voice Memos database is never opened, modified or locked, and recent recordings still sitting in the write-ahead log are visible. The copy is deleted afterwards.
- **Search:** The `--search` expression is parsed into a small tree (a recursive-descent parser, `and` above `or`) and evaluated in Swift rather than SQL, because SQLite's `LIKE` is only case-insensitive for ASCII and ignores diacritics. Date filters are applied in SQL; the title expression is applied to the rows that remain.
- **Start-time statistics:** `ZDATE` is converted to local hour and minute, shifted by `--day-start` and reduced modulo 24 hours, which gives each recording an offset in minutes from the start of the "day". Earliest, latest, mean and the nearest-rank percentiles are computed on those offsets, then converted back to wall-clock time for display. The same offsets feed the histogram. The audio file's own metadata is never read, so nothing needs to be downloaded from iCloud.
- **Paths:** `ZPATH` is normally absolute. If it is relative, it's resolved against the folder containing the database.

## Known limitations

- Only the title is searched; transcripts are not.
- Recordings whose audio isn't downloaded locally are skipped by `list` unless you pass `--include-missing`. `stats` always counts them.
- Start times are shown in your current time zone, not the zone in which a recording was made.
- Statistics describe the time of day only; there is no breakdown by weekday or month.
- The histogram is text only. For other tools, use `list --format tsv` or `json`, which have the date of every recording.
- The schema is private to Apple and can change between macOS releases. This tool was written against the schema of the `ZCLOUDRECORDING` table as found on macOS Sonoma and later.
- On macOS versions before Sonoma, the database is in a different place. Pass it explicitly:

  ```sh
  voice-memos-utils list --db ~/Library/Application\ Support/com.apple.voicememos/Recordings/CloudRecordings.db --date 2026-10-23
  ```

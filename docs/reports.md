# Reading `stats` and `topics` reports

Both reports are made on your Mac and nothing is sent anywhere. They go to stdout, so you can redirect them to
a file or pipe them through `less`.

| | `stats` | `topics` |
|---|---|---|
| `whatsapp-utils`, `messages-utils` | messages, one report per chat | messages, one report for the selection |
| `mail-utils` | emails, one report for the selection | emails, one report for the selection |
| `pdf-utils` | – | pages, one report for the selection |

`voice-memos-utils stats` is a different report, about the time of day. See [its README](../VoiceMemos/README.md#start-time-statistics).

## `stats`

Counts what each sender wrote per day, per ISO week and per month:

```
Chat:      Family
ID:        120363-1@g.us
Type:      group
Messages:  6 from 3 sender(s)
Range:     2026-02-01 -> 2026-02-06 (CET)
========================================================================

Total per sender
----------------
Marta            3   50.0%
Ana López        2   33.3%
Me               1   16.7%

...

Messages per week (ISO, Mon-Sun)
--------------------------------
Week                   Marta  Ana López  Me  Total
2026-W05 (2026-01-26)      -          -   1      1
2026-W06 (2026-02-02)      3          2   -      5
```

- Only periods with something in them are listed.
- With more than 6 senders a table would be too wide, so each period is a list of senders instead.
- Anything without a valid date is left out, and a `Note:` line says how many.
- Weeks follow ISO 8601: Monday to Sunday, labelled with the Monday. Week 1 contains the first Thursday, so around
  1 January a week can belong to another year than its days.

## `topics`

Lists the nouns found in the most messages, emails or pages:

```
Chat:      Ana López
ID:        34600111222@s.whatsapp.net
Topics:    NaturalLanguage noun extraction, on-device | language: English (auto-detected)
Messages:  8 text messages analysed
Range:     2026-01-02 -> 2026-01-09 (CET)
========================================================================
Top 1 topics: nouns found in the most messages (a message counts once per topic)

 1. budget  -  8 messages  |  2026-01-02 -> 2026-01-09  |  peak 2026-01 (8)
      Ana López 4 (50%), Me 4 (50%)
      e.g. [2026-01-02] Ana López: "The meeting about the budget was moved, number 0"
```

Each topic shows how many messages mention it, the first and last mention, the busiest month, who mentions it (the
top 5) and an example, so that you can check it makes sense. `pdf-utils` shows the documents instead, with the page
of the example.

### How topics are found

1. The language is detected from a sample of the text, or set with `--lang`. One language is used for everything.
2. Apple's NaturalLanguage framework marks the nouns and reduces them to their base form, so that singular and
   plural count together.
3. Words of fewer than 3 letters, words with digits and words in `--ignore` are dropped.
4. A noun that appears in at least 5 messages is a topic. A message counts once per noun.

### Getting better topics

- **Generic words** ("thing", "time") are the main source of noise. Hide them with `--ignore thing,time`.
- **Wrong language:** set it with `--lang`, for example `--lang it`. Texts that mix languages are often misdetected.
- **Number of topics:** `-n 40` for more, `-n 8` for fewer.
- Topics are single words. "Job" and "office" are two topics, and "ice cream" is split.

### Messages you may see

| Message | Cause / fix |
|---|---|
| `could not detect the language` | Set it with `--lang`. |
| `no part-of-speech model for 'xx'` | macOS cannot find nouns in that language. All words of 5 or more letters are used instead, which gives weak topics. |
| `No noun appears in at least 5 messages` | The selection is too small. |

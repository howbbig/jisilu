---
name: jisilu-registered-convertibles
description: Fetch the current Jisilu pending-convertible-bond feed and write the current "同意注册" list with estimated per-share allotment and safety cushion plus the previous figures for newly removed stocks to a space-padded, display-width-aligned stock.log file. Use when asked to refresh this registered-convertible watchlist; do not use for historical issuance research.
---

# Jisilu Registered Convertibles

## Execution requirements

For a routine Jisilu refresh, set the execution tool's `workdir` to `/home/user/.codex/skills/jisilu-registered-convertibles` and pass exactly `./scripts/refresh_stock_log.sh` as the command. If the user specifies an output path, pass it as a single literal argument.

Run preliminary checks, verification, and opening Sublime Text in separate tool calls. Do not combine the refresh with `cd`, `ls`, `cat`, `sha256sum`, command substitution, or other shell commands. The standalone command matches the existing Codex authorization rule.

## Refresh workflow

Fetch `https://www.jisilu.cn/webapi/cb/pre/` as JSON. This is a current watchlist, not a complete historical dataset.

Prepend each run's results to `stock.log` in this skill's root directory, unless the user specifies another destination. Create the file if absent. Keep all historical content after the newest batch without changing or deleting it. Do not create Markdown output.

For routine refreshes, run `./scripts/refresh_stock_log.sh [output-path]`. With no argument it changes to the skill root and prepends to `./stock.log`; an explicit output path overrides that default. The script fetches, filters, records its Shanghai run time, and validates internal field separators and formats the new table with `scripts/align_stock_log.py` before placing the new batch ahead of the existing content and atomically replacing the file. Before refreshing, check the latest registration list against issuer disclosures for A-share capital and shares still held in repurchase accounts. Update scripts/shares.json for verified figures by code/registration date, with amount in 亿元, aShares and treasury in shares, disclosure date and source URL. Verify that both figures are current together. Replace stale records when capital or buybacks change. Never use cumulative purchases or treasury stock book value as the balance. Do not enter zero without evidence. Recheck new names after refresh.

In the current table include only records whose current progress is exactly `同意注册`. For each record, write these fields in this order, as a space-aligned plain-text table:

`正股 | 规模(亿) | 现价 | 每股配债 | 安全垫 | 注册日`

Use these compact headers without the unit character 元. Values retain their original units: size in 亿元, price and per-share allotment in 元, cushion in percent. Keep the estimate explanation above the table. 注册日 means 同意注册日. Recompute padding after changing headers; do not preserve obsolete column widths.

Align each snapshot by balancing two kinds of glyphs separately per column: count wide/fullwidth characters and narrow characters (ignore combining marks), and take the maximum of each count across the header and values. Pad the missing wide count with ideographic spaces U+3000 and the missing narrow count with ordinary spaces, then separate columns with one ordinary space. This avoids assuming the current Sublime font renders a Chinese character at exactly twice a Latin space. Left-align all headers and values. Do not output pipes or Tabs. Preserve the user's current font; never set or change fonts. Disable word wrapping only for the opened stock.log view so columns stay on one line.

- Extract the registration date from the `progress_full` timeline entry ending in `同意注册`.
- Divide issue size in yuan by eligible A shares (including restricted A shares, excluding H/B shares and shares held in repurchase accounts). Show three decimal places, rounded to nearest. The issuer may truncate instead. If no verified record is available, use Eastmoney A shares and mark the repurchase balance unverified. If A shares cannot be established, print —. Never infer A shares from market cap.
- Calculate the cushion from the unrounded estimate divided by current price times 40%, displayed to two decimal places. Missing price only suppresses price and cushion. Render missing fields as —. One failed lookup must not discard other records.
- Put a short plain-text title, data-source line, and Shanghai fetch/run timestamp (to seconds) above the column header. Describe fields as space-aligned in the timestamp line.
- Preserve all prior runs unchanged. Prepend a complete new batch (title, sources, timestamp, header, and current records), separated from existing content by a blank line. Keep repeated records across runs so each batch is a snapshot of its fetch time.

Before writing, report the number of source records and the number retained. Validate the six fields and consistent wide/narrow glyph counts before replacing the destination. After writing, verify that `stock.log` exists and its newly added table contains no Tabs.

End each new snapshot with a separate 本次移除 section after a blank line. Copy all six fields for each removed stock from the preceding snapshot’s current table, preserving its values and marking them as prior data. Compute one set of column widths across the current and removed tables of each snapshot so all six columns start at the same positions. Size different snapshots independently. Write 本次移除（0）：无 when empty, including on the first run. Compare only the first table of each snapshot so prior removals never count as current entries or repeat on subsequent runs.

After a successful refresh, print the counts, names, and codes of stocks added to and removed from the immediately preceding snapshot to the terminal. Compare by stock code, falling back to name when the code is missing. Print both counts even when zero. On the first run, identify it as such and count all current stocks as additions.

When asked to align existing legacy or space-aligned history, run `python3 scripts/align_stock_log.py stock.log`. This changes only spacing and the separator description, preserving all values, dates, and snapshot ordering. Normal refreshes preserve existing history unchanged.

After a successful refresh and verification, open the resulting `stock.log` in Sublime Text with `subl`. Open the target and disable wrapping for that view:

```bash
subl "$output_path" --command 'set_setting {"setting": "word_wrap", "value": false}'
```

Do not change fonts or global editor preferences.

If the feed cannot be fetched or parsed, leave an existing `stock.log` unchanged and explain the failure. Do not infer or fabricate project status.

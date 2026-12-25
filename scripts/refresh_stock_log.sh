#!/usr/bin/env bash
# Refresh a display-width-aligned list of Jisilu projects at the 同意注册 stage.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ $# -gt 0 ]]; then
  output_path="$1"
else
  cd "$(dirname "$script_dir")"
  output_path="./stock.log"
fi
work_dir="$(dirname "$output_path")"
raw_file="$(mktemp)"
new_file="$(mktemp "${work_dir}/.stock.log.XXXXXX")"

cleanup() { rm -f "$raw_file" "$new_file"; }
trap cleanup EXIT

if ! curl -L --fail --silent --show-error --connect-timeout 10 --max-time 30 --retry 3 --retry-all-errors --retry-delay 1 'https://www.jisilu.cn/webapi/cb/pre/' > "$raw_file"; then
  echo "无法获取集思录待发转债数据；未修改 ${output_path}" >&2
  exit 1
fi

result="$(node - "$raw_file" "$new_file" "$script_dir" <<'NODE'
const fs = require('fs');
const { execFile } = require('child_process');
const { promisify } = require('util');
const execFileAsync = promisify(execFile);
const [rawPath, outputPath] = process.argv.slice(2);
const { valuation } = require(process.argv[4] + '/allotment.cjs');
const today = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Shanghai' }).format(new Date());
let payload;
try { payload = JSON.parse(fs.readFileSync(rawPath, 'utf8')); }
catch (error) { console.error(`无法解析集思录响应：${error.message}`); process.exit(1); }
if (!Array.isArray(payload.data)) { console.error('集思录响应缺少 data 数组。'); process.exit(1); }
const dash = '—';
const clean = (value) => String(value ?? dash).replace(/<br\s*\/?>/gi, ' ').replace(/[\r\n\t]+/g, ' ').replace(/\|/g, '｜').trim() || dash;
const registrationDate = (timeline) => {
  const matches = [...String(timeline ?? '').matchAll(/(\d{4}-\d{2}-\d{2})\s+同意注册/g)];
  return matches.length ? matches.at(-1)[1] : dash;
};
const progress = (item) => clean(item.progress_nm);
const twoTabs = '\t\t';
const eastmoneyQuote = async (stockId) => {
  const market = /^6/.test(String(stockId)) ? '1' : '0';
  const url = `https://push2.eastmoney.com/api/qt/stock/get?secid=${market}.${encodeURIComponent(stockId)}&fields=f43`;
  try {
    // Use curl because this environment provides its network route to curl, but not Node's https client.
    // --retry 3 means up to four attempts in total, with a one-second pause between retries.
    const { stdout } = await execFileAsync('curl', [
      '-L', '--fail', '--silent', '--show-error', '--connect-timeout', '10', '--max-time', '20',
      '--retry', '3', '--retry-all-errors', '--retry-delay', '1', url,
    ], { maxBuffer: 1024 * 1024 });
    const data = JSON.parse(stdout).data;
    const price = Number(data?.f43) / 100;
    return Number.isFinite(price) && price > 0
      ? { price, source: '东方财富' }
      : null;
  } catch { return null; }
};
const tencentQuote = async (stockId) => {
  const code = `${/^6/.test(String(stockId)) ? 'sh' : 'sz'}${encodeURIComponent(stockId)}`;
  try {
    const { stdout } = await execFileAsync('curl', [
      '-L', '--fail', '--silent', '--show-error', '--connect-timeout', '10', '--max-time', '20',
      '--retry', '3', '--retry-all-errors', '--retry-delay', '1', `http://qt.gtimg.cn/q=${code}`,
    ], { maxBuffer: 1024 * 1024 });
    const match = stdout.match(/="([\s\S]*)"\s*;?/);
    const fields = match?.[1]?.split('~') ?? [];
    // 腾讯 A 股快照：3 为现价。
    const price = Number(fields[3]);
    return Number.isFinite(price) && price > 0
      ? { price, source: '腾讯财经' }
      : null;
  } catch { return null; }
};
const quote = async (stockId) => {
  // The sources are deliberately sequential: use the next provider only after the
  // preceding one fails or lacks a price.
  for (const provider of [eastmoneyQuote, tencentQuote]) {
    const result = await provider(stockId);
    if (result) return result;
  }
  return null;
};
const registered = payload.data.filter((item) => progress(item) === '同意注册');
(async () => {
// Query sequentially: the quote service/proxy may reset bursts of concurrent connections.
const quotes = [];
const estimates = [];
const warnings = new Map();
for (const item of registered) {
  const code = clean(item.stock_id);
  quotes.push(await quote(code));
  const {value, note} = await valuation(code, registrationDate(item.progress_full), Number(item.amount), today);
  estimates.push(value);
  if (note) warnings.set(note, [...(warnings.get(note) ?? []), code]);
}
const notes = Array.from(warnings, ([note, codes]) => codes.join('、') + ' ' + note);
for (const note of notes) console.error(note);
const rows = registered.map((item, index) => {
  const quoteData = quotes[index];
  const allotment = estimates[index];
  const price = quoteData ? quoteData.price.toFixed(2) : dash;
  const perShareAllotment = allotment === null ? dash : allotment.toFixed(3);
  const cushion = !quoteData || allotment === null
    ? dash
    : `${(allotment / quoteData.price * 0.4 * 100).toFixed(2)}%`;
  return [
    `${clean(item.stock_nm)}（${clean(item.stock_id)}）`, clean(item.amount), price, perShareAllotment, cushion, registrationDate(item.progress_full),
  ].join(twoTabs);
});
const fetchedAt = new Intl.DateTimeFormat('sv-SE', {
  timeZone: 'Asia/Shanghai',
  year: 'numeric', month: '2-digit', day: '2-digit',
  hour: '2-digit', minute: '2-digit', second: '2-digit',
  hour12: false,
}).format(new Date()).replace(' ', ' ');
const text = ['集思录待发转债：同意注册项目', '数据源：集思录待发转债接口；行情取自东方财富或腾讯财经，股本取自公告或东方财富。每股配债按发行规模除以可配售A股数估算，安全垫按溢价40%估算。' + notes.join('。'), `抓取时间：${fetchedAt}（Asia/Shanghai）；字段以两个 Tab 分隔；每股配债额及安全垫均为估算值。`, '', ['正股', '规模(亿)', '现价', '每股配债', '安全垫', '注册日'].join(twoTabs), ...rows, ''].join('\n');
fs.writeFileSync(outputPath, text, 'utf8');
for (const row of rows) if ((row.match(/\t/g) || []).length !== 10) { console.error('输出校验失败：数据行不是五个两 Tab 分隔字段。'); process.exit(1); }
console.log(JSON.stringify({ source: payload.data.length, retained: rows.length, quote_sources: quotes.map((item) => item?.source ?? '失败') }));
})().catch((error) => { console.error(`生成输出失败：${error.message}`); process.exit(1); });
NODE
)"

if [[ ! -s "$new_file" ]]; then
  echo "未生成有效输出；未修改 ${output_path}" >&2
  exit 1
fi

echo "本次数据：${result}"
# Serialize the comparison and prepend so overlapping refreshes use the latest batch.
exec 9<"$work_dir"
flock -x 9
changes="$(python3 - "$new_file" "$output_path" <<'PY'
from pathlib import Path
import re
import sys


def latest_stocks(path):
    with path.open(encoding="utf-8") as log:
        for line in log:
            if line.split()[:1] == ["正股"]:
                break
        else:
            raise ValueError(f"{path} 中缺少正股表头")

        stocks = {}
        for line in log:
            if not line.strip():
                break
            label, *values = line.rsplit(None, 5)
            if len(values) != 5:
                raise ValueError(f"正股数据缺少字段：{line.strip()}")
            match = re.fullmatch(r"(.+)（([^（）]+)）", label.strip())
            if not match:
                raise ValueError(f"无法识别正股名称及代码：{label}")
            name, code = match.groups()
            key = ("名称", name) if code == "—" else ("代码", code)
            stocks[key] = [label.strip(), *values]
        return stocks


new_file, history = map(Path, sys.argv[1:])
current = latest_stocks(new_file)
if history.exists() and history.stat().st_size:
    previous = latest_stocks(history)
else:
    previous = {}
    print("首次运行，当前标的均计为新增。")

for heading, source, other in [("新增", current, previous), ("减少", previous, current)]:
    labels = [row[0] for key, row in source.items() if key not in other]
    print(f"{heading}（{len(labels)}）：{'、'.join(labels) or '无'}")

removed = [row for key, row in previous.items() if key not in current]
with new_file.open("a", encoding="utf-8") as log:
    print(file=log)
    if removed:
        print(f"本次移除（{len(removed)}，数据取自上期）", file=log)
        print("正股", "规模(亿)", "现价", "每股配债", "安全垫", "注册日", sep="\t\t", file=log)
        for row in removed:
            print(*row, sep="\t\t", file=log)
    else:
        print("本次移除（0）：无", file=log)
PY
)"
python3 "$script_dir/align_stock_log.py" "$new_file"
if [[ -s "$output_path" ]]; then
  printf '\n' >> "$new_file"
  cat "$output_path" >> "$new_file"
fi
mv -- "$new_file" "$output_path"
echo "已将最新结果置于 ${output_path} 开头，历史内容保留在后"
printf '%s\n' "$changes"

const { promisify } = require('node:util');
const run = promisify(require('node:child_process').execFile);
const disclosures = require('./shares.json');

function estimate(amount, aShares, treasury) {
  if (!Number.isFinite(amount) || amount <= 0 ||
      !Number.isSafeInteger(aShares) || aShares <= 0 ||
      !Number.isSafeInteger(treasury) || treasury < 0 || treasury >= aShares) return null;
  return amount * 1e8 / (aShares - treasury);
}

function capital(data, code, today) {
  // 股本结构以股为单位。限售 A 股也有配售权，不能只取流通股。
  const rows = Object.values(data).filter(Array.isArray).flat()
    .filter(r => r?.SECURITY_CODE === code && 'LISTED_A_SHARES' in r &&
      /^\d{4}-\d\d-\d\d/.test(r.END_DATE ?? r.CHANGE_DATE));
  const date = r => (r.END_DATE ?? r.CHANGE_DATE).slice(0, 10);
  const row = rows.filter(r => date(r) <= today).sort((a,b) => date(b).localeCompare(date(a)))[0];
  if (!row || !('LIMITED_A_SHARES' in row)) return null;
  const listed = Number(row.LISTED_A_SHARES);
  const limited = Number(row.LIMITED_A_SHARES);
  const total = Number(row.TOTAL_SHARES);
  if (![listed, limited, total].every(Number.isSafeInteger) ||
      listed <= 0 || limited < 0 || listed + limited > total ||
      (row.LIMITED_A_SHARES == null && listed !== total)) return null;
  return listed + limited;
}

async function valuation(code, registration, amount, today) {
  const record = disclosures[code + '/' + registration];
  if (record && record.amount === amount && record.date <= today && record.source) {
    const value = estimate(amount, record.aShares, record.treasury);
    return { value, note: value == null ? '公告股本无效' : null };
  }
  if (!/^\d{6}$/.test(code)) return { value: null, note: '代码无效' };
  try {
    const symbol = (/^6/.test(code) ? 'SH' : 'SZ') + code;
    const url = 'https://emweb.securities.eastmoney.com/PC_HSF10/CapitalStockStructure/PageAjax?code=' + symbol;
    const { stdout } = await run('curl', ['-fsSL', '--max-time', '10', '--retry', '1', url],
      {maxBuffer: 4*1024*1024, timeout: 23000});
    const shares = capital(JSON.parse(stdout), code, today);
    const value = estimate(amount, shares, 0);
    if (value !== null) return { value, note: '未核实回购余额，按全部A股估算' };
  } catch { /* 单只股本查询失败不影响其他股票 */ }
  return { value: null, note: '缺少可靠A股股本或发行规模' };
}
module.exports = { estimate, capital, valuation };

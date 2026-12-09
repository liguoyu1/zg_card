/**
 * 埋点分析页（单文件，无外部依赖，不走构建）。
 *
 * 为什么不做成前端页面：这份后台只有自己人看，放进 Flutter 包会白占体积；
 * 直接由服务端返回一段 HTML，零依赖、零构建、打开即用。
 *
 * 安全：页面里所有来自数据库的值都走 textContent 赋值，不用 innerHTML 拼接，
 * 避免事件 params 里的用户输入变成 XSS。
 */
export const analyticsDashboardHtml = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>战国卡牌 · 埋点分析</title>
<style>
  :root{--bg:#14100c;--panel:#1e1812;--line:#3a2f22;--gold:#d9a441;--text:#e8ddc8;--dim:#9c8f7a;--red:#c0392b;--green:#27ae60}
  *{box-sizing:border-box}
  body{margin:0;background:var(--bg);color:var(--text);font:14px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC","Microsoft YaHei",sans-serif;padding:20px}
  h1{font-size:20px;margin:0 0 4px;color:var(--gold)}
  .sub{color:var(--dim);font-size:12px;margin-bottom:18px}
  .bar{display:flex;gap:8px;align-items:center;margin-bottom:18px;flex-wrap:wrap}
  button{background:var(--panel);color:var(--text);border:1px solid var(--line);padding:6px 14px;border-radius:6px;cursor:pointer;font-size:13px}
  button:hover{border-color:var(--gold)}
  button.on{background:var(--gold);color:#241a0d;border-color:var(--gold);font-weight:600}
  .card{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:16px;margin-bottom:16px}
  .card h2{font-size:14px;margin:0 0 14px;color:var(--gold);font-weight:600}
  .row{display:grid;grid-template-columns:150px 1fr 70px 70px 62px;gap:10px;align-items:center;padding:5px 0;font-size:13px}
  .row.head{color:var(--dim);font-size:11px;letter-spacing:.5px;border-bottom:1px solid var(--line);padding-bottom:8px;margin-bottom:6px}
  .name{font-family:ui-monospace,Menlo,monospace;font-size:12px;color:var(--text);overflow:hidden;text-overflow:ellipsis}
  .track{background:#0e0b08;border-radius:4px;height:18px;overflow:hidden}
  .fill{height:100%;background:linear-gradient(90deg,#8a6a2a,var(--gold));border-radius:4px;min-width:2px}
  .num{text-align:right;font-variant-numeric:tabular-nums;color:var(--text)}
  .dim{color:var(--dim)}
  .pct{text-align:right;font-variant-numeric:tabular-nums;font-size:12px}
  .bad{color:var(--red)}.good{color:var(--green)}
  table{width:100%;border-collapse:collapse;font-size:13px}
  th,td{text-align:left;padding:6px 8px;border-bottom:1px solid var(--line)}
  th{color:var(--dim);font-size:11px;font-weight:500;letter-spacing:.5px}
  td.n{text-align:right;font-variant-numeric:tabular-nums}
  .grid2{display:grid;grid-template-columns:1fr 1fr;gap:16px}
  @media(max-width:760px){.grid2{grid-template-columns:1fr}.row{grid-template-columns:110px 1fr 52px 52px 48px}}
  #msg{color:var(--dim);font-size:12px}
</style>
</head>
<body>
<h1>战国卡牌 · 埋点分析</h1>
<div class="sub" id="meta">加载中…</div>

<div class="bar">
  <button data-d="1">今天</button>
  <button data-d="7" class="on">7 天</button>
  <button data-d="30">30 天</button>
  <button data-d="90">90 天</button>
  <span id="msg"></span>
</div>

<div class="card">
  <h2>转化漏斗</h2>
  <div class="row head"><div>事件</div><div></div><div class="pct">次数</div><div class="pct">设备</div><div class="pct">转化</div></div>
  <div id="funnel"></div>
</div>

<div class="grid2">
  <div class="card"><h2>平台</h2><table id="platforms"><tbody></tbody></table></div>
  <div class="card"><h2>语言</h2><table id="locales"><tbody></tbody></table></div>
</div>

<script>
const KEY = new URLSearchParams(location.search).get('key') || '';
let days = 7;
document.querySelectorAll('button[data-d]').forEach(b => {
  b.onclick = () => {
    days = +b.dataset.d;
    document.querySelectorAll('button[data-d]').forEach(x => x.classList.toggle('on', x === b));
    load();
  };
});

const FUNNEL_ORDER = ['web_load','web_stuck','app_boot','home_ready','tutorial_show','tutorial_done',
                      'battle_start','battle_begin','battle_end',
                      'match_start','match_found','match_fallback_ai','match_cancel','day_return'];
// 漏斗里「后一步应小于前一步」的相邻对，用来算转化率
const STEPS = [['app_boot','home_ready'],['home_ready','tutorial_show'],['tutorial_show','tutorial_done'],
               ['tutorial_done','battle_start'],['battle_start','battle_begin'],['battle_begin','battle_end']];

function esc(t){ return String(t); }

async function j(path){
  const sep = path.includes('?') ? '&' : '?';
  const r = await fetch(path + sep + 'days=' + days + '&key=' + encodeURIComponent(KEY));
  if (!r.ok) throw new Error('HTTP ' + r.status);
  return r.json();
}

async function load(){
  document.getElementById('msg').textContent = '加载中…';
  try {
    const [f, seg] = await Promise.all([
      j('/api/analytics/funnel'),
      j('/api/analytics/segments'),
    ]);
    renderFunnel(f.funnel);
    renderTable('platforms', seg.platforms, '平台');
    renderTable('locales', seg.locales, '语言');
    const tot = f.funnel.reduce((s,e) => s + e.count, 0);
    document.getElementById('meta').textContent =
      '最近 ' + days + ' 天 · 共 ' + tot + ' 条事件 · 更新于 ' + new Date().toLocaleTimeString();
    document.getElementById('msg').textContent = '';
  } catch (e) {
    document.getElementById('msg').textContent = '加载失败：' + e.message;
  }
}

function renderFunnel(list){
  const map = new Map(list.map(e => [e.name, e]));
  // 漏斗用**独立设备数**而不是次数：同一设备会重复触发同名事件
  // （home_ready 每回首页都发一次），用次数算会出现 184% 这种非单调值。
  const max = Math.max(1, ...list.map(e => e.devices));
  const conv = new Map();
  for (const [a,b] of STEPS){
    const va = map.get(a)?.devices || 0, vb = map.get(b)?.devices || 0;
    // 只在前一步确实有设备时才给转化率，且夹在 0~100
    // （后一步可能因事件重发而略超前一步，那种情况标 100% 而不是 120%）
    if (va > 0) conv.set(b, Math.min(100, Math.round(vb / va * 100)));
  }
  const box = document.getElementById('funnel');
  box.textContent = '';
  for (const name of FUNNEL_ORDER){
    const e = map.get(name);
    if (!e) continue;
    const row = document.createElement('div');
    row.className = 'row';

    const n = document.createElement('div');
    n.className = 'name'; n.textContent = esc(name);

    const track = document.createElement('div');
    track.className = 'track';
    const fill = document.createElement('div');
    fill.className = 'fill';
    fill.style.width = (e.devices / max * 100) + '%';
    track.appendChild(fill);

    const c = document.createElement('div');
    c.className = 'num dim'; c.textContent = e.count;

    const d = document.createElement('div');
    d.className = 'num'; d.textContent = e.devices;

    const p = document.createElement('div');
    p.className = 'pct dim';
    p.textContent = conv.has(name) ? conv.get(name) + '%' : '—';
    p.classList.remove('dim');
    // 转化率低于 50% 标红，提醒这里有流失
    const v = conv.get(name);
    if (v !== undefined) p.classList.add(v < 50 ? 'bad' : 'good');

    row.append(n, track, c, d, p);
    box.appendChild(row);
  }
  if (!box.children.length) box.textContent = '暂无数据';
}

function renderTable(id, rows, label){
  const t = document.getElementById(id);
  t.textContent = '';
  const thead = document.createElement('thead');
  const hr = document.createElement('tr');
  for (const [txt, cls] of [[label,''],['次数','n'],['设备','n']]){
    const th = document.createElement('th');
    th.textContent = txt; if (cls) th.className = cls;
    hr.appendChild(th);
  }
  thead.appendChild(hr); t.appendChild(thead);
  const tb = document.createElement('tbody');
  if (!rows || !rows.length){
    const tr = document.createElement('tr');
    const td = document.createElement('td');
    td.colSpan = 3; td.className = 'dim'; td.textContent = '暂无数据';
    tr.appendChild(td); tb.appendChild(tr);
  } else {
    for (const r of rows){
      const tr = document.createElement('tr');
      const a = document.createElement('td'); a.textContent = esc(r.key || '未知');
      const b = document.createElement('td'); b.className = 'n'; b.textContent = r.count;
      const c = document.createElement('td'); c.className = 'n'; c.textContent = r.devices;
      tr.append(a,b,c); tb.appendChild(tr);
    }
  }
  t.appendChild(tb);
}

load();
setInterval(load, 60000);
</script>
</body>
</html>`;

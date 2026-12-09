/**
 * 埋点 BI 分析页（单文件，无外部依赖，不走构建）。
 *
 * 为什么不做成前端页面：这份后台只有自己人看，塞进 Flutter 包白占体积；
 * 服务端直接返回一段 HTML，零依赖、零构建、打开即用。
 *
 * 安全：所有来自数据库的值一律 textContent 赋值，不用 innerHTML 拼接，
 * 避免事件 params 里的用户输入变成 XSS。
 */
export const analyticsDashboardHtml = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>战国卡牌 · BI 分析</title>
<style>
  :root{--bg:#14100c;--panel:#1e1812;--line:#3a2f22;--gold:#d9a441;--text:#e8ddc8;--dim:#9c8f7a;--red:#c0392b;--green:#27ae60;--blue:#5b8db8}
  *{box-sizing:border-box}
  body{margin:0;background:var(--bg);color:var(--text);font:14px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC","Microsoft YaHei",sans-serif;padding:20px}
  h1{font-size:20px;margin:0 0 4px;color:var(--gold)}
  .sub{color:var(--dim);font-size:12px;margin-bottom:16px}
  .bar{display:flex;gap:8px;align-items:center;margin-bottom:16px;flex-wrap:wrap}
  button{background:var(--panel);color:var(--text);border:1px solid var(--line);padding:6px 14px;border-radius:6px;cursor:pointer;font-size:13px}
  button:hover{border-color:var(--gold)}
  button.on{background:var(--gold);color:#241a0d;border-color:var(--gold);font-weight:600}
  .card{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:16px;margin-bottom:16px}
  .card h2{font-size:13px;margin:0 0 14px;color:var(--gold);font-weight:600;letter-spacing:.5px}
  .kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:12px;margin-bottom:16px}
  .kpi{background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:14px}
  .kpi .v{font-size:24px;font-weight:600;font-variant-numeric:tabular-nums;line-height:1.2}
  .kpi .l{font-size:11px;color:var(--dim);margin-top:4px;letter-spacing:.5px}
  .kpi .h{font-size:11px;margin-top:2px}
  .row{display:grid;grid-template-columns:150px 1fr 62px 62px 58px;gap:10px;align-items:center;padding:5px 0;font-size:13px}
  .row.head{color:var(--dim);font-size:11px;border-bottom:1px solid var(--line);padding-bottom:8px;margin-bottom:6px}
  .name{font-family:ui-monospace,Menlo,monospace;font-size:12px;overflow:hidden;text-overflow:ellipsis}
  .track{background:#0e0b08;border-radius:4px;height:18px;overflow:hidden}
  .fill{height:100%;background:linear-gradient(90deg,#8a6a2a,var(--gold));border-radius:4px}
  .num{text-align:right;font-variant-numeric:tabular-nums}
  .pct{text-align:right;font-variant-numeric:tabular-nums;font-size:12px}
  .dim{color:var(--dim)}.bad{color:var(--red)}.good{color:var(--green)}
  table{width:100%;border-collapse:collapse;font-size:13px}
  th,td{text-align:left;padding:6px 8px;border-bottom:1px solid var(--line)}
  th{color:var(--dim);font-size:11px;font-weight:500}
  td.n,th.n{text-align:right;font-variant-numeric:tabular-nums}
  .grid2{display:grid;grid-template-columns:1fr 1fr;gap:16px}
  .grid3{display:grid;grid-template-columns:1fr 1fr 1fr;gap:16px}
  @media(max-width:900px){.grid2,.grid3{grid-template-columns:1fr}}
  #msg{color:var(--dim);font-size:12px}
  svg{display:block;width:100%;height:auto}
  .legend{display:flex;gap:16px;font-size:11px;color:var(--dim);margin-top:8px;flex-wrap:wrap}
  .legend i{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:5px;vertical-align:-1px}
  .empty{color:var(--dim);font-size:12px;padding:8px 0}
</style>
</head>
<body>
<h1>战国卡牌 · BI 分析</h1>
<div class="sub" id="meta">加载中…</div>

<div class="bar">
  <button data-d="1">今天</button>
  <button data-d="7" class="on">7 天</button>
  <button data-d="30">30 天</button>
  <button data-d="90">90 天</button>
  <label style="display:flex;gap:6px;align-items:center;font-size:12px;color:var(--dim);cursor:pointer">
    <input type="checkbox" id="incTest"> 含测试流量
  </label>
  <span id="msg"></span>
</div>

<div class="kpis" id="kpis"></div>

<div class="card">
  <h2>趋势</h2>
  <div id="chart"></div>
  <div class="legend">
    <span><i style="background:#d9a441"></i>事件数</span>
    <span><i style="background:#5b8db8"></i>活跃用户</span>
    <span><i style="background:#27ae60"></i>对局开始</span>
    <span><i style="background:#c0392b"></i>降级为 AI</span>
  </div>
</div>

<div class="card">
  <h2>转化漏斗（按独立用户）</h2>
  <div class="row head"><div>事件</div><div></div><div class="pct">次数</div><div class="pct">用户</div><div class="pct">转化</div></div>
  <div id="funnel"></div>
</div>

<div class="card">
  <h2>留存（按首次出现日分组）</h2>
  <table id="retention"><tbody></tbody></table>
</div>

<div class="grid2">
  <div class="card"><h2>平台</h2><table id="platforms"><tbody></tbody></table></div>
  <div class="card"><h2>语言</h2><table id="locales"><tbody></tbody></table></div>
</div>

<div class="grid3">
  <div class="card"><h2>AI 难度分布</h2><table id="difficulty"><tbody></tbody></table></div>
  <div class="card"><h2>对局结果</h2><table id="results"><tbody></tbody></table></div>
  <div class="card"><h2>耗时 / 等待</h2><table id="timing"><tbody></tbody></table></div>
</div>

<script>
const KEY = new URLSearchParams(location.search).get('key') || '';
document.getElementById('incTest').onchange = () => load();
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
                      'match_start','match_found','match_fallback_ai','match_cancel','day_return','l10n_miss'];

const fmt = n => (n === null || n === undefined) ? '—' : Number(n).toLocaleString();

function kpi(label, value, hint, cls){
  const d = document.createElement('div');
  d.className = 'kpi';
  const v = document.createElement('div'); v.className = 'v'; v.textContent = value;
  const l = document.createElement('div'); l.className = 'l'; l.textContent = label;
  d.append(v, l);
  if (hint){ const h = document.createElement('div'); h.className = 'h ' + (cls || 'dim'); h.textContent = hint; d.append(h); }
  return d;
}

function pctCell(v){
  const d = document.createElement('div');
  d.className = 'pct';
  if (v === null || v === undefined){ d.textContent = '—'; d.classList.add('dim'); return d; }
  d.textContent = v + '%';
  d.classList.add(v < 50 ? 'bad' : 'good');
  return d;
}

async function load(){
  const msg = document.getElementById('msg');
  msg.textContent = '加载中…';
  try {
    const incTest = document.getElementById('incTest').checked ? '&includeTest=1' : '';
    const r = await fetch('/api/analytics/report?days=' + days + incTest + '&key=' + encodeURIComponent(KEY));
    if (!r.ok) throw new Error('HTTP ' + r.status + (r.status === 403 ? '（密钥错误）' : ''));
    const d = await r.json();
    renderKpi(d);
    renderChart(d.timeseries);
    renderFunnel(d.funnel, d.conv);
    renderRetention(d.retention);
    renderTable('platforms', d.segments.platforms, '平台');
    renderTable('locales', d.segments.locales, '语言');
    renderTable('difficulty', d.quality.difficulty, '难度');
    renderTable('results', d.quality.results, '结果');
    renderTiming(d.quality);
    document.getElementById('meta').textContent =
      '最近 ' + d.days + ' 天 · 数据起点 ' + (d.kpi.since ? String(d.kpi.since).slice(0, 10) : '—') +
      ' · 更新于 ' + new Date().toLocaleString('zh-CN');
    msg.textContent = '';
  } catch (e) {
    msg.textContent = '加载失败：' + e.message;
  }
}

function renderKpi(d){
  const box = document.getElementById('kpis');
  box.textContent = '';
  box.append(
    kpi('日活用户 DAU', fmt(d.kpi.dau), '已按账号合并多设备'),
    kpi('总用户', fmt(d.kpi.users ?? d.kpi.devices), '同账号多设备只算一个'),
    kpi('总事件', fmt(d.kpi.events)),
    kpi('教程完成率', d.kpi.tutorialCompletion === null ? '—' : d.kpi.tutorialCompletion + '%',
        d.kpi.tutorialCompletion === null ? '' : '看教程的人里完成的占比',
        (d.kpi.tutorialCompletion ?? 100) < 60 ? 'bad' : 'good'),
    kpi('进桌率', d.kpi.battleEntry === null ? '—' : d.kpi.battleEntry + '%',
        '点了开始对战 → 真进牌桌',
        (d.kpi.battleEntry ?? 100) < 60 ? 'bad' : 'good'),
    kpi('对局完成率', d.kpi.battleCompletion === null ? '—' : d.kpi.battleCompletion + '%',
        '进牌桌 → 打完',
        (d.kpi.battleCompletion ?? 100) < 60 ? 'bad' : 'good'),
  );
}

/** 纯 SVG 折线图：不引第三方图表库，离线可用、体积为零。 */
function renderChart(series){
  const box = document.getElementById('chart');
  box.textContent = '';
  if (!series || !series.length){ box.innerHTML = '<div class="empty">暂无数据</div>'; return; }

  const W = 900, H = 220, PADL = 44, PADR = 12, PADT = 12, PADB = 28;
  const iw = W - PADL - PADR, ih = H - PADT - PADB;
  const ns = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('viewBox', '0 0 ' + W + ' ' + H);
  svg.setAttribute('preserveAspectRatio', 'none');
  svg.style.height = '240px';

  const lines = [
    { k: 'events',      c: '#d9a441' },
    { k: 'devices',     c: '#5b8db8' },
    { k: 'battle_start',c: '#27ae60' },
    { k: 'fallback',    c: '#c0392b' },
  ];
  const max = Math.max(1, ...series.flatMap(p => lines.map(l => p[l.k] || 0)));
  const x = i => PADL + (series.length === 1 ? iw / 2 : (i / (series.length - 1)) * iw);
  const y = v => PADT + ih - (v / max) * ih;

  // 网格线 + Y 轴刻度
  for (let g = 0; g <= 4; g++){
    const gy = PADT + (ih / 4) * g;
    const ln = document.createElementNS(ns, 'line');
    ln.setAttribute('x1', PADL); ln.setAttribute('x2', W - PADR);
    ln.setAttribute('y1', gy);   ln.setAttribute('y2', gy);
    ln.setAttribute('stroke', '#2a2218'); ln.setAttribute('stroke-width', '1');
    svg.appendChild(ln);
    const tx = document.createElementNS(ns, 'text');
    tx.setAttribute('x', PADL - 8); tx.setAttribute('y', gy + 4);
    tx.setAttribute('text-anchor', 'end'); tx.setAttribute('fill', '#9c8f7a');
    tx.setAttribute('font-size', '10');
    tx.textContent = Math.round(max - (max / 4) * g);
    svg.appendChild(tx);
  }

  // X 轴日期（点多时抽稀，避免糊成一片）
  const step = Math.ceil(series.length / 8);
  series.forEach((p, i) => {
    if (i % step) return;
    const tx = document.createElementNS(ns, 'text');
    tx.setAttribute('x', x(i)); tx.setAttribute('y', H - 8);
    tx.setAttribute('text-anchor', 'middle'); tx.setAttribute('fill', '#9c8f7a');
    tx.setAttribute('font-size', '10');
    tx.textContent = String(p.day).slice(5);
    svg.appendChild(tx);
  });

  for (const l of lines){
    const pts = series.map((p, i) => x(i) + ',' + y(p[l.k] || 0)).join(' ');
    const pl = document.createElementNS(ns, 'polyline');
    pl.setAttribute('points', pts);
    pl.setAttribute('fill', 'none');
    pl.setAttribute('stroke', l.c);
    pl.setAttribute('stroke-width', '2');
    pl.setAttribute('stroke-linejoin', 'round');
    svg.appendChild(pl);
    // 单点时画个圆，否则线看不见
    if (series.length === 1){
      const c = document.createElementNS(ns, 'circle');
      c.setAttribute('cx', x(0)); c.setAttribute('cy', y(series[0][l.k] || 0));
      c.setAttribute('r', '4'); c.setAttribute('fill', l.c);
      svg.appendChild(c);
    }
  }
  box.appendChild(svg);
}

function renderFunnel(list, conv){
  const map = new Map(list.map(e => [e.name, e]));
  const max = Math.max(1, ...list.map(e => e.devices));
  const box = document.getElementById('funnel');
  box.textContent = '';
  let any = false;
  for (const name of FUNNEL_ORDER){
    const e = map.get(name);
    if (!e || (!e.count && !e.devices)) continue;
    any = true;
    const row = document.createElement('div'); row.className = 'row';
    const n = document.createElement('div'); n.className = 'name'; n.textContent = name;
    const track = document.createElement('div'); track.className = 'track';
    const fill = document.createElement('div'); fill.className = 'fill';
    fill.style.width = (e.devices / max * 100) + '%';
    track.appendChild(fill);
    const c = document.createElement('div'); c.className = 'num dim'; c.textContent = fmt(e.count);
    const dv = document.createElement('div'); dv.className = 'num'; dv.textContent = fmt(e.devices);
    row.append(n, track, c, dv, pctCell(conv[name]));
    box.appendChild(row);
  }
  if (!any) box.innerHTML = '<div class="empty">暂无数据</div>';
}

function renderRetention(rows){
  const t = document.getElementById('retention');
  t.textContent = '';
  const cols = [['分组日期',''],['新增用户','n'],['D0','n'],['D1','n'],['D3','n'],['D7','n']];
  const thead = document.createElement('thead'); const hr = document.createElement('tr');
  for (const [txt, cls] of cols){ const th = document.createElement('th'); th.textContent = txt; if (cls) th.className = cls; hr.appendChild(th); }
  thead.appendChild(hr); t.appendChild(thead);
  const tb = document.createElement('tbody');
  if (!rows || !rows.length){
    const tr = document.createElement('tr'); const td = document.createElement('td');
    td.colSpan = cols.length; td.className = 'dim'; td.textContent = '暂无足够数据（需要至少 2 天）';
    tr.appendChild(td); tb.appendChild(tr);
  } else {
    for (const r of rows){
      const tr = document.createElement('tr');
      const c0 = document.createElement('td'); c0.textContent = r.cohort;
      const c1 = document.createElement('td'); c1.className = 'n'; c1.textContent = fmt(r.size);
      tr.append(c0, c1);
      for (const k of ['d0','d1','d3','d7']){
        const td = document.createElement('td'); td.className = 'n';
        const v = r[k];
        if (v === null || v === undefined) { td.textContent = '—'; td.classList.add('dim'); }
        else {
          const p = r.size ? Math.round(v / r.size * 100) : 0;
          td.textContent = v + ' (' + p + '%)';
          if (k !== 'd0') td.classList.add(p < 20 ? 'bad' : 'good');
        }
        tr.appendChild(td);
      }
      tb.appendChild(tr);
    }
  }
  t.appendChild(tb);
}

function renderTable(id, rows, label){
  const t = document.getElementById(id);
  t.textContent = '';
  const thead = document.createElement('thead'); const hr = document.createElement('tr');
  for (const [txt, cls] of [[label,''],['次数','n'],['用户','n']]){
    const th = document.createElement('th'); th.textContent = txt; if (cls) th.className = cls; hr.appendChild(th);
  }
  thead.appendChild(hr); t.appendChild(thead);
  const tb = document.createElement('tbody');
  if (!rows || !rows.length){
    const tr = document.createElement('tr'); const td = document.createElement('td');
    td.colSpan = 3; td.className = 'dim'; td.textContent = '暂无数据';
    tr.appendChild(td); tb.appendChild(tr);
  } else {
    for (const r of rows){
      const tr = document.createElement('tr');
      const a = document.createElement('td'); a.textContent = String(r.key || 'unknown');
      const b = document.createElement('td'); b.className = 'n'; b.textContent = fmt(r.count);
      const c = document.createElement('td'); c.className = 'n';
      if (r.devices === undefined) { c.textContent = '—'; c.classList.add('dim'); }
      else c.textContent = fmt(r.devices);
      tr.append(a, b, c); tb.appendChild(tr);
    }
  }
  t.appendChild(tb);
}

function renderTiming(q){
  const t = document.getElementById('timing');
  t.textContent = '';
  const thead = document.createElement('thead'); const hr = document.createElement('tr');
  for (const txt of ['指标','样本','P50','P90']){
    const th = document.createElement('th'); th.textContent = txt;
    if (txt !== '指标') th.className = 'n';
    hr.appendChild(th);
  }
  thead.appendChild(hr); t.appendChild(thead);
  const tb = document.createElement('tbody');
  const rows = [
    ['对局时长', q.durations.samples, q.durations.p50, q.durations.p90, 'ms'],
    ['匹配等待', q.matchWait.samples, q.matchWait.p50, q.matchWait.p90, 'ms'],
  ];
  for (const [label, samples, p50, p90, unit] of rows){
    const tr = document.createElement('tr');
    const a = document.createElement('td'); a.textContent = label;
    const b = document.createElement('td'); b.className = 'n'; b.textContent = fmt(samples);
    const fmtMs = v => (v === null || v === undefined) ? '—'
      : (v >= 1000 ? (v / 1000).toFixed(1) + 's' : v + unit);
    const c = document.createElement('td'); c.className = 'n'; c.textContent = fmtMs(p50);
    const d = document.createElement('td'); d.className = 'n'; d.textContent = fmtMs(p90);
    tr.append(a,b,c,d); tb.appendChild(tr);
  }
  t.appendChild(tb);
}

load();
setInterval(load, 60000);
</script>
</body>
</html>`;

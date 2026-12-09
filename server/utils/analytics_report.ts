/**
 * 埋点 BI 报表：把所有指标一次性算好返回，前端只负责画。
 *
 * 为什么合成一个接口而不是多个：后台只有自己人看，页面一打开就要看全貌；
 * 拆成 6 个接口会让首屏出 6 次往返，弱网下明显卡。这里一次查完。
 *
 * 每个查询都独立 try/catch：某个指标算挂了（例如当天还没有 params），
 * 其余指标仍然要能显示，不能整页白屏。
 */
import { prisma } from './database';

/** 漏斗顺序（与客户端 Ev 定义保持一致） */
const FUNNEL_ORDER = [
  'web_load', 'web_stuck', 'app_boot', 'home_ready',
  'tutorial_show', 'tutorial_done',
  'battle_start', 'battle_begin', 'battle_end',
  'match_start', 'match_found', 'match_fallback_ai', 'match_cancel',
  'day_return', 'l10n_miss',
];

/** 相邻步骤：用于算「上一步 → 这一步」的转化率 */
const STEPS: [string, string][] = [
  ['app_boot', 'home_ready'],
  ['home_ready', 'tutorial_show'],
  ['tutorial_show', 'tutorial_done'],
  ['tutorial_done', 'battle_start'],
  ['battle_start', 'battle_begin'],
  ['battle_begin', 'battle_end'],
];

async function safe<T>(label: string, fn: () => Promise<T>, fallback: T): Promise<T> {
  try {
    return await fn();
  } catch (e: any) {
    console.error(`[analytics] ${label} 查询失败:`, e?.message || e);
    return fallback;
  }
}

export async function buildReport(rawDays: number) {
  const days = Math.min(Math.max(rawDays || 7, 1), 365);
  const win = `${days} days`;

  // ── 1) 总览 ────────────────────────────────────────────────
  const kpiRows = await safe<any[]>('kpi', () => prisma.$queryRaw`
    SELECT COUNT(*)::int                              AS events,
           COUNT(DISTINCT client_id)::int             AS devices,
           COUNT(DISTINCT client_id)
             FILTER (WHERE created_at::date = CURRENT_DATE)::int AS dau,
           MIN(created_at)::date                      AS since
    FROM analytics_events
    WHERE created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'`, []);
  const k0 = kpiRows[0] || {};

  // ── 2) 按天趋势 ────────────────────────────────────────────
  // 用 FILTER 一次性 PIVOT，避免 8 个独立查询
  const timeseries = await safe<any[]>('timeseries', () => prisma.$queryRaw`
    SELECT TO_CHAR(created_at::date, 'YYYY-MM-DD') AS day,
           COUNT(*)::int                          AS events,
           COUNT(DISTINCT client_id)::int         AS devices,
           COUNT(*) FILTER (WHERE name = 'app_boot')::int          AS new_devices,
           COUNT(*) FILTER (WHERE name = 'home_ready')::int        AS home_ready,
           COUNT(*) FILTER (WHERE name = 'battle_start')::int      AS battle_start,
           COUNT(*) FILTER (WHERE name = 'battle_begin')::int      AS battle_begin,
           COUNT(*) FILTER (WHERE name = 'battle_end')::int        AS battle_end,
           COUNT(*) FILTER (WHERE name = 'match_fallback_ai')::int AS fallback,
           COUNT(*) FILTER (WHERE name = 'l10n_miss')::int         AS l10n_miss
    FROM analytics_events
    WHERE created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'
    GROUP BY 1 ORDER BY 1`, []);

  // ── 3) 漏斗（次数 + 独立设备）────────────────────────────────
  const funnelRows = await safe<any[]>('funnel', () => prisma.$queryRaw`
    SELECT name,
           COUNT(*)::int                    AS count,
           COUNT(DISTINCT client_id)::int   AS devices,
           MAX(created_at)                  AS last_at
    FROM analytics_events
    WHERE created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'
    GROUP BY name`, []);
  const byName = new Map(funnelRows.map((r: any) => [r.name, r]));
  const funnel = FUNNEL_ORDER.map((name) => {
    const r: any = byName.get(name);
    const devices = r?.devices ?? 0;
    return { name, count: r?.count ?? 0, devices, last_at: r?.last_at ?? null };
  });
  // 转化率挂在「后一步」上，用独立设备算（次数会因重复触发而不单调）
  const conv: Record<string, number> = {};
  for (const [a, b] of STEPS) {
    const va = (byName.get(a) as any)?.devices ?? 0;
    const vb = (byName.get(b) as any)?.devices ?? 0;
    if (va > 0) conv[b] = Math.min(100, Math.round((vb / va) * 100));
  }

  // ── 4) 留存（按首次出现日做 cohort）─────────────────────────
  // 只取最近 14 个 cohort，且活跃窗口 30 天，避免全表扫。
  const retention = await safe<any[]>('retention', () => prisma.$queryRaw`
    WITH first_seen AS (
      SELECT client_id, MIN(created_at::date) AS cohort
      FROM analytics_events
      WHERE client_id IS NOT NULL
        AND client_id NOT LIKE 't-%'
      GROUP BY client_id
    ),
    activity AS (
      SELECT DISTINCT client_id, created_at::date AS day
      FROM analytics_events
      WHERE client_id IS NOT NULL
        AND client_id NOT LIKE 't-%'
        AND created_at > NOW() - INTERVAL '45 days'
    )
    SELECT TO_CHAR(f.cohort, 'YYYY-MM-DD') AS cohort,
           COUNT(DISTINCT f.client_id)::int AS size,
           COUNT(DISTINCT a.client_id) FILTER (WHERE a.day - f.cohort = 0)::int AS d0,
           COUNT(DISTINCT a.client_id) FILTER (WHERE a.day - f.cohort = 1)::int AS d1,
           COUNT(DISTINCT a.client_id) FILTER (WHERE a.day - f.cohort = 3)::int AS d3,
           COUNT(DISTINCT a.client_id) FILTER (WHERE a.day - f.cohort = 7)::int AS d7
    FROM first_seen f
    JOIN activity a ON a.client_id = f.client_id
    WHERE f.cohort > CURRENT_DATE - INTERVAL '14 days'
    GROUP BY f.cohort
    ORDER BY f.cohort DESC`, []);

  // ── 5) 分段 ────────────────────────────────────────────────
  const platforms = await safe<any[]>('platforms', () => prisma.$queryRaw`
    SELECT COALESCE(platform, 'unknown') AS key,
           COUNT(*)::int                  AS count,
           COUNT(DISTINCT client_id)::int AS devices
    FROM analytics_events
    WHERE created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'
    GROUP BY platform ORDER BY count DESC`, []);

  const locales = await safe<any[]>('locales', () => prisma.$queryRaw`
    SELECT COALESCE(locale, 'unknown') AS key,
           COUNT(*)::int                  AS count,
           COUNT(DISTINCT client_id)::int AS devices
    FROM analytics_events
    WHERE created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'
    GROUP BY locale ORDER BY count DESC`, []);

  // ── 6) 对局质量（来自 params）────────────────────────────────
  // 难度分布：判断「自适应 AI」有没有真的按新手发简单难度
  const difficulty = await safe<any[]>('difficulty', () => prisma.$queryRaw`
    SELECT COALESCE(params->>'difficulty', 'unknown') AS key,
           COUNT(*)::int AS count
    FROM analytics_events
    WHERE name = 'battle_begin'
      AND created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'
    GROUP BY 1 ORDER BY count DESC`, []);

  // 对局结果分布：胜率是最直观的体验指标
  const results = await safe<any[]>('results', () => prisma.$queryRaw`
    SELECT COALESCE(params->>'result', 'unknown') AS key,
           COUNT(*)::int AS count
    FROM analytics_events
    WHERE name = 'battle_end'
      AND created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'
    GROUP BY 1 ORDER BY count DESC`, []);

  // 帧耗时/对局时长分布：粗看牌桌有没有明显卡顿或速崩
  const durations = await safe<any[]>('durations', () => prisma.$queryRaw`
    SELECT COUNT(*)::int AS samples,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (params->>'duration_ms')::numeric)::int AS p50,
           PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY (params->>'duration_ms')::numeric)::int AS p90
    FROM analytics_events
    WHERE name = 'battle_end'
      AND params ? 'duration_ms'
      AND created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'`, [{ samples: 0, p50: null, p90: null }]);

  // 匹配等待：match_start → 出结果 的耗时，直接反映「PK 是否有人」
  const matchWait = await safe<any[]>('match_wait', () => prisma.$queryRaw`
    SELECT COUNT(*)::int AS samples,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (params->>'wait_ms')::numeric)::int AS p50,
           PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY (params->>'wait_ms')::numeric)::int AS p90
    FROM analytics_events
    WHERE name IN ('match_found', 'match_fallback_ai', 'match_cancel')
      AND params ? 'wait_ms'
      AND created_at > NOW() - (${win})::interval
      AND client_id NOT LIKE 't-%'`, [{ samples: 0, p50: null, p90: null }]);

  return {
    days,
    generatedAt: new Date().toISOString(),
    kpi: {
      events: k0.events ?? 0,
      devices: k0.devices ?? 0,
      dau: k0.dau ?? 0,
      since: k0.since ?? null,
      // 下面几个是派生指标，直接给结论，省得看表自己算
      tutorialCompletion: conv['tutorial_done'] ?? null,
      battleEntry: conv['battle_begin'] ?? null,
      battleCompletion: conv['battle_end'] ?? null,
    },
    timeseries,
    funnel,
    conv,
    retention,
    segments: { platforms, locales },
    quality: {
      difficulty,
      results,
      durations: durations[0] || { samples: 0, p50: null, p90: null },
      matchWait: matchWait[0] || { samples: 0, p50: null, p90: null },
    },
  };
}

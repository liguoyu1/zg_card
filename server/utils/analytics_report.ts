/**
 * 埋点 BI 报表：把所有指标一次性算好返回，前端只负责画。
 *
 * 为什么合成一个接口而不是多个：后台只有自己人看，页面一打开要看全貌；
 * 拆成 6 个接口会让首屏出 6 次往返，弱网下明显卡。这里一次查完。
 *
 * ## 口径：用户 = COALESCE(该设备绑定的账号, 设备id)
 *
 * 只按 client_id 去重会把同一个人算成多个：换手机登录、清缓存、
 * 登录前先逛了一圈，都会产生新的 client_id。只按 account_id 去重又会
 * 丢掉所有未登录的流量（大部分玩家从游客开始）。
 *
 * 所以先建一张「设备 → 账号」映射：某个 client_id 只要**曾经**带着
 * account_id 上报过，它历史上的全部事件都归到那个账号名下；没有账号的
 * 仍按设备计。这样同一个人无论在哪台设备、登录前后，都只算一个用户。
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

export async function buildReport(rawDays: number, includeTest = false) {
  const days = Math.min(Math.max(rawDays || 7, 1), 365);
  const win = `${days} days`;
  // 默认排除自己自动化测试的流量（clientId 带 t- 前缀）。
  // 但排查「埋点到底通不通」时必须能看到它，否则会误以为上报坏了。
  const testFilter = includeTest ? '' : "AND e.client_id NOT LIKE 't-%'";

  // ── 0) 身份归一：设备 → 账号 ──────────────────────────────
  // 只扫最近 90 天的 account_id，避免全表 group by。
  const identityCte = `
    WITH identity AS (
      SELECT client_id, MAX(account_id) AS account_id
      FROM analytics_events
      WHERE client_id IS NOT NULL
        AND account_id IS NOT NULL
        AND created_at > NOW() - INTERVAL '90 days'
      GROUP BY client_id
    ),
    ev AS (
      SELECT e.name, e.params, e.platform, e.locale, e.client_id, e.created_at,
             COALESCE(i.account_id, e.client_id) AS uid
      FROM analytics_events e
      LEFT JOIN identity i ON i.client_id = e.client_id
      WHERE e.created_at > NOW() - ('${win}')::interval
        ${testFilter}
    )`;

  // ── 1) 总览 ────────────────────────────────────────────────
  const kpiRows = await safe<any[]>('kpi', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT COUNT(*)::int                       AS events,
           COUNT(DISTINCT uid)::int            AS users,
           COUNT(DISTINCT uid) FILTER (WHERE created_at::date = CURRENT_DATE)::int AS dau,
           MIN(created_at)::date               AS since
    FROM ev`), []);
  const k0 = kpiRows[0] || {};

  // 已登录 / 未登录用户拆分：判断是不是「全是游客」
  const guestSplit = await safe<any[]>('guest_split', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT CASE WHEN uid LIKE 'u-%' THEN 'account' ELSE 'guest' END AS key,
           COUNT(DISTINCT uid)::int AS users
    FROM ev GROUP BY 1 ORDER BY users DESC`), []);

  // ── 2) 按天趋势 ────────────────────────────────────────────
  const timeseries = await safe<any[]>('timeseries', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT TO_CHAR(created_at::date, 'YYYY-MM-DD') AS day,
           COUNT(*)::int                          AS events,
           COUNT(DISTINCT uid)::int               AS users,
           COUNT(*) FILTER (WHERE name = 'app_boot')::int          AS new_devices,
           COUNT(*) FILTER (WHERE name = 'battle_start')::int      AS battle_start,
           COUNT(*) FILTER (WHERE name = 'battle_begin')::int      AS battle_begin,
           COUNT(*) FILTER (WHERE name = 'battle_end')::int        AS battle_end,
           COUNT(*) FILTER (WHERE name = 'match_fallback_ai')::int AS fallback,
           COUNT(*) FILTER (WHERE name = 'l10n_miss')::int         AS l10n_miss
    FROM ev GROUP BY 1 ORDER BY 1`), []);

  // ── 3) 漏斗 ───────────────────────────────────────────────
  const funnelRows = await safe<any[]>('funnel', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT name,
           COUNT(*)::int          AS count,
           COUNT(DISTINCT uid)::int AS devices,
           MAX(created_at)        AS last_at
    FROM ev GROUP BY name`), []);
  const byName = new Map(funnelRows.map((r: any) => [r.name, r]));
  const funnel = FUNNEL_ORDER.map((name) => {
    const r: any = byName.get(name);
    return { name, count: r?.count ?? 0, devices: r?.devices ?? 0, last_at: r?.last_at ?? null };
  });
  // 转化率挂在「后一步」上，用归一后的用户数算
  const conv: Record<string, number> = {};
  for (const [a, b] of STEPS) {
    const va = (byName.get(a) as any)?.devices ?? 0;
    const vb = (byName.get(b) as any)?.devices ?? 0;
    if (va > 0) conv[b] = Math.min(100, Math.round((vb / va) * 100));
  }

  // ── 4) 留存（按首次出现日做 cohort）─────────────────────────
  const retention = await safe<any[]>('retention', () => prisma.$queryRawUnsafe(`
    WITH identity AS (
      SELECT client_id, MAX(account_id) AS account_id
      FROM analytics_events
      WHERE client_id IS NOT NULL AND account_id IS NOT NULL
        AND created_at > NOW() - INTERVAL '90 days'
      GROUP BY client_id
    ),
    ev AS (
      SELECT COALESCE(i.account_id, e.client_id) AS uid, e.created_at
      FROM analytics_events e
      LEFT JOIN identity i ON i.client_id = e.client_id
      WHERE e.client_id IS NOT NULL
        ${testFilter}
        AND e.created_at > NOW() - INTERVAL '45 days'
    ),
    first_seen AS (
      SELECT uid, MIN(created_at::date) AS cohort FROM ev GROUP BY uid
    ),
    activity AS (
      SELECT DISTINCT uid, created_at::date AS day FROM ev
    )
    SELECT TO_CHAR(f.cohort, 'YYYY-MM-DD') AS cohort,
           COUNT(DISTINCT f.uid)::int AS size,
           COUNT(DISTINCT a.uid) FILTER (WHERE a.day - f.cohort = 0)::int AS d0,
           COUNT(DISTINCT a.uid) FILTER (WHERE a.day - f.cohort = 1)::int AS d1,
           COUNT(DISTINCT a.uid) FILTER (WHERE a.day - f.cohort = 3)::int AS d3,
           COUNT(DISTINCT a.uid) FILTER (WHERE a.day - f.cohort = 7)::int AS d7
    FROM first_seen f
    JOIN activity a ON a.uid = f.uid
    WHERE f.cohort > CURRENT_DATE - INTERVAL '14 days'
    GROUP BY f.cohort ORDER BY f.cohort DESC`), []);

  // ── 5) 分段 ────────────────────────────────────────────────
  const platforms = await safe<any[]>('platforms', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT COALESCE(platform, 'unknown') AS key,
           COUNT(*)::int AS count,
           COUNT(DISTINCT uid)::int AS devices
    FROM ev GROUP BY platform ORDER BY count DESC`), []);

  const locales = await safe<any[]>('locales', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT COALESCE(locale, 'unknown') AS key,
           COUNT(*)::int AS count,
           COUNT(DISTINCT uid)::int AS devices
    FROM ev GROUP BY locale ORDER BY count DESC`), []);

  // ── 6) 对局质量（来自 params）────────────────────────────────
  const difficulty = await safe<any[]>('difficulty', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT COALESCE(params->>'difficulty', 'unknown') AS key, COUNT(*)::int AS count
    FROM ev WHERE name = 'battle_begin' GROUP BY 1 ORDER BY count DESC`), []);

  const results = await safe<any[]>('results', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT COALESCE(params->>'result', 'unknown') AS key, COUNT(*)::int AS count
    FROM ev WHERE name = 'battle_end' GROUP BY 1 ORDER BY count DESC`), []);

  const durations = await safe<any[]>('durations', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT COUNT(*)::int AS samples,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (params->>'duration_ms')::numeric)::int AS p50,
           PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY (params->>'duration_ms')::numeric)::int AS p90
    FROM ev WHERE name = 'battle_end' AND params ? 'duration_ms'`,
    [{ samples: 0, p50: null, p90: null }]), [{ samples: 0, p50: null, p90: null }]);

  const matchWait = await safe<any[]>('match_wait', () => prisma.$queryRawUnsafe(`
    ${identityCte}
    SELECT COUNT(*)::int AS samples,
           PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (params->>'wait_ms')::numeric)::int AS p50,
           PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY (params->>'wait_ms')::numeric)::int AS p90
    FROM ev
    WHERE name IN ('match_found', 'match_fallback_ai', 'match_cancel')
      AND params ? 'wait_ms'`,
    [{ samples: 0, p50: null, p90: null }]), [{ samples: 0, p50: null, p90: null }]);

  return {
    days,
    includeTest,
    generatedAt: new Date().toISOString(),
    kpi: {
      events: k0.events ?? 0,
      // users = 归一后的用户数（同账号多设备、登录前后都只算一个）
      devices: k0.users ?? 0,
      users: k0.users ?? 0,
      dau: k0.dau ?? 0,
      since: k0.since ?? null,
      tutorialCompletion: conv['tutorial_done'] ?? null,
      battleEntry: conv['battle_begin'] ?? null,
      battleCompletion: conv['battle_end'] ?? null,
    },
    guestSplit,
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

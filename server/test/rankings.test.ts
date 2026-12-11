// 周期榜单（/api/rankings）纯逻辑测试：不连数据库，只校验窗口与参数归一化。
//
// 口径（与 utils/database.ts:getRankings 一致）：
//   day = 近 24 小时 / week = 近 7 天 / month = 近 30 天，滚动窗口而非自然日；
//   未知 metric / period 一律回落 wins / week，避免客户端拼错参数拿到空榜。
import assert from 'node:assert/strict';
import { rankingSince, normalizeRankingQuery, RANKING_METRICS, RANKING_PERIODS } from '../utils/database.ts';

const DAY = 86400_000;
const now = Date.UTC(2026, 11, 11, 0, 0, 0);

assert.equal(RANKING_METRICS.length, 2);
assert.deepEqual([...RANKING_METRICS], ['wins', 'gold']);
assert.deepEqual([...RANKING_PERIODS], ['day', 'week', 'month']);

// 窗口长度
assert.equal(rankingSince('day', now).getTime(), now - 1 * DAY);
assert.equal(rankingSince('week', now).getTime(), now - 7 * DAY);
assert.equal(rankingSince('month', now).getTime(), now - 30 * DAY);
// 未知周期按 week 算（与 normalizeRankingQuery 的默认值一致）
assert.equal(rankingSince('century', now).getTime(), now - 7 * DAY, '未知周期必须和 normalize 的默认值一致');

// 参数归一化
assert.deepEqual(normalizeRankingQuery({ metric: 'gold', period: 'day' }), { metric: 'gold', period: 'day' });
assert.deepEqual(normalizeRankingQuery({}), { metric: 'wins', period: 'week' });
assert.deepEqual(normalizeRankingQuery({ metric: 'hacker', period: 'forever' }), { metric: 'wins', period: 'week' });
assert.deepEqual(normalizeRankingQuery({ metric: undefined, period: undefined }), { metric: 'wins', period: 'week' });

console.log('✓ 周期榜单窗口与参数归一化校验通过');

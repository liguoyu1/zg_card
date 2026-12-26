import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

// 契约测试：匹配队列/对局房间必须落 PostgreSQL（不能再是进程内数组/Map），
// 并保护支付订单惰性过期清理的接线，防止回退。
const root = path.resolve(import.meta.dirname, '..');
const db = fs.readFileSync(path.join(root, 'utils/database.ts'), 'utf8');
const api = fs.readFileSync(path.join(root, 'routes/api/[...].ts'), 'utf8');

test('匹配队列与待通知结果落库，并使用 advisory lock 串行化', () => {
  assert.match(db, /CREATE TABLE IF NOT EXISTS "matchmaking_queue"/);
  assert.match(db, /CREATE TABLE IF NOT EXISTS "pending_matches"/);
  assert.match(db, /INSERT INTO "matchmaking_queue"/);
  assert.match(db, /DELETE FROM "pending_matches"[\s\S]*RETURNING/);
  assert.match(db, /pg_advisory_xact_lock\(4815162342\)/);
  // 旧的进程内队列 push 不应再作为主路径
  assert.doesNotMatch(db, /matchQueue\.push\(entry\)/);
});

test('对局房间与动作落库，保留每房最近 200 动作', () => {
  assert.match(db, /CREATE TABLE IF NOT EXISTS "game_rooms"/);
  assert.match(db, /CREATE TABLE IF NOT EXISTS "game_room_actions"/);
  assert.match(db, /INSERT INTO "game_room_actions"/);
  assert.match(db, /ORDER BY "id" DESC LIMIT 200/);
  assert.doesNotMatch(db, /const rooms = new Map<string, GameRoom>\(\)/);
});

test('支付订单超时惰性过期：order-status / my-orders / create-token 均接线', () => {
  assert.match(db, /export async function expireStalePaymentOrders/);
  assert.match(db, /status: 'expired'/);
  assert.match(api, /expireStalePaymentOrders\(token\.playerId\)/);
  const hits = api.match(/await expireStalePaymentOrders\(token\.playerId\)/g) || [];
  assert.ok(hits.length >= 3, `expected >=3 expiry hooks, got ${hits.length}`);
  // 只清 pending，不能误伤已支付
  assert.match(db, /status: 'pending', createdAt: \{ lt: cutoff \}/);
});

test('联机 4 张表必须登记在 Prisma schema（否则 prisma db push 会在部署时 drop）', () => {
  const schema = fs.readFileSync(path.join(root, 'prisma/schema.prisma'), 'utf8');
  for (const m of ['MatchmakingQueue', 'PendingMatch', 'GameRoom', 'GameRoomAction']) {
    assert.match(schema, new RegExp(`model ${m} \\{`), `missing model ${m}`);
  }
  for (const t of ['matchmaking_queue', 'pending_matches', 'game_rooms', 'game_room_actions']) {
    assert.match(schema, new RegExp(`@@map\\("${t}"\\)`), `missing table mapping ${t}`);
  }
});

test('对局动作 seq 必须为 BIGINT（客户端传毫秒时间戳，INTEGER 会溢出丢动作）', () => {
  const schema = fs.readFileSync(path.join(root, 'prisma/schema.prisma'), 'utf8');
  const m = schema.match(/model GameRoomAction \{([\s\S]*?)\n\}/);
  assert.ok(m, 'GameRoomAction model missing');
  assert.match(m![1], /\bseq\s+BigInt\b/);
});

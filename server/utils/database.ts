import { PrismaClient } from '@prisma/client';
import type { TxnContext } from './txn_context';
import jwt from 'jsonwebtoken';
import { verifyAppleReceipt, IAP_GEM_MAP } from './apple_iap.ts';
import { randomBytes, scryptSync, timingSafeEqual } from 'node:crypto';
import { EventEmitter } from 'node:events';

/** 房间动作写入通知：HTTP 长轮询与 WebSocket 提交共用，新动作立刻唤醒挂起的 poll，不再空转 60ms 查库 */
export const actionBus = new EventEmitter();
actionBus.setMaxListeners(0);

// 环境变量
const DATABASE_URL = process.env.DATABASE_URL || 'postgresql://postgres:***@localhost:5432/warring_states';
const REDIS_URL = process.env.REDIS_URL || 'redis://localhost:6379';
const JWT_SECRET = process.env.JWT_SECRET || 'warring-states-secret-key-change-in-production';
const ELO_K_FACTOR = 32;

// ── 运营配置（环境变量可覆盖）───────────────────────────────────────────────
const NEW_USER_BONUS_DIAMONDS = Number(process.env.NEW_USER_BONUS_DIAMONDS || 100);
// 新用户活动结束时间（ISO）。缺省 = 服务启动 +30 天（"持续一个月"）。
const NEW_USER_BONUS_UNTIL = process.env.NEW_USER_BONUS_UNTIL
  ? new Date(process.env.NEW_USER_BONUS_UNTIL).getTime()
  : (Date.now() + 30 * 86400_000);
const REFERRAL_BONUS_DIAMONDS = Number(process.env.REFERRAL_BONUS_DIAMONDS || 50);
const CHECKIN_GOLD = Number(process.env.CHECKIN_GOLD || 500);
const CHECKIN_BONUS_GOLD = Number(process.env.CHECKIN_BONUS_GOLD || 2000);
const CHECKIN_BONUS_STREAK = Number(process.env.CHECKIN_BONUS_STREAK || 8);
const CHECKIN_TZ_OFFSET_H = Number(process.env.CHECKIN_TZ_OFFSET_HOURS || 8);

// Prisma 连接池配置
export const prisma = new PrismaClient({
  datasources: {
    db: { url: DATABASE_URL },
  },
  log: process.env.NODE_ENV === 'development' ? ['error', 'warn'] : ['error'],
});

/** 启动时幂等建表（PlayerSave），避免依赖外部 migration */
export async function ensurePlayerSaveTable() {
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS "player_saves" (
      "player_id" TEXT NOT NULL,
      "data" JSONB NOT NULL,
      "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
      CONSTRAINT "player_saves_pkey" PRIMARY KEY ("player_id")
    );
  `).catch(() => {});
}
ensurePlayerSaveTable();

/** 启动时幂等建表（SupportTicket），避免依赖外部 migration */
export async function ensureSupportTicketTable() {
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS "support_tickets" (
      "id" TEXT NOT NULL,
      "player_id" TEXT NOT NULL,
      "category" TEXT NOT NULL DEFAULT 'other',
      "message" TEXT NOT NULL,
      "contact" TEXT,
      "platform" TEXT,
      "data" JSONB NOT NULL,
      "status" TEXT NOT NULL DEFAULT 'open',
      "closed_at" TIMESTAMP(3),
      "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
      CONSTRAINT "support_tickets_pkey" PRIMARY KEY ("id")
    );
  `).catch(() => {});
  await prisma.$executeRawUnsafe(`
    CREATE INDEX IF NOT EXISTS "support_tickets_status_created_at_idx"
    ON "support_tickets" ("status", "created_at");
  `).catch(() => {});
}
ensureSupportTicketTable();

// Redis 客户端
let redisClient: any = null;

async function getRedisClient() {
  if (!redisClient) {
    try {
      const { createClient } = await import('redis');
      redisClient = createClient({ url: REDIS_URL });
      await redisClient.connect();
      console.log('[Redis] Connected');
    } catch (e) {
      console.log('[Redis] Not available, using memory cache');
      redisClient = { get: async () => null, set: async () => null, del: async () => {} };
    }
  }
  return redisClient;
}

// 内存缓存 (备用)
const memoryCache = new Map<string, { data: any; expire: number }>();

async function cacheGet(key: string): Promise<any | null> {
  try {
    const redis = await getRedisClient();
    const data = await redis.get(key);
    if (data) return JSON.parse(data);
  } catch {}
  // 内存缓存
  const mem = memoryCache.get(key);
  if (mem && mem.expire > Date.now()) return mem.data;
  return null;
}

async function cacheSet(key: string, data: any, ttl: number = 60) {
  try {
    const redis = await getRedisClient();
    await redis.set(key, JSON.stringify(data), { EX: ttl });
  } catch {}
  // 内存缓存
  memoryCache.set(key, { data, expire: Date.now() + ttl * 1000 });
}

async function cacheDel(key: string) {
  try {
    const redis = await getRedisClient();
    await redis.del(key);
  } catch {}
  memoryCache.delete(key);
}

// JWT
export interface TokenPayload {
  playerId: string;
  guestToken: string;
}

export function verifyToken(token: string): TokenPayload | null {
  try {
    return jwt.verify(token, JWT_SECRET) as TokenPayload;
  } catch {
    return null;
  }
}

export function createToken(payload: TokenPayload): string {
  return jwt.sign(payload, JWT_SECRET, { expiresIn: '30d' });
}

// ELO计算
export function calculateElo(winnerElo: number, loserElo: number) {
  const expectedWinner = 1 / (1 + Math.pow(10, (loserElo - winnerElo) / 400));
  const winnerNew = Math.round(winnerElo + ELO_K_FACTOR * (1 - expectedWinner));
  const loserNew = Math.round(loserElo - (winnerNew - winnerElo));
  return { winnerNew, loserNew };
}

export function calculateRank(elo: number): number {
  if (elo < 1000) return 1;
  if (elo < 1100) return 2;
  if (elo < 1200) return 3;
  if (elo < 1300) return 4;
  if (elo < 1400) return 5;
  if (elo < 1500) return 6;
  if (elo < 1600) return 7;
  if (elo < 1700) return 8;
  if (elo < 1800) return 9;
  if (elo < 1900) return 10;
  if (elo < 2000) return 11;
  if (elo < 2100) return 12;
  if (elo < 2200) return 13;
  if (elo < 2300) return 14;
  if (elo < 2400) return 15;
  if (elo < 2500) return 16;
  if (elo < 2600) return 17;
  if (elo < 2700) return 18;
  if (elo < 2800) return 19;
  return 20;
}

export function getRankName(rank: number): string {
  const names = ['', '青铜一', '青铜二', '青铜三', '白银一', '白银二', '白银三', '黄金一', '黄金二', '黄金三', '钻石一', '钻石二', '钻石三', '大师一', '大师二', '大师三', '宗师一', '宗师二', '宗师三', '传奇', '王者'];
  return names[rank] || '青铜一';
}

// 匹配队列 (Redis)
async function getMatchQueueRedis() {
  const redis = await getRedisClient();
  return redis;
}

// 内存匹配队列 (备用)
const matchQueue: Array<{ odID: string; odName: string; odHeroId: string; rating: number }> = [];

// 待通知的匹配结果（双方轮询时都能拿到）
const pendingMatches = new Map<string, { opponent: any; roomId: string }>();

// ─── 密码工具 ───
function hashPassword(password: string): string {
  const salt = randomBytes(16).toString('hex');
  const derivedKey = scryptSync(password, salt, 64).toString('hex');
  return `${salt}:${derivedKey}`;
}

function verifyPassword(password: string, hash: string): boolean {
  const [salt, key] = hash.split(':');
  const derivedKey = scryptSync(password, salt, 64).toString('hex');
  return key.length === derivedKey.length && timingSafeEqual(Buffer.from(key), Buffer.from(derivedKey));
}

export async function guestLogin(name: string) {
  const guestToken = crypto.randomUUID();
  const player = await prisma.player.create({
    data: {
      guestToken,
      name: name || `玩家${Math.floor(Math.random() * 9999)}`,
    },
  });
  await prisma.collection.create({ data: { playerId: player.id, cards: [] } });
  const token = createToken({ playerId: player.id, guestToken });
  return { token, player: { id: player.id, name: player.name, rank: player.rank } };
}

/** 设备登录：同一设备幂等返回同一账号（guestToken = dev_<deviceId>），
 *  用于 iOS 匿名购买（Apple 5.1.1(v)：IAP 不得要求注册个人信息的账号）。 */
export async function deviceLogin(deviceId: string) {
  const guestToken = `dev_${deviceId}`;
  const existing = await prisma.player.findUnique({ where: { guestToken } });
  if (existing) {
    const token = createToken({ playerId: existing.id, guestToken });
    return { token, player: { id: existing.id, name: existing.name, rank: existing.rank } };
  }
  const player = await prisma.player.create({
    data: { guestToken, name: `玩家${deviceId.slice(0, 4)}` },
  });
  await prisma.collection.create({ data: { playerId: player.id, cards: [] } });
  const token = createToken({ playerId: player.id, guestToken });
  return { token, player: { id: player.id, name: player.name, rank: player.rank } };
}

/** 删除账号：彻底删除 Player 及其全部关联数据（存档/卡组/流水/工单由外键级联，
 *  Collection/Leaderboard 无外键需手动删）。成功后该 token 立即失效。 */
export async function deleteAccount(playerId: string) {
  try {
    const player = await prisma.player.findUnique({ where: { id: playerId } });
    if (!player) return { error: '账号不存在' };
    await prisma.$transaction([
      prisma.collection.deleteMany({ where: { playerId } }),
      prisma.leaderboard.deleteMany({ where: { playerId } }),
      prisma.player.delete({ where: { id: playerId } }), // 其余关联表级联删除
    ]);
    return { success: true };
  } catch (e: any) {
    return { error: e.message || '删除账号失败' };
  }
}

export async function register(email: string, password: string, name: string, referrerId?: string, migrateToken?: string) {
  const existing = await prisma.player.findUnique({ where: { email } });
  if (existing) return { error: '邮箱已注册' };
  // 匿名会话升级（Apple 5.1.1(v)）：设备/游客账号绑定邮箱密码，原 Player 保留，
  // 已购钻石与进度自然延续；playerId 不变，客户端本地存档无需迁移。
  if (migrateToken) {
    const payload = verifyToken(migrateToken);
    if (payload) {
      const anon = await prisma.player.findUnique({ where: { id: payload.playerId } });
      if (anon && !anon.email) {
        const passwordHash = hashPassword(password);
        const referrer = referrerId && referrerId !== anon.id
            ? await prisma.player.findUnique({ where: { id: referrerId } })
            : null;
        // 邀请人必须是注册用户（且不能是自己），否则不绑定也不发奖励
        const validReferrer = referrer && referrer.email ? referrer : null;
        await prisma.player.update({
          where: { id: anon.id },
          data: {
            email, passwordHash,
            name: name || email.split('@')[0],
            ...(validReferrer ? { referrerId: validReferrer.id } : {}),
          },
        });
        if (validReferrer) {
          await addGems(validReferrer.id, REFERRAL_BONUS_DIAMONDS, `邀请新用户奖励`).catch(() => {});
          await addGems(anon.id, REFERRAL_BONUS_DIAMONDS, `受邀注册奖励`).catch(() => {});
        }
        const updated = await prisma.player.findUnique({ where: { id: anon.id } });
        const token = createToken({ playerId: anon.id, guestToken: anon.guestToken });
        return {
          token,
          player: {
            id: anon.id, name: anon.name, rank: anon.rank, email,
            gems: updated?.gems ?? 0, gold: updated?.gold ?? 0,
          },
        };
      }
    }
  }
  const guestToken = crypto.randomUUID();
  const passwordHash = hashPassword(password);
  // 邀请人必须是注册用户（有邮箱）且不能是自己
  let referrer = null;
  if (referrerId) {
    referrer = await prisma.player.findUnique({ where: { id: referrerId } });
    if (referrer && !referrer.email) referrer = null; // 必须注册用户
  }
  const player = await prisma.player.create({
    data: {
      guestToken, email, passwordHash,
      name: name || email.split('@')[0],
      referrerId: referrer?.id ?? null,
    },
  });
  await prisma.collection.create({ data: { playerId: player.id, cards: [] } });
  // 新用户活动期间赠送钻石（失败不阻止注册）
  if (Date.now() < NEW_USER_BONUS_UNTIL) {
    await addGems(player.id, NEW_USER_BONUS_DIAMONDS, '新用户注册奖励').catch(() => {});
  }
  // 邀请奖励：邀请人与被邀请的新用户各得钻石（与公告"各得50钻石"一致）
  if (referrer) {
    await addGems(referrer.id, REFERRAL_BONUS_DIAMONDS, `邀请新用户奖励`).catch(() => {});
    await addGems(player.id, REFERRAL_BONUS_DIAMONDS, '受邀注册奖励').catch(() => {});
  }
  // 重新读取最新余额（含赠钻）
  const updated = await prisma.player.findUnique({ where: { id: player.id } });
  const token = createToken({ playerId: player.id, guestToken });
  return {
    token,
    player: {
      id: player.id, name: player.name, rank: player.rank, email: player.email,
      gems: updated?.gems ?? 0, gold: updated?.gold ?? 100,
    },
  };
}

export async function login(email: string, password: string) {
  const player = await prisma.player.findUnique({ where: { email } });
  if (!player || !player.passwordHash) return { error: '邮箱或密码错误' };
  if (!verifyPassword(password, player.passwordHash)) return { error: '邮箱或密码错误' };
  const token = createToken({ playerId: player.id, guestToken: player.guestToken });
  return { token, player: { id: player.id, name: player.name, rank: player.rank, email: player.email } };
}

// ─── Xsolla / 第三方平台账号登录 ───
// 邮箱存在 → 合并（沿用历史 id，更新平台绑定）；xsollaSub 命中 → 复用；否则创建新账号。
export async function platformLogin(input: {
  platform: string;          // 平台标识：'xsolla' / 其它
  platformUserId: string;    // 平台用户 ID（Xsolla sub 等）
  email?: string | null;
  name?: string | null;
}) {
  const { platform, platformUserId, email, name } = input;
  const field = platform === 'xsolla' ? 'xsollaSub' : 'guestToken'; // 扩展平台时在 schema 加列
  let player: any = null;

  // 1) 邮箱优先合并（邮箱是用户体系去重键）
  if (email) {
    player = await prisma.player.findUnique({ where: { email } });
  }
  // 2) 平台 ID 命中（用户改邮箱后仍能识别）
  if (!player && platformUserId) {
    player = await prisma.player.findUnique({ where: { [field]: platformUserId } as any });
  }
  if (player) {
    // 合并：补齐邮箱（如原为游客）、更新昵称（游客未改名时）、绑定平台 ID
    const data: any = {};
    if (email && !player.email) data.email = email;
    if (name && (!player.name || player.name.startsWith('玩家') || player.name === '无名氏')) data.name = name;
    if (field === 'xsollaSub' && !player.xsollaSub) data.xsollaSub = platformUserId;
    if (Object.keys(data).length) {
      await prisma.player.update({ where: { id: player.id }, data });
      player = { ...player, ...data };
    }
    const token = createToken({ playerId: player.id, guestToken: player.guestToken });
    return {
      token,
      merged: true,
      player: { id: player.id, name: player.name, rank: player.rank, email: player.email },
    };
  }

  // 3) 全新账号
  const guestToken = crypto.randomUUID();
  const created = await prisma.player.create({
    data: {
      guestToken,
      email: email || null,
      name: name || `玩家${Math.floor(Math.random() * 9999)}`,
      ...(field === 'xsollaSub' ? { xsollaSub: platformUserId } : {}),
    },
  });
  await prisma.collection.create({ data: { playerId: created.id, cards: [] } });
  if (Date.now() < NEW_USER_BONUS_UNTIL) {
    await addGems(created.id, NEW_USER_BONUS_DIAMONDS, '新用户注册奖励').catch(() => {});
  }
  const token = createToken({ playerId: created.id, guestToken });
  return {
    token,
    merged: false,
    player: { id: created.id, name: created.name, rank: created.rank, email: created.email },
  };
}

export async function getPlayerProfile(playerId: string) {
  const cacheKey = `player:${playerId}`;
  const cached = await cacheGet(cacheKey);
  if (cached) return cached;
  
  // 显式 select，绝不返回 passwordHash / guestToken / xsollaSub。
  // 这几个字段一旦出去就是账号被接管：passwordHash 可离线爆破，
  // guestToken 直接就是免登录凭证。
  const profile = await prisma.player.findUnique({
    where: { id: playerId },
    select: {
      id: true, name: true, avatar: true, rank: true, elo: true,
      wins: true, losses: true, gems: true, gold: true,
      balanceVersion: true, sandboxPayment: true,
      createdAt: true, updatedAt: true,
      decks: true, quests: true,
    },
  });
  
  // 同时给两套字段名：Flutter 线上客户端读的是 odID/odName/rating/
  // totalMatches/winCount/winRate（online_game_service.dart:239-247），
  // 只返回 id/name/elo/wins/losses 会让它拿到全默认值（空名字、段位恒 bronze）。
  // 加别名不动安全面：仍是显式白名单，没有 passwordHash / guestToken。
  const out = profile
    ? {
        ...profile,
        odID: profile.id,
        odName: profile.name,
        rating: profile.elo,
        totalMatches: profile.wins + profile.losses,
        winCount: profile.wins,
        winRate:
          profile.wins + profile.losses > 0
            ? Number((profile.wins / (profile.wins + profile.losses)).toFixed(4))
            : 0,
      }
    : profile;
  if (out) await cacheSet(cacheKey, out, 300);
  return out;
}

/** 设置账号的支付环境（沙盒/生产）。测试账号打开沙盒后付款不扣真钱，
 *  但 webhook 照常回调、钻石照常到账，方便反复验证购买链路。
 *  必须清掉 getPlayerProfile 的缓存，否则改完要等 5 分钟才生效。 */
export async function setPlayerSandboxPayment(email: string, enabled: boolean) {
  const target = await prisma.player.findUnique({ where: { email } });
  if (!target) return null;
  const updated = await prisma.player.update({
    where: { id: target.id },
    data: { sandboxPayment: enabled },
  });
  await cacheDel(`player:${target.id}`);
  return { id: updated.id, email: updated.email, sandboxPayment: updated.sandboxPayment };
}

export async function updatePlayerStats(
  playerId: string,
  won: boolean,
  opponentRating?: number,
  matchId?: string,
): Promise<any> {
  const player = await prisma.player.findUnique({ where: { id: playerId } });
  if (!player) return null;

  // 【F4 / 权威化】带 matchId 时只认服务端 record_match 已落库的终局：
  // 客户端不能再拿本地 won 布尔裸刷 ELO。一条 matchId 只能结算一次（幂等）。
  // 不带 matchId 是线上 Flutter 的旧路径，保留兼容但记 anomaly 便于审计。
  const mid = String(matchId || '').trim().slice(0, 64);
  if (mid) {
    const extId = `elo_apply:${mid}`;
    if (await prisma.transaction.findFirst({ where: { externalId: extId } })) {
      return { ...player, alreadyProcessed: true };
    }
    const match = await prisma.match.findFirst({ where: { id: mid, playerId } });
    if (!match) return { error: 'match not found', rejected: true };
    // 服务端判定胜负，不信客户端的 won
    won = match.winnerId === playerId;
    await prisma.transaction.create({
      data: {
        playerId, type: 'elo_apply', currency: 'gem', amount: 0,
        balanceBefore: player.gems, balanceAfter: player.gems,
        gemsAfter: player.gems, goldAfter: player.gold,
        sku: mid, externalId: extId,
        detail: `ELO 结算 match=${mid} won=${won}`, platform: 'web',
      },
    }).catch(() => {});
  }

  let newElo = player.elo;
  if (opponentRating) {
    const { winnerNew } = calculateElo(won ? player.elo : opponentRating, won ? opponentRating : player.elo);
    newElo = winnerNew;
  }

  const updated = await prisma.player.update({
    where: { id: playerId },
    data: {
      wins: player.wins + (won ? 1 : 0),
      losses: player.losses + (won ? 0 : 1),
      elo: newElo,
      rank: calculateRank(newElo)
    },
  });

  await cacheDel(`player:${playerId}`);
  await cacheDel('leaderboard:top100');
  return updated;
}

/**
 * 记录一局对战。
 *
 * matches 表一直在 schema 里但从来没人写过 —— 玩家打了几百局，服务端一条
 * 记录都没有：客服收到「我明明赢了」查不到任何依据，成就/战绩也没法在
 * 换设备后恢复。
 *
 * 只接收「这局发生了什么」的事实（胜负、英雄、伤害、时长、奖励），
 * **绝不在这里改余额** —— 金币只能走 addGold 幂等通道（客户端 pending 队列），
 * ELO 走 updatePlayerStats（服务端按 matchId 校验），各管各的。
 * 以前这里用「客户端上报的 rewardGold」直接写一条 earn_gold 流水，
 * 与 pending 队列一起构成同一笔钱两条路径入账，污染周期榜单并可能双发。
 */
export async function recordMatch(
  odID: string,
  data: {
    won?: boolean; draw?: boolean; heroId?: string; opponentId?: string;
    damage?: number; turns?: number; duration?: number; boss?: boolean;
    mode?: string; rewardGold?: number; rewardCard?: string;
    eloBefore?: number; eloAfter?: number;
    heroClass?: string; opponentHero?: string; goldEarned?: number; isPk?: boolean;
    matchId?: string;
  },
) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };

    // 【SEC-10】按客户端 match_id 幂等收终局：断线重连/双设备重复上报同一局，
    // 绝不能记两局，更不能把同一笔奖励记两遍。matchId 为空（离线 AI 局）才新建。
    const clientMatchId = String(data.matchId || '').trim().slice(0, 64);
    if (clientMatchId) {
      const extId = `match:${clientMatchId}`;
      const dup = await prisma.transaction.findFirst({ where: { externalId: extId } });
      if (dup) {
        const existing = await prisma.match.findFirst({
          where: { playerId: odID, mode: String(data.mode || 'ai').slice(0, 24) },
          orderBy: { createdAt: 'desc' },
        });
        return { success: true, alreadyProcessed: true, matchId: existing?.id || '',
          won: Boolean(data.won), draw: Boolean(data.draw), mode: String(data.mode || 'ai') };
      }
    }

    const won = Boolean(data.won);
    const draw = Boolean(data.draw);
    const gameMode = String(data.mode || (data.boss ? 'boss' : 'ai')).slice(0, 24);
    const row = await prisma.match.create({
      data: {
        playerId: odID,
        opponentId: String(data.opponentId || (gameMode === 'ai' ? 'AI' : '')).slice(0, 64) || 'AI',
        winnerId: draw ? '' : (won ? odID : (data.opponentId ? String(data.opponentId) : 'AI')),
        playerDeck: [],
        opponentDeck: [],
        turns: Math.max(0, Math.floor(Number(data.turns) || 0)),
        duration: Math.max(0, Math.floor(Number(data.duration) || 0)),
        isRanked: gameMode === 'ranked' || gameMode === 'online',
        heroId: data.heroId ? String(data.heroId).slice(0, 16) : null,
        damage: data.damage != null ? Math.max(0, Math.floor(Number(data.damage) || 0)) : null,
        mode: gameMode,
        heroClass: data.heroClass ? String(data.heroClass).slice(0, 24) : null,
        opponentHero: data.opponentHero ? String(data.opponentHero).slice(0, 16) : null,
        goldEarned: data.goldEarned != null ? Math.max(0, Math.floor(Number(data.goldEarned) || 0)) : null,
        isPk: Boolean(data.isPk),
      },
    });
    // 【F2/F4】对局奖励金币一律走 addGold 幂等通道（客户端 pending 队列），
    // 这里只写一条 amount=0 的 match_record 幂等标记流水，不再碰余额、
    // 也不再写 earn_gold —— 杜绝同一笔钱双路径入账污染周期榜单。
    await prisma.transaction.create({
      data: {
        playerId: odID, type: 'match_record', currency: 'gold', amount: 0,
        balanceBefore: player.gold, balanceAfter: player.gold,
        gemsAfter: player.gems, goldAfter: player.gold,
        sku: clientMatchId || undefined,
        externalId: clientMatchId ? `match:${clientMatchId}` : null,
        detail: `对局记录 ${won ? '胜' : (draw ? '平' : '负')}`
          + (data.heroId ? ` hero=${data.heroId}` : '')
          + (data.rewardCard ? ` card=${data.rewardCard}` : '')
          + ` match=${row.id}`,
        platform: 'web',
      },
    }).catch(() => {});
    return {
      success: true, matchId: row.id,
      won, draw, mode: gameMode,
      wins: player.wins, losses: player.losses,
    };
  } catch (e: any) {
    return { error: e.message || 'record match failed' };
  }
}

/** 最近对局，新在前。换设备后客户端用它恢复历史。 */
export async function listMatches(odID: string, limit: number = 20) {
  try {
    const rows = await prisma.match.findMany({
      where: { playerId: odID },
      orderBy: { createdAt: 'desc' },
      take: Math.min(100, Math.max(1, Math.floor(Number(limit) || 20))),
      select: {
        id: true, opponentId: true, winnerId: true,
        turns: true, duration: true, isRanked: true, createdAt: true,
        heroId: true, heroClass: true, damage: true, mode: true,
        opponentHero: true, goldEarned: true, isPk: true,
      },
    });
    return {
      matches: rows.map((m) => ({
        id: m.id,
        won: m.winnerId === odID,
        draw: m.winnerId === '',
        opponent: m.opponentId,
        turns: m.turns,
        duration: m.duration,
        ranked: m.isRanked,
        heroId: m.heroId, heroClass: m.heroClass, damage: m.damage, mode: m.mode,
        opponentHero: m.opponentHero, goldEarned: m.goldEarned, isPk: m.isPk,
        at: m.createdAt,
      })),
    };
  } catch (e: any) {
    return { error: e.message || 'list matches failed' };
  }
}

export async function getLeaderboard(limit: number = 100) {
  const cacheKey = `leaderboard:${limit}`;
  const cached = await cacheGet(cacheKey);
  if (cached) return cached;
  
  const leaderboard = await prisma.player.findMany({ 
    orderBy: { elo: 'desc' }, 
    take: limit, 
    select: { id: true, name: true, elo: true, wins: true, rank: true } 
  });
  
  await cacheSet(cacheKey, leaderboard, 60);
  return leaderboard;
}

export async function getPlayerRank(playerId: string) {
  const cacheKey = `rank:${playerId}`;
  const cached = await cacheGet(cacheKey);
  if (cached !== null) return cached;
  
  const player = await prisma.player.findUnique({ where: { id: playerId } });
  if (!player) return null;
  
  const rank = await prisma.player.count({ where: { elo: { gt: player.elo } } }) + 1;
  await cacheSet(cacheKey, rank, 300);
  return rank;
}

// ── 周期榜单（/api/rankings）────────────────────────────────────────────
// 与 /api/leaderboard（ELO 总榜）并存：这里按「周期 × 维度」聚合，
// 供客户端「日/周/月 + 胜场/金币」两个切换使用。
export const RANKING_METRICS = ['wins', 'gold'] as const;
export const RANKING_PERIODS = ['day', 'week', 'month'] as const;
export type RankingMetric = (typeof RANKING_METRICS)[number];
export type RankingPeriod = (typeof RANKING_PERIODS)[number];

/** 周期 → 滚动窗口（day=24h / week=7d / month=30d），不按自然日切，免得时区扯皮 */
export function rankingSince(period: string, now: number = Date.now()): Date {
  const days = period === 'day' ? 1 : period === 'month' ? 30 : 7; // 未知周期 = week，与 normalize 默认一致
  return new Date(now - days * 86400_000);
}

export function normalizeRankingQuery(query: { metric?: unknown; period?: unknown }) {
  const metric = (RANKING_METRICS as readonly string[]).includes(String(query.metric))
    ? (String(query.metric) as RankingMetric)
    : 'wins';
  const period = (RANKING_PERIODS as readonly string[]).includes(String(query.period))
    ? (String(query.period) as RankingPeriod)
    : 'week';
  return { metric, period };
}

/**
 * 周期榜单。
 *
 * score 口径：
 *   wins → 窗口内该玩家赢下的对局数（matches.winner_id = player_id）
 *   gold → 窗口内该玩家入账的金币总额（transactions.type = 'earn_gold'）
 *
 * 返回结构与 Flutter 端 `leaderboard_screen.dart` 消费的一致：
 *   { metric, period, board: { list: [{rank, odID, name, avatar, score, isMe}], myRank, myScore } }
 */
export async function getRankings(opts: { metric?: unknown; period?: unknown; odID?: string; limit?: number }) {
  const { metric, period } = normalizeRankingQuery(opts);
  const since = rankingSince(period);
  const limit = Math.min(Math.max(opts.limit ?? 100, 1), 100);

  const rows: Array<{ player_id: string; score: number }> = metric === 'wins'
    ? await prisma.$queryRaw`
        SELECT player_id, COUNT(*)::int AS score
        FROM matches
        WHERE created_at >= ${since} AND winner_id = player_id
        GROUP BY player_id
        ORDER BY score DESC`
    : await prisma.$queryRaw`
        SELECT player_id, COALESCE(SUM(amount), 0)::int AS score
        FROM transactions
        WHERE created_at >= ${since} AND type = 'earn_gold' AND currency = 'gold'
        GROUP BY player_id
        ORDER BY score DESC`;

  const scored = rows
    .map(r => ({ id: String(r.player_id), score: Number(r.score) || 0 }))
    .filter(r => r.score > 0);

  if (scored.length === 0) {
    return { metric, period, board: { list: [], myRank: null, myScore: null } };
  }

  const players = await prisma.player.findMany({
    where: { id: { in: scored.slice(0, limit).map(s => s.id) } },
    select: { id: true, name: true, avatar: true },
  });
  const byId = new Map(players.map(p => [p.id, p]));

  const list = scored.slice(0, limit).map((s, i) => {
    const p = byId.get(s.id);
    return {
      rank: i + 1,
      odID: s.id,
      name: p?.name || '无名氏',
      avatar: p?.avatar || '',
      score: s.score,
      isMe: !!opts.odID && s.id === opts.odID,
    };
  });

  // 名次按全量聚合算，不受 limit 影响（没上榜也能拿到自己的名次）
  const mine = opts.odID ? scored.findIndex(s => s.id === opts.odID) : -1;
  return {
    metric,
    period,
    board: {
      list,
      myRank: mine >= 0 ? mine + 1 : null,
      myScore: mine >= 0 ? scored[mine].score : null,
    },
  };
}

// ─── 匹配队列 / 对局房间：PostgreSQL 持久化（服务重启/多实例不丢）────────────────
// 之前登记在进程内数组/Map，Railway 重新部署后排队与进行中的对局全部丢失。
// 这里用幂等建表（与 player_saves / support_tickets 同款）落库；单条 advisory lock 串行化匹配，
// 避免两名玩家同时 check 抢到同一人或互相锁死。
let _realtimeTablesReady: Promise<void> | null = null;

async function ensureRealtimeTables() {
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS "matchmaking_queue" (
      "od_id" TEXT NOT NULL,
      "od_name" TEXT NOT NULL DEFAULT '',
      "od_hero_id" TEXT NOT NULL DEFAULT '',
      "rating" DOUBLE PRECISION NOT NULL DEFAULT 1000,
      "joined_at" BIGINT NOT NULL,
      CONSTRAINT "matchmaking_queue_pkey" PRIMARY KEY ("od_id")
    );
  `);
  await prisma.$executeRawUnsafe(`CREATE INDEX IF NOT EXISTS "matchmaking_queue_rating_idx" ON "matchmaking_queue" ("rating", "joined_at");`);
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS "pending_matches" (
      "od_id" TEXT NOT NULL,
      "opponent" JSONB NOT NULL,
      "room_id" TEXT NOT NULL,
      "created_at" BIGINT NOT NULL,
      CONSTRAINT "pending_matches_pkey" PRIMARY KEY ("od_id")
    );
  `);
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS "game_rooms" (
      "match_id" TEXT NOT NULL,
      "players" JSONB NOT NULL,
      "hero_ids" JSONB NOT NULL,
      "created_at" BIGINT NOT NULL,
      "last_action" BIGINT NOT NULL,
      CONSTRAINT "game_rooms_pkey" PRIMARY KEY ("match_id")
    );
  `);
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS "game_room_actions" (
      "id" BIGSERIAL PRIMARY KEY,
      "match_id" TEXT NOT NULL,
      "seq" BIGINT NOT NULL,
      "od_id" TEXT NOT NULL,
      "action" JSONB,
      "ts" BIGINT NOT NULL
    );
  `);
  await prisma.$executeRawUnsafe(`CREATE INDEX IF NOT EXISTS "game_room_actions_match_seq_idx" ON "game_room_actions" ("match_id", "seq");`);
}

function ensureRealtimeTablesOnce(): Promise<void> {
  if (!_realtimeTablesReady) {
    _realtimeTablesReady = ensureRealtimeTables().catch((e) => {
      _realtimeTablesReady = null;
      console.error('[realtime] ensure tables failed:', e?.message || e);
      throw e;
    });
  }
  return _realtimeTablesReady;
}

export async function joinMatchQueue(entry: { odID: string; odName: string; odHeroId: string; rating: number }) {
  await ensureRealtimeTablesOnce();
  const now = Date.now();
  const rating = Number(entry.rating) || 1000;
  const rows: any[] = await prisma.$transaction(async (tx) => {
    await tx.$executeRaw`
      INSERT INTO "matchmaking_queue" ("od_id", "od_name", "od_hero_id", "rating", "joined_at")
      VALUES (${entry.odID}, ${entry.odName || ''}, ${entry.odHeroId || ''}, ${rating}, ${now})
      ON CONFLICT ("od_id") DO UPDATE
      SET "od_name" = EXCLUDED."od_name", "od_hero_id" = EXCLUDED."od_hero_id",
          "rating" = EXCLUDED."rating", "joined_at" = EXCLUDED."joined_at"`;
    return await tx.$queryRaw`SELECT COUNT(*)::int AS n FROM "matchmaking_queue"`;
  });
  return { status: 'queued', queueSize: Number(rows[0]?.n || 0) };
}

export async function leaveMatchQueue(odID: string) {
  await ensureRealtimeTablesOnce();
  await prisma.$executeRaw`DELETE FROM "matchmaking_queue" WHERE "od_id" = ${odID}`;
  return { success: true };
}

export async function checkMatchStatus(odID: string, odHeroId: string, rating: number) {
  await ensureRealtimeTablesOnce();
  const now = Date.now();
  const myRating = Number(rating) || 1000;
  const heroId = odHeroId || '';

  const result = await prisma.$transaction(async (tx) => {
    // 串行化匹配/取结果，保证「待通知」只被取走一次、同一候选不会被两人同时配走
    await tx.$executeRaw`SELECT pg_advisory_xact_lock(4815162342)`;

    // 1. 先取走待通知结果（DELETE ... RETURNING 原子，避免并发重复消费）
    const pend: any[] = await tx.$queryRaw`
      DELETE FROM "pending_matches" WHERE "od_id" = ${odID}
      RETURNING "opponent", "room_id"`;
    if (pend.length > 0) {
      return { matched: true, opponent: pend[0].opponent, roomId: String(pend[0].room_id) };
    }

    // 2. 移除自己的旧队列条目
    await tx.$executeRaw`DELETE FROM "matchmaking_queue" WHERE "od_id" = ${odID}`;

    // 3. 找分差 < 200 的候选
    const cand: any[] = await tx.$queryRaw`
      SELECT "od_id", "od_name", "od_hero_id", "rating", "joined_at"
      FROM "matchmaking_queue"
      WHERE "od_id" <> ${odID} AND ABS("rating" - ${myRating}) < 200
      ORDER BY "joined_at" ASC LIMIT 1`;
    if (cand.length === 0) return { matched: false };
    const e = cand[0];
    await tx.$executeRaw`DELETE FROM "matchmaking_queue" WHERE "od_id" = ${e.od_id}`;

    const matchId = crypto.randomUUID();
    const playersJson = JSON.stringify([odID, String(e.od_id)]);
    const heroesJson = JSON.stringify([heroId, String(e.od_hero_id || '')]);
    await tx.$executeRaw`
      INSERT INTO "game_rooms" ("match_id", "players", "hero_ids", "created_at", "last_action")
      VALUES (${matchId}, ${playersJson}::jsonb, ${heroesJson}::jsonb, ${now}, ${now})
      ON CONFLICT ("match_id") DO NOTHING`;

    // 被通知方是候选 e（先排队的人），其对手必须是本次发起 check 的玩家（odID/heroId），
    // 不能写成候选自己（旧线上实测 checkA.opponent.odID 错成了 A 自己）。
    const opponent = { odID: odID, odHeroId: heroId, odName: '对手' };
    await tx.$executeRaw`
      INSERT INTO "pending_matches" ("od_id", "opponent", "room_id", "created_at")
      VALUES (${e.od_id}, ${JSON.stringify(opponent)}::jsonb, ${matchId}, ${now})
      ON CONFLICT ("od_id") DO UPDATE
      SET "opponent" = EXCLUDED."opponent", "room_id" = EXCLUDED."room_id", "created_at" = EXCLUDED."created_at"`;

    return {
      matched: true,
      opponent: { odID: String(e.od_id), odHeroId: String(e.od_hero_id || ''), odName: String(e.od_name || '对手'), rating: Number(e.rating) },
      roomId: matchId,
    };
  });
  return result;
}

interface GameRoom {
  matchId: string;
  players: string[];
  heroIds: string[];
  created: number;
  lastAction: number;
}

export async function createRoom(matchId: string, p1: { odID: string; odHeroId: string }, p2: { odID: string; odHeroId: string }): Promise<GameRoom> {
  await ensureRealtimeTablesOnce();
  const now = Date.now();
  const players = [p1.odID, p2.odID];
  const heroIds = [p1.odHeroId || '', p2.odHeroId || ''];
  await prisma.$executeRaw`
    INSERT INTO "game_rooms" ("match_id", "players", "hero_ids", "created_at", "last_action")
    VALUES (${matchId}, ${JSON.stringify(players)}::jsonb, ${JSON.stringify(heroIds)}::jsonb, ${now}, ${now})
    ON CONFLICT ("match_id") DO UPDATE SET "last_action" = EXCLUDED."last_action"`;
  return { matchId, players, heroIds, created: now, lastAction: now };
}

export async function submitGameAction(matchId: string, odID: string, seq: number, action: any) {
  await ensureRealtimeTablesOnce();
  if (!matchId) return { error: 'room not found' };
  const rows: any[] = await prisma.$queryRaw`SELECT "players" FROM "game_rooms" WHERE "match_id" = ${matchId} LIMIT 1`;
  if (rows.length === 0) return { error: 'room not found' };
  const players: string[] = Array.isArray(rows[0].players) ? rows[0].players.map(String) : [];
  if (!players.includes(odID)) return { error: 'not in room' };

  const ts = Date.now();
  const actionJson = JSON.stringify(action === undefined ? null : action);
  // seq 可能超过 32 位（客户端用毫秒时间戳）；数据库列为 BIGINT，按整数写入
  const seqNum = Math.trunc(Number(seq) || 0);
  if (!Number.isSafeInteger(seqNum)) return { error: 'invalid seq' };

  // 幂等/顺序校验：同一玩家同一 seq 重发（网络重试）按成功返回且不重复写入；
  // 比该玩家已写入的最大 seq 还小的新动作拒绝，避免乱序覆盖。
  const dup = await prisma.gameRoomAction.findFirst({ where: { matchId, odId: odID, seq: BigInt(seqNum) } });
  if (dup) return { success: true, seq: seqNum, duplicate: true };
  const mine = await prisma.gameRoomAction.findMany({ where: { matchId, odId: odID }, select: { seq: true } });
  const maxSeq = mine.reduce((m, r) => Math.max(m, Number(r.seq)), 0);
  if (seqNum <= maxSeq) return { error: 'stale seq' };

  await prisma.$transaction(async (tx) => {
    await tx.$executeRaw`
      INSERT INTO "game_room_actions" ("match_id", "seq", "od_id", "action", "ts")
      VALUES (${matchId}, ${seqNum}, ${odID}, ${actionJson}::jsonb, ${ts})`;
    await tx.$executeRaw`UPDATE "game_rooms" SET "last_action" = ${ts} WHERE "match_id" = ${matchId}`;
    // 每个房间只保留最近 200 个动作（与旧内存实现一致）
    await tx.$executeRaw`
      DELETE FROM "game_room_actions"
      WHERE "match_id" = ${matchId} AND "id" NOT IN (
        SELECT "id" FROM "game_room_actions" WHERE "match_id" = ${matchId} ORDER BY "id" DESC LIMIT 200
      )`;
  });
  actionBus.emit('room:' + matchId);
  return { success: true, seq: seqNum };
}

/** WebSocket 权威通道写入：seq 由服务端按房间单调分配（不再用客户端本地时钟当全局序号），
 *  持久化与广播解耦——广播走内存立即完成，落库在后台完成，落库失败不影响实时对战。 */
export async function insertServerAction(matchId: string, seqNum: number, odID: string, action: any, ts: number) {
  await ensureRealtimeTablesOnce();
  const actionJson = JSON.stringify(action === undefined ? null : action);
  // 单条 INSERT 本身原子，无需把「插一行 + 删历史 200 行外旧记录」包成大事务每次跑；
  // 裁剪改为每 100 条异步做一次，避免高频率实时动作在 DB 上产生长事务与锁竞争。
  const jobs: Promise<any>[] = [
    prisma.$executeRaw`
      INSERT INTO "game_room_actions" ("match_id", "seq", "od_id", "action", "ts")
      VALUES (${matchId}, ${seqNum}, ${odID}, ${actionJson}::jsonb, ${ts})`,
    prisma.$executeRaw`UPDATE "game_rooms" SET "last_action" = ${ts} WHERE "match_id" = ${matchId}`,
  ];
  if (seqNum % 100 === 0) {
    jobs.push(prisma.$executeRaw`
      DELETE FROM "game_room_actions"
      WHERE "match_id" = ${matchId} AND "seq" < ${seqNum - 200}`);
  }
  await Promise.all(jobs);
  actionBus.emit('room:' + matchId);
}

/** 房间重进内存时恢复服务端单调 seq 与回合奇偶（防服务端重启后 seq 归 0 被客户端 _seen_seq 过滤）。 */
export async function getGameRoomReplayHint(matchId: string) {
  await ensureRealtimeTablesOnce();
  const rows: any[] = await prisma.$queryRaw`
    SELECT COALESCE(MAX("seq"), 0) AS max_seq,
           COUNT(*) FILTER (WHERE "action"->>'type' = 'end') AS end_count,
           COUNT(*) FILTER (WHERE "action"->>'type' IN ('start', 'begin')) AS start_count,
           COUNT(*) FILTER (WHERE "action"->>'type' = 'concede') AS concede_count
    FROM "game_room_actions"
    WHERE "match_id" = ${matchId}`;
  const r = rows[0] || {};
  return {
    maxSeq: Number(r.max_seq || 0),
    endCount: Number(r.end_count || 0),
    startCount: Number(r.start_count || 0),
    concedeCount: Number(r.concede_count || 0),
  };
}

/** 查询单个房间基本信息（WebSocket 进房校验成员 / 权威时钟初始化用） */
export async function getGameRoomInfo(matchId: string) {
  await ensureRealtimeTablesOnce();
  const rows: any[] = await prisma.$queryRaw`
    SELECT "match_id", "players", "hero_ids", "created_at" FROM "game_rooms" WHERE "match_id" = ${matchId} LIMIT 1`;
  if (!rows.length) return null;
  const r = rows[0];
  return {
    matchId: String(r.match_id),
    players: Array.isArray(r.players) ? r.players.map(String) : [],
    heroIds: Array.isArray(r.hero_ids) ? r.hero_ids.map(String) : [],
    created: Number(r.created_at),
  };
}

/** 实时 WebSocket 匹配入队并立即尝试配对。
 *  配对成功时 room.players 固定按 odID 字典序升序 [p1Id, p2Id]（与客户端 is_host = id < opp_id 完全一致），
 *  同时写一条 pending_matches 兼容仍在走 HTTP check 的旧端；新端收到 WS 推送后进房即消费掉自己的 pending 记录。 */
export async function pairOnlineMatch(entry: { odID: string; heroId: string; rating: number; name?: string }) {
  await ensureRealtimeTablesOnce();
  const now = Date.now();
  const rating = Number(entry.rating) || 1000;
  return await prisma.$transaction(async (tx) => {
    await tx.$executeRaw`SELECT pg_advisory_xact_lock(4815162342)`;
    await tx.$executeRaw`
      INSERT INTO "matchmaking_queue" ("od_id", "od_name", "od_hero_id", "rating", "joined_at")
      VALUES (${entry.odID}, ${entry.name || ''}, ${entry.heroId || ''}, ${rating}, ${now})
      ON CONFLICT ("od_id") DO UPDATE
      SET "od_hero_id" = EXCLUDED."od_hero_id", "rating" = EXCLUDED."rating",
          "od_name" = EXCLUDED."od_name", "joined_at" = EXCLUDED."joined_at"`;

    // 先看自己有没有已经被对手配好但还没来得及取走的 pending
    const pend: any[] = await tx.$queryRaw`
      SELECT "room_id", "opponent" FROM "pending_matches" WHERE "od_id" = ${entry.odID} LIMIT 1`;
    if (pend.length > 0) {
      const roomId = String(pend[0].room_id);
      const roomRows: any[] = await tx.$queryRaw`
        SELECT "players", "hero_ids" FROM "game_rooms" WHERE "match_id" = ${roomId} LIMIT 1`;
      if (roomRows.length) {
        await tx.$executeRaw`DELETE FROM "matchmaking_queue" WHERE "od_id" = ${entry.odID}`;
        const ps = roomRows[0].players.map(String);
        const hs = Array.isArray(roomRows[0].hero_ids) ? roomRows[0].hero_ids.map(String) : [];
        return { matched: true, matchId: roomId, players: ps, heroes: hs };
      }
      await tx.$executeRaw`DELETE FROM "pending_matches" WHERE "od_id" = ${entry.odID}`;
    }

    await tx.$executeRaw`DELETE FROM "matchmaking_queue" WHERE "od_id" = ${entry.odID}`;
    await tx.$executeRaw`
      INSERT INTO "matchmaking_queue" ("od_id", "od_name", "od_hero_id", "rating", "joined_at")
      VALUES (${entry.odID}, ${entry.name || ''}, ${entry.heroId || ''}, ${rating}, ${now})`;

    const cand: any[] = await tx.$queryRaw`
      SELECT "od_id", "od_name", "od_hero_id", "rating" FROM "matchmaking_queue"
      WHERE "od_id" <> ${entry.odID} AND ABS("rating" - ${rating}) < 200
      ORDER BY "joined_at" ASC LIMIT 1`;
    if (!cand.length) {
      const cnt: any[] = await tx.$queryRaw`SELECT COUNT(*)::int AS n FROM "matchmaking_queue"`;
      return { matched: false, queueSize: Number(cnt[0]?.n || 1) };
    }
    const e = cand[0];
    const otherId = String(e.od_id);
    const ids = [entry.odID, otherId].sort();
    const heroesMap: Record<string, string> = {
      [entry.odID]: entry.heroId || '',
      [otherId]: String(e.od_hero_id || ''),
    };
    const namesMap: Record<string, string> = {
      [entry.odID]: entry.name || '',
      [otherId]: String(e.od_name || ''),
    };
    const p1 = ids[0];
    const p2 = ids[1];
    const matchId = crypto.randomUUID();
    await tx.$executeRaw`DELETE FROM "matchmaking_queue" WHERE "od_id" IN (${entry.odID}, ${otherId})`;
    await tx.$executeRaw`DELETE FROM "pending_matches" WHERE "od_id" IN (${entry.odID}, ${otherId})`;
    await tx.$executeRaw`
      INSERT INTO "game_rooms" ("match_id", "players", "hero_ids", "created_at", "last_action")
      VALUES (${matchId}, ${JSON.stringify([p1, p2])}::jsonb, ${JSON.stringify([heroesMap[p1], heroesMap[p2]])}::jsonb, ${now}, ${now})`;
    await tx.$executeRaw`
      INSERT INTO "pending_matches" ("od_id", "opponent", "room_id", "created_at")
      VALUES
        (${p1}, ${JSON.stringify({ odID: p2, odHeroId: heroesMap[p2], odName: namesMap[p2] || '对手' })}::jsonb, ${matchId}, ${now}),
        (${p2}, ${JSON.stringify({ odID: p1, odHeroId: heroesMap[p1], odName: namesMap[p1] || '对手' })}::jsonb, ${matchId}, ${now})`;
    return { matched: true, matchId, players: [p1, p2], heroes: [heroesMap[p1], heroesMap[p2]] };
  });
}

/** WS 进房后消费本玩家在该房间的 pending_matches，避免下次走 HTTP check 时弹出上一局 */
export async function consumePendingMatch(odID: string, matchId: string) {
  await ensureRealtimeTablesOnce();
  await prisma.$executeRaw`DELETE FROM "pending_matches" WHERE "od_id" = ${odID} AND "room_id" = ${matchId}`;
}

/** 由 realtime_hub 注入权威回合状态读取器，避免 database ↔ hub 循环依赖 */
let _turnStateProvider: ((matchId: string) => any) | null = null;
export function setTurnStateProvider(fn: (matchId: string) => any) {
  _turnStateProvider = fn;
}

export async function pollGameActions(matchId: string, afterSeq: number, waitMs: number = 0) {
  await ensureRealtimeTablesOnce();
  if (!matchId) return { actions: [], room: null, serverNow: Date.now() };
  const after = Number(afterSeq) || 0;
  const readOnce = async () => {
    const roomsRows: any[] = await prisma.$queryRaw`
      SELECT "match_id", "players", "hero_ids", "created_at" FROM "game_rooms" WHERE "match_id" = ${matchId} LIMIT 1`;
    if (roomsRows.length === 0) return { actions: [], room: null };
    const r = roomsRows[0];
    const actionRows: any[] = await prisma.$queryRaw`
      SELECT "seq", "od_id", "action", "ts" FROM "game_room_actions"
      WHERE "match_id" = ${matchId} AND "seq" > ${after} ORDER BY "seq" ASC LIMIT 200`;
    return {
      actions: actionRows.map((a) => ({
        seq: Number(a.seq), odID: String(a.od_id), action: a.action, ts: Number(a.ts),
      })),
      room: {
        matchId: String(r.match_id),
        players: Array.isArray(r.players) ? r.players.map(String) : [],
        heroIds: Array.isArray(r.hero_ids) ? r.hero_ids.map(String) : [],
        created: Number(r.created_at),
      },
    };
  };
  const decorate = (res: any) => ({
    ...res,
    serverNow: Date.now(),
    turn: _turnStateProvider ? _turnStateProvider(matchId) : null,
  });
  let result = await readOnce();
  // 长轮询：无新动作时挂起最多 waitMs。本进程内写入通过 actionBus 事件「零延迟唤醒」，
  // 另加 500ms 兜底节拍兼容跨进程写入，不再每 60ms 打两次 Postgres。
  const wait = Math.min(Math.max(Number(waitMs) || 0, 0), 25000);
  if (wait > 0 && result.actions.length === 0 && result.room) {
    const topic = 'room:' + matchId;
    const deadline = Date.now() + wait;
    while (Date.now() < deadline) {
      await new Promise<void>((resolve) => {
        let done = false;
        const finish = () => {
          if (done) return;
          done = true;
          clearTimeout(tm);
          actionBus.off(topic, finish);
          resolve();
        };
        const tm = setTimeout(finish, Math.min(500, Math.max(1, deadline - Date.now())));
        actionBus.once(topic, finish);
      });
      result = await readOnce();
      if (result.actions.length > 0 || !result.room) break;
    }
  }
  return decorate(result);
}

// ─── 资产（钻石/金币）包含乐观锁版本号 ───

export async function getBalance(odID: string) {
  const player = await prisma.player.findUnique({ where: { id: odID } });
  if (!player) return { error: 'player not found' };
  return {
    gems: player.gems,
    gold: player.gold,
    balanceVersion: player.balanceVersion,
  };
}

/**
 * 记账公共实现。
 *
 * ctx 把「这笔钱从哪来」记全（金额/SKU/订单号/设备/IP/UA/是否沙盒）。
 * 之前这里只写 amount 和 balanceAfter，排查充值异常时根本对不上账。
 */
async function _addBalance(
  odID: string,
  currency: string,
  amount: number,
  detail: string,
  externalId?: string,
  ctx: TxnContext = {},
) {
  const player = await prisma.player.findUnique({ where: { id: odID } });
  if (!player) throw new Error('player not found');
  const field = currency === 'gem' ? 'gems' : 'gold';
  const current = player[field] as number;
  const newBalance = current + amount;
  const txType = amount > 0 ? `earn_${currency}s` : `spend_${currency}s`;
  // 两种货币都拍快照：出问题时能一眼看出另一边的余额有没有被误改
  const gemsAfter = currency === 'gem' ? newBalance : player.gems;
  const goldAfter = currency === 'gold' ? newBalance : player.gold;

  await prisma.$transaction([
    prisma.player.update({
      where: { id: odID, balanceVersion: player.balanceVersion },
      data: { [field]: newBalance, balanceVersion: { increment: 1 } },
    }),
    prisma.transaction.create({
      data: {
        playerId: odID,
        type: txType,
        currency,
        amount,
        balanceBefore: current,
        balanceAfter: newBalance,
        gemsAfter,
        goldAfter,
        detail,
        externalId,
        platform: ctx.platform || 'web',
        amountCents: ctx.amountCents ?? null,
        currencyCode: ctx.currencyCode ?? null,
        sku: ctx.sku ?? null,
        orderId: ctx.orderId ?? null,
        isSandbox: ctx.isSandbox ?? false,
        deviceId: ctx.deviceId ?? null,
        ipAddress: ctx.ipAddress ?? null,
        userAgent: ctx.userAgent ?? null,
        clientVersion: ctx.clientVersion ?? null,
        anomaly: ctx.anomaly ?? null,
      },
    }),
  ]);
}

/** Xsolla webhook 专用：加钻 + 幂等检查 */
export async function addGemsFromXsolla(
  odID: string,
  amount: number,
  externalId: string,
  ctx: TxnContext = {},
) {
  try {
    // Redis 锁防 webhook 并发重试双发；余额乐观锁兜底
    const redis = await getRedisClient();
    let lockOk: any = null;
    try {
      lockOk = await redis.set(`xsolla:${externalId}`, '1', { NX: true, EX: 300 });
    } catch {}
    if (lockOk !== null && !lockOk) {
      await new Promise((r) => setTimeout(r, 500));
      const existing = await prisma.transaction.findFirst({ where: { externalId } });
      if (existing) return { success: true, alreadyProcessed: true };
      return { error: 'Xsolla order processing in progress' };
    }
    // 幂等检查：同一笔 transaction 不重复加
    const existing = await prisma.transaction.findFirst({
      where: { externalId },
    });
    if (existing) return { success: true, alreadyProcessed: true };

    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const newBalance = player.gems + amount;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gems: newBalance, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: {
          playerId: odID,
          type: 'earn_gems',
          currency: 'gem',
          amount,
          balanceBefore: player.gems,
          balanceAfter: newBalance,
          gemsAfter: newBalance,
          goldAfter: player.gold,
          detail: 'Xsolla购买',
          externalId,
          platform: 'xsolla',
          amountCents: ctx.amountCents ?? null,
          currencyCode: ctx.currencyCode ?? null,
          sku: ctx.sku ?? null,
          orderId: ctx.orderId ?? externalId,
          isSandbox: ctx.isSandbox ?? false,
          deviceId: ctx.deviceId ?? null,
          ipAddress: ctx.ipAddress ?? null,
          userAgent: ctx.userAgent ?? null,
          clientVersion: ctx.clientVersion ?? null,
          anomaly: ctx.anomaly ?? null,
        },
      }),
    ]);
    return { success: true, gems: newBalance, before: player.gems };
  } catch (e: any) {
    return { error: e.message || 'add gems from xsolla failed' };
  }
}

/** Apple IAP 专用：服务端验证 receipt + 幂等发放钻石 */
export async function verifyIAPReceipt(odID: string, receipt: string, productId: string, transactionId?: string) {
  try {
    const info = await verifyAppleReceipt(receipt, productId);
    if ('error' in info) return { error: info.error };

    // 校验 productId 与 receipt 一致
    if (info.productId !== productId) return { error: 'Product mismatch' };
    const amount = IAP_GEM_MAP[productId];
    if (!amount) return { error: 'Invalid product' };

    // 幂等：同一笔交易不重复发放（Redis 锁防并发双发；余额乐观锁兜底）
    const txId = transactionId || info.transactionId;
    const redis = await getRedisClient();
    let lockOk: any = null;
    try {
      lockOk = await redis.set(`iap:${txId}`, '1', { NX: true, EX: 120 });
    } catch {}
    if (lockOk !== null && !lockOk) {
      await new Promise((r) => setTimeout(r, 800));
      const existing = await prisma.transaction.findFirst({ where: { externalId: txId } });
      if (existing) return { success: true, alreadyProcessed: true, gems: existing.balanceAfter, gained: existing.amount };
      return { error: 'IAP verification in progress' };
    }
    const existing = await prisma.transaction.findFirst({ where: { externalId: txId } });
    if (existing) return { success: true, alreadyProcessed: true, gems: existing.balanceAfter, gained: existing.amount };

    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const newBalance = player.gems + amount;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gems: newBalance, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: { playerId: odID, type: 'earn_gems', currency: 'gem', amount, balanceAfter: newBalance, detail: 'Apple IAP', externalId: txId, platform: 'ios' },
      }),
    ]);
    return { success: true, gems: newBalance, gained: amount };
  } catch (e: any) {
    return { error: e.message || 'verify iap failed' };
  }
}

export async function addGems(odID: string, amount: number, detail: string = '', receiptId?: string) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const newBalance = player.gems + amount;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gems: newBalance, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: { playerId: odID, type: 'earn_gems', currency: 'gem', amount, balanceAfter: newBalance, detail: detail || '购买钻石', externalId: receiptId, platform: receiptId ? 'ios' : 'other' },
      }),
    ]);
    return { success: true, gems: newBalance, balanceVersion: player.balanceVersion + 1 };
  } catch (e: any) {
    return { error: e.message || 'add gems failed' };
  }
}

/** 钻石→金币兑换（单事务：扣钻石+发金币+双流水），并发冲突时返回 error 由客户端重试 */
export async function exchangeCurrency(
  odID: string,
  gemsCost: number,
  goldReward: number,
  rewardId: string = '',
) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const cost = Math.max(0, Math.floor(Number(gemsCost) || 0));
    const reward = Math.max(0, Math.floor(Number(goldReward) || 0));
    if (reward <= 0 || cost <= 0) return { error: 'invalid amount' };

    // 【F2 / SEC-16】离线兑换走 pending 队列重放，带客户端稳定 reward_id。
    // 断线重连 / 双设备会重复投递，这里按 externalId 幂等，绝不二次扣钻加钱。
    // 幂等键必须用客户端的 reward_id，不能用「金额」推导——同一笔金额可以合法兑换多次。
    const extId = rewardId
      ? (String(rewardId).startsWith('exchange:') ? String(rewardId) : `exchange:${rewardId}`)
      : '';
    if (extId) {
      const dup = await prisma.transaction.findFirst({ where: { externalId: extId } });
      if (dup) return {
        success: true, alreadyProcessed: true,
        gems: player.gems, gold: player.gold, balanceVersion: player.balanceVersion,
      };
    }

    if (player.gems < cost) return { error: 'insufficient gems', gems: player.gems };
    const newGems = player.gems - cost;
    const newGold = player.gold + reward;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gems: newGems, gold: newGold, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: { playerId: odID, type: 'spend_gems', currency: 'gem', amount: -cost, balanceBefore: player.gems, balanceAfter: newGems, gemsAfter: newGems, goldAfter: newGold, detail: `兑换${reward}金币`, externalId: extId || null, platform: 'web' },
      }),
      prisma.transaction.create({
        data: { playerId: odID, type: 'earn_gold', currency: 'gold', amount: reward, balanceBefore: player.gold, balanceAfter: newGold, gemsAfter: newGems, goldAfter: newGold, detail: '钻石兑换', platform: 'web' },
      }),
    ]);
    return { success: true, gems: newGems, gold: newGold, balanceVersion: player.balanceVersion + 1 };
  } catch (e: any) {
    return { error: e.message || 'exchange failed' };
  }
}

/**
 * 余额对账：**只读**，返回服务端权威余额。
 *
 * 曾经这里是「客户端上报的余额 > 服务端余额就补差，小于则忽略」，
 * 即只加不减。这是个致命的业务缺陷：
 *   1. 玩家花 480 钻买英雄 → 服务端扣到 X
 *   2. 客户端紧接着用**自己还没刷新的旧余额**上报 → 服务端看到「本地比我还多」
 *   3. 于是把刚扣掉的 480 又补回去
 * 结果每次消费都被自动退款，钻石只增不减，玩家点几下就凭空多出几万。
 *
 * 另外这本身就是提权漏洞：任何持有合法 token 的客户端都能任意调大自己的余额。
 *
 * 余额的真相只有一个 —— 服务端。客户端只能读，不能写。
 * 入账必须走明确的业务路径（充值回调 / 关卡奖励 / 签到），每条都有服务端校验。
 */
export async function syncBalance(odID: string, gems?: number, gold?: number) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const clientGems = Math.max(0, Math.floor(Number(gems) || 0));
    const clientGold = Math.max(0, Math.floor(Number(gold) || 0));
    // 【RK-01 / 终裁 F2】本接口彻底改为只读：一律不认客户端上报的余额。
    // 资金入账的唯一合法通道是服务端自有业务接口（add-gold 幂等 / verify-iap /
    // payment webhook / 服务端结算 / 签到），每一条都带服务端凭据或幂等键。
    // 历史上这里对 gold 保留「正差补入账 + 单日封顶」，等于开放一个任意加金币接口：
    // 持有合法 token 的客户端改一下内存就能刷钱，封顶只是把一次刷钱的上限抬高而已。
    // 现在正差一律拒绝并记 anomaly 供检测；余额永远返回服务端权威值。
    const gemDelta = clientGems - player.gems;
    const goldDelta = clientGold - player.gold;
    if (gemDelta > 0 || goldDelta > 0) {
      await prisma.transaction.create({
        data: {
          playerId: odID,
          type: 'sync_rejected',
          currency: goldDelta > 0 ? 'gold' : 'gem',
          amount: 0,
          balanceBefore: player.gold,
          balanceAfter: player.gold,
          gemsAfter: player.gems,
          goldAfter: player.gold,
          detail: `拒绝客户端余额上报（gem+${gemDelta} / gold+${goldDelta}）`,
          platform: 'web',
          anomaly: 'client_balance_report_rejected',
        },
      }).catch(() => {});
    }
    return {
      success: true,
      refused: true,
      gems: player.gems,
      gold: player.gold,
      balanceVersion: player.balanceVersion,
      goldCredited: 0,
    };
  } catch (e: any) {
    return { error: e.message || 'sync balance failed' };
  }
}

/**
 * 分解（回收）一张卡：从存档里移除一张，按规则发钻石 + 金币。
 *
 * 为什么必须有这个接口：客户端 disenchant_card 只在本地 +5 钻 +1 金，
 * 而 syncBalance 明确拒绝客户端上报的钻石（防刷），所以本地钻石一涨，
 * 服务端和本地就永久分叉 —— 玩家换个设备，分解出来的钻全消失。
 *
 * 服务端先校验存档里确实有这张卡才发钻，且一次只拆一张，
 * 收起卡数量也要能对上，不能让客户端凭一个 base_id 空手套钻。
 */
export async function disenchantPlayerCard(
  odID: string,
  baseId: string,
  gems: number,
  gold: number,
  rewardId: string = '',
) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const id = String(baseId || '').trim();
    if (!id) return { error: 'invalid card' };
    // 【RK-19/SEC-15/16】分解重放幂等：断线重连或双设备重复投递同一 reward_id，
    // 绝不能二次扣卡二次发钻。externalId 与 addGold / addGemsFromXsolla 同语义。
    const extId = rewardId
      ? (String(rewardId).startsWith('disenchant:') ? String(rewardId) : `disenchant:${rewardId}`)
      : '';
    if (extId) {
      const dup = await prisma.transaction.findFirst({ where: { externalId: extId } });
      if (dup) return { success: true, alreadyProcessed: true, gems: player.gems, gold: player.gold };
    }
    const gemReward = Math.max(0, Math.floor(Number(gems) || 0));
    const goldReward = Math.max(0, Math.floor(Number(gold) || 0));

    const save = await prisma.playerSave.findUnique({ where: { playerId: odID } });
    const data = (save?.data as any) || {};
    const pd = data.playerData && typeof data.playerData === 'object' ? { ...data.playerData } : {};
    const cards: string[] = Array.isArray(pd.unlockedCards) ? [...(pd.unlockedCards as string[])] : [];
    const at = cards.indexOf(id);
    if (at < 0) return { error: 'card not owned', gems: player.gems, gold: player.gold };
    cards.splice(at, 1);
    pd.unlockedCards = cards;

    const newGems = player.gems + gemReward;
    const newGold = player.gold + goldReward;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gems: newGems, gold: newGold, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: {
          playerId: odID, type: 'card_disenchant', currency: 'gem',
          amount: gemReward, balanceBefore: player.gems, balanceAfter: newGems,
          gemsAfter: newGems, goldAfter: newGold,
          sku: id, externalId: extId || null,
          detail: `分解卡牌 ${id}（+${goldReward}金）`, platform: 'web',
        },
      }),
      prisma.playerSave.upsert({
        where: { playerId: odID },
        update: { data: { ...data, playerData: pd } },
        create: { playerId: odID, data: { ...data, playerData: pd } },
      }),
    ]);
    return {
      success: true, gems: newGems, gold: newGold,
      left: cards.filter((c) => c === id).length,
      balanceVersion: player.balanceVersion + 1,
    };
  } catch (e: any) {
    return { error: e.message || 'disenchant failed' };
  }
}

/** 全英雄目录（21 位）。只用来识别「旧客户端把全部英雄塞进存档上传」这种脏数据，
 *  不参与业务判断 —— 英雄归属仍以服务端记录与客户端列表的并集为准。 */
/** 高级战令服务端定价（钻石）。客户端报价一律不采信。 */
const BP_PREMIUM_GEMS = 300;

/** 购买类接口的最低价下限：低于这个数的报价一律拒绝。
 *  只为挡住「1 钻买 16000 金币的英雄」这类明显伪造，
 *  不做逐件精确校验（服务端没有卡牌/英雄目录，精确校验会误伤合法价格）。 */
const MIN_PURCHASE_COST: Record<string, number> = { card: 100, hero: 16000, cardback: 18 };

/** 钻石定价 = 金币定价 / 50（客户端 ShopDefs.hero_gem_price、MetaDefs.gem_price 同一口径）。
 *  下限必须按币种折算：直接用金币口径的下限会把**所有**钻石购买判成伪造
 *  （英雄钻石价 320 永远小于 16000），真机实测「钻石买英雄/卡牌 100% 失败」就是这么来的。 */
const GEM_PRICE_RATIO = 50;
function minPurchaseCost(kind: string, currency: 'gold' | 'gem'): number {
  const goldFloor = MIN_PURCHASE_COST[kind] || 1;
  if (currency !== 'gem') return goldFloor;
  return Math.max(1, Math.ceil(goldFloor / GEM_PRICE_RATIO));
}

const ALL_HERO_IDS = [
  'H_B001', 'H_B002', 'H_B003', 'H_D001', 'H_D002', 'H_D003',
  'H_F001', 'H_F002', 'H_F003', 'H_M001', 'H_M002', 'H_M003',
  'H_R001', 'H_R002', 'H_R003', 'H_Y001', 'H_Y002', 'H_Y003',
  'H_Z001', 'H_Z002', 'H_Z003',
];

/** 购买卡牌/英雄：服务端事务处理（扣款+入档），返回权威状态供客户端落存
 * currency: 'gold' 扣金币；'gem' 扣钻石 */
export async function purchasePlayerAsset(
  odID: string,
  kind: 'card' | 'hero' | 'cardback',
  assetId: string,
  cost: number,
  currency: 'gold' | 'gem' = 'gold',
) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const isGem = currency === 'gem';
    const price = Math.max(0, Math.floor(Number(cost) || 0));
    const floor = minPurchaseCost(kind, isGem ? 'gem' : 'gold');
    if (price < floor) {
      return { error: `invalid cost (min ${floor})`, gold: player.gold, gems: player.gems };
    }
    if (isGem ? player.gems < price : player.gold < price) {
      return { error: isGem ? 'insufficient gems' : 'insufficient gold', gold: player.gold, gems: player.gems };
    }

    const save = await prisma.playerSave.findUnique({ where: { playerId: odID } });
    const data = (save?.data as any) || {};
    const pd = data.playerData && typeof data.playerData === 'object' ? { ...data.playerData } : {};
    const key = kind === 'card' ? 'unlockedCards' : kind === 'cardback' ? 'unlockedCardbacks' : 'unlockedHeroes';
    const list: string[] = Array.isArray(pd[key]) ? [...(pd[key] as string[])] : [];
    if (list.includes(assetId)) return { error: 'already owned', gold: player.gold, gems: player.gems };
    list.push(assetId);
    pd[key] = list;
    const newSave = { ...data, playerData: pd };

    const kindLabel = kind === 'card' ? '购买卡牌' : kind === 'cardback' ? '购买卡背' : '购买英雄';
    const newGold = isGem ? player.gold : player.gold - price;
    const newGems = isGem ? player.gems - price : player.gems;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gold: newGold, gems: newGems, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: {
          playerId: odID,
          type: isGem ? 'spend_gems' : 'spend_gold',
          currency: isGem ? 'gem' : 'gold',
          amount: -price,
          balanceAfter: isGem ? newGems : newGold,
          // sku 存商品 ID，交易明细页和客服后台靠它显示「买了什么」。
          // 以前只写在 detail 里，客户端读不出商品、客服也只能看字符串。
          sku: assetId,
          detail: `${kindLabel} ${assetId}（${isGem ? '钻石' : '金币'}）`,
          platform: 'web',
        },
      }),
      prisma.playerSave.upsert({
        where: { playerId: odID },
        update: { data: newSave },
        create: { playerId: odID, data: newSave },
      }),
    ]);
    return {
      success: true,
      gold: newGold,
      gems: newGems,
      balanceVersion: player.balanceVersion + 1,
      unlockedCards: (pd.unlockedCards as string[]) ?? [],
      unlockedHeroes: (pd.unlockedHeroes as string[]) ?? [],
      unlockedCardbacks: (pd.unlockedCardbacks as string[]) ?? [],
    };
  } catch (e: any) {
    return { error: e.message || 'purchase asset failed' };
  }
}

/** 保存玩家存档（PlayerData + Collection + 战斗历史） */
export async function savePlayerArchive(
  odID: string,
  data: any,
  baseUpdatedAt: string = '',
  baseVersion: number = 0,
) {
  try {
    if (!data || typeof data !== 'object') return { error: 'Invalid save data' };
    // 默认档（新设备刚进来、还没开局）不上传 —— 与 Flutter 版一致：
    // BalanceSyncService 里 `if (data == null || isDefaultSave(data)) return;`
    // 只跳过上传，云端原有存档原样保留。
    //
    // 这里以前是 deleteMany 把云端存档**删掉**：一旦客户端在恢复存档失败的情况下
    // 先把默认档传上来（启动时序出过一次这种事），玩家的卡牌、英雄、卡背就整份没了，
    // 而且是静默的。删档这种不可逆动作不该由一次空上传触发。
    const pd = data?.playerData;
    const isEmpty =
      pd &&
      pd.gems === 0 &&
      (pd.gold ?? 100) <= 100 &&
      (!Array.isArray(pd.unlockedCards) || pd.unlockedCards.length === 0) &&
      (!Array.isArray(pd.unlockedHeroes) || pd.unlockedHeroes.length <= 1);
    if (isEmpty) {
      return { success: true, skipped: true };
    }
    // 英雄归属：服务端记的那份是权威（/api/shop/buy-hero 写入），
    // 但客户端那份也要采纳 —— Flutter 线上客户端在本地买、靠整包上传落库，
    // 一律忽略等于把 Flutter 玩家买的英雄吞掉。
    //
    // 只挡一种脏数据：旧版 Godot 客户端把全部 21 位英雄无脑塞进上传，
    // 会把所有人写成全英雄。识别方式很直接 —— 上传列表恰好等于全英雄目录
    // 就判定为旧客户端，保留库里那份；其余情况取并集（只增不减）。
    const existing = await prisma.playerSave.findUnique({ where: { playerId: odID } });

    // 【多端覆盖防护】可选乐观锁：客户端带上它上次拉取到的版本标记，
    // 云端已被别的设备更新过就返回 conflict（路由转 409），让客户端先拉取合并，
    // 而不是静默把另一台设备的进度冲掉。旧客户端不传 → 行为不变。
    // 兼容两种协议：baseVersion(unix 秒整数，Godot 客户端当前发的) 与
    // baseUpdatedAt(ISO 字符串)。二者任一命中即可。
    const baseIso = String(baseUpdatedAt || '').trim();
    const serverIso = existing ? existing.updatedAt.toISOString() : '';
    if (existing && (baseIso || baseVersion > 0)) {
      const serverSec = Math.floor(existing.updatedAt.getTime() / 1000);
      const isoMatches = baseIso !== '' && baseIso === serverIso;
      const secMatches = baseVersion > 0 && baseVersion === serverSec;
      if (!isoMatches && !secMatches) {
        return {
          conflict: true,
          error: 'save version conflict',
          serverUpdatedAt: serverIso,
          serverVersion: serverSec,
        };
      }
    }

    // 【存档白名单】资金与战绩是服务端权威（Player 表），不接受客户端整包改写。
    // 旧客户端上传里若带这些字段，只保留在存档的展示副本，绝不参与任何入账。
    // 这里只做字段收敛，不删除客户端自有进度字段。
    const existingPd = (existing?.data as any)?.playerData;
    const stored: string[] = Array.isArray(existingPd?.unlockedHeroes)
      ? (existingPd.unlockedHeroes as string[])
      : [];
    const incomingRaw = (data.playerData as any)?.unlockedHeroes;
    if (Array.isArray(incomingRaw)) {
      const incoming = (incomingRaw as any[]).map((x) => String(x)).filter((x) => x !== '');
      const looksLikeLegacyFullRoster =
        incoming.length >= ALL_HERO_IDS.length && ALL_HERO_IDS.every((id) => incoming.includes(id));
      const merged = looksLikeLegacyFullRoster ? stored : Array.from(new Set([...stored, ...incoming]));
      if (!data.playerData || typeof data.playerData !== 'object') data.playerData = {};
      data.playerData.unlockedHeroes = merged;
    }
    // 卡牌列表不能取并集：分解卡牌要靠「客户端上传少了那张」来删。
    // 但「传了一张空卡表」几乎一定是本地还没恢复完就上传了
    // （今天实测：一次 PUT 把云端 22 张卡冲成 2 张），
    // 这种情况保留库里那份，避免已购卡被静默抹掉。
    if (
      Array.isArray(existingPd?.unlockedCards) &&
      (existingPd.unlockedCards as any[]).length > 0 &&
      Array.isArray((data.playerData as any)?.unlockedCards) &&
      ((data.playerData as any).unlockedCards as any[]).length === 0
    ) {
      (data.playerData as any).unlockedCards = existingPd.unlockedCards;
    }

    const saved = await prisma.playerSave.upsert({
      where: { playerId: odID },
      update: { data },
      create: { playerId: odID, data },
    });
    return { success: true, updatedAt: saved.updatedAt.toISOString() };
  } catch (e: any) {
    return { error: e.message || 'save archive failed' };
  }
}

/** 读取玩家完整存档版本（轻量轮询用，只查 updatedAt） */
export async function getPlayerSaveVersion(odID: string) {
  try {
    const row = await prisma.playerSave.findUnique({
      where: { playerId: odID },
      select: { updatedAt: true },
    });
    return { success: true, updatedAt: row ? row.updatedAt.toISOString() : null };
  } catch (e: any) {
    return { error: e.message || 'load save version failed' };
  }
}

/** 读取玩家完整存档 */
/**
 * 解锁战斗通行证高级档。
 *
 * 和服务资产购买同一个口径：扣钻、记流水、把 bpPremium 写进 PlayerSave
 * 都在一个事务里。以前客户端只 add_gems(-n)，服务端既没扣钱也不知道
 * 玩家买了通行证 —— 重装后白嫖高级档，账上也查不到这笔消费。
 */
export async function unlockBattlePassPremium(odID: string, cost: number) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    // 价格由服务端给定，不采信客户端传的 cost ——
    // 以前这里 `Math.floor(Number(cost))`，实测 1 钻就能解锁 300 钻的战令。
    // Flutter 版不调用本接口（它免费解锁），改成服务端定价不影响线上版本。
    const price = BP_PREMIUM_GEMS;
    if (player.gems < price) return { error: 'insufficient gems', gems: player.gems };

    const save = await prisma.playerSave.findUnique({ where: { playerId: odID } });
    const data = (save?.data as any) || {};
    const pd = data.playerData && typeof data.playerData === 'object' ? { ...data.playerData } : {};
    if (pd.bpPremium === true) return { error: 'already owned', gems: player.gems, gold: player.gold };
    pd.bpPremium = true;

    const newGems = player.gems - price;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gems: newGems, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: {
          playerId: odID, type: 'spend_gems', currency: 'gem',
          amount: -price, balanceAfter: newGems,
          sku: 'battle_pass_premium',
          detail: '解锁高级战令（钻石）', platform: 'web',
        },
      }),
      prisma.playerSave.upsert({
        where: { playerId: odID },
        update: { data: { ...data, playerData: pd } },
        create: { playerId: odID, data: { ...data, playerData: pd } },
      }),
    ]);
    return { success: true, gems: newGems, gold: player.gold, balanceVersion: player.balanceVersion + 1 };
  } catch (e: any) {
    return { error: e.message || 'unlock premium failed' };
  }
}

export async function getPlayerArchive(odID: string) {
  try {
    const row = await prisma.playerSave.findUnique({ where: { playerId: odID } });
    if (!row) return { success: true, save: null };
    return { success: true, save: row.data, updatedAt: row.updatedAt.toISOString() };
  } catch (e: any) {
    return { error: e.message || 'load archive failed' };
  }
}

export async function spendGems(
  odID: string,
  amount: number,
  detail: string = '',
  ctx: TxnContext = {},
) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    if (player.gems < amount) return { error: 'insufficient gems', gems: player.gems };
    const newBalance = player.gems - amount;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gems: newBalance, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: {
          playerId: odID, type: 'spend_gems', currency: 'gem', amount: -amount,
          balanceBefore: player.gems, balanceAfter: newBalance,
          gemsAfter: newBalance, goldAfter: player.gold,
          detail, platform: ctx.platform || 'web',
          deviceId: ctx.deviceId ?? null, ipAddress: ctx.ipAddress ?? null,
          userAgent: ctx.userAgent ?? null, clientVersion: ctx.clientVersion ?? null,
        },
      }),
    ]);
    return { success: true, gems: newBalance, balanceVersion: player.balanceVersion + 1 };
  } catch (e: any) {
    return { error: e.message || 'spend failed' };
  }
}

/**
 * 服务端权威加金币（客户端待入账队列 flush 的落点）。
 *
 * 【RK-01/F2 / SEC-15/16】客户端不再本地造钱，任务/成就/战令/分解/兑换/对局
 * 奖励统统带一个稳定 reward_id 进 pending 队列，联网后由本接口入账。
 * 因此这里必须幂等：同一 reward_id 重放（断线重连、双设备、用户狂点）只加一次。
 * 幂等键走 Transaction.externalId（已有 @@index），与 Xsolla/IAP 复用同一套语义。
 *
 * amount 必须有服务端上限：这是 defense-in-depth，真正的额度判断在业务方
 * （谁有资格发这笔奖励）。上限只保证「即便业务方被绕过，单次也不会铸出天量金币」。
 */
export async function addGold(
  odID: string,
  amount: number,
  detail: string = '',
  rewardId: string = '',
  ctx: TxnContext = {},
) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    const n = Math.floor(Number(amount) || 0);
    if (n <= 0) return { error: 'invalid amount' };
    // 单笔硬上限（保底/任务/战令/对局奖励都远低于此；挡住手滑或伪造的巨额）
    const GOLD_SINGLE_CAP = 5000;
    if (n > GOLD_SINGLE_CAP) return { error: 'amount exceeds cap', gold: player.gold };

    // 幂等：externalId 前缀 reward: 与 detail 里客户端传的 "reward:<id>" 对齐，
    // 也兼容调用方直接传裸 id（补上前缀）。
    const extId = rewardId
      ? (String(rewardId).startsWith('reward:') ? String(rewardId) : `reward:${rewardId}`)
      : (String(detail).startsWith('reward:') ? String(detail) : '');
    if (extId) {
      const dup = await prisma.transaction.findFirst({ where: { externalId: extId } });
      if (dup) {
        // 已入账：返回当前权威余额，绝不重复加
        return { success: true, alreadyProcessed: true, gold: player.gold, balanceVersion: player.balanceVersion };
      }
    }

    const newBalance = player.gold + n;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gold: newBalance, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: {
          playerId: odID, type: 'earn_gold', currency: 'gold', amount: n,
          balanceBefore: player.gold, balanceAfter: newBalance,
          gemsAfter: player.gems, goldAfter: newBalance,
          detail, externalId: extId || null,
          platform: ctx.platform || 'web',
          deviceId: ctx.deviceId ?? null, ipAddress: ctx.ipAddress ?? null,
          userAgent: ctx.userAgent ?? null, clientVersion: ctx.clientVersion ?? null,
        },
      }),
    ]);
    return { success: true, gold: newBalance, balanceVersion: player.balanceVersion + 1, rewardId: extId || undefined };
  } catch (e: any) {
    return { error: e.message || 'add gold failed' };
  }
}

// ── 每日打卡 ────────────────────────────────────────────────────────────────
function serDay(d: Date): string {
  const off = CHECKIN_TZ_OFFSET_H * 3600_000;
  return new Date(d.getTime() + off).toISOString().slice(0, 10);
}

export async function checkin(odID: string) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    // 显式带 success:false —— 客户端按 success 判定成败，
    // 缺这个字段会被反序列化成「签到成功但 +0 金币」。
    if (!player) return { success: false, error: 'player not found' };
    const now = new Date();
    const today = serDay(now);
    const existing = await prisma.checkin.findUnique({
      where: { playerId_date: { playerId: odID, date: today } },
    });
    if (existing) {
      return { success: true, already: true, date: today, streak: existing.streak, gold: 0, bonus: 0, goldTotal: player.gold };
    }
    const yesterday = serDay(new Date(now.getTime() - 86400_000));
    const last = await prisma.checkin.findFirst({ where: { playerId: odID }, orderBy: { date: 'desc' } });
    const streak = (last && last.date === yesterday) ? last.streak + 1 : 1;
    const gold = CHECKIN_GOLD;
    const bonus = streak >= CHECKIN_BONUS_STREAK ? CHECKIN_BONUS_GOLD : 0;
    const amount = gold + bonus;

    // 用原子自增而不是「读到旧 gold → 算 newGold → 带 balanceVersion 条件更新」。
    //
    // 原来的写法是乐观锁：where 里带上了进函数那一刻读到的 balanceVersion。
    // 只要玩家金币在这期间被任何并发请求改过（打牌结算、别的奖励、重复点击），
    // update 就匹配不到行、抛 P2025，整个 $transaction 回滚 ——
    // checkins 表什么都没写进去，客户端却只看到 gold 缺失被解析成 0，
    // 界面上就是「签到成功！+0 金币」。签到只加钱不扣钱，不需要乐观锁。
    const updated = await prisma.$transaction(async (tx) => {
      await tx.checkin.create({ data: { playerId: odID, date: today, streak, bonus } });
      const after = await tx.player.update({
        where: { id: odID },
        data: { gold: { increment: amount }, balanceVersion: { increment: 1 } },
        select: { gold: true },
      });
      await tx.transaction.create({
        data: {
          playerId: odID, type: 'earn_gold', currency: 'gold',
          amount, balanceAfter: after.gold,
          detail: bonus ? `每日打卡+连续${streak}天额外奖励` : '每日打卡',
          platform: 'web',
        },
      });
      return after.gold;
    });
    return { success: true, already: false, date: today, streak, gold, bonus, goldTotal: updated };
  } catch (e: any) {
    // 并发重复点击：唯一约束 (playerId, date) 挡住第二次写入。
    // 这不是失败，按「今日已签」回给客户端，避免玩家看到莫名的错误提示。
    if (e?.code === 'P2002') {
      const today = serDay(new Date());
      const existing = await prisma.checkin
        .findUnique({ where: { playerId_date: { playerId: odID, date: today } } })
        .catch(() => null);
      return {
        success: true, already: true, date: today,
        streak: existing?.streak ?? 1, gold: 0, bonus: 0,
      };
    }
    return { success: false, error: e.message || 'checkin failed' };
  }
}

// ── 系统公告 ────────────────────────────────────────────────────────────────
// 生效周期：startsAt(null=立刻) / endsAt(null=长期)，当前时间落在 [startsAt, endsAt) 才返回
export async function listAnnouncements(locale: string = 'zh') {
  const now = new Date();
  return await prisma.announcement.findMany({
    where: {
      locale,
      AND: [
        { OR: [{ startsAt: null }, { startsAt: { lte: now } }] },
        { OR: [{ endsAt: null }, { endsAt: { gt: now } }] },
      ],
    },
    orderBy: { sort: 'asc' },
    select: { id: true, title: true, content: true, startsAt: true, endsAt: true },
  });
}

// 后台管理：新增公告（生效周期用 startsAt/endsAt 指定，null 表示不限制）
export async function createAnnouncement(input: {
  locale?: string;
  title: string;
  content: string;
  startsAt?: Date | null;
  endsAt?: Date | null;
  sort?: number;
}) {
  return await prisma.announcement.create({
    data: {
      locale: input.locale || 'zh',
      title: input.title,
      content: input.content,
      startsAt: input.startsAt ?? null,
      endsAt: input.endsAt ?? null,
      sort: input.sort ?? 0,
    },
  });
}

export async function spendGold(
  odID: string,
  amount: number,
  detail: string = '',
  ctx: TxnContext = {},
) {
  try {
    const player = await prisma.player.findUnique({ where: { id: odID } });
    if (!player) return { error: 'player not found' };
    if (player.gold < amount) return { error: 'insufficient gold', gold: player.gold };
    const newBalance = player.gold - amount;
    await prisma.$transaction([
      prisma.player.update({
        where: { id: odID, balanceVersion: player.balanceVersion },
        data: { gold: newBalance, balanceVersion: { increment: 1 } },
      }),
      prisma.transaction.create({
        data: {
          playerId: odID, type: 'spend_gold', currency: 'gold', amount: -amount,
          balanceBefore: player.gold, balanceAfter: newBalance,
          gemsAfter: player.gems, goldAfter: newBalance,
          detail, platform: ctx.platform || 'web',
          deviceId: ctx.deviceId ?? null, ipAddress: ctx.ipAddress ?? null,
          userAgent: ctx.userAgent ?? null, clientVersion: ctx.clientVersion ?? null,
        },
      }),
    ]);
    return { success: true, gold: newBalance, balanceVersion: player.balanceVersion + 1 };
  } catch (e: any) {
    return { error: e.message || 'spend gold failed' };
  }
}

export async function getTransactions(odID: string, days: number = 3) {
  // days<=0 表示查询全部历史
  const since = days > 0 ? new Date(Date.now() - days * 86400000) : undefined;
  const txns = await prisma.transaction.findMany({
    where: { playerId: odID, ...(since ? { createdAt: { gte: since } } : {}) },
    orderBy: { createdAt: 'desc' },
    take: 2000,
  });
  return txns;
}

// ─── 客服工单 ───
/** 创建工单：自动附带玩家信息 + 近30天订单流水快照 */
export async function createSupportTicket(
  playerId: string,
  input: { category?: string; message: string; contact?: string; platform?: string },
) {
  const player = await prisma.player.findUnique({
    where: { id: playerId },
    select: { id: true, name: true, email: true },
  });
  const transactions = await getTransactions(playerId, 30);
  const ticket = await prisma.supportTicket.create({
    data: {
      playerId,
      category: input.category || 'other',
      message: input.message,
      contact: input.contact?.trim() || null,
      platform: input.platform?.trim() || null,
      data: { player, transactions },
    },
  });
  return { id: ticket.id, createdAt: ticket.createdAt };
}

/** 客服后台：拉取工单列表（open / closed / 全部） */
export async function listSupportTickets(status?: string, limit: number = 50) {
  return prisma.supportTicket.findMany({
    where: status === 'open' || status === 'closed' ? { status } : undefined,
    orderBy: { createdAt: 'desc' },
    take: Math.min(Math.max(limit, 1), 200),
  });
}

/** 客服后台：关闭工单 */
export async function closeSupportTicket(id: string) {
  const ticket = await prisma.supportTicket.update({
    where: { id },
    data: { status: 'closed', closedAt: new Date() },
  });
  return { id: ticket.id, status: ticket.status };
}

export async function initDatabase() {
  console.log('[DB] Connecting to:', DATABASE_URL.substring(0, 40) + '...');
  await prisma.$connect();
  console.log('[DB] Connected');
}

export async function closeConnections() {
  await prisma.$disconnect();
  if (redisClient) {
    await redisClient.quit();
  }
}

/**
 * 把一笔充值订单收口到 paid / failed。
 *
 * 通知里能用来对号的有两个：transaction.id（Xsolla 交易号）和
 * 用户回跳 URL 里的 invoice_id。两者都可能对不上历史数据，所以按
 * 「transactionId 命中 → invoiceId 命中 → 该用户最近一条 pending」逐级回落。
 *
 * 最后一档是必要的兜底：真实付款的通知常常不带我们建单时存的东西，
 * 若只认精确匹配，玩家付了钱订单永远停在 pending，对账时看不出该不该补发。
 * 限定 pending 状态 + 同一用户，保证不会误改已完成的单。
 */
/** 惰性清理超时未支付的 pending 订单（默认 24h，可用 PAYMENT_PENDING_TTL_HOURS 覆盖）。
 *  只把仍为 pending 且超过 TTL 的单标为 expired，不动 paid/failed；不删除历史，
 *  留下完整对账轨迹。真实迟到的支付到达时 markPaymentOrder 仍可按交易号/最近单收口。 */
export async function expireStalePaymentOrders(playerId?: string, ttlMs?: number) {
  const hours = Number(process.env.PAYMENT_PENDING_TTL_HOURS || 24);
  const ttl = ttlMs ?? (Number.isFinite(hours) && hours > 0 ? hours * 60 * 60 * 1000 : 24 * 60 * 60 * 1000);
  const cutoff = new Date(Date.now() - ttl);
  const where: any = { status: 'pending', createdAt: { lt: cutoff } };
  if (playerId) where.playerId = playerId;
  const res = await prisma.paymentOrder.updateMany({
    where,
    data: { status: 'expired', note: 'expired: pending over TTL' },
  });
  return { expired: res.count, ttlMs: ttl };
}

export async function markPaymentOrder(
  playerId: string,
  transactionId: string,
  payload: any,
  status: 'paid' | 'failed',
  note: string,
) {
  const invoiceId = String(
    payload?.invoice_id ??
      payload?.invoice?.id ??
      payload?.transaction?.invoice_id ??
      '',
  );

  const base = { status, note: note.slice(0, 400), transactionId };
  const tryUpdate = async (where: any) => {
    const hit = await prisma.paymentOrder.findFirst({ where, orderBy: { createdAt: 'desc' } });
    if (!hit) return null;
    return prisma.paymentOrder.update({ where: { id: hit.id }, data: base });
  };

  const byTxn = await tryUpdate({ playerId, transactionId });
  if (byTxn) return byTxn;

  if (invoiceId) {
    const byInvoice = await tryUpdate({ playerId, invoiceId });
    if (byInvoice) return byInvoice;
  }

  // 兜底：该用户最近 2 小时内最近的一条 pending 单。
  //
  // 这条兜底很危险：玩家连续点几次「购买」会留好几条 pending 单，
  // 而 webhook 不一定带 transactionId/invoiceId，于是一笔钱可能把
  // **最早**那条 pending 标成 paid，真正付的那条反而一直挂着。
  // 之前 10:01 那单显示 paid 却没有任何入账流水，就是这么来的。
  //
  // 所以只在「该用户 2 小时内只有一条 pending」时才敢兜底，
  // 多条 pending 说明无法判断是哪一笔，宁可留着让人工核对。
  const pendings = await prisma.paymentOrder.findMany({
    where: {
      playerId,
      status: 'pending',
      createdAt: { gt: new Date(Date.now() - 2 * 60 * 60 * 1000) },
    },
    orderBy: { createdAt: 'desc' },
    take: 2,
  });
  if (pendings.length !== 1) return null;
  return prisma.paymentOrder.update({ where: { id: pendings[0].id }, data: base });
}

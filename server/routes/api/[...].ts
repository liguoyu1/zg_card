import { guestLogin, deviceLogin, deleteAccount, register, login, platformLogin, verifyToken, getPlayerProfile, updatePlayerStats, getLeaderboard, getRankings, getPlayerRank, getBalance, addGems, spendGems, addGold, spendGold, getTransactions, addGemsFromXsolla, verifyIAPReceipt, syncBalance, savePlayerArchive, getPlayerArchive, getPlayerSaveVersion, purchasePlayerAsset, unlockBattlePassPremium, recordMatch, listMatches, disenchantPlayerCard, exchangeCurrency, checkin, listAnnouncements, createAnnouncement } from '../../utils/database';
import { joinMatchQueue, leaveMatchQueue, checkMatchStatus, submitGameAction, pollGameActions } from '../../utils/database';
import { handleHttpSubmitViaHub } from '../../utils/realtime_hub';
import { createSupportTicket, listSupportTickets, closeSupportTicket, prisma, setPlayerSandboxPayment, markPaymentOrder, expireStalePaymentOrders } from '../../utils/database';
import { createPaymentToken, sanitizeReturnUrl, getSignatureSource, handleUserValidation, resolveXsollaAmount, GEM_SKU_MAP, GEM_PRICE_MAP, GEM_PRICE_MAP_BY_SKU, validateXsollaUserToken, isXsollaTestUserId, isDryRunNotification, XSOLLA_TEST_USER_ID } from '../../utils/xsolla';
import { analyticsDashboardHtml } from '../../utils/analytics_dashboard';
import { txnContextFrom, toCents } from '../../utils/txn_context';

/** 从请求提取可追溯上下文（设备/IP/UA/版本）。取不到不影响业务。 */
function reqCtx(event: any) {
  const h = (k: string) => (getRequestHeader(event, k) || '') as string;
  return txnContextFrom({
    'x-forwarded-for': h('x-forwarded-for'),
    'cf-connecting-ip': h('cf-connecting-ip'),
    'x-real-ip': h('x-real-ip'),
    'true-client-ip': h('true-client-ip'),
    'user-agent': h('user-agent'),
    'x-device-id': h('x-device-id'),
    'x-client-version': h('x-client-version'),
    'x-client-platform': h('x-client-platform'),
  });
}
import { buildReport } from '../../utils/analytics_report';

/** 埋点事件白名单：与 lib/data/analytics/analytics_event.dart 的 Ev 保持一致 */
const ANALYTICS_EVENTS = new Set([
  'app_boot', 'web_load', 'web_stuck', 'home_ready',
  'tutorial_show', 'tutorial_done',
  'battle_start', 'battle_begin', 'battle_end',
  'match_start', 'match_found', 'match_fallback_ai', 'match_cancel',
  'day_return', 'l10n_miss',
]);

/** 客服后台鉴权：x-admin-key 头或 ?key= 查询参数，需配置 SUPPORT_ADMIN_KEY */
function isSupportAdmin(event: any): boolean {
  const key = getQuery(event).key || getRequestHeader(event, 'x-admin-key') || '';
  return !!process.env.SUPPORT_ADMIN_KEY && key === process.env.SUPPORT_ADMIN_KEY;
}

export default defineEventHandler(async (event) => {
  const method = event.method;
  // event.path 在 h3/Nitro 含 query string，先剥离，避免 split('/').pop() 解析 odID 时带上 ?xxx
  const path = event.path.split('?')[0];
  // 请求日志：默认开（测试阶段）；上线后设 LOG_REQUESTS=false 关闭；错误日志始终保留
  if (process.env.LOG_REQUESTS !== 'false') console.log('[API]', method, path);
  
  // CORS：回显具体 Origin 而不是 '*'。
  // 原因：埋点走 navigator.sendBeacon，而 sendBeacon 按规范**强制** credentials=include，
  // 浏览器此时会拒绝 Access-Control-Allow-Origin: '*'（"must not be the wildcard '*'
  // when the request's credentials mode is 'include'"）。回显 Origin + 允许凭证即可，
  // 对不使用凭证的普通 fetch 请求同样有效（仍是全放行，只是换了写法）。
  const origin = getRequestHeader(event, 'origin');
  // 预检请求里浏览器会列出它真正想发的头，原样回显最稳。
  // 写死白名单踩过坑：Godot 客户端的 HTTPRequest 每个请求都带 Accept: application/json，
  // 而这里原来只写了 Content-Type / Authorization，预检直接判不通过，
  // 浏览器连请求都不发——表现就是「登录点了没反应」，服务端日志里干干净净什么都没有。
  // 回显有回退值，避免没有该头时变成空列表把普通请求也挡掉。
  const requestedHeaders = getRequestHeader(event, 'access-control-request-headers');
  setResponseHeaders(event, {
    'Access-Control-Allow-Origin': origin || '*',
    'Access-Control-Allow-Credentials': 'true',
    // 回显 Origin 后必须声明 Vary，否则 CDN/中间层会把某个 Origin 的响应
    // 缓存给另一个 Origin，造成随机 CORS 失败。
    'Vary': 'Origin',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': requestedHeaders || 'Content-Type, Authorization, Accept',
    'Access-Control-Max-Age': '86400',
  });
  
  if (method === 'OPTIONS') {
    return { status: 'ok' };
  }
  
  try {
    if (path === '/api/auth/guest' && method === 'POST') {
      const body = await readBody(event);
      return await guestLogin(body.name || `玩家${Date.now() % 10000}`);
    }

    // 设备登录（iOS 匿名 IAP）：device_id 幂等
    if (path === '/api/auth/device' && method === 'POST') {
      const { deviceId } = await readBody(event);
      if (!deviceId || typeof deviceId !== 'string' || deviceId.length < 8) return { error: '无效的设备标识' };
      return await deviceLogin(deviceId);
    }

    // 删除账号（彻底删除）：需登录
    if (path === '/api/auth/delete' && method === 'POST') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      return await deleteAccount(token.playerId);
    }

    if (path === '/api/auth/register' && method === 'POST') {
      const { email, password, name, referrerId, migrateToken } = await readBody(event);
      if (!email || !password) return { error: '邮箱和密码不能为空' };
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return { error: '邮箱格式不正确' };
      if (password.length < 6) return { error: '密码至少6位' };
      return await register(email, password, name || email.split('@')[0], referrerId, migrateToken);
    }

    if (path === '/api/auth/login' && method === 'POST') {
      const { email, password } = await readBody(event);
      if (!email || !password) return { error: '邮箱和密码不能为空' };
      return await login(email, password);
    }

    // ── Xsolla / 第三方平台登录（邮箱合并） ──
    if (path === '/api/auth/xsolla' && method === 'POST') {
      const { token } = await readBody(event);
      if (!token) return { error: '缺少 token' };
      const xsollaUser = await validateXsollaUserToken(token);
      if (!xsollaUser) return { error: 'Xsolla token 无效或已过期' };
      return await platformLogin({
        platform: 'xsolla',
        platformUserId: xsollaUser.sub,
        email: xsollaUser.email || null,
        name: xsollaUser.name || null,
      });
    }
    
    if (path.startsWith('/api/player/') && method === 'GET') {
      const odID = path.split('/').pop()!;
      return await getPlayerProfile(odID) || { error: 'Player not found' };
    }
    
    if (path === '/api/card/disenchant' && method === 'POST') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { baseId, gems, gold, rewardId } = await readBody(event);
      return await disenchantPlayerCard(token.playerId, String(baseId || ''),
        Number(gems) || 0, Number(gold) || 0, String(rewardId || ''));
    }

    if (path === '/api/match/record' && method === 'POST') {
      // 兼容两种客户端：
      //   * Godot（新）：带 Bearer token，身份只认 token；
      //   * Flutter（线上）：不带 Authorization，只在 body 里传 odID。
      // 加严鉴权时只认 token，会把线上 Flutter 的对局上报打成 401，
      // 而它是 fire-and-forget，玩家侧完全无感，服务端 matches 表直接断流。
      // 这里 token 优先，没有 token 才回落到 body.odID。
      const auth = getRequestHeader(event, 'authorization');
      const b = await readBody(event);
      let playerId = '';
      if (auth?.startsWith('Bearer ')) {
        const token = verifyToken(auth.slice(7));
        if (!token) return { error: 'Invalid token' };
        playerId = token.playerId;
      } else {
        playerId = String((b && b.odID) || '');
      }
      if (!playerId) return { error: 'Unauthorized' };
      return await recordMatch(playerId, b || {});
    }

    if (path === '/api/match/list' && method === 'GET') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const limit = Number(getRequestHeader(event, 'x-limit') || 20) || 20;
      return await listMatches(token.playerId, limit);
    }

    if (path === '/api/player/update-stats' && method === 'POST') {
      // 必须用 token 里的 playerId，不能信 body 里的 odID。
      // 之前这里直接 updatePlayerStats(odID) —— 任何人一条 curl 就能改任何人的
      // 战绩和 ELO（实测未登录把沙盒号 wins 从 0 刷成 1）。
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { won, opponentRating, matchId } = await readBody(event);
      const updated = await updatePlayerStats(token.playerId, Boolean(won),
        Number(opponentRating) || undefined, String(matchId || ''));
      if (!updated) return { error: 'player not found' };
      // 只回客户端需要的字段，别把整行 Player 甩出去
      return {
        id: updated.id, name: updated.name, won: Boolean(won),
        wins: updated.wins, losses: updated.losses,
        elo: updated.elo, rank: updated.rank,
      };
    }

    
    // 版本更新提醒：客户端拿它和自己的版本号比较，决定要不要弹「发现新版本」。
    // 发布时只需要把 APP_VERSION 环境变量改成新版本；APP_MIN_VERSION 用于强制更新。
    if (path === '/api/version' && method === 'GET') {
      return {
        version: process.env.APP_VERSION || '1.2.0',
        minSupported: process.env.APP_MIN_VERSION || '1.0.0',
        urls: {
          ios: 'https://apps.apple.com/app/id6782076699',
          android: 'https://play.google.com/store/apps/details?id=com.zgcard.warring_states_card',
          web: 'https://wscard.games',
        },
      };
    }

    // 周期榜单：?metric=wins|gold&period=day|week|month&odID=xxx
    // 与 /api/leaderboard（ELO 总榜）并存；返回 {metric, period, board:{list,myRank,myScore}}
    if (path === '/api/rankings' && method === 'GET') {
      const q = getQuery(event);
      return await getRankings({
        metric: q.metric,
        period: q.period,
        odID: q.odID ? String(q.odID) : undefined,
        limit: parseInt(String(q.limit || '100')) || 100,
      });
    }

    if (path === '/api/leaderboard' && method === 'GET') {
      const limit = parseInt(getQuery(event).limit as string) || 100;
      return await getLeaderboard(limit);
    }
    
    if (path.startsWith('/api/rank/') && method === 'GET') {
      const odID = path.split('/').pop()!;
      return { odID, rank: await getPlayerRank(odID) };
    }
    
    if (path === '/api/match/join' && method === 'POST') {
      const body = await readBody(event);
      return await joinMatchQueue({
        odID: body.odID,
        odName: body.odName,
        odHeroId: body.odHeroId,
        rating: body.rating || 1000,
      });
    }
    
    if (path === '/api/match/leave' && method === 'POST') {
      const { odID } = await readBody(event);
      await leaveMatchQueue(odID);
      return { success: true };
    }
    
    if (path === '/api/match/check' && method === 'POST') {
      const { odID, odHeroId, rating } = await readBody(event);
      return await checkMatchStatus(odID, odHeroId, rating);
    }
    
    // Game actions
    if (method === 'POST' && path.endsWith('/game/submit-action')) {
      // 联机动作必须由登录玩家本人提交：服务端不信任 body.odID，只认 Bearer token 身份
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const body = await readBody(event);
      if (String(body.odID || '') !== String(token.playerId)) return { error: 'Forbidden' };
      // 优先走实时中枢（统一服务端 seq + 权威回合时钟 + WS 广播 + 异步落库）；异常时兜底旧写库路径
      const viaHub = await handleHttpSubmitViaHub(String(body.matchId || ''), token.playerId, body.action).catch(() => null);
      if (viaHub) return viaHub;
      return await submitGameAction(body.matchId, token.playerId, body.seq, body.action);
    }

    if (method === 'POST' && path.endsWith('/game/poll-actions')) {
      const body = await readBody(event);
      return await pollGameActions(body.matchId, body.after || 0, Number(body.wait) || 0);
    }

    // === 资产 ===
    if (method === 'POST' && path.endsWith('/balance/verify-iap')) {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };

      const { odID, receipt, productId, transactionId } = await readBody(event);
      if (odID !== token.playerId) return { error: 'Forbidden' };
      return await verifyIAPReceipt(odID, receipt, productId, transactionId);
    }

    if (method === 'POST' && path === '/api/balance/exchange') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { gemsCost, goldReward, rewardId } = await readBody(event);
      return await exchangeCurrency(token.playerId, Number(gemsCost) || 0,
        Number(goldReward) || 0, String(rewardId || ''));
    }

    if (method === 'POST' && path.endsWith('/balance/sync')) {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { odID, gems, gold } = await readBody(event);
      if (odID !== token.playerId) return { error: 'Forbidden' };
      return await syncBalance(odID, Number(gems) || 0, Number(gold) || 0);
    }

    // === 存档云同步（完整资产回滚，跨设备） ===
    if (method === 'PUT' && path.endsWith('/save')) {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { odID, save, baseUpdatedAt, baseVersion } = await readBody(event);
      if (odID !== token.playerId) return { error: 'Forbidden' };
      const result = await savePlayerArchive(odID, save,
        String(baseUpdatedAt || ''), Number(baseVersion) || 0);
      if (result && (result as any).conflict) {
        setResponseStatus(event, 409);
        return { error: 'save version conflict', serverUpdatedAt: (result as any).serverUpdatedAt };
      }
      return result;
    }

    if (method === 'POST' && (path === '/api/shop/buy-card' || path === '/api/shop/buy-hero' || path === '/api/shop/buy-cardback')) {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { assetId, cost, currency } = await readBody(event);
      if (!assetId || typeof assetId !== 'string') return { error: 'assetId required' };
      const kind = path.endsWith('/buy-hero') ? 'hero' : path.endsWith('/buy-cardback') ? 'cardback' : 'card';
      return await purchasePlayerAsset(token.playerId, kind, assetId, Number(cost) || 0, currency === 'gem' ? 'gem' : 'gold');
    }

    if (method === 'POST' && path === '/api/shop/unlock-premium') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { cost } = await readBody(event);
      return await unlockBattlePassPremium(token.playerId, Number(cost) || 0);
    }

    if (method === 'GET' && path === '/api/save/version') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      return await getPlayerSaveVersion(token.playerId);
    }

    if (method === 'GET' && path.endsWith('/save')) {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      return await getPlayerArchive(token.playerId);
    }

    if (method === 'POST' && path.endsWith('/balance/add-gems')) {
      // 【SEC-16 / 线上实测 P0】这个 HTTP 入口曾经无鉴权、无金额校验，任何人都能给任意账号凭空加钻。
      // 服务端自己的奖励（注册/邀请）都直接调数据库层 addGems()，客户端没有合法调用方；
      // 真正需要“客户端触发入账”的只有 IAP 核销与 Xsolla webhook 两条已验签通道。
      // 因此直接关闭该入口，而不是只加 token（否则任何登录用户仍可给自己刷钻）。
      console.warn('[SEC] blocked client call to /api/balance/add-gems');
      setResponseStatus(event, 403);
      return { error: 'Forbidden: add-gems is disabled' };
    }

    if (method === 'POST' && path.endsWith('/balance/spend-gems')) {
      // 【线上实测 P0】曾经无鉴权、信任 body.odID → 可恶意掏空任意玩家钻石。身份只认 Bearer token。
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token || !token.playerId) return { error: 'Invalid token' };
      const { odID, amount, detail } = await readBody(event);
      if (odID && String(odID) !== token.playerId) return { error: 'Forbidden' };
      return await spendGems(token.playerId, Number(amount) || 0, String(detail || ''), reqCtx(event));
    }

    if (method === 'POST' && path.endsWith('/balance/add-gold')) {
      // 【SEC-15 / RK-01】加金币是入账接口，必须鉴权：身份只认 token，
      // 不再相信 body 里自报的 odID（否则任何人一条 curl 就能给任意玩家加钱）。
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { odID, amount, detail, rewardId } = await readBody(event);
      // 允许 body 省略 odID（用 token 身份）；若显式带了却与 token 不符，拒绝。
      if (odID && String(odID) !== token.playerId) return { error: 'Forbidden' };
      return await addGold(token.playerId, Number(amount) || 0,
        String(detail || ''), String(rewardId || ''), reqCtx(event));
    }

    if (method === 'POST' && path.endsWith('/balance/spend-gold')) {
      // 【线上实测 P0】同 spend-gems：必须登录，身份只认 token。
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token || !token.playerId) return { error: 'Invalid token' };
      const { odID, amount, detail } = await readBody(event);
      if (odID && String(odID) !== token.playerId) return { error: 'Forbidden' };
      return await spendGold(token.playerId, Number(amount) || 0, String(detail || ''), reqCtx(event));
    }

    if (method === 'GET' && path.includes('/balance/get/')) {
      const odID = path.split('/').pop()!;
      return await getBalance(odID);
    }

    if (method === 'GET' && path.includes('/balance/transactions/')) {
      // 【线上实测 P1】曾经无鉴权按 odID 返回任意玩家的完整资金流水（金额/余额/设备/IP）。
      // 现在必须带自己的 Bearer token；Godot 客户端的 Api.transactions 已同步带鉴权。
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token || !token.playerId) return { error: 'Invalid token' };
      const odID = decodeURIComponent(path.split('/').pop() || '');
      if (odID !== token.playerId) return { error: 'Forbidden' };
      const days = Number(getQuery(event).days) || 0;
      return await getTransactions(odID, Math.min(Math.max(days, 0), 3650));
    }

    // === 客服工单 ===
    if (method === 'POST' && path === '/api/support/tickets') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const { message, category, contact, platform } = await readBody(event);
      if (!message || typeof message !== 'string' || message.trim().length === 0) return { error: 'message required' };
      if (message.length > 2000) return { error: 'message too long' };
      return await createSupportTicket(token.playerId, {
        message: message.trim(),
        category: typeof category === 'string' ? category : undefined,
        contact: typeof contact === 'string' ? contact : undefined,
        platform: typeof platform === 'string' ? platform : undefined,
      });
    }

    if (method === 'GET' && path === '/api/support/tickets') {
      if (!isSupportAdmin(event)) { setResponseStatus(event, 403); return { error: 'Forbidden' }; }
      return await listSupportTickets(getQuery(event).status as string | undefined);
    }

    if (method === 'POST' && path.includes('/support/tickets/') && path.endsWith('/close')) {
      if (!isSupportAdmin(event)) { setResponseStatus(event, 403); return { error: 'Forbidden' }; }
      return await closeSupportTicket(path.split('/').pop()!);
    }

    // === Xsolla 支付 ===
    // 查询该玩家在指定时间后是否有 Xsolla 入账记录（webhook 校验+发钻成功的直接结果）
    if (path.startsWith('/api/payment/recent/') && method === 'GET') {
      // 【线上实测 P1】曾无鉴权泄漏任意玩家的充值到账情况；现在必须登录且只能查自己。
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token || !token.playerId) return { error: 'Invalid token' };
      const odID = decodeURIComponent(path.split('/').pop() || '');
      if (odID !== token.playerId) return { error: 'Forbidden' };
      const after = Number(getQuery(event).after) || 0;
      const txn = await prisma.transaction.findFirst({
        where: {
          playerId: odID,
          detail: 'Xsolla购买',
          createdAt: { gt: new Date(after) },
        },
        orderBy: { createdAt: 'desc' },
      });
      return {
        credited: !!txn,
        amount: txn?.amount ?? 0,
        createdAt: txn?.createdAt ?? null,
      };
    }

    // 付款跳回后前端来问结果。这是「玩家已付款」这条链路的兜底：
    // webhook 没到（Xsolla 侧没推、网络丢了、我们部署重启）时，
    // 前端仍能拿到明确答复，而不是让玩家对着没变化的余额干瞪眼。
    if (path === '/api/payment/order-status' && method === 'GET') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };

      const q = getQuery(event);
      const invoiceId = String(q.invoice ?? '').trim();
      const orderId = String(q.order ?? '').trim();
      if (!invoiceId && !orderId) return { error: 'invoice or order required' };

      // 惰性清理该玩家超时未支付的 pending 单（默认 24h），避免一直显示「进行中」
      await expireStalePaymentOrders(token.playerId).catch(() => {});
      // 只允许查自己的单，避免拿别人 invoice 探余额
      const order = await prisma.paymentOrder.findFirst({
        where: {
          playerId: token.playerId,
          ...(invoiceId ? { invoiceId } : { id: orderId }),
        },
        orderBy: { createdAt: 'desc' },
      });
      if (!order) {
        // 【支付正确性】查不到这笔订单就如实回 unknown。
        // 旧逻辑会拿「该玩家最近任意一笔 Xsolla 入账流水」冒充本单已付款：
        // 玩家上一单到账后再点一次购买、订单号传错/未落库时，会看到 paid+credited=true 的假成功。
        // 现在客户端收到 unknown 后会继续走 payment_recent(after=发起支付时刻) 兜底，不会误报。
        return { status: 'unknown', credited: false, gems: 0 };
      }
      return {
        status: order.status,
        credited: order.status === 'paid',
        gems: order.gems,
        sku: order.sku,
        amount: order.amount,
        invoiceId: order.invoiceId,
        note: order.note,
        createdAt: order.createdAt,
      };
    }

    // 玩家自己的充值订单列表。
    //
    // 为什么要单独开一个接口：交易记录页原本只拉「流水」(transactions)，
    // 而流水只记到账成功的那几笔。玩家付了钱却没到账时，恰恰看不到任何
    // 失败/进行中的单——这正是排查「充了钱没到账」时最需要的信息。
    // 订单是玩家侧的账本视图，必须自成一体，不能只靠已到账的流水倒推。
    if (path === '/api/payment/my-orders' && method === 'GET') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };

      const q = getQuery(event);
      const take = Math.min(Math.max(Number(q.limit) || 50, 1), 200);
      await expireStalePaymentOrders(token.playerId).catch(() => {});
      const rows = await prisma.paymentOrder.findMany({
        where: { playerId: token.playerId },
        orderBy: { createdAt: 'desc' },
        take,
      });
      return {
        count: rows.length,
        orders: rows.map((r) => ({
          id: r.id,
          createdAt: r.createdAt,
          updatedAt: r.updatedAt,
          sku: r.sku,
          gems: r.gems,
          amount: r.amount,
          currency: r.currency,
          status: r.status,
          sandbox: r.sandbox,
          invoiceId: r.invoiceId,
          transactionId: r.transactionId,
          note: r.note,
        })),
      };
    }

    if (path === '/api/payment/create-token' && method === 'POST') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };

      const { sku, returnUrl } = await readBody(event);
      if (!GEM_SKU_MAP[sku]) return { error: 'Invalid SKU' };

      // 【线上实测 P0】getPlayerProfile 是给排行榜/联机用的安全白名单，显式 select 不含 email，
      // 这里曾误用它判断邮箱 → email 恒为 undefined → 所有账号下单都报
      // "Registered email account required"，充值入口 100% 失败。
      // 付款相关字段必须直接查库取：email / sandboxPayment / name。
      const payPlayer = await prisma.player.findUnique({
        where: { id: token.playerId },
        select: { email: true, sandboxPayment: true, name: true },
      });
      const player = payPlayer;
      if (!payPlayer?.email) return { error: 'Registered email account required' };
      // 沙盒/生产由账号决定，不接受客户端传参：
      // 沙盒订单不扣真钱，但 webhook 照样回调、服务端照样发钻石，
      // 让客户端说了算等于把「改个请求头换免费钻石」这个口子敞开。
      // 测试账号在库里把 players.sandbox_payment 置 true 即可，互不影响线上玩家。
      const sandboxFlag = Boolean((player as any)?.sandboxPayment);
      // 回跳地址收敛到白名单域名：Godot 版在 /g/ 下付款要回到 /g/，Flutter 版回根路径
      const returnUrlSafe = sanitizeReturnUrl(returnUrl);

      // 先落一条 pending 订单再去拿支付令牌。
      // 顺序很关键：如果反过来（先建令牌再落库），令牌创建成功但那一步失败了，
      // 玩家付了钱我们对这笔单子一无所知。先落库，最坏是多一条 pending 记录。
      // 顺手清理该玩家超过 TTL 的旧 pending 单，避免重复点击累积
      await expireStalePaymentOrders(token.playerId).catch(() => {});
      const order = await prisma.paymentOrder.create({
        data: {
          playerId: token.playerId,
          sku,
          gems: GEM_SKU_MAP[sku],
          amount: GEM_PRICE_MAP_BY_SKU[sku] ?? 0,
          status: 'pending',
          sandbox: sandboxFlag,
        },
      });

      const result = await createPaymentToken(
        token.playerId, sku, (player as any)?.name, (player as any).email, sandboxFlag, returnUrlSafe,
      );
      if ('error' in result) {
        // 连支付页都没打开，玩家不可能付钱，直接把订单标失败，别留 pending 污染对账
        await prisma.paymentOrder
          .update({ where: { id: order.id }, data: { status: 'failed', note: String(result.error).slice(0, 400) } })
          .catch(() => {});
        return result;
      }
      return { ...result, orderId: order.id };
    }

    if (path === '/api/payment/webhook' && method === 'POST') {
      // 进门先无条件记一笔，包含来源 IP 和签名头长度。
      // 之前签名失败是静默 return 的，如果 Xsolla 换了把没配到我们这儿的密钥
      // 来签，请求会被无声拒掉，服务端日志里一片空白——排查时等于瞎了。
      const peer =
        getRequestHeader(event, 'x-forwarded-for') ||
        getRequestHeader(event, 'cf-connecting-ip') ||
        'unknown';
      const ua = getRequestHeader(event, 'user-agent') || '';
      console.log('[Xsolla][webhook][hit] from=', peer, 'ua=', ua.slice(0, 60));

      const rawBody = await readRawBody(event);
      if (!rawBody) {
        setResponseStatus(event, 400);
        return { error: 'Empty body' };
      }
      // 落库一份原始请求，控制台日志会被 Railway 轮转掉，数据库才是事后能查的
      prisma.xsollaWebhookLog
        .create({
          data: {
            notificationType: 'raw_hit',
            orderId: '',
            userId: '',
            raw: rawBody.slice(0, 4096),
          },
        })
        .catch(() => {});

      const sig = getRequestHeader(event, 'authorization') || '';
      // 记录这次是用哪把密钥验签通过的：生产 / 沙盒 / 失败。
      // 沙盒密钥签出的通知只允许动沙盒账号（见下方 viaSandboxKey 分支）——
      // 它同样能签出合法 order_paid，不设限就等于给真实玩家留了个刷钻后门。
      const sigSource = getSignatureSource(rawBody, sig);
      const sigOk = sigSource !== null;
      const viaSandboxKey = sigSource === 'sandbox';
      console.log('[Xsolla][webhook]', 'notification=', rawBody.slice(0, 60), 'sigOk=', sigOk, 'keySource=', sigSource);
      if (!sigOk) {
        console.error('[Xsolla][webhook] INVALID_SIGNATURE from', sig.slice(0, 24), '...');
        setResponseStatus(event, 400);
        return { error: { code: 'INVALID_SIGNATURE', message: 'Signature mismatch' } };
      }

      const data = JSON.parse(rawBody);
      const nt = data.notification_type;
      console.log('[Xsolla][webhook] type=', nt, 'user=', data.user?.id?.value ?? data.user?.id ?? data.user?.external_id, 'payload=', JSON.stringify(data).slice(0, 1200));

      // 落一条原始记录：Railway 日志滚动很快，付款出问题时光看日志根本追不到
      // 「Xsolla 到底发没发、发的是什么」。这里只存类型和前 4KB 原文，够排查又不撑库。
      try {
        await prisma.xsollaWebhookLog.create({
          data: {
            notificationType: String(nt ?? 'unknown'),
            orderId: String(data.order?.id ?? data.transaction?.id ?? ''),
            userId: String(data.user?.id?.value ?? data.user?.id ?? ''),
            raw: rawBody.slice(0, 4096),
          },
        });
      } catch (e: any) {
        // 记不下来不能挡着入账：这只是排查用的旁路
        console.error('[Xsolla][webhook] log failed:', e?.message);
      }

      if (nt === 'user_validation') {
        // 后台「测试」套件里「现有用户」那条固定发 user.id=1111 并断言 200。
        // 它是占位用户，库里不会有，必须先认下来，否则这一项永远是红的。
        if (isXsollaTestUserId(data?.user?.id)) {
          const testId = String(XSOLLA_TEST_USER_ID);
          console.log('[Xsolla][user_validation] 后台自检占位用户', testId, '-> 200');
          return { user: { id: testId } };
        }
        const result = await handleUserValidation(data, (id) => getPlayerProfile(id));
        setResponseStatus(event, result.status);
        return result.body;
      }

      if (nt === 'order_paid' || nt === 'payment') {
        const odID = data.user?.id?.value ?? data.user?.id ?? data.user?.external_id;
        const txnId = String(data.transaction?.id ?? data.billing?.transaction?.id ?? data.notification_id);
        if (!txnId || txnId === 'undefined') {
          console.error('[Xsolla][order_paid] missing transaction id, return 500 for retry');
          setResponseStatus(event, 500);
          return { error: 'Missing transaction id' };
        }

        // 后台「测试」套件签发的通知带 transaction.dry_run=1，金额/用户都是占位值。
        // 套件只要一个 200，不代表真收款：不入账、不改订单，直接收口。
        if (isDryRunNotification(data)) {
          console.log('[Xsolla][order_paid] dry_run=1（后台自检通知）-> 200，不入账',
            'user=', odID, 'txn=', txnId);
          setResponseStatus(event, 200);
          return { ok: true, dryRun: true };
        }

        // 沙盒密钥只能给沙盒账号入账：真实玩家即使拿到沙盒密钥也刷不出钻石。
        // 这里返回 200 而不是 4xx —— 4xx 会让 Xsolla 反复重试一条注定失败的
        // 通知，既刷日志又没意义。拒绝的事实记在 warn 里备查。
        if (viaSandboxKey) {
          const target = odID ? await getPlayerProfile(String(odID)) : null;
          if (!(target as any)?.sandboxPayment) {
            console.warn(
              '[Xsolla][order_paid] REJECTED test-key notification for non-sandbox account',
              'user=', odID, 'txn=', txnId,
            );
            setResponseStatus(event, 200);
            return { ok: false, reason: 'sandbox key may only credit sandbox accounts' };
          }
        }

        // 套餐模式：商店已售数量优先；目录模式：SKU 映射
        let amount = resolveXsollaAmount(data);

        // 旧版 payment 事件不带 virtual_currency，只带 purchase.total.amount，
        // 光靠 payload 解析不出该发多少钻 —— 而项目级 webhook 推的恰恰是这种。
        // 这时用「金额 + 玩家 + 最近 pending 单」反查我们自己建的订单，
        // 拿到 sku 再换算钻数。查不到才认定真的无法处理。
        let recoveredOrder: any = null;
        if (amount <= 0 && odID) {
          const paid = Number(
            data?.purchase?.total?.amount ?? data?.purchase?.checkout?.amount ?? 0,
          );
          if (Number.isFinite(paid) && paid > 0) {
            const cand = await prisma.paymentOrder.findFirst({
              where: {
                playerId: String(odID),
                status: 'pending',
                createdAt: { gt: new Date(Date.now() - 6 * 60 * 60 * 1000) },
              },
              orderBy: { createdAt: 'desc' },
            });
            // 金额差控制在 1 美分内，避免把 $9.99 的单匹配到 $0.99 上去
            if (cand && Math.abs(Number(cand.amount) - paid) <= 0.01) {
              recoveredOrder = cand;
              amount = cand.gems;
              console.warn(
                '[Xsolla][payment] 由订单表反查补全',
                'orderId=', cand.id, 'sku=', cand.sku, 'gems=', cand.gems, 'paid=', paid,
              );
            }
          }
        }

        if (!odID || amount <= 0) {
          // Xsolla 后台「测试 Webhook」会用任意金额（例如 1111）构造
          // dry_run=1 的「正确支付」通知，断言只要求 HTTP 200。它不是真实购买，
          // 没有可映射的套餐时回 200 且不入账即可；回 500 会让测试项判失败，
          // 并触发 Xsolla 对一条永远无法处理的通知反复重试。
          // 真实付款（无 dry_run）仍保持 500 → 重试 + 完整日志。
          if (Number(data?.transaction?.dry_run ?? 0) === 1) {
            console.warn(
              '[Xsolla][payment] dry_run test notification has no matching package',
              'user=', odID, 'txn=', txnId,
            );
            setResponseStatus(event, 200);
            return { ok: true, dry_run: true, reason: 'no matching package' };
          }
          // 解析失败不允许静默 204（Xsolla 不会重试 → 钻石永久丢失）：返回 500 触发重试并留完整日志
          console.error('[Xsolla][order_paid] PARSE_FAILED', 'odID=', odID, 'amount=', amount, 'txn=', txnId, 'payload=', JSON.stringify(data));
          setResponseStatus(event, 500);
          return { error: 'cannot resolve odID or amount' };
        }
        // 记账上下文：金额 / SKU / 订单号 / 是否沙盒 / 真实 IP。
        // 之前这里只传钻数，事后想核对「付了多少钱、买的哪档」无据可查。
        const payCtx = reqCtx(event);
        const vc: any = (data?.purchase?.virtual_currency) || {};
        const purchaseTotal: any = data?.purchase?.total || data?.purchase?.checkout || {};
        payCtx.sku = vc?.sku
          ? String(vc.sku).slice(0, 64)
          : (recoveredOrder ? String(recoveredOrder.sku).slice(0, 64) : undefined);
        payCtx.orderId = String(txnId).slice(0, 64);
        // 法币金额取 purchase.total（实付），没有再退到 checkout
        const paidAmt = Number(purchaseTotal?.amount ?? vc?.amount ?? 0);
        if (Number.isFinite(paidAmt) && paidAmt > 0) {
          payCtx.amountCents = toCents(paidAmt);
          payCtx.currencyCode = String(purchaseTotal?.currency || 'USD').slice(0, 8);
        }
        payCtx.isSandbox = viaSandboxKey;
        payCtx.platform = 'xsolla';

        // 同步处理：失败返回 500，Xsolla 会重试；成功返回 204
        try {
          const result = await addGemsFromXsolla(odID, amount, txnId, payCtx);
          console.log('[Xsolla][order_paid]', 'odID=', odID, 'amount=', amount, 'txn=', txnId, 'result=', JSON.stringify(result));
          if ('error' in result && result.error) {
            console.error('[Xsolla] addGems error:', result.error);
            await markPaymentOrder(odID, txnId, data, 'failed', String(result.error)).catch(() => {});
            setResponseStatus(event, 500);
            return { error: result.error };
          }
          // 钻石已入账，订单收口。这里用 try 包住：订单表更新失败不该让整条
          // 通知返回 500 —— 那会导致 Xsolla 重试，而 addGemsFromXsolla 幂等，
          // 重试不会重复发钻，但会白白多跑一轮。
          await markPaymentOrder(odID, txnId, data, 'paid', '').catch((e) => {
            console.error('[Xsolla] markPaymentOrder failed:', e?.message);
          });
        } catch (e: any) {
          console.error('[Xsolla] addGems exception:', e);
          setResponseStatus(event, 500);
          return { error: 'internal error' };
        }
      }

      // 走到这里说明这个通知类型我们没有专门处理。
      // 以前是静默 204，结果「付了钱没到账」时完全看不出 Xsolla 发了什么类型——
      // 显式记一笔，下次排查直接从 /api/admin/xsolla-webhooks 里看。
      if (nt !== 'order_paid' && nt !== 'payment' && nt !== 'user_validation') {
        console.warn('[Xsolla][webhook] UNHANDLED type=', nt);
      }

      // 成功返回 200。依据 Xsolla 后台「测试 webhook」的实际断言：
      // user_validation / payment 的成功场景都要求 HTTP 200。
      // 之前回 204 会让后台测试项直接失败。200 同样是官方认可的成功码。
      setResponseStatus(event, 200);
      return { ok: true };
    }

    // ── 每日打卡（需登录） ──
    if (path === '/api/checkin' && method === 'POST') {
      const auth = getRequestHeader(event, 'authorization');
      if (!auth || !auth.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      // token 失效/伪造时 verifyToken 拿不到 playerId，直接抛会被外层 catch
      // 包成 {error}，客户端再当成「+0 金币」。这里显式回 success:false。
      if (!token || !token.playerId) return { success: false, error: 'invalid token' };
      return await checkin(token.playerId);
    }

    // ── 系统公告（公开，按语言返回） ──
    if (path === '/api/announcements' && method === 'GET') {
      const lang = getQuery(event).lang as string | undefined;
      return await listAnnouncements(lang && lang.length <= 16 ? lang : 'zh');
    }

    // ── 后台管理：新增公告（x-admin-key 头 / ?key= 鉴权） ──────────
    if (path === '/api/admin/announcements' && method === 'POST') {
      if (!isSupportAdmin(event)) {
        throw createError({ statusCode: 403, message: 'Forbidden' });
      }
      const body = await readBody(event);
      return await createAnnouncement(body);
    }

    // ── 后台管理：设置账号的支付环境（x-admin-key 头 / ?key= 鉴权） ──────
    // 测试账号打开沙盒后，付真钱不会扣，钻石照常到账，方便反复验证购买链路。
    if (path === '/api/admin/sandbox-payment' && method === 'POST') {
      if (!isSupportAdmin(event)) {
        throw createError({ statusCode: 403, message: 'Forbidden' });
      }
      const { email, enabled } = await readBody(event);
      if (!email) throw createError({ statusCode: 400, message: 'email required' });
      const result = await setPlayerSandboxPayment(email, enabled !== false);
      if (!result) throw createError({ statusCode: 404, message: 'player not found' });
      return { ok: true, ...result };
    }

    // ── 后台管理：手工补单（webhook 丢了但 Xsolla 实际已收款） ──
    // 用途：玩家截图显示 Xsolla「支付成功」+ 交易号，但我们一条通知都没收到。
    // 这时凭 Xsolla 交易号补发，externalId 用交易号做幂等，
    // 重复调用同一个交易号不会二次发放。
    if (path === '/api/admin/credit-payment' && method === 'POST') {
      if (!isSupportAdmin(event)) {
        throw createError({ statusCode: 403, message: 'Forbidden' });
      }
      const body = await readBody(event);
      const odID = String(body?.odID ?? '').trim();
      const txnId = String(body?.transactionId ?? '').trim();
      const sku = String(body?.sku ?? '').trim();
      const amountHint = Number(body?.amount ?? 0);
      if (!odID || !txnId) {
        throw createError({ statusCode: 400, message: 'odID and transactionId required' });
      }
      // 钻数优先取 SKU 映射（可信），没有 SKU 才用调用方给的数
      const gems = GEM_SKU_MAP[sku] ?? (amountHint > 0 ? amountHint : 0);
      if (!gems) {
        throw createError({ statusCode: 400, message: 'unknown sku and no amount' });
      }
      const res = await addGemsFromXsolla(odID, gems, txnId, {
        sku: sku || 'manual',
        orderId: txnId,
        platform: 'manual-credit',
        isSandbox: true,
        deviceId: 'admin',
      });
      // 顺手把同名 pending 订单标成已付，别让它一直挂着
      if (res?.success) {
        await markPaymentOrder(odID, txnId, {}, 'paid', '后台按交易号补单').catch(() => {});
      }
      return { ok: Boolean(res?.success), gems: res?.gems, before: res?.before, transactionId: txnId };
    }

    // ── 后台管理：查看支付订单（排查「付了钱没到账」） ──
    // 之前只有 order-status 按单号查，玩家报「充了没到账」时
    // 根本不知道他到底建过哪些单、卡在哪一步。
    if (path === '/api/admin/payment-orders' && method === 'GET') {
      if (!isSupportAdmin(event)) {
        throw createError({ statusCode: 403, message: 'Forbidden' });
      }
      const q = getQuery(event);
      const take = Math.min(Number(q.limit) || 20, 100);
      const where: any = {};
      if (q.email) {
        const pl = await prisma.player.findFirst({ where: { email: String(q.email) } });
        if (pl) where.playerId = pl.id;
      }
      if (q.status) where.status = String(q.status);
      const rows = await prisma.paymentOrder.findMany({
        where,
        orderBy: { createdAt: 'desc' },
        take,
      });
      return {
        count: rows.length,
        rows: rows.map((r) => ({
          id: r.id,
          createdAt: r.createdAt,
          sku: r.sku,
          gems: r.gems,
          amount: r.amount,
          status: r.status,
          sandbox: r.sandbox,
          invoiceId: r.invoiceId,
          note: r.note,
        })),
      };
    }

    // ── 后台管理：查看 Xsolla webhook 原始记录（排查付款不到账） ──
    if (path === '/api/admin/xsolla-webhooks' && method === 'GET') {
      if (!isSupportAdmin(event)) {
        throw createError({ statusCode: 403, message: 'Forbidden' });
      }
      const limit = Math.min(Number(getQuery(event).limit) || 20, 100);
      const rows = await prisma.xsollaWebhookLog.findMany({
        orderBy: { createdAt: 'desc' },
        take: limit,
      });
      const summary = await prisma.xsollaWebhookLog.groupBy({
        by: ['notificationType'],
        _count: { _all: true },
      });
      return {
        counts: summary.map((r) => ({ type: r.notificationType, count: r._count._all })),
        rows,
      };
    }

    if (path === '/api/health' && method === 'GET') {
      return { status: 'ok', timestamp: new Date().toISOString() };
    }

    if (method === 'POST' && path.endsWith('/game/submit-action')) {
      // 联机动作必须由登录玩家本人提交：服务端不信任 body.odID，只认 Bearer token 身份
      const auth = getRequestHeader(event, 'authorization');
      if (!auth?.startsWith('Bearer ')) return { error: 'Unauthorized' };
      const token = verifyToken(auth.slice(7));
      if (!token) return { error: 'Invalid token' };
      const body = await readBody(event);
      if (String(body.odID || '') !== String(token.playerId)) return { error: 'Forbidden' };
      // 优先走实时中枢（统一服务端 seq + 权威回合时钟 + WS 广播 + 异步落库）；异常时兜底旧写库路径
      const viaHub = await handleHttpSubmitViaHub(String(body.matchId || ''), token.playerId, body.action).catch(() => null);
      if (viaHub) return viaHub;
      return await submitGameAction(body.matchId, token.playerId, body.seq, body.action);
    }

    if (method === 'POST' && path.endsWith('/game/poll-actions')) {
      const body = await readBody(event);
      return await pollGameActions(body.matchId, body.after || 0, Number(body.wait) || 0);
    }

    // ---- 英雄战绩统计（Flutter hero_stats_screen 调 GET /api/hero-stats）----
    // 之前没有这条路由，该页永远显示「加载失败 HTTP 404」。
    // 玩家身份不入参（Flutter 没带鉴权）：按时间窗统计全服对局。
    if (path === '/api/hero-stats' && method === 'GET') {
      const scope = String(getQuery(event).scope || 'all');
      const sinceMs = scope === 'day' ? 1 : scope === 'week' ? 7 : scope === 'month' ? 30 : 0;
      const since = sinceMs > 0 ? new Date(Date.now() - sinceMs * 86400000) : null;
      const rows = await prisma.match.findMany({
        where: { heroId: { not: null }, ...(since ? { createdAt: { gte: since } } : {}) },
        select: { heroId: true, winnerId: true, playerId: true, damage: true },
        take: 200000,
      });
      const CLASS_BY_PREFIX: Record<string, string> = {
        B: 'bingjia', D: 'daojia', F: 'fajia', M: 'mojia',
        R: 'rujia', Y: 'yinyangjia', Z: 'zonghengjia',
      };
      const classOf = (hid: string) => {
        const seg = hid.split('_')[1] || '';
        return CLASS_BY_PREFIX[seg[0] || ''] || 'neutral';
      };
      const heroes = new Map<string, any>();
      const classes = new Map<string, any>();
      for (const r of rows) {
        const hid = String(r.heroId);
        const cls = classOf(hid);
        const won = r.winnerId === r.playerId;
        const dmg = Number(r.damage) || 0;
        const h = heroes.get(hid) || { heroId: hid, heroClass: cls, matches: 0, wins: 0, losses: 0, totalDamage: 0 };
        h.matches += 1; if (won) h.wins += 1; else h.losses += 1; h.totalDamage += dmg;
        heroes.set(hid, h);
        const c = classes.get(cls) || { heroClass: cls, matches: 0, wins: 0, totalDamage: 0 };
        c.matches += 1; if (won) c.wins += 1; c.totalDamage += dmg;
        classes.set(cls, c);
      }
      const pct = (w: number, n: number) => (n > 0 ? Number(((w / n) * 100).toFixed(1)) : 0);
      const heroList = Array.from(heroes.values())
        .map((h: any) => ({ ...h, winRate: pct(h.wins, h.matches) }))
        .sort((a: any, b: any) => b.matches - a.matches);
      const classList = Array.from(classes.values())
        .map((c: any) => ({ heroClass: c.heroClass, matches: c.matches, winRate: pct(c.wins, c.matches), totalDamage: c.totalDamage }))
        .sort((a: any, b: any) => b.matches - a.matches);
      return { scope, heroes: heroList, classes: classList };
    }

    // ---- 设备信息上报（Flutter 启动/登录/支付回跳各调一次）------------
    // 之前没有这条路由，三次全是 404；匿名设备 → 账号的关联只能靠埋点里的 clientId。
    // 这里按 deviceId upsert，带 playerId 的补报覆盖匿名那次。
    if (path === '/api/device-report' && method === 'POST') {
      const b = await readBody(event);
      const deviceId = String(b?.deviceId || '').trim().slice(0, 64);
      if (!deviceId) return { error: 'deviceId required' };
      const ctx = reqCtx(event);
      const playerId = String(b?.playerId || '').trim();
      const row = await prisma.deviceReport.upsert({
        where: { deviceId },
        update: {
          ...(playerId ? { playerId, playerName: String(b?.playerName || '').slice(0, 64), isGuest: false } : {}),
          deviceModel: String(b?.deviceModel || '').slice(0, 64),
          screen: String(b?.screen || '').slice(0, 32),
          lang: String(b?.lang || '').slice(0, 16),
          tz: String(b?.tz || '').slice(0, 32),
          userAgent: ctx.userAgent || null,
          platform: ctx.platform || null,
          ip: ctx.ipAddress || null,
        },
        create: {
          deviceId,
          playerId: playerId || null,
          playerName: String(b?.playerName || '').slice(0, 64) || null,
          isGuest: b?.isGuest === undefined ? !playerId : Boolean(b.isGuest),
          deviceModel: String(b?.deviceModel || '').slice(0, 64),
          screen: String(b?.screen || '').slice(0, 32),
          lang: String(b?.lang || '').slice(0, 16),
          tz: String(b?.tz || '').slice(0, 32),
          userAgent: ctx.userAgent || null,
          platform: ctx.platform || null,
          ip: ctx.ipAddress || null,
        },
      });
      return { status: 'ok', deviceId: row.deviceId };
    }

    // ---- 广告事件埋点（Web 端收益诊断）-------------------------------
    // 记录每次广告触发的结果，用于分离「流量小」与「广告没展示」两种零收益原因。
    if (path === '/api/ad-event' && method === 'POST') {
      const b = await readBody(event);
      // 把 Godot 旧版的命名归一到 Flutter 口径，避免同一张报表被撕成两半：
      //   placement: gold_bonus → ad_gold_bonus，interstitial → ad_interstitial
      //   outcome:   shown → opened，unavailable → blocked
      const LEGACY_PLACEMENT: Record<string, string> = {
        gold_bonus: 'ad_gold_bonus',
        interstitial: 'ad_interstitial',
      };
      const LEGACY_OUTCOME: Record<string, string> = {
        shown: 'opened',
        unavailable: 'blocked',
      };
      const rawPlacement = String(b?.placement || '').slice(0, 32);
      const rawOutcome = String(b?.outcome || '').slice(0, 32);
      const placement = LEGACY_PLACEMENT[rawPlacement] || rawPlacement;
      const outcome = LEGACY_OUTCOME[rawOutcome] || rawOutcome;
      if (!placement || !outcome) return { error: 'placement/outcome required' };
      await prisma.adEvent.create({
        data: {
          platform: String(b?.platform || 'web').slice(0, 16),
          placement,
          outcome,
          deviceId: b?.deviceId ? String(b.deviceId).slice(0, 64) : null,
        },
      });
      return { status: 'ok' };
    }

    // 汇总：按 位置 × 结果 计数，最近 N 天（默认 30）
    if (path === '/api/ad-stats' && method === 'GET') {
      const days = Math.min(parseInt(getQuery(event).days as string) || 30, 365);
      // 历史行里还有旧命名（改口径前写入的），读的时候一并归到同一组，
      // 否则 2026-12-15 之前的报表数据还是分裂的。
      const rows = await prisma.$queryRaw`
        SELECT
          CASE placement
            WHEN 'gold_bonus' THEN 'ad_gold_bonus'
            WHEN 'interstitial' THEN 'ad_interstitial'
            ELSE placement
          END AS placement,
          CASE outcome
            WHEN 'shown' THEN 'opened'
            WHEN 'unavailable' THEN 'blocked'
            ELSE outcome
          END AS outcome,
          COUNT(*)::int AS count,
          COUNT(DISTINCT device_id)::int AS devices,
          MAX(created_at) AS last_at
        FROM ad_events
        WHERE created_at > NOW() - (${days} || ' days')::interval
        GROUP BY 1, 2
        ORDER BY placement, count DESC`;
      return { days, rows };
    }

    // ---- 产品埋点（漏斗诊断）----------------------------------------
    // 与 /api/ad-event 分开：ad-event 回答「广告有没有展示」，
    // 这里回答「玩家走到哪一步停了」。只接收漏斗节点事件，不做逐点击。
    if (path === '/api/analytics/event' && method === 'POST') {
      const b = await readBody(event);

      // 批量：一次请求最多 50 条，减少移动端请求数。
      // 兼容单条（无 events 数组时，请求体本身即为一条事件）。
      const batch: any[] = Array.isArray(b?.events) ? b.events.slice(0, 50) : [b];
      if (!batch.length) return { error: 'empty batch' };

      // 设备/语言/平台是「整批共享」的，客户端只在请求体外层带一次；
      // 单条事件里也可覆盖（兼容少量特殊场景）。
      const shared = {
        clientId: b?.clientId ? String(b.clientId).slice(0, 64) : null,
        // 登录账号 id（可选）。与 clientId 一起用于把多设备合并成一个用户
        accountId: b?.accountId ? String(b.accountId).slice(0, 64) : null,
        platform: String(b?.platform || 'web').slice(0, 16),
        locale: b?.locale ? String(b.locale).slice(0, 16) : null,
      };

      // 白名单在映射阶段逐个校验：只接受已知事件，防止被刷库写入任意字符串
      const rows = batch.map((e: any) => ({
        name: String(e?.name || '').slice(0, 48),
        clientId: e?.clientId ? String(e.clientId).slice(0, 64) : shared.clientId,
        accountId: e?.accountId ? String(e.accountId).slice(0, 64) : shared.accountId,
        params: e?.params && typeof e.params === 'object' ? e.params : null,
        platform: e?.platform ? String(e.platform).slice(0, 16) : shared.platform,
        locale: e?.locale ? String(e.locale).slice(0, 16) : shared.locale,
        clientTs: Number.isFinite(e?.ts) ? new Date(Number(e.ts)) : null,
      })).filter((r: any) => r.name && ANALYTICS_EVENTS.has(r.name));

      if (!rows.length) return { error: 'no valid events' };
      await prisma.analyticsEvent.createMany({ data: rows });
      return { status: 'ok', stored: rows.length };
    }

    // ---- 埋点分析后台 --------------------------------------------------
    // 为什么不放在 Web 前端：这份后台只有自己人看，塞进 Flutter 包会白占
    // 体积；服务端直接吐一段 HTML，零依赖、零构建，打开链接即用。
    if (path === '/api/analytics/dashboard' && method === 'GET') {
      if (!isSupportAdmin(event)) { setResponseStatus(event, 403); return { error: 'Forbidden' }; }
      setResponseHeader(event, 'content-type', 'text/html; charset=utf-8');
      // 后台页面本身不该被缓存，避免看到过期数据
      setResponseHeader(event, 'cache-control', 'no-store');
      return analyticsDashboardHtml;
    }

    // BI 报表：漏斗 / 趋势 / 留存 / 分段 / 对局质量，一次查完。
    // 必须鉴权：这里能看到真实玩家行为数据，不能公开。
    if (path === '/api/analytics/report' && method === 'GET') {
      if (!isSupportAdmin(event)) { setResponseStatus(event, 403); return { error: 'Forbidden' }; }
      const days = parseInt(getQuery(event).days as string) || 7;
      // includeTest=1 时把自动化测试流量也算进来（排查上报是否通时用）
      const includeTest = getQuery(event).includeTest === '1';
      return await buildReport(days, includeTest);
    }

    console.error('Route not matched:', method, path);
    return { error: 'Not found', path, method };
  } catch (e: any) {
    console.error('API error:', e);
    return { error: e.message || 'Internal error' };
  }
});

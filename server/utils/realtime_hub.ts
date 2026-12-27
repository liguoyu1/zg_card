import { verifyToken, pairOnlineMatch, leaveMatchQueue, getGameRoomInfo, insertServerAction, consumePendingMatch, setTurnStateProvider, getGameRoomReplayHint, pollGameActions } from './database.ts';

/**
 * 实时在线 PK 中枢（WebSocket + 服务器权威回合时钟）。
 *
 * 设计原则（参考 Nakama Active Turn-Based / Colyseus Authoritative Rooms，但直接长在现有 Nitro 进程内）：
 *  1. 控制面与广播面走内存：动作到达即分配服务端全局单调 seq、立即推给房间内所有连接，
 *     不再经过「客户端毫秒时间戳当 seq」「每次请求新建 TLS 连接」「60ms 轮询数据库」。
 *  2. Postgres 只做成员鉴权、匹配落库和动作异步持久化（审计/断线重连/旧客户端兜底），
 *     写库失败或慢查询绝不阻塞实时广播。
 *  3. 回合时钟唯一权威在服务端：turnDeadline 由服务器 epoch 毫秒给出，两端按时钟偏移各自渲染；
 *     超时由服务端统一裁决并广播 end 动作，双方客户端用同一动作推进状态。
 */

const TURN_BUDGET_MS = Math.max(5, Number(process.env.TURN_BUDGET_SEC) || 20) * 1000;
const BUFFER_CAP = 500;

export interface TurnState {
  turnIndex: number;
  activePid: string;
  activeOdID: string;
  startedAt: number;
  deadline: number;
  budgetMs: number;
}

interface RoomState {
  matchId: string;
  players: string[];
  heroIds: string[];
  peers: Map<string, Set<any>>;
  seq: number;
  phase: 'lobby' | 'playing' | 'ended';
  turn: TurnState;
  buffer: any[];
  lastTouch: number;
}

interface ClientSession {
  peer: any;
  playerId: string;
  rooms: Set<string>;
  queued: boolean;
}

const sessions = new Map<string, ClientSession>();
const rooms = new Map<string, RoomState>();
const searchingPeers = new Set<string>();

function sendToPeer(peer: any, obj: any) {
  try {
    peer.send(JSON.stringify(obj));
  } catch (e: any) {
    console.warn('[rt] send failed:', e?.message || e);
  }
}


function broadcastRoom(room: RoomState, obj: any, exceptOdID?: string) {
  for (const [odID, set] of room.peers.entries()) {
    if (exceptOdID && odID === exceptOdID) continue;
    for (const peer of set) sendToPeer(peer, obj);
  }
}

function onlinePlayersInRoom(room: RoomState): string[] {
  const out: string[] = [];
  for (const [odID, set] of room.peers.entries()) if (set.size > 0) out.push(odID);
  return out;
}

function freshTurn(activeOdID = ''): TurnState {
  return { turnIndex: 0, activePid: 'p1', activeOdID, startedAt: 0, deadline: 0, budgetMs: TURN_BUDGET_MS };
}

function turnSnapshot(room: RoomState): TurnState {
  return { ...room.turn };
}

function publicTurnState(matchId: string) {
  const room = rooms.get(matchId);
  if (!room || room.phase !== 'playing') return null;
  return { ...turnSnapshot(room), serverNow: Date.now(), phase: room.phase };
}

setTurnStateProvider(publicTurnState);

async function getOrLoadRoom(matchId: string): Promise<RoomState | null> {
  const cached = rooms.get(matchId);
  if (cached) return cached;
  const info = await getGameRoomInfo(matchId).catch(() => null);
  if (!info) return null;
  // 与客户端约定一致：字典序较小的 odID 为 host（p1），另一方为 p2。
  const sortedPlayers = [...info.players].map(String).sort();
  // hero_ids 原本按 [发起方, 候选方] 存；若顺序与排序后 players 不一致，按 original index 对齐。
  const heroIds = sortedPlayers.map((pid) => {
    const origIdx = info.players.indexOf(pid);
    return origIdx >= 0 && origIdx < info.heroIds.length ? info.heroIds[origIdx] : '';
  });
  const hint = await getGameRoomReplayHint(matchId).catch(() => ({ maxSeq: 0, endCount: 0, startCount: 0, concedeCount: 0 }));
  const phase: 'lobby' | 'playing' | 'ended' = hint.concedeCount > 0 ? 'ended' : (hint.startCount > 0 ? 'playing' : 'lobby');
  const activePid = hint.endCount % 2 === 0 ? 'p1' : 'p2';
  const now = Date.now();
  const room: RoomState = {
    matchId,
    players: sortedPlayers,
    heroIds,
    peers: new Map(),
    seq: hint.maxSeq,
    phase,
    turn: {
      turnIndex: hint.endCount + 1,
      activePid,
      activeOdID: activePid === 'p1' ? (sortedPlayers[0] || '') : (sortedPlayers[1] || ''),
      startedAt: now,
      deadline: phase === 'playing' ? now + TURN_BUDGET_MS : 0,
      budgetMs: TURN_BUDGET_MS,
    },
    buffer: [],
    lastTouch: Date.now(),
  };
  rooms.set(matchId, room);
  return room;
}

function bindPeerToRoom(room: RoomState, playerId: string, peer: any) {
  if (!room.peers.has(playerId)) room.peers.set(playerId, new Set());
  room.peers.get(playerId)!.add(peer);
  const sid = peer.id || '';
  if (sessions.has(sid)) sessions.get(sid)!.rooms.add(room.matchId);
}

function pushMatchFound(room: RoomState) {
  const [p1, p2] = room.players;
  const h1 = room.heroIds[0] || '';
  const h2 = room.heroIds[1] || '';
  for (const s of sessions.values()) {
    if (!s.queued) continue;
    if (s.playerId !== p1 && s.playerId !== p2) continue;
    const isP1 = s.playerId === p1;
    sendToPeer(s.peer, {
      t: 'match.found',
      matchId: room.matchId,
      roomId: room.matchId,
      isHost: isP1,
      opponent: isP1 ? { odID: p2, odHeroId: h2 } : { odID: p1, odHeroId: h1 },
      players: room.players,
      heroes: room.heroIds,
    });
    s.queued = false;
  }
  for (const sid of [...searchingPeers]) {
    const s = sessions.get(sid);
    if (!s || (!s.queued)) searchingPeers.delete(sid);
  }
}

/** 把动作处理成权威广播：校验成员/轮次 → 更新回合时钟 → 立即推送 → 后台异步落库。 */
export function processAction(room: RoomState, odID: string, action: any, clientActionId = '', byServer = false) {
  const now = Date.now();
  const type = String(action?.type || '');
  if (!type) return null;

  // 非服务端裁决的 end 动作：只有当前行动玩家能交回合，迟到的重复 end 直接丢弃，
  // 避免「一端已超时或已结束回合，对面慢半拍的 end 又把下一回合砍掉」。
  if (type === 'end' && !byServer && room.phase === 'playing') {
    if (room.turn.activeOdID && odID !== room.turn.activeOdID) {
      return null;
    }
  }

  if (type === 'start') {
    room.phase = 'playing';
    room.turn = {
      turnIndex: 1,
      activePid: 'p1',
      activeOdID: room.players[0] || odID,
      startedAt: now,
      deadline: now + TURN_BUDGET_MS,
      budgetMs: TURN_BUDGET_MS,
    };
  } else if (type === 'begin') {
    // 正式开打（start 之后的 begin）重新起算第 1 回合时钟，避免建房 start 到 begin 之间的耗时吃掉首回合预算。
    room.phase = 'playing';
    room.turn = {
      turnIndex: 1,
      activePid: 'p1',
      activeOdID: room.players[0] || odID,
      startedAt: now,
      deadline: now + TURN_BUDGET_MS,
      budgetMs: TURN_BUDGET_MS,
    };
  } else if (type === 'end') {
    if (room.phase !== 'playing') {
      room.phase = 'playing';
      room.turn.turnIndex = 1;
    } else {
      room.turn.turnIndex += 1;
    }
    const nextPid = room.turn.activePid === 'p1' ? 'p2' : 'p1';
    room.turn.activePid = nextPid;
    room.turn.activeOdID = nextPid === 'p1' ? (room.players[0] || '') : (room.players[1] || '');
    room.turn.startedAt = now;
    room.turn.deadline = now + TURN_BUDGET_MS;
    room.turn.budgetMs = TURN_BUDGET_MS;
  } else if (type === 'concede') {
    room.phase = 'ended';
    room.turn.deadline = 0;
  }

  room.lastTouch = now;
  room.seq += 1;
  const msg = {
    t: 'action',
    matchId: room.matchId,
    seq: room.seq,
    odID,
    action,
    caid: clientActionId || '',
    byServer: !!byServer,
    serverTs: now,
    serverNow: now,
    turn: turnSnapshot(room),
  };
  room.buffer.push(msg);
  if (room.buffer.length > BUFFER_CAP) room.buffer.splice(0, room.buffer.length - BUFFER_CAP);

  // 实时面：先推内存通道，延迟 ≈ 纯 RTT；持久化异步走，不阻塞广播。
  broadcastRoom(room, msg);
  insertServerAction(room.matchId, room.seq, odID, action, now).catch((e) => {
    console.error('[rt] persist action failed (broadcast already delivered):', e?.message || e);
  });
  return msg;
}

/** 兼容仍走 HTTP submit-action 的客户端：若房间在 WS 中枢里，走同一套服务端 seq 与权威时钟，保证 seq 空间不混号。 */
export async function handleHttpSubmitViaHub(matchId: string, odID: string, action: any): Promise<any | null> {
  const room = await getOrLoadRoom(matchId);
  if (!room) return null;
  if (!room.players.includes(odID)) return { error: 'not in room' };
  const msg = processAction(room, odID, action, '', false);
  if (!msg) return { success: true, ignored: true, seq: room.seq };
  return { success: true, seq: msg.seq };
}

export function bindWsAuth(peer: any, token: string): string | null {
  const payload = token ? verifyToken(token) : null;
  if (!payload?.playerId) return null;
  const sid = peer.id || '';
  const prev = sessions.get(sid);
  if (prev) {
    prev.playerId = payload.playerId;
    return prev.playerId;
  }
  sessions.set(sid, { peer, playerId: payload.playerId, rooms: new Set(), queued: false });
  return payload.playerId;
}

export function onPeerOpen(peer: any, token: string) {
  sessions.set(peer.id || '', { peer, playerId: '', rooms: new Set(), queued: false });
  const pid = token ? bindWsAuth(peer, token) : null;
  sendToPeer(peer, { t: 'hello', serverNow: Date.now(), authenticated: !!pid, playerId: pid || '' });
}

async function handleClientMessage(peer: any, msg: any) {
  const t = String(msg?.t || '');
  const sid = peer.id || '';
  if (!sessions.has(sid)) sessions.set(sid, { peer, playerId: '', rooms: new Set(), queued: false });
  const sess = sessions.get(sid)!;

  if (t === 'auth') {
    const pid = bindWsAuth(peer, String(msg.token || ''));
    sendToPeer(peer, { t: 'auth.ok', ok: !!pid, playerId: pid || '', serverNow: Date.now() });
    return;
  }
  if (t === 'ping') {
    sendToPeer(peer, { t: 'pong', now: Date.now(), c: msg.c ?? 0, m: msg.m ?? 0 });
    return;
  }
  if (t === 'room.leave') {
    const matchId = String(msg.matchId || '');
    sess.rooms.delete(matchId);
    const room = rooms.get(matchId);
    if (room) {
      for (const [odID, set] of room.peers.entries()) {
        for (const p of [...set]) if ((p.id || '') === sid) set.delete(p);
      }
      broadcastRoom(room, { t: 'presence', matchId, online: onlinePlayersInRoom(room) });
    }
    return;
  }

  if (!sess.playerId) {
    sendToPeer(peer, { t: 'error', code: 'unauthorized', msg: 'send auth first' });
    return;
  }

  if (t === 'queue.join') {
    const heroId = String(msg.heroId || '');
    const rating = Number(msg.rating) || 1000;
    sess.queued = true;
    searchingPeers.add(sid);
    const res: any = await pairOnlineMatch({ odID: sess.playerId, heroId, rating }).catch((e) => ({ error: e?.message || String(e) }));
    if (res.error) {
      sendToPeer(peer, { t: 'error', code: 'queue_failed', msg: String(res.error) });
      return;
    }
    if (res.matched) {
      const info = await getGameRoomInfo(res.matchId);
      if (!info) return;
      // 用 pairOnlineMatch 写入好的 [p1, p2] 顺序建内存房间（不要重新排英雄错位）
      const sortedPlayers = [...info.players].map(String).sort();
      const heroIds = sortedPlayers.map((pid) => {
        const idx = info.players.indexOf(pid);
        return idx >= 0 && idx < info.heroIds.length ? info.heroIds[idx] : '';
      });
      let room = rooms.get(res.matchId);
      if (!room) {
        room = {
          matchId: res.matchId,
          players: sortedPlayers,
          heroIds,
          peers: new Map(),
          seq: 0,
          phase: 'lobby',
          turn: freshTurn(sortedPlayers[0] || ''),
          buffer: [],
          lastTouch: Date.now(),
        };
        rooms.set(res.matchId, room);
      }
      // 双方 WS 都连上时直接内存互推；若一方只走 HTTP check，也能靠 DB pending 兜底。
      pushMatchFound(room);
    } else {
      sendToPeer(peer, { t: 'queue.queued', queueSize: Number(res.queueSize || 1), serverNow: Date.now() });
    }
    return;
  }

  if (t === 'queue.leave') {
    sess.queued = false;
    searchingPeers.delete(sid);
    await leaveMatchQueue(sess.playerId).catch(() => {});
    sendToPeer(peer, { t: 'queue.left' });
    return;
  }

  if (t === 'room.join') {
    const matchId = String(msg.matchId || '');
    if (!matchId) return;
    const room = await getOrLoadRoom(matchId);
    if (!room || !room.players.includes(sess.playerId)) {
      sendToPeer(peer, { t: 'error', code: 'not_in_room', matchId });
      return;
    }
    // 清掉 DB 里留给旧客户端的 pending 通知，避免下一局 HTTP check 误取
    consumePendingMatch(sess.playerId, matchId).catch(() => {});
    bindPeerToRoom(room, sess.playerId, peer);
    room.lastTouch = Date.now();
    sendToPeer(peer, {
      t: 'room.state',
      matchId,
      serverNow: Date.now(),
      players: room.players,
      heroes: room.heroIds,
      lastSeq: room.seq,
      turn: room.phase === 'playing' ? turnSnapshot(room) : null,
      phase: room.phase,
    });
    broadcastRoom(room, { t: 'presence', matchId, online: onlinePlayersInRoom(room) });
    return;
  }

  if (t === 'action') {
    const matchId = String(msg.matchId || '');
    const room = await getOrLoadRoom(matchId);
    if (!room) {
      sendToPeer(peer, { t: 'error', code: 'room_not_found', matchId });
      return;
    }
    if (!room.players.includes(sess.playerId)) {
      sendToPeer(peer, { t: 'error', code: 'not_in_room', matchId });
      return;
    }
    // 确保发送者已绑定进房间（即使 room.join 还没回完），保证自己的广播回执也能收到
    bindPeerToRoom(room, sess.playerId, peer);
    const sent = processAction(room, sess.playerId, msg.action || {}, String(msg.caid || ''), false);
    if (sent) room.lastTouch = Date.now();
    return;
  }

  if (t === 'sync') {
    const matchId = String(msg.matchId || '');
    const after = Number(msg.after) || 0;
    const room = await getOrLoadRoom(matchId);
    if (!room || !room.players.includes(sess.playerId)) return;
    let messages = room.buffer.filter((m) => m.seq > after);
    // 若内存环形缓冲覆盖不到客户端 lastSeq（例如服务端重启或房间刚被回收重建），从 Postgres 补齐缺口，
    // 并按服务端 seq 去重排序；byServer 标记在 DB 里以 action.data.auto/timeout 兼容推导。
    const oldestBuffered = room.buffer.length > 0 ? room.buffer[0].seq : room.seq + 1;
    if (after < oldestBuffered - 1) {
      const fromDb = await pollGameActions(matchId, after, 0).catch(() => ({ actions: [] }));
      const seen = new Set(messages.map((m) => Number(m.seq)));
      for (const row of fromDb.actions || []) {
        const sq = Number(row.seq);
        if (seen.has(sq)) continue;
        seen.add(sq);
        messages.push({
          t: 'action', matchId, seq: sq, odID: String(row.odID), action: row.action,
          caid: '', byServer: !!(row.action?.data?.auto && row.action?.data?.timeout),
          serverTs: Number(row.ts || Date.now()), serverNow: Date.now(), turn: turnSnapshot(room),
        });
      }
      messages.sort((a, b) => Number(a.seq) - Number(b.seq));
    }
    sendToPeer(peer, {
      t: 'sync', matchId, serverNow: Date.now(), messages,
      turn: room.phase === 'playing' ? turnSnapshot(room) : null,
    });
    return;
  }
}

export function onPeerMessage(peer: any, rawText: string) {
  let msg: any = null;
  try {
    msg = JSON.parse(rawText);
  } catch {
    return;
  }
  Promise.resolve(handleClientMessage(peer, msg)).catch((e) => {
    console.error('[rt] message handler error:', e?.message || e);
  });
}

export function onPeerClose(peer: any) {
  const sid = peer.id || '';
  const sess = sessions.get(sid);
  sessions.delete(sid);
  searchingPeers.delete(sid);
  if (!sess) return;
  if (sess.queued && sess.playerId) {
    // 关闭连接自动退队，防止真人排队断开后留下僵尸条目（5s 延迟避免弱网抖动误退）
    setTimeout(() => {
      const stillSearching = [...sessions.values()].some((s) => s.queued && s.playerId === sess.playerId);
      if (!stillSearching) leaveMatchQueue(sess.playerId).catch(() => {});
    }, 5000).unref?.();
  }
  for (const matchId of sess.rooms) {
    const room = rooms.get(matchId);
    if (!room) continue;
    for (const [, set] of room.peers.entries()) {
      for (const p of [...set]) if ((p.id || '') === sid) set.delete(p);
    }
    broadcastRoom(room, { t: 'presence', matchId, online: onlinePlayersInRoom(room) });
  }
}

// 权威回合超时裁决：每 200ms 扫一次活跃房间（200ms 粒度相对 20s 回合并不可感知，且所有端一致）。
const _ticker = setInterval(() => {
  const now = Date.now();
  for (const room of rooms.values()) {
    if (room.phase !== 'playing') continue;
    const dl = room.turn.deadline;
    if (!dl || now < dl) continue;
    const timedOutOdID = room.turn.activeOdID || room.players[0] || '';
    // 防呆：若极端情况下引擎有未结算项导致本次 end 被忽略，下一拍再裁决（客户端动作已服务端下发过）
    processAction(room, timedOutOdID, { type: 'end', data: { auto: true, timeout: true } },
      `timeout_${room.turn.turnIndex + 1}`, true);
  }
  // 回收无人在线且 15 分钟未动的房间缓存
  for (const [mid, room] of rooms.entries()) {
    const online = onlinePlayersInRoom(room).length;
    if (online === 0 && now - room.lastTouch > 15 * 60 * 1000) rooms.delete(mid);
  }
}, 200);
_ticker.unref?.();

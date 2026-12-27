import { defineWebSocketHandler } from 'h3';
import { onPeerOpen, onPeerMessage, onPeerClose } from '../../utils/realtime_hub.ts';

/**
 * 实时 PK WebSocket 入口：/ws/game?token=<JWT>
 * 认证既支持 URL query token（Godot WebSocketPeer 一行连接即可），也支持连接后首条 {t:'auth',token}。
 */
export default defineWebSocketHandler({
  open(peer: any) {
    let token = '';
    try {
      const url = new URL(peer.request?.url || '', 'http://localhost');
      token = url.searchParams.get('token') || '';
    } catch {
      token = '';
    }
    onPeerOpen(peer, token);
  },
  message(peer: any, message: any) {
    try {
      onPeerMessage(peer, message.text());
    } catch (e: any) {
      console.error('[ws] message error:', e?.message || e);
    }
  },
  close(peer: any) {
    onPeerClose(peer);
  },
  error(peer: any, error: any) {
    console.error('[ws] peer error:', error?.message || error);
  },
});

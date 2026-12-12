/**
 * 交易流水上下文：把「这笔钱从哪来、谁在什么设备上操作」记全。
 *
 * 起因：排查「充了 600 钻，到账 11321」时，流水里只有钻数、没有金额、
 * 没有 IP、没有设备号，完全无法对账——只能靠猜。
 *
 * 设计原则：
 * 1. 这些字段全部可选。取不到就留空，绝不能让记账失败。
 * 2. 只在服务端入口收集（webhook / API handler），写库时统一带上。
 * 3. IP 要穿过 Railway 的代理头，否则所有人都是 127.0.0.1。
 */

/** 一次请求的可追溯信息 */
export interface TxnContext {
  platform?: string;
  deviceId?: string;
  ipAddress?: string;
  userAgent?: string;
  clientVersion?: string;
  /** 法币金额（分）。整数避免浮点误差。 */
  amountCents?: number;
  currencyCode?: string;
  sku?: string;
  orderId?: string;
  isSandbox?: boolean;
  anomaly?: string;
}

/**
 * 从请求里提取 IP。
 *
 * Railway 在容器前面有一层代理，直连地址永远是内网的；
 * 必须读 x-forwarded-for 的第一段才是真实客户端 IP。
 */
export function clientIp(headers: Record<string, string | undefined>): string {
  const fwd = headers['x-forwarded-for'];
  if (fwd) {
    // 可能是 "客户端, 代理1, 代理2"，第一段才是真实来源
    const first = fwd.split(',')[0]?.trim();
    if (first) return first.slice(0, 64);
  }
  return (
    headers['cf-connecting-ip'] ||
    headers['x-real-ip'] ||
    headers['true-client-ip'] ||
    ''
  ).slice(0, 64);
}

/** 从 UA 里粗判平台，客户端没上报时的兜底 */
export function guessPlatform(userAgent: string): string {
  if (!userAgent) return '';
  const ua = userAgent.toLowerCase();
  if (ua.includes('android')) return 'android';
  if (ua.includes('iphone') || ua.includes('ipad')) return 'ios';
  return 'web';
}

/** 把 h3 event 上的信息整成一个上下文对象。缺字段不影响记账。 */
export function txnContextFrom(h: {
  'x-forwarded-for'?: string;
  'cf-connecting-ip'?: string;
  'x-real-ip'?: string;
  'true-client-ip'?: string;
  'user-agent'?: string;
  'x-device-id'?: string;
  'x-client-version'?: string;
  'x-client-platform'?: string;
}): TxnContext {
  const ua = (h['user-agent'] || '').slice(0, 300);
  return {
    ipAddress: clientIp(h),
    userAgent: ua,
    deviceId: (h['x-device-id'] || '').slice(0, 64) || undefined,
    clientVersion: (h['x-client-version'] || '').slice(0, 32) || undefined,
    platform: (h['x-client-platform'] || guessPlatform(ua)).slice(0, 24) || undefined,
  };
}

/**
 * 法币金额转「分」。给定浮点数 4.99 → 499。
 * 用四舍五入而不是截断，避免 4.99 * 100 = 498.99999 变成 498。
 */
export function toCents(amount: number | string): number {
  const n = typeof amount === 'string' ? parseFloat(amount) : amount;
  if (!Number.isFinite(n)) return 0;
  return Math.round(n * 100);
}

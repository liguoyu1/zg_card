import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

// ─── 环境变量 ───
const MERCHANT_ID = process.env.XSOLLA_MERCHANT_ID || '';
const API_KEY = process.env.XSOLLA_API_KEY || '';
const PROJECT_ID = process.env.XSOLLA_PROJECT_ID || '';
// Login 验证用 UUID（数字支付 project_id 不适用于 Login API）
const LOGIN_PROJECT_ID = process.env.XSOLLA_LOGIN_PROJECT_ID || PROJECT_ID;
/** Webhook 签名密钥。支持多个（逗号分隔），任一匹配即通过。
 *  用途：Xsolla 后台可以并存「生效中」和「测试用」两把密钥，
 *  切换密钥时也不必停机——先把新密钥加进来，等 Xsolla 侧确定用它再删旧的。
 *
 *  写法：生效密钥直接写，测试密钥加 `test:` 前缀。
 *    XSOLLA_WEBHOOK_SECRET=q3Cu...L2mY,test:zgcard2的值
 *  带 test: 前缀的密钥签出来的通知只能作用于沙盒账号（见 isTestSecretSignature），
 *  避免测试密钥变成一把能给真实玩家刷钻石的钥匙。 */
const webhookSecrets = (): { secret: string; test: boolean }[] =>
  (process.env.XSOLLA_WEBHOOK_SECRET || '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean)
    .map((s) =>
      s.startsWith('test:')
        ? { secret: s.slice(5).trim(), test: true }
        : { secret: s, test: false },
    )
    .filter((s) => s.secret.length > 0);

const XSOLLA_API = 'https://api.xsolla.com';
const XSOLLA_STORE = 'https://store.xsolla.com/api';
const XSOLLA_PAYSTATION = 'https://secure.xsolla.com/paystation4';
const XSOLLA_PAYSTATION_SANDBOX = 'https://sandbox-secure.xsolla.com/paystation4';
const XSOLLA_LOGIN_VALIDATE = 'https://login.xsolla.com/api/oauth2/token/validate';

// ─── Xsolla Login（OAuth 登录）───
// 验证用户 JWT（客户端登录成功后回调携带的 access token）。
// 返回 Xsolla 账号信息：sub（用户 ID）、email、name；失败返回 null。
export async function validateXsollaUserToken(token: string): Promise<{
  sub: string;
  email?: string;
  name?: string;
} | null> {
  if (!token || !PROJECT_ID) return null;
  try {
    const resp = await fetch(
      `${XSOLLA_LOGIN_VALIDATE}?projectId=${encodeURIComponent(LOGIN_PROJECT_ID)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ token }),
      },
    );
    let body: Record<string, unknown> = {};
    try { body = (await resp.json()) as Record<string, unknown>; } catch { /* ignore */ }
    if (resp.status !== 200) return null;
    // Xsolla 返回体含 auth_info.user.id / user.id 等结构，采样兼容性解析
    const auth = body['auth_info'] ?? body;
    const user =
      typeof auth === 'object' && auth !== null && 'user' in auth
        ? (auth as { user: unknown }).user
        : auth;
    const u = (typeof user === 'object' && user !== null ? user : {}) as Record<string, unknown>;
    const sub = String(u['id'] ?? body['sub'] ?? '');
    if (!sub) return null;
    return {
      sub,
      email: typeof u['email'] === 'string' ? u['email'] : undefined,
      name: typeof u['name'] === 'string' ? u['name'] : undefined,
    };
  } catch {
    return null;
  }
}

// ─── 支付回跳地址（防开放重定向）───
// 允许的回跳站点：主域名本身。Godot 版灰度跑在 /g/ 子路径，Flutter 版在根路径，
// 两边都要能回到各自的页面，所以只校验「域名 + 路径前缀」，路径本身由客户端给。
const RETURN_HOSTS = ['wscard.games', 'www.wscard.games'];
const DEFAULT_RETURN_URL = 'https://wscard.games';

/**
 * 把客户端传来的回跳地址收敛到白名单。
 * 非法/空值一律回落到默认地址，绝不让请求方把用户带去第三方站点。
 */
/** Android App 的自定义 scheme。浏览器付款完成后靠它把玩家唤回 App，
 *  而不是丢在网页版里——App 的设备会话在网页上是没有登录态的。
 *  由 android/AndroidManifest.xml 的 intent-filter 声明，两端必须一致。 */
const ANDROID_APP_SCHEME = 'zgcard:';
const ANDROID_APP_HOST = 'payment-return';

export function sanitizeReturnUrl(raw: unknown): string {
  if (typeof raw !== 'string' || raw.length > 300) return DEFAULT_RETURN_URL;
  let u: URL;
  try {
    u = new URL(raw.trim());
  } catch {
    return DEFAULT_RETURN_URL;
  }
  // Android 回跳：这是唯一的非 https 白名单，必须精确到 scheme + host。
  // 放宽成任意自定义 scheme 会让请求方把玩家唤起任意 App，所以只认这一个。
  if (u.protocol === ANDROID_APP_SCHEME) {
    if (u.hostname.toLowerCase() !== ANDROID_APP_HOST) return DEFAULT_RETURN_URL;
    return `${ANDROID_APP_SCHEME}//${ANDROID_APP_HOST}`;
  }
  // 只认 https：回跳地址会被 Xsolla 直接 302，降级到 http 等于把玩家丢到明文页
  if (u.protocol !== 'https:') return DEFAULT_RETURN_URL;
  if (!RETURN_HOSTS.includes(u.hostname.toLowerCase())) return DEFAULT_RETURN_URL;
  // 只保留站点根与 /g/ 这类前端子路径；顺带丢掉 query/hash，避免把令牌带进 URL
  u.search = '';
  u.hash = '';
  return u.toString();
}

// SKU → 钻石数量（Xsolla 专属：活动赠予 +20%）
// 以各档位总额（如 gem_300 → 350）为基准新增 20% 活动钻（如 420），平台手续费仍低于 IAP
export const GEM_SKU_MAP: Record<string, number> = {
  gem_60: 72,
  gem_300: 420,
  gem_600: 900,
  gem_1500: 2400,
  gem_3000: 5400,
};

/** 套餐美元价 → SKU。仅用于旧模型 payment 事件：那种通知里没有 SKU，
 *  只带 purchase.total.amount 这个实付金额，只能靠金额反查套餐。
 *  价格必须与客户端 shop_defs.gd 的 GEM_TIERS 完全一致，改价要两处同步。 */
export const GEM_PRICE_MAP: Record<string, string> = {
  '0.99': 'gem_60',
  '4.99': 'gem_300',
  '9.99': 'gem_600',
  '19.99': 'gem_1500',
  '29.99': 'gem_3000',
};

/** SKU → 美元价。建 pending 订单时要把金额一起存下来，
 *  否则事后对账只剩一个 SKU，跟 Xsolla 报表对不上号。 */
export const GEM_PRICE_MAP_BY_SKU: Record<string, number> = {
  gem_60: 0.99,
  gem_300: 4.99,
  gem_600: 9.99,
  gem_1500: 19.99,
  gem_3000: 29.99,
};

/** 创建 Xsolla 支付令牌 → 返回 PayStation URL */
export async function createPaymentToken(
  odID: string,
  sku: string,
  userName?: string,
  userEmail?: string,
  /* 沙盒/生产。必传项：调用方按账号的 players.sandbox_payment 决定，
     不再读客户端请求参数。留着环境变量回落只是为了兼容老调用方。 */
  sandboxOverride?: boolean,
  /* 付款完成后回到哪个前端（Flutter 根路径 / Godot 的 /g/）。
     客户端不传就回落默认站点，老版 Flutter 行为完全不变。 */
  returnUrlOverride?: string,
): Promise<{ url: string } | { error: string }> {
  if (!MERCHANT_ID || !API_KEY) {
    return { error: 'Xsolla not configured' };
  }
  if (!GEM_SKU_MAP[sku]) {
    return { error: 'Invalid SKU' };
  }

  try {
    // 沙盒/生产必须在**第一步取 token** 时就定下来：
    // Xsolla 只认 settings.mode='sandbox' 签发的 token 能开 sandbox-secure 的支付页，
    // 只在后面创建订单时传 sandbox:true 是不够的——token 仍是生产 token，
    // 送到沙盒主机就报 0004-0008「Host should be secure.xsolla.com」。
    const sandbox = sandboxOverride ?? (process.env.XSOLLA_SANDBOX !== 'false');
    const auth = Buffer.from(`${MERCHANT_ID}:${API_KEY}`).toString('base64');
    const resp = await fetch(`${XSOLLA_API}/merchant/v2/merchants/${MERCHANT_ID}/token`, {
      method: 'POST',
      headers: {
        Authorization: `Basic ${auth}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        settings: {
          project_id: Number(PROJECT_ID),
          currency: 'USD',
          language: 'zh',
          ...(sandbox ? { mode: 'sandbox' } : {}),
          // 官方设置：关闭"自定义数量"输入框，PayStation 展示虚拟货币套餐
          ui: {
            components: {
              virtual_currency: {
                custom_amount: false,
              },
            },
          },
        },
        user: {
          id: { value: odID },
          name: { value: userName || odID },
          ...(userEmail ? { email: { value: userEmail } } : {}),
        },
      }),
    });

    const data = await resp.json();
    if (!resp.ok) {
      return { error: data.message || `Xsolla API error: ${resp.status}` };
    }

    // 官方流程：先取用户 token，再创建带商品的订单，拿到支付 token
    const orderResp = await fetch(
      `${XSOLLA_STORE}/v2/project/${PROJECT_ID}/payment/item/${sku}`,
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${data.token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          quantity: 1,
          sandbox,
          settings: {
            return_url:
              returnUrlOverride ??
              process.env.XSOLLA_RETURN_URL ??
              DEFAULT_RETURN_URL,
            redirect_policy: {
              redirect_conditions: 'successful',
              delay: 5,
              status_for_manual_redirection: 'successful_or_canceled',
              redirect_button_caption: '返回游戏',
            },
            ui: {
              components: {
                virtual_currency: { custom_amount: false },
              },
            },
          },
        }),
      },
    );
    const order = await orderResp.json();
    if (!orderResp.ok || !order.token) {
      return { error: order.errorMessage || order.message || `Xsolla order error: ${orderResp.status}` };
    }

    const paystation = sandbox ? XSOLLA_PAYSTATION_SANDBOX : XSOLLA_PAYSTATION;
    return { url: `${paystation}/?token=${order.token}` };
  } catch (e: any) {
    return { error: e.message || 'Failed to create payment token' };
  }
}

/** 处理 Xsolla user_validation webhook：校验用户是否在游戏内注册
 * 返回 200 { user: { id } } 视为有效；404 用户不存在；400 缺少 user.id */
export async function handleUserValidation(
  data: any,
  findUser: (id: string) => Promise<unknown>,
): Promise<{ status: number; body: Record<string, unknown> }> {
  // Xsolla user_validation 的 user.id 是对象 { value, type }，必须解包 value 再查库
  const raw = data?.user?.id?.value ?? data?.user?.id;
  const uid = typeof raw === 'object' ? raw?.value : raw;
  if (uid === undefined || uid === null || String(uid) === '') {
    // 参数缺失按 INVALID_PARAMETER 回 400。Xsolla 只认 400 + error.code 这一种错误形态：
    // 回其它状态码（例如 404）会被判为「未按规范处理」，而官方规定
    // user_validation 一旦没有正确响应，后续 order_paid 等通知就不会再发。
    return {
      status: 400,
      body: { error: { code: 'INVALID_PARAMETER', message: 'Invalid parameter' } },
    };
  }
  const user = await findUser(String(uid));
  if (!user) {
    // 官方错误码表：用户不存在必须是 400 INVALID_USER。
    // 之前这里回 404 + {"error":"User not found"}，格式不符合规范，
    // Xsolla 会认为该 webhook 未正确处理，测试必失败、后续通知链中断。
    return {
      status: 400,
      body: { error: { code: 'INVALID_USER', message: 'Invalid user' } },
    };
  }
  // 成功一律回 204 空响应体。
  // 官方 user-validation 接口的 responses 只声明了 204（成功）/400/500，
  // 没有 200。通用说明虽然写「200、201、204 都算成功」，但按接口 schema 返回
  // 200+JSON 实测会让 Xsolla 认为该通知未被规范处理，
  // 进而中断后续 order_paid 的推送。这里统一收敛到 204。
  return { status: 204, body: {} };
}

/**
 * SKU 归一化查找。
 *
 * Xsolla 后台配置的虚拟货币商品，实际下发时 SKU 可能带命名空间前缀，
 * 例如配置成 gem_60 但通知里是 `gem_60.gem_60`（形如 `<sku>.<sku>`）。
 * 精确匹配会漏掉这种写法，然后掉到「按数量发钻」的兜底分支——
 * 那会把数量（1、321 之类）当成钻石数发出去，正是历史上
 * 「充 600 到账 11321」这类异常的成因之一。
 *
 * 这里按「逐段剥离前缀」的方式匹配：gem_60.gem_60 → gem_60 → 命中。
 */
export function lookupGemSku(raw: string): number | undefined {
  const s = raw.trim();
  if (!s) return undefined;
  if (GEM_SKU_MAP[s]) return GEM_SKU_MAP[s];
  // 去掉可能的命名空间前缀，从最长的候选开始试
  const parts = s.split('.');
  for (let i = parts.length - 1; i >= 1; i--) {
    const tail = parts.slice(i).join('.');
    if (GEM_SKU_MAP[tail]) return GEM_SKU_MAP[tail];
  }
  return undefined;
}

/** 从 order_paid/payment webhook 解析应发放的钻石数
 * 仅按 SKU 映射发钻 = 套餐钻石 + 活动赠送（与 iOS IAP_GEM_MAP 同表，如 gem_300 → 350）；
 * 无 SKU 返回 0，不发钻 */
export function resolveXsollaAmount(data: any): number {
  const vc = data?.purchase?.virtual_currency ?? {};
  const item = data?.items?.[0] ?? {};
  const sku = vc.sku ?? item.sku;
  const mapped = sku ? lookupGemSku(String(sku)) : undefined;
  if (mapped) return mapped;

  // 旧模型 payment 事件没有 SKU，只有实付金额。
  // 例如 {"purchase":{"total":{"currency":"USD","amount":0.99}}} → gem_60。
  // 这是本项目唯一能认商品的地方：拿不到金额就发不了钻石，
  // 所以宁可返回 0 让调用方报错重试，也不要凭数量瞎猜。
  const paid = Number(data?.purchase?.total?.amount ?? data?.purchase?.checkout?.amount ?? 0);
  if (paid > 0) {
    const byPrice = GEM_PRICE_MAP[paid.toFixed(2)];
    if (byPrice) return GEM_SKU_MAP[byPrice];
  }

  // 套餐订单 items 可能用通用货币 SKU（如 gem）+ 数量：按数量发钻
  return Number(vc.quantity ?? item.quantity ?? item.amount) > 0
    ? Number(vc.quantity ?? item.quantity ?? item.amount)
    : 0;
}

/** 验证 Xsolla webhook 签名（header: Authorization: Signature <hex>）
 * 官方算法：sha1(body + secret)，兼容历史 HMAC-SHA1 */
export function verifyWebhookSignature(rawBody: string, signatureHeader: string): boolean {
  const secrets = webhookSecrets();
  if (secrets.length === 0) return false;

  // header 格式: "Signature <value>"
  const received = signatureHeader.replace(/^Signature\s+/i, '').trim().toLowerCase();
  if (!received) return false;

  // 常量时间比较防时序攻击
  const bufB = Buffer.from(received);
  return secrets.some(({ secret }) => {
    const candidates = [
      createHash('sha1').update(rawBody + secret).digest('hex'),
      createHmac('sha1', secret).update(rawBody).digest('hex'),
    ].filter((c) => c.length === received.length);
    return candidates.some((c) => timingSafeEqual(Buffer.from(c), bufB));
  });
}

/**
 * 判断这条 webhook 是不是「测试密钥」签的。
 *
 * 为什么要区分：Xsolla 后台能并存生效密钥和测试密钥，测试密钥的用途是
 * 在后台点 Test 验证回调。但它和生效密钥一样能签出合法的 order_paid，
 * 而 order_paid 是直接发钻石的——测试密钥一旦外泄，就等于一把刷钻钥匙。
 *
 * 所以测试密钥签名的通知只允许作用于沙盒账号（players.sandbox_payment），
 * 真实玩家永远拿不到「靠测试密钥入账」这条路。
 */
export function isTestSecretSignature(rawBody: string, signatureHeader: string): boolean {
  const testSecrets = webhookSecrets().filter((s) => s.test);
  if (testSecrets.length === 0) return false;

  const received = signatureHeader.replace(/^Signature\s+/i, '').trim().toLowerCase();
  if (!received) return false;

  const bufB = Buffer.from(received);
  return testSecrets.some(({ secret }) => {
    const candidates = [
      createHash('sha1').update(rawBody + secret).digest('hex'),
      createHmac('sha1', secret).update(rawBody).digest('hex'),
    ].filter((c) => c.length === received.length);
    return candidates.some((c) => timingSafeEqual(Buffer.from(c), bufB));
  });
}

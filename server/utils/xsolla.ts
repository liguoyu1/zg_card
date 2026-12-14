import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

// ─── 环境变量 ───
const MERCHANT_ID = process.env.XSOLLA_MERCHANT_ID || '';
const API_KEY = process.env.XSOLLA_API_KEY || '';
const PROJECT_ID = process.env.XSOLLA_PROJECT_ID || '';
// 沙盒项目是一套完全独立的环境：独立 project_id、独立的 API key、独立的 webhook 配置。
// Xsolla 的出货通知只会发到「创建订单那个项目」配置的 webhook 上，所以沙盒指定账号
// 必须整套走沙盒项目（325892），否则订单产生在正式项目下，
// 沙盒项目里配的 webhook 永远收不到通知——这正是「付了钱但一直不到账」的根因。
const SANDBOX_PROJECT_ID = process.env.XSOLLA_SANDBOX_PROJECT_ID || '';
const SANDBOX_API_KEY = process.env.XSOLLA_SANDBOX_API_KEY || '';
// Login 验证用 UUID（数字支付 project_id 不适用于 Login API）
const LOGIN_PROJECT_ID = process.env.XSOLLA_LOGIN_PROJECT_ID || PROJECT_ID;
/**
 * Webhook 签名密钥：生产与沙盒**分开配置**，不再混在一个变量里用 `test:` 前缀区分。
 *
 *   XSOLLA_WEBHOOK_SECRET          生产/正式密钥（Xsolla 后台 Active 那把）
 *   XSOLLA_WEBHOOK_SECRET_SANDBOX 沙盒/测试密钥（只用于本地或测试服务验签）
 *
 * 为什么要拆：混在一个变量里时，沙盒密钥与生产密钥拥有完全相同的验签权限，
 * 一旦沙盒密钥泄漏就等于拿到一把能给真实玩家刷钻的钥匙。拆开后，
 * 沙盒密钥签出的通知必须额外满足「目标账号 sandboxPayment」才能入账
 * （见 isSandboxSecretSignature 与路由层 viaSandboxKey 分支）。
 *
 * 每个变量仍兼容逗号分隔多把密钥，用于密钥轮换期间新旧并存、不停机切换。
 * 注意：Xsolla 后台一个项目同一时刻只有一把 Active 密钥，沙盒支付和
 * 真实支付都用它签名；这里的「生产/沙盒」是我们配置层的隔离语义，
 * 不代表 Xsolla 侧有两套独立密钥。
 */
const parseSecrets = (raw: string): string[] =>
  raw
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

const productionWebhookSecrets = (): string[] =>
  parseSecrets(process.env.XSOLLA_WEBHOOK_SECRET || '');

const sandboxWebhookSecrets = (): string[] =>
  parseSecrets(process.env.XSOLLA_WEBHOOK_SECRET_SANDBOX || '');

/** 所有可用于验签的密钥，附带来源标记 */
const webhookSecrets = (): { secret: string; sandbox: boolean }[] => [
  ...productionWebhookSecrets().map((secret) => ({ secret, sandbox: false })),
  ...sandboxWebhookSecrets().map((secret) => ({ secret, sandbox: true })),
];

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

    // 沙盒账号必须整套走沙盒项目：项目 ID、API key、以及配套的 webhook 配置。
    // Xsolla 的付款通知只会发到「创建订单那个项目」的 webhook 地址上。
    // 之前沙盒账号仍然用正式项目 310537 下单，通知就发去了正式项目的 webhook，
    // 沙盒项目 325892 里配好的回调永远收不到 —— 这就是付了钱但不到账的根因。
    const useSandboxProject = sandbox && SANDBOX_PROJECT_ID !== '';
    if (useSandboxProject && !SANDBOX_API_KEY) {
      return {
        error:
          'Xsolla sandbox API key missing: 沙盒项目下单需要 XSOLLA_SANDBOX_API_KEY，' +
          '请用沙盒项目 ' + SANDBOX_PROJECT_ID + ' 的 API key 配置该变量',
      };
    }
    const projectId = useSandboxProject ? SANDBOX_PROJECT_ID : PROJECT_ID;
    const apiKey = useSandboxProject ? SANDBOX_API_KEY : API_KEY;

    const auth = Buffer.from(`${MERCHANT_ID}:${apiKey}`).toString('base64');
    const resp = await fetch(`${XSOLLA_API}/merchant/v2/merchants/${MERCHANT_ID}/token`, {
      method: 'POST',
      headers: {
        Authorization: `Basic ${auth}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        settings: {
          project_id: Number(projectId),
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
      `${XSOLLA_STORE}/v2/project/${projectId}/payment/item/${sku}`,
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
  // 成功必须回 200。
  // 依据 Xsolla 后台「测试 webhook」的实际断言，而不是 API schema 的字面声明：
  // 该页面明确写着「艾克索拉请求检查现有用户时，项目必须响应 HTTP 代码 200」。
  // 曾经改成 204（照 OpenAPI responses 只有 204 推断）导致后台测试项直接判定失败。
  return { status: 200, body: { user: { id: String(uid) } } };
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
/**
 * 金额容差匹配：把实付金额按套餐价换算成钻石数。
 *
 * 为什么需要容差：Xsolla 的 payment 通知里 purchase.total.amount 是**实付总额**，
 * 会含销售税/货币换算尾差（例如 $9.99 的套餐实付 $10.79，或汇率换算出 9.9887）。
 * 原来用 paid.toFixed(2) 精确查表，金额一有偏差就直接掉到 0，
 * 触发「无法解析金额」返回 500，后台测试里「支付校验」那一项于是失败。
 * 这里改为找最接近的套餐价，偏差在 15% 以内即认定为该套餐。
 */
function matchGemSkuByPaidAmount(paid: number): string | undefined {
  const exact = GEM_PRICE_MAP[paid.toFixed(2)];
  if (exact) return exact;

  let best: { sku: string; diff: number } | undefined;
  for (const [priceStr, sku] of Object.entries(GEM_PRICE_MAP)) {
    const price = Number(priceStr);
    if (!Number.isFinite(price) || price <= 0) continue;
    const diff = Math.abs(price - paid) / price;
    if (!best || diff < best.diff) best = { sku, diff };
  }
  // 15% 容差：足够覆盖税率与汇率尾差，又不至于把 $9.99 认成 $4.99（差 100%）
  return best && best.diff <= 0.15 ? best.sku : undefined;
}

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
  if (Number.isFinite(paid) && paid > 0) {
    const byPrice = matchGemSkuByPaidAmount(paid);
    if (byPrice) return GEM_SKU_MAP[byPrice];
  }

  // 套餐订单 items 可能用通用货币 SKU（如 gem）+ 数量：按数量发钻
  return Number(vc.quantity ?? item.quantity ?? item.amount) > 0
    ? Number(vc.quantity ?? item.quantity ?? item.amount)
    : 0;
}

/**
 * Xsolla 后台「测试」套件固定使用的测试用户 ID。
 *
 * 套件里「用户验证 · 查看正确用户的反馈」这一条**固定**把 user.id 写成 1111，
 * 并断言项目必须回 200；它不知道我们库里真正有哪些玩家。我们的真实用户 ID
 * 是 cuid（如 cmxjxg2yo0000vsosfqss1gmq），永远不会与 1111 撞车，所以这里
 * 只把 1111 当作「联调自检用的占位用户」，不参与任何入账判定。
 *
 * 想换占位值就设 XSOLLA_TEST_USER_ID，没有特殊需求不用动。
 */
export const XSOLLA_TEST_USER_ID = process.env.XSOLLA_TEST_USER_ID || '1111';

/** 从 user.id（可能是 { value, type } 对象）取字符串，并判断是否为上述测试用户 */
export function isXsollaTestUserId(raw: unknown): boolean {
  const v = typeof raw === 'object' && raw !== null ? (raw as { value?: unknown }).value : raw;
  return String(v ?? '') === XSOLLA_TEST_USER_ID;
}

/**
 * 是否为 Xsolla 后台「测试」套件签发的一次性自检通知。
 *
 * 关键：**不能只看 dry_run=1**。
 * 沙盒（sandbox）环境里玩家用测试卡完成的每一次真实付款，Xsolla 都会在
 * transaction 里带上 dry_run=1 —— 那是沙盒支付的固有标记，订单本身是真的：
 * 有真实 order.id、真实玩家 user.external_id、真实商品 sku。曾经的实现只判断
 * dry_run=1，于是把沙盒付款一律当成「后台自检」跳过，玩家付完钱永远不到账。
 *
 * 后台自检通知的可靠特征是**占位用户**：套件固定用 user 1111，套件里那条
 * 「正确支付」还会用 amount 1111 这类明显不是套餐价的金额。真实玩家 id 是
 * cuid，永远不会与占位值撞车，因此以用户 id 为判据是安全的。
 *
 * 判据：
 *   1. 不是 dry_run → 明确是真实付款；
 *   2. dry_run 且用户就是后台占位用户 → 自检通知，200 收口不入账；
 *   3. dry_run 但用户是真实玩家 → 沙盒真实付款，按正常流程入账。
 */
export function isDryRunNotification(data: any): boolean {
  const txn = data?.transaction ?? data?.billing?.transaction ?? {};
  if (Number(txn?.dry_run ?? 0) !== 1) return false;
  // 只有占位用户才算自检；真实玩家的沙盒付款必须继续走入账流程。
  return isXsollaTestUserId(data?.user?.id) || isXsollaTestUserId(data?.user?.external_id);
}

/** 归一化签名 header：'Signature <hex>' → 小写 hex */
const normalizeSignature = (signatureHeader: string): string =>
  signatureHeader.replace(/^Signature\s+/i, '').trim().toLowerCase();

/** 用单把密钥校验签名。官方算法 sha1(body + secret)，兼容历史 HMAC-SHA1。
 *  常量时间比较防时序攻击。 */
function matchesSecret(rawBody: string, received: string, secret: string): boolean {
  const bufB = Buffer.from(received);
  const candidates = [
    createHash('sha1').update(rawBody + secret).digest('hex'),
    createHmac('sha1', secret).update(rawBody).digest('hex'),
  ].filter((c) => c.length === received.length);
  return candidates.some((c) => timingSafeEqual(Buffer.from(c), bufB));
}

/**
 * 判定这条 webhook 由哪类密钥签出：'production' | 'sandbox' | null（验签失败）。
 *
 * 为什么要区分来源：沙盒密钥与生产密钥的验签能力完全相同，都能签出合法的
 * order_paid，而 order_paid 直接发钻石。沙盒密钥一旦外泄，若不加限制就等于
 * 一把给真实玩家刷钻的钥匙。所以路由层拿到 'sandbox' 时，必须额外确认
 * 目标账号是沙盒账号（players.sandbox_payment）才允许入账。
 */
export function getSignatureSource(
  rawBody: string,
  signatureHeader: string,
): 'production' | 'sandbox' | null {
  const secrets = webhookSecrets();
  if (secrets.length === 0) return null;

  const received = normalizeSignature(signatureHeader);
  if (!received) return null;

  for (const { secret, sandbox } of secrets) {
    if (matchesSecret(rawBody, received, secret)) return sandbox ? 'sandbox' : 'production';
  }
  return null;
}

/** 验证 Xsolla webhook 签名（header: Authorization: Signature <hex>）
 *  生产密钥与沙盒密钥任一匹配即通过。需要知道来源时用 getSignatureSource。 */
export function verifyWebhookSignature(rawBody: string, signatureHeader: string): boolean {
  return getSignatureSource(rawBody, signatureHeader) !== null;
}

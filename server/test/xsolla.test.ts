import { createHash, createHmac } from 'node:crypto';
import assert from 'node:assert/strict';
import { verifyWebhookSignature, getSignatureSource, handleUserValidation, resolveXsollaAmount, GEM_SKU_MAP, isXsollaTestUserId, isDryRunNotification } from '../utils/xsolla.ts';
import { IAP_GEM_MAP } from '../utils/apple_iap.ts';

const SECRET = 'test-webhook-secret';
process.env.XSOLLA_WEBHOOK_SECRET = SECRET;
const SANDBOX_SECRET = 'test-sandbox-webhook-secret';
process.env.XSOLLA_WEBHOOK_SECRET_SANDBOX = SANDBOX_SECRET;

const body = JSON.stringify({ notification_type: 'order_paid', user: { id: 'u1' } });
const hmac = (s: string, b: string) => createHmac('sha1', s).update(b).digest('hex');
const concatSha1 = (s: string, b: string) => createHash('sha1').update(b + s).digest('hex');

assert.equal(verifyWebhookSignature(body, `Signature ${hmac(SECRET, body)}`), true, 'valid HMAC should pass');
assert.equal(verifyWebhookSignature(body, `Signature ${concatSha1(SECRET, body)}`), true, 'valid concat sha1 should pass');
assert.equal(verifyWebhookSignature(body, `Signature ${hmac('wrong-secret', body)}`), false, 'wrong secret should fail');
assert.equal(verifyWebhookSignature(body, 'Signature deadbeef'), false, 'tampered body should fail');
assert.equal(verifyWebhookSignature(body, ''), false, 'missing header should fail');
assert.equal(verifyWebhookSignature(body, `Signature ${hmac(SECRET, body + 'x')}`), false, 'replay with extra body should fail');

// 生产 / 沙盒密钥分开配置后，必须能分辨签名来源：
// 沙盒密钥签出的通知只能动沙盒账号，不能与生产密钥混为一谈。
assert.equal(getSignatureSource(body, `Signature ${hmac(SECRET, body)}`), 'production', 'production secret → production source');
assert.equal(getSignatureSource(body, `Signature ${hmac(SANDBOX_SECRET, body)}`), 'sandbox', 'sandbox secret → sandbox source');
assert.equal(getSignatureSource(body, `Signature ${concatSha1(SANDBOX_SECRET, body)}`), 'sandbox', 'sandbox secret via sha1 concat → sandbox source');
assert.equal(getSignatureSource(body, `Signature ${hmac('wrong-secret', body)}`), null, 'wrong secret → no source');
assert.equal(getSignatureSource(body, ''), null, 'missing header → no source');

// 只配了生产密钥时，沙盒来源必须不存在，避免把生产密钥误当沙盒密钥放宽入账限制
delete process.env.XSOLLA_WEBHOOK_SECRET_SANDBOX;
assert.equal(getSignatureSource(body, `Signature ${hmac(SANDBOX_SECRET, body)}`), null, 'unset sandbox secret must not verify');
assert.equal(getSignatureSource(body, `Signature ${hmac(SECRET, body)}`), 'production', 'production still works without sandbox secret');
process.env.XSOLLA_WEBHOOK_SECRET_SANDBOX = SANDBOX_SECRET;

const findUser = async (id: string) => (id === 'u1' ? { id } : null);
assert.deepEqual(
  await handleUserValidation({ user: { id: 'u1' } }, findUser),
  { status: 200, body: { user: { id: 'u1' } } },
  'existing user should return 200 with user id',
);
// Xsolla 只认 400 + error.code 这一种错误形态；用户不存在必须是 INVALID_USER。
// 曾经返回 404 {"error":"User not found"}，格式不合规会被判为「未正确处理」。
assert.deepEqual(
  await handleUserValidation({ user: { id: 'ghost' } }, findUser),
  { status: 400, body: { error: { code: 'INVALID_USER', message: 'Invalid user' } } },
  'unknown user should return 400 INVALID_USER',
);
assert.equal((await handleUserValidation({}, findUser)).status, 400, 'missing user id should return 400');

// 后台「测试」套件里有两条固定用例，必须能按规范回 200，否则 Xsolla 侧一直判红：
//   1. 「现有用户」固定发 user.id=1111      → 认作占位用户，200
//   2. 「正确支付」固定发 user 1111 + dry_run=1 → 只 200 收口，绝不入账
assert.equal(isXsollaTestUserId({ value: '1111', type: 'string' }), true, '后台测试用户 1111（对象形态）应被认出');
assert.equal(isXsollaTestUserId('1111'), true, '后台测试用户 1111（字符串形态）应被认出');
assert.equal(isXsollaTestUserId({ value: 'cmxjxg2yo0000vsosfqss1gmq' }), false, '真实 cuid 不能被当成测试用户');
assert.equal(isXsollaTestUserId(undefined), false, '缺 user.id 不能当测试用户');

// 注意：dry_run=1 **不足以**判定自检。沙盒环境的真实付款同样带 dry_run=1，
// 真正的判据是「占位用户 1111」。只看 dry_run 会把沙盒付款一律吞掉（曾经的真实 bug）。
assert.equal(
  isDryRunNotification({ transaction: { id: 1111, dry_run: 1 }, user: { id: '1111' } }),
  true,
  'dry_run=1 + 占位用户 1111 才是后台自检通知',
);
assert.equal(
  isDryRunNotification({ transaction: { id: 2253349946, dry_run: 1 }, user: { external_id: 'cmxjxg2yo0000vsosfqss1gmq' } }),
  false,
  '沙盒真实付款 dry_run=1 但用户是真实玩家，不得当自检',
);
assert.equal(isDryRunNotification({ transaction: { id: 2253349946, dry_run: 0 } }), false, '真实交易 dry_run=0 不得当自检');
assert.equal(isDryRunNotification({ transaction: { id: 1 } }), false, '无 dry_run 字段按真实交易处理');
assert.equal(isDryRunNotification({}), false, '空 payload 不能当自检');

assert.equal(resolveXsollaAmount({ items: [{ sku: 'gem_300', quantity: 300 }] }), 420, 'gem_300 = 套餐300 + 20%活动 = 350 × 1.2 = 420');
assert.equal(resolveXsollaAmount({ purchase: { virtual_currency: { sku: 'gem_300', quantity: 300 } } }), 420, 'sku wins over package quantity');
assert.equal(resolveXsollaAmount({ items: [{ sku: 'gem', type: 'virtual_currency', quantity: 300 }] }), 300, 'generic currency sku: grant by quantity');
assert.equal(resolveXsollaAmount({ purchase: { virtual_currency: { quantity: 300 } } }), 300, 'quantity-only: grant by quantity');
assert.equal(resolveXsollaAmount({}), 0, 'no purchase info should grant 0');

// Xsolla 渠道有意在 iOS 基准档位上新增 20% 活动钻（见 GEM_SKU_MAP 注释），
// 因此两表不应强相等；改为校验 Xsolla = round(iOS × 1.2) 的映射关系。
for (const [sku, iapValue] of Object.entries(IAP_GEM_MAP)) {
  assert.equal(GEM_SKU_MAP[sku], Math.round(iapValue * 1.2),
    `Xsolla ${sku} should be 120% of iOS ${sku} (${iapValue} -> ${Math.round(iapValue * 1.2)})`);
}
console.log('ALL_XSOLLA_TESTS_PASS');

// 沙盒真实付款带 dry_run=1，但用户是真实玩家 —— 必须正常入账，不能被当成后台自检跳过。
{
  const { isDryRunNotification } = await import('../utils/xsolla.ts');
  const sandboxPayment = {
    transaction: { dry_run: 1 },
    user: { external_id: 'cmxjxg2yo0000vsosfqss1gmq' },
    order: { id: 822015886 },
  };
  assert.equal(isDryRunNotification(sandboxPayment), false, 'sandbox real payment must not be skipped');
  const adminSelfTest = { transaction: { dry_run: 1 }, user: { id: '1111' } };
  assert.equal(isDryRunNotification(adminSelfTest), true, 'admin placeholder self-test must be skipped');
  const prodPayment = { transaction: { dry_run: 0 }, user: { id: 'someone' } };
  assert.equal(isDryRunNotification(prodPayment), false, 'non-dry-run payment must not be skipped');
}

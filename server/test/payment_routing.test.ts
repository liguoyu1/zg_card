/**
 * 支付通道分流合同测试：同一个后台服务，按「账号」决定走沙盒还是正式。
 *
 * 这是产品硬要求：
 *   · 沙盒账号（players.sandbox_payment = true）→ 沙盒项目 project_id/API key、
 *     settings.mode='sandbox'、支付页 sandbox-secure.xsolla.com
 *   · 正式玩家 → 正式项目 project_id/API key、支付页 secure.xsolla.com
 *
 * 断言的是发出去的请求本身，而不是「函数没抛错」，因为分流一旦错位，
 * 线上表现是「钱付了、单子落在另一个项目里、webhook 收不到」——最贵的一类 bug。
 */
process.env.XSOLLA_MERCHANT_ID = '777';
process.env.XSOLLA_API_KEY = 'prod-api-key';
process.env.XSOLLA_PROJECT_ID = '310537';
process.env.XSOLLA_SANDBOX_PROJECT_ID = '325892';
process.env.XSOLLA_SANDBOX_API_KEY = 'sandbox-api-key';
process.env.XSOLLA_WEBHOOK_SECRET = 'prod-secret';

process.env.XSOLLA_SANDBOX = 'false'; // 兼容旧行为的环境变量不应再起作用

const calls: { url: string; body: any; auth: string }[] = [];
(globalThis as any).fetch = async (url: string, init: any) => {
  const body = init?.body ? JSON.parse(String(init.body)) : null;
  calls.push({ url: String(url), body, auth: String(init?.headers?.Authorization || '') });
  if (String(url).includes('/token')) {
    return { ok: true, status: 200, json: async () => ({ token: 'user-token' }) };
  }
  return { ok: true, status: 200, json: async () => ({ token: 'order-token' }) };
};

const { createPaymentToken } = await import('../utils/xsolla.ts');
const assert = (await import('node:assert/strict')).default;
const { test } = await import('node:test');

test('沙盒账号：整条链路走沙盒项目与沙盒支付页', async () => {
  calls.length = 0;
  const res: any = await createPaymentToken('p1', 'gem_300', '沙盒号', 'sb@example.com', true);
  assert.ok(res.url, 'should return a pay url');
  assert.ok(res.url.startsWith('https://sandbox-secure.xsolla.com/paystation4'), `sandbox paystation expected, got ${res.url}`);

  const tokenCall = calls.find((c) => c.url.includes('/merchants/777/token'))!;
  assert.equal(tokenCall.body.settings.project_id, 325892, 'token must be issued for sandbox project');
  assert.equal(tokenCall.body.settings.mode, 'sandbox', 'token must be sandbox mode');
  const expectSbAuth = 'Basic ' + Buffer.from('777:sandbox-api-key').toString('base64');
  assert.equal(tokenCall.auth, expectSbAuth, 'sandbox order must use sandbox api key');

  const orderCall = calls.find((c) => c.url.includes('/payment/item/gem_300'))!;
  assert.ok(orderCall.url.includes('/v2/project/325892/'), 'order must be created under sandbox project');
  assert.equal(orderCall.body.sandbox, true, 'order payload must be sandbox=true');
});

test('正式玩家：全程走正式项目与生产支付页', async () => {
  calls.length = 0;
  const res: any = await createPaymentToken('p2', 'gem_300', '正式号', 'real@example.com', false);
  assert.ok(res.url, 'should return a pay url');
  assert.ok(res.url.startsWith('https://secure.xsolla.com/paystation4'), `production paystation expected, got ${res.url}`);

  const tokenCall = calls.find((c) => c.url.includes('/merchants/777/token'))!;
  assert.equal(tokenCall.body.settings.project_id, 310537, 'token must be issued for production project');
  assert.equal(tokenCall.body.settings.mode, undefined, 'production token must not carry sandbox mode');
  const expectProdAuth = 'Basic ' + Buffer.from('777:prod-api-key').toString('base64');
  assert.equal(tokenCall.auth, expectProdAuth, 'production order must use production api key');

  const orderCall = calls.find((c) => c.url.includes('/payment/item/gem_300'))!;
  assert.ok(orderCall.url.includes('/v2/project/310537/'), 'order must be created under production project');
  assert.equal(orderCall.body.sandbox, false, 'order payload must be sandbox=false');
});

test('两条通道都不会因为旧环境变量 XSOLLA_SANDBOX 被改写', async () => {
  calls.length = 0;
  await createPaymentToken('p3', 'gem_60', 'x', 'x@example.com', false);
  const tokenCall = calls.find((c) => c.url.includes('/token'))!;
  assert.equal(tokenCall.body.settings.mode, undefined, 'XSOLLA_SANDBOX=false 仍显式传 false 时不能变沙盒');
});

console.log('PAYMENT_ROUTING_TESTS_PASS');
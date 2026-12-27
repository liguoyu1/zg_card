// 支付/资产接口的静态安全契约测试（2026-12-26 生产探针发现的问题不再回退）。
// 只读源码做断言，不需要数据库/Redis；真实行为由 e2e + 线上探针覆盖。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const src = readFileSync(join(here, '..', 'routes', 'api', '[...].ts'), 'utf8');

function block(startMarker: string, length = 1400): string {
  const i = src.indexOf(startMarker);
  assert.ok(i >= 0, `路由块未找到: ${startMarker}`);
  return src.slice(i, i + length);
}

// 1) 凭空加钻入口必须关闭（服务端奖励直接调函数，不走 HTTP）
const addGems = block("path.endsWith('/balance/add-gems')", 700);
assert.ok(addGems.includes('add-gems is disabled'), 'add-gems 必须保持禁用');
assert.ok(!addGems.includes('return await addGems('), 'add-gems 不得再直接落账');

// 2) 扣钻/扣金必须校验 Bearer 并只使用 token 身份，不再信任 body.odID
for (const p of ["/balance/spend-gems", "/balance/spend-gold"]) {
  const b = block(`path.endsWith('${p}')`, 800);
  assert.ok(b.includes("auth?.startsWith('Bearer ')"), `${p} 必须校验 Bearer`);
  assert.ok(b.includes('token.playerId'), `${p} 身份必须取自 token`);
  assert.ok(b.includes("String(odID) !== token.playerId"), `${p} 必须拒绝 body 里的他人 odID`);
}

// 3) 资金流水 / 充值到账查询必须鉴权 + 只能查自己
const tx = block("path.includes('/balance/transactions/')", 900);
assert.ok(tx.includes("auth?.startsWith('Bearer ')") && tx.includes('odID !== token.playerId'), 'transactions 必须鉴权且只能读自己');
const recent = block("path.startsWith('/api/payment/recent/')", 900);
assert.ok(recent.includes("auth?.startsWith('Bearer ')") && recent.includes('odID !== token.playerId'), 'payment/recent 必须鉴权且只能读自己');

// 4) create-token 必须直接从库里取 email（getPlayerProfile 白名单不含 email，曾导致下单 100% 失败）
const ct = block("path === '/api/payment/create-token'", 1800);
assert.ok(!ct.includes('getPlayerProfile(token.playerId)'), 'create-token 不得再用不含 email 的 getPlayerProfile');
assert.ok(ct.includes('email: true') && ct.includes('sandboxPayment: true'), 'create-token 必须直接查询 email/sandboxPayment');

// 5) order-status 查不到订单时不得用历史入账流水冒充本单已付款
const os = block("path === '/api/payment/order-status'", 2200);
assert.ok(os.includes("status: 'unknown', credited: false, gems: 0"), '未知订单必须如实返回 unknown');
assert.ok(!os.includes('credited: true, gems: txn.amount'), '不得再把历史流水当成当前订单的 paid 结论');

console.log('PAYMENT_CONTRACT_TESTS_PASS');

// 6) 购买下限必须按币种折算（钻石定价是金币价 /50）。
//    曾用金币口径的下限卡钻石购买：英雄钻石价 320 永远 < 16000，
//    真机实测「用钻石买英雄/卡牌」100% 返回 invalid cost。
const dbSrc = readFileSync(join(here, '..', 'utils', 'database.ts'), 'utf8');
assert.ok(/GEM_PRICE_RATIO\s*=\s*50/.test(dbSrc), '钻石/金币定价比必须是 50');
assert.ok(dbSrc.includes('function minPurchaseCost('), '购买下限必须按币种分别计算');
assert.ok(dbSrc.includes("const floor = minPurchaseCost(kind, isGem ? 'gem' : 'gold')"), 'purchasePlayerAsset 必须使用按币种的下限');
assert.ok(!/const floor = MIN_PURCHASE_COST\[kind\] \|\| 1;/.test(dbSrc), '不得再直接用金币口径的下限卡钻石购买');

# 真机部署与验证清单（Stage 0.1 + 奖励闭环）

> 本轮修复：金币奖励改为服务端确认后入账（任务/成就/战令/对局），
> 封堵客户端自报余额铸币、对局奖励双发、存档多端静默覆盖。
> 代码侧测试已全绿；**以下必须真机验证后才算闭环**。

---

## 0. 已完成（代码侧，本次改动）

| 项 | 状态 | 证据 |
|---|---|---|
| syncBalance 改纯只读（拒客户端正向补差 + 记 anomaly） | ✅ | server e2e `sync.refused=true` |
| add-gold 加 Bearer 鉴权 + 单笔上限 + rewardId 幂等 | ✅ | e2e `addGold` 重复投放不二次入账 |
| disenchant / exchange 加 rewardId 幂等 | ✅ | e2e 双投放 `alreadyProcessed=true` |
| recordMatch 按 matchId 幂等 + 不再直写 earn_gold | ✅ | e2e 奖励不双发、同 matchId 不记两局 |
| update-stats 带 matchId 只认服务端落库终局 | ✅ | tsc=0 |
| 存档 PUT 支持 baseVersion/baseUpdatedAt 乐观锁，冲突 409 | ✅ | e2e 旧版本不覆盖新存档 |
| 客户端本地经济 1075 项 / 安全探针 48 项 | ✅ | `ALL PASS` / `SEC OK` |
| 服务端单测 4/4、e2e 全绿、tsc=0 | ✅ | `npm test` / `node --test test/e2e` |

---

## 1. 部署顺序（明天统一部署，务必按序）

> 生产构建**忽略 `ZG_API_BASE` 环境变量**（RK-16），真机只能连死在生产地址：
> `https://app-server-production-39d1.up.railway.app`
> 所以必须**先服务端、后客户端**，否则新客户端会打旧接口 → 奖励全部卡在待入账。

1. **服务端先上 Railway**（git push 触发自动构建，约 90–150 秒）
   - 确认环境变量齐全：`DATABASE_URL` / `REDIS_URL` / `JWT_SECRET` / `NODE_ENV=production`
   - 若 schema 有变（本轮没有），先 `prisma migrate deploy`
2. **服务端冒烟**（见第 2 节）全过，再做下一步
3. **客户端发布打包**（按 AGENTS.md 强制流程）：
   - 递增 `pubspec.yaml` 版本号（x.y.z+n，build 号严格大于上一版）
   - 同步全部 `assets/l10n/*.json` 的 `home.version`
   - 只用 `./scripts/package_release.sh --build`，确认签名指纹 / 版本号 / AD_ID 权限自检通过
   - 清理 `dist/` 旧版本文件；Android / iOS 必须同一次构建的产物
4. 真机安装新包，按第 3–6 节验证

---

## 2. 服务端冒烟（部署后立刻做，5 分钟）

用游客登录拿 token（odID 与 token 必须一致）：

```bash
BASE=https://app-server-production-39d1.up.railway.app
# 游客登录 → 记录返回的 token / playerId
curl -s -X POST $BASE/api/auth/guest -H 'Content-Type: application/json' -d '{"name":"冒烟测试"}'
TOKEN=<上一步 token>
```

**2.1 铸币封堵**：报高余额必须被拒，余额不变
```bash
curl -s -X POST $BASE/api/balance/sync -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"odID":"<playerId>","gems":999999,"gold":999999}'
# 期望：{"refused":true, ...}；随后查 /api/balance 余额未变
```

**2.2 奖励幂等**：同一 rewardId 连发两次，只入账一次
```bash
curl -s -X POST $BASE/api/balance/add-gold -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"amount":15,"detail":"reward:smoke_001"}'
# 第二次同样请求 → 期望 alreadyProcessed=true，余额不再增长
```

**2.3 鉴权**：不带 token 调 add-gold 必须 401
```bash
curl -s -o /dev/null -w '%{http_code}' -X POST $BASE/api/balance/add-gold \
  -H 'Content-Type: application/json' -d '{"amount":99999}'
# 期望 401
```

**2.4 对局奖励不双发**：带 matchId 上报胜负后，查余额没有额外 earn_gold。
**2.5 存档乐观锁**：先 GET `/api/save/version` 拿 updatedAt → 用旧 baseVersion PUT → 期望 409，
云端存档未被覆盖。

---

## 3. 奖励闭环（最关键，逐条走）

用真机完成以下操作，**每步后到设置页的「余额/流水」确认服务端到账**：

- [ ] 完成一个每日任务 → 金币到帐；**杀进程重进**再领一次 → 不重复入账
- [ ] 解锁一个成就 → 同上，重进不重复
- [ ] 战领奖励领取 → 同上
- [ ] 打一局 AI 胜利 → 金币结算；**断网重连**后不重复入账
- [ ] 失败安慰金（15 金）→ 待入账提示出现 → 联网后转绿
- [ ] 商店钻石兑换金币 → 扣钻加钱一次；重复提交不二次扣钻
- [ ] 分解卡牌 → 扣卡发钻一次；重复提交不二次发钻

> 判定标准：**每条奖励在服务端流水里只有一条记录**。用双设备登录同一账号反复触发，确认幂等。

---

## 4. 触控 / 布局（390×844 真机）

- [ ] 字体不溢出、按钮不被安全区遮挡（刘海 / 底部 home 条）
- [ ] 触控目标 ≥ 44px；新手教学三步不可误触跳过
- [ ] 卡牌网格 / 商店 / 收藏页滚动流畅，无卡顿掉帧
- [ ] 横竖屏切换后布局不重叠（若本版支持横屏）

## 5. 读屏与无障碍

- [ ] VoiceOver（iOS）/ TalkBack（Android）能读到主要按钮与金币数
- [ ] 键盘焦点环可见（外接键盘场景）

## 6. 支付回跳（有真实支付才做）

- [ ] Xsolla 支付完成 → 回跳游戏 → 钻石到账，重复回跳不二次发放
- [ ] iOS 内购 receipt 校验 → 到账；沙盒支付与真实支付分开统计
- [ ] ATT 授权弹窗正常（iOS 14+）

---

## 7. 观察指标（验证后 24 小时内）

- 服务端日志：`anomaly='client_balance_report_rejected'` 是否有量（有说明还有旧客户端在铸币）
- 交易流水：同一 `externalId` 是否出现多条（幂等失效信号）
- 存档 409 频率：过高说明多端切换场景需要产品层提示
- 崩溃率 / 首屏加载时长无明显回退

---

## 8. 回滚预案

- 服务端异常：Railway 回滚上一个部署；本轮改动数据库 schema 未变，回滚无需改库
- 客户端严重问题：AGENTS.md 流程重新打包，**不要**覆盖已上传的同版本号
- 奖励幂等异常（玩家投诉少钱）：查 Transaction.externalId 定位，手动补发走 add-gold 同一 rewardId（幂等，不会重复）

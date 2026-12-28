# AI 生成资产来源与授权登记

> 记录通过本地 MediaForge 平台（http://8.222.225.115:10015）生成的美术资产，满足商用溯源要求。
> 密钥与项目配置见工作区 `.dsh/AGENTS.md`（不入库）。

| 资产 | 用途 | 生成模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| `assets/ui/bg_menu_hero.webp` | 主菜单主视觉横幅（1280×720） | qwen-image-2.1-turbo | 战国水墨横幅、古代战场远山云海、青铜鼎与竹简、低饱和墨蓝暗金、宣纸纹理、无文字 | 2026-12-25 | PNG→WebP 88% 1280×720 | 本地自部署生成，待人工复核商用授权 |
| `assets/ui/panel_lacquer.webp` | 仪式性弹窗漆器纹理（512×512） | qwen-image-2.1-turbo | 战国水墨暗色漆器面板、深墨蓝黑底、极淡金色云雷回纹、宣纸纤维、无文字无人物 | 2026-12-25 | PNG→WebP 85% 512×512 | 本地自部署生成，待人工复核商用授权 |

## 历史存量资产

`assets/art/heroes/*.webp`（21）、`minions/*.webp`（109）、`spells/*.webp`（66）、`weapons/*.webp`（18）与 `assets/ui/bg_battlefield.webp` 为既有 AI 生成资产，逐图提示词/模型/授权记录尚未补全，属已知合规缺口（见 `output/02_art.md` 第十一节）。

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| B004 | `/tmp/card_regen_probe/minions/yansishi.webp` | qwen-image-2.1-turbo | minion 燕死士 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B017 | `/tmp/card_regen_probe/spells/shengdongjixi.webp` | qwen-image-2.1-turbo | spell 声东击西 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| B007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/hanjibing.webp` | qwen-image-2.1-turbo | minion 韩戟兵 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yiyidailao.webp` | qwen-image-2.1-turbo | spell 以逸待劳 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qinruishi.webp` | qwen-image-2.1-turbo | minion 秦锐士 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/weiwuzu.webp` | qwen-image-2.1-turbo | minion 魏武卒 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| BW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/wugou.webp` | qwen-image-2.1-turbo | weapon 吴钩 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/beishuiyizhan.webp` | qwen-image-2.1-turbo | spell 背水一战 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| BW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/yuewangjian.webp` | qwen-image-2.1-turbo | weapon 越王剑 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qijijishi.webp` | qwen-image-2.1-turbo | minion 齐技击士 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/weiweijiuzhao.webp` | qwen-image-2.1-turbo | spell 围魏救赵 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/pofuchenzhou.webp` | qwen-image-2.1-turbo | spell 破釜沉舟 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| B009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuqi.webp` | qwen-image-2.1-turbo | minion 吴起 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/daofaziran.webp` | qwen-image-2.1-turbo | spell 道法自然 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/qinzeiqinwang.webp` | qwen-image-2.1-turbo | spell 擒贼擒王 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/sunwu.webp` | qwen-image-2.1-turbo | minion 孙武 / bingjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/daotong.webp` | qwen-image-2.1-turbo | minion 道童 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| BW003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zhangbashemao.webp` | qwen-image-2.1-turbo | weapon 丈八蛇矛 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/limu.webp` | qwen-image-2.1-turbo | minion 李牧 / bingjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yangshengzhu.webp` | qwen-image-2.1-turbo | spell 养生主 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/lianpo.webp` | qwen-image-2.1-turbo | minion 廉颇 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/anduchencang.webp` | qwen-image-2.1-turbo | spell 暗度陈仓 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| D015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/shangshanruoshui.webp` | qwen-image-2.1-turbo | spell 上善若水 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/guanxingzhe.webp` | qwen-image-2.1-turbo | minion 观星者 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/shimianmaifu.webp` | qwen-image-2.1-turbo | spell 十面埋伏 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/paodingjieniu.webp` | qwen-image-2.1-turbo | spell 庖丁解牛 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| DW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/daojiafuchen.webp` | qwen-image-2.1-turbo | weapon 道家拂尘 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shoushanren.webp` | qwen-image-2.1-turbo | minion 守山人 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/xujingwuwei.webp` | qwen-image-2.1-turbo | spell 虚静无为 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wenzi.webp` | qwen-image-2.1-turbo | minion 文子 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fushi.webp` | qwen-image-2.1-turbo | minion 符师 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| DW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/taijijian.webp` | qwen-image-2.1-turbo | weapon 太极剑 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhenren.webp` | qwen-image-2.1-turbo | minion 真人 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wuweierzhi.webp` | qwen-image-2.1-turbo | spell 无为而治 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/liezi.webp` | qwen-image-2.1-turbo | minion 列子 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yinshi.webp` | qwen-image-2.1-turbo | minion 隐士 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhuangzi.webp` | qwen-image-2.1-turbo | minion 庄子 / daojia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/qiwulun.webp` | qwen-image-2.1-turbo | spell 齐物论 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/laozi.webp` | qwen-image-2.1-turbo | minion 老子 / daojia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/guanyinzi.webp` | qwen-image-2.1-turbo | minion 关尹子 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/xiaoyaoyou.webp` | qwen-image-2.1-turbo | spell 逍遥游 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| F007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fajiadizi.webp` | qwen-image-2.1-turbo | minion 法家弟子 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/tongyiduliang.webp` | qwen-image-2.1-turbo | spell 统一度量 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xingtu.webp` | qwen-image-2.1-turbo | minion 刑徒 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhifali.webp` | qwen-image-2.1-turbo | minion 执法吏 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yiduanyufa.webp` | qwen-image-2.1-turbo | spell 一断于法 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yuzu.webp` | qwen-image-2.1-turbo | minion 狱卒 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/xingmingzhifa.webp` | qwen-image-2.1-turbo | spell 刑名之法 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/lvlingguan.webp` | qwen-image-2.1-turbo | minion 律令官 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jiangligengzhan.webp` | qwen-image-2.1-turbo | spell 奖励耕战 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| FW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/fajialvchi.webp` | qwen-image-2.1-turbo | weapon 法家律尺 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| F009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/hanfei.webp` | qwen-image-2.1-turbo | minion 韩非 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/sikou.webp` | qwen-image-2.1-turbo | minion 司寇 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| FW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/xingding.webp` | qwen-image-2.1-turbo | weapon 刑鼎 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/likui.webp` | qwen-image-2.1-turbo | minion 李悝 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yifazhiguo.webp` | qwen-image-2.1-turbo | spell 以法治国 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/dali.webp` | qwen-image-2.1-turbo | minion 大理 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/junfayanxing.webp` | qwen-image-2.1-turbo | spell 峻法严刑 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/feichujingtian.webp` | qwen-image-2.1-turbo | spell 废除井田 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shenbuhai.webp` | qwen-image-2.1-turbo | minion 申不害 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mojiadizi.webp` | qwen-image-2.1-turbo | minion 墨家弟子 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| F012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuqibianfa.webp` | qwen-image-2.1-turbo | minion 吴起变法 / fajia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/moshouchenggui.webp` | qwen-image-2.1-turbo | spell 墨守成规 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shouchenggongbing.webp` | qwen-image-2.1-turbo | minion 守城工兵 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/lianzuozhifa.webp` | qwen-image-2.1-turbo | spell 连坐之法 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiguanshou.webp` | qwen-image-2.1-turbo | minion 机关兽 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/dangshizhishu.webp` | qwen-image-2.1-turbo | spell 挡矢之术 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shangyang.webp` | qwen-image-2.1-turbo | minion 商鞅 / fajia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| MW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/mojiajiguannu.webp` | qwen-image-2.1-turbo | weapon 墨家机关弩 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/futun.webp` | qwen-image-2.1-turbo | minion 腹䵍 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/feilefeiming.webp` | qwen-image-2.1-turbo | spell 非乐非命 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| M013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jianaifeigong.webp` | qwen-image-2.1-turbo | spell 兼爱非攻 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qinhuali.webp` | qwen-image-2.1-turbo | minion 禽滑厘 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/huchengnubing.webp` | qwen-image-2.1-turbo | minion 护城弩兵 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/tianzhiminggui.webp` | qwen-image-2.1-turbo | spell 天志明鬼 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiguannushou.webp` | qwen-image-2.1-turbo | minion 机关弩手 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongjiangdashi.webp` | qwen-image-2.1-turbo | minion 工匠大师 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jieyongjiezang.webp` | qwen-image-2.1-turbo | spell 节用节葬 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jiguanzhishu.webp` | qwen-image-2.1-turbo | spell 机关之术 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| MW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/gongshuchi.webp` | qwen-image-2.1-turbo | weapon 公输尺 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mozi.webp` | qwen-image-2.1-turbo | minion 墨子 / mojia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| M006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongchengjuxie.webp` | qwen-image-2.1-turbo | minion 攻城巨械 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/chihou.webp` | qwen-image-2.1-turbo | minion 斥候 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/minbing.webp` | qwen-image-2.1-turbo | minion 民兵 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/liulangzhe.webp` | qwen-image-2.1-turbo | minion 流浪者 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/shangxianshangtong.webp` | qwen-image-2.1-turbo | spell 尚贤尚同 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongshuban.webp` | qwen-image-2.1-turbo | minion 公输班 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shiwei.webp` | qwen-image-2.1-turbo | minion 侍卫 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| NW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/qingtongjian.webp` | qwen-image-2.1-turbo | weapon 青铜剑 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N029 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/diaobingqianjiang.webp` | qwen-image-2.1-turbo | spell 调兵遣将 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi.webp` | qwen-image-2.1-turbo | minion 谋士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jianke.webp` | qwen-image-2.1-turbo | minion 剑客 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yaoshi.webp` | qwen-image-2.1-turbo | minion 药师 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiashi.webp` | qwen-image-2.1-turbo | minion 甲士 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N030 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/simianchuge.webp` | qwen-image-2.1-turbo | spell 四面楚歌 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N031 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zhijizhibi.webp` | qwen-image-2.1-turbo | spell 知己知彼 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongshou.webp` | qwen-image-2.1-turbo | minion 弓手 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/tianjiu.webp` | qwen-image-2.1-turbo | minion 田鸠 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yishi.webp` | qwen-image-2.1-turbo | minion 医师 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qibing.webp` | qwen-image-2.1-turbo | minion 骑兵 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N021 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiangjun.webp` | qwen-image-2.1-turbo | minion 将军 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N032 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jianbiqingye.webp` | qwen-image-2.1-turbo | spell 坚壁清野 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N034 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/qixi.webp` | qwen-image-2.1-turbo | spell 奇袭 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N022 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yongshi.webp` | qwen-image-2.1-turbo | minion 勇士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N036 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jueshengju.webp` | qwen-image-2.1-turbo | spell 决胜局 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N024 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shangjiangjun.webp` | qwen-image-2.1-turbo | minion 上将军 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N023 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zongshi.webp` | qwen-image-2.1-turbo | minion 宗师 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/sanxingwushen.webp` | qwen-image-2.1-turbo | spell 三省吾身 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| NW003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/qinwangjian.webp` | qwen-image-2.1-turbo | weapon 秦王剑 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N025 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhanshen.webp` | qwen-image-2.1-turbo | minion 战神 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N028 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shenlong.webp` | qwen-image-2.1-turbo | minion 神龙 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N027 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/tiandi.webp` | qwen-image-2.1-turbo | minion 天帝 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/rusheng.webp` | qwen-image-2.1-turbo | minion 儒生 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N026 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/bawang.webp` | qwen-image-2.1-turbo | minion 霸王 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cengzi.webp` | qwen-image-2.1-turbo | minion 曾子 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yueshi.webp` | qwen-image-2.1-turbo | minion 乐师 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/dianyuguan.webp` | qwen-image-2.1-turbo | minion 典狱官 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xunzi.webp` | qwen-image-2.1-turbo | minion 荀子 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jiaohuazhongsheng.webp` | qwen-image-2.1-turbo | spell 教化众生 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/renzhenghuamin.webp` | qwen-image-2.1-turbo | spell 仁政化民 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| RW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/liqibianzhong.webp` | qwen-image-2.1-turbo | weapon 礼器编钟 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xianren.webp` | qwen-image-2.1-turbo | minion 贤人 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/kejifuli.webp` | qwen-image-2.1-turbo | spell 克己复礼 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zhanxingwenbu.webp` | qwen-image-2.1-turbo | spell 占星问卜 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/furuixiangzhao.webp` | qwen-image-2.1-turbo | spell 符瑞祥兆 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/renyizhishi.webp` | qwen-image-2.1-turbo | spell 仁义之师 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/kongzi.webp` | qwen-image-2.1-turbo | minion 孔子 / rujia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuxingdizi.webp` | qwen-image-2.1-turbo | minion 五行弟子 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mengzi.webp` | qwen-image-2.1-turbo | minion 孟子 / rujia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhanbushi.webp` | qwen-image-2.1-turbo | minion 占卜师 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Y001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuzhu.webp` | qwen-image-2.1-turbo | minion 巫祝 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zaiyiqiangao.webp` | qwen-image-2.1-turbo | spell 灾异谴告 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wuxingxiangsheng.webp` | qwen-image-2.1-turbo | spell 五行相生 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fengshuishi.webp` | qwen-image-2.1-turbo | minion 风水师 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/anqisheng.webp` | qwen-image-2.1-turbo | minion 安期生 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jisi.webp` | qwen-image-2.1-turbo | minion 祭司 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yinyangtiaohe.webp` | qwen-image-2.1-turbo | spell 阴阳调和 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xingxiangshi.webp` | qwen-image-2.1-turbo | minion 星象师 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wudezhongshi.webp` | qwen-image-2.1-turbo | spell 五德终始 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| YW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/yinyangwuxingzhang.webp` | qwen-image-2.1-turbo | weapon 阴阳五行杖 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Y011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/nangong.webp` | qwen-image-2.1-turbo | minion 南公 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/tianxiangyibian.webp` | qwen-image-2.1-turbo | spell 天象异变 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshushi.webp` | qwen-image-2.1-turbo | minion 方术士 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| YW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zhanxingluopan.webp` | qwen-image-2.1-turbo | weapon 占星罗盘 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gande.webp` | qwen-image-2.1-turbo | minion 甘德 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/dajiuzhoushuo.webp` | qwen-image-2.1-turbo | spell 大九州说 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shishen.webp` | qwen-image-2.1-turbo | minion 石申 / yinyangjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shizhe.webp` | qwen-image-2.1-turbo | minion 使者 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wanbiguizhao.webp` | qwen-image-2.1-turbo | spell 完璧归赵 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Z006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/waijiaoguan.webp` | qwen-image-2.1-turbo | minion 外交官 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| ZW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/hezonglianhengshu.webp` | qwen-image-2.1-turbo | weapon 合纵连横书 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/diaohulishan.webp` | qwen-image-2.1-turbo | spell 调虎离山 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi.webp` | qwen-image-2.1-turbo | minion 谋士 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yuanjiaojingong.webp` | qwen-image-2.1-turbo | spell 远交近攻 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/lijianji.webp` | qwen-image-2.1-turbo | spell 离间计 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/linxiangru.webp` | qwen-image-2.1-turbo | minion 蔺相如 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zonghengbaihe.webp` | qwen-image-2.1-turbo | spell 纵横捭阖 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhangyi.webp` | qwen-image-2.1-turbo | minion 张仪 / zonghengjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/suqin.webp` | qwen-image-2.1-turbo | minion 苏秦 / zonghengjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Z012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/guiguzi.webp` | qwen-image-2.1-turbo | minion 鬼谷子 / zonghengjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fanju.webp` | qwen-image-2.1-turbo | minion 范雎 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| NW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zhangji.webp` | qwen-image-2.1-turbo | weapon 长戟 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wushi.webp` | qwen-image-2.1-turbo | minion 武士 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xiaowei.webp` | qwen-image-2.1-turbo | minion 校尉 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiangling.webp` | qwen-image-2.1-turbo | minion 将领 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N033 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yishaoshengduo.webp` | qwen-image-2.1-turbo | spell 以少胜多 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N038 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/fangeyiji.webp` | qwen-image-2.1-turbo | spell 反戈一击 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mengjiang.webp` | qwen-image-2.1-turbo | minion 猛将 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mouzhu.webp` | qwen-image-2.1-turbo | minion 谋主 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/duwei.webp` | qwen-image-2.1-turbo | minion 都尉 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N035 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zengyuan.webp` | qwen-image-2.1-turbo | spell 增援 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N037 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/hengsaoqianjun.webp` | qwen-image-2.1-turbo | spell 横扫千军 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yidefuren.webp` | qwen-image-2.1-turbo | spell 以德服人 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mengma.webp` | qwen-image-2.1-turbo | minion 猛犸 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/liyuetongchun.webp` | qwen-image-2.1-turbo | spell 礼乐同春 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/liguan.webp` | qwen-image-2.1-turbo | minion 礼官 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fuzi.webp` | qwen-image-2.1-turbo | minion 夫子 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/youjiaowulei.webp` | qwen-image-2.1-turbo | spell 有教无类 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| RW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/rujiayugui.webp` | qwen-image-2.1-turbo | weapon 儒家玉圭 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zilu.webp` | qwen-image-2.1-turbo | minion 子路 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘（AAA 暗黑奇幻 concept art 风格）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Z019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/kongchengji.webp` | qwen-image-2.1-turbo | spell 空城计 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/lianheng.webp` | qwen-image-2.1-turbo | spell 连横 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| ZW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zonghengjiaduanjian.webp` | qwen-image-2.1-turbo | weapon 纵横家短剑 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shuoke.webp` | qwen-image-2.1-turbo | minion 说客 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/hezong.webp` | qwen-image-2.1-turbo | spell 合纵 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/ceshi.webp` | qwen-image-2.1-turbo | minion 策士 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| BW001 | `/tmp/card_regen_v2_probe/weapons/wugou.webp` | qwen-image-2.1-turbo | weapon 吴钩 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D007 | `/tmp/card_regen_v2_probe/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B004 | `/tmp/card_regen_v2_probe/minions/yansishi.webp` | qwen-image-2.1-turbo | minion 燕死士 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N011 | `/tmp/card_regen_v2_probe/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N016 | `/tmp/card_regen_v2_probe/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z003 | `/tmp/card_regen_v2_probe/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z005 | `/tmp/card_regen_v2_probe/minions/moushi.webp` | qwen-image-2.1-turbo | minion 谋士 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B017 | `/tmp/card_regen_v2_probe/spells/shengdongjixi.webp` | qwen-image-2.1-turbo | spell 声东击西 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| B002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qinruishi.webp` | qwen-image-2.1-turbo | minion 秦锐士 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/weiweijiuzhao.webp` | qwen-image-2.1-turbo | spell 围魏救赵 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/shengdongjixi.webp` | qwen-image-2.1-turbo | spell 声东击西 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yansishi.webp` | qwen-image-2.1-turbo | minion 燕死士 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/weiwuzu.webp` | qwen-image-2.1-turbo | minion 魏武卒 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| BW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/wugou.webp` | qwen-image-2.1-turbo | weapon 吴钩 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yiyidailao.webp` | qwen-image-2.1-turbo | spell 以逸待劳 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/hanjibing.webp` | qwen-image-2.1-turbo | minion 韩戟兵 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qijijishi.webp` | qwen-image-2.1-turbo | minion 齐技击士 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| BW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/yuewangjian.webp` | qwen-image-2.1-turbo | weapon 越王剑 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| B003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhaobianqi.webp` | qwen-image-2.1-turbo | minion 赵边骑 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/beishuiyizhan.webp` | qwen-image-2.1-turbo | spell 背水一战 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/shimianmaifu.webp` | qwen-image-2.1-turbo | spell 十面埋伏 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/limu.webp` | qwen-image-2.1-turbo | minion 李牧 / bingjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| BW003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zhangbashemao.webp` | qwen-image-2.1-turbo | weapon 丈八蛇矛 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/sunwu.webp` | qwen-image-2.1-turbo | minion 孙武 / bingjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yangshengzhu.webp` | qwen-image-2.1-turbo | spell 养生主 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/lianpo.webp` | qwen-image-2.1-turbo | minion 廉颇 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/daofaziran.webp` | qwen-image-2.1-turbo | spell 道法自然 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shoushanren.webp` | qwen-image-2.1-turbo | minion 守山人 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| D004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fushi.webp` | qwen-image-2.1-turbo | minion 符师 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/guanxingzhe.webp` | qwen-image-2.1-turbo | minion 观星者 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wenzi.webp` | qwen-image-2.1-turbo | minion 文子 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| DW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/daojiafuchen.webp` | qwen-image-2.1-turbo | weapon 道家拂尘 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| DW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/taijijian.webp` | qwen-image-2.1-turbo | weapon 太极剑 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/xujingwuwei.webp` | qwen-image-2.1-turbo | spell 虚静无为 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhenren.webp` | qwen-image-2.1-turbo | minion 真人 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/guanyinzi.webp` | qwen-image-2.1-turbo | minion 关尹子 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/liezi.webp` | qwen-image-2.1-turbo | minion 列子 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wuweierzhi.webp` | qwen-image-2.1-turbo | spell 无为而治 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| D017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/qiwulun.webp` | qwen-image-2.1-turbo | spell 齐物论 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/xiaoyaoyou.webp` | qwen-image-2.1-turbo | spell 逍遥游 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yinshi.webp` | qwen-image-2.1-turbo | minion 隐士 / daojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/laozi.webp` | qwen-image-2.1-turbo | minion 老子 / daojia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhuangzi.webp` | qwen-image-2.1-turbo | minion 庄子 / daojia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xingtu.webp` | qwen-image-2.1-turbo | minion 刑徒 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yiduanyufa.webp` | qwen-image-2.1-turbo | spell 一断于法 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhifali.webp` | qwen-image-2.1-turbo | minion 执法吏 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fajiadizi.webp` | qwen-image-2.1-turbo | minion 法家弟子 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/tongyiduliang.webp` | qwen-image-2.1-turbo | spell 统一度量 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| FW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/fajialvchi.webp` | qwen-image-2.1-turbo | weapon 法家律尺 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/dali.webp` | qwen-image-2.1-turbo | minion 大理 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shenbuhai.webp` | qwen-image-2.1-turbo | minion 申不害 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/sikou.webp` | qwen-image-2.1-turbo | minion 司寇 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yuzu.webp` | qwen-image-2.1-turbo | minion 狱卒 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/junfayanxing.webp` | qwen-image-2.1-turbo | spell 峻法严刑 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/feichujingtian.webp` | qwen-image-2.1-turbo | spell 废除井田 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuqibianfa.webp` | qwen-image-2.1-turbo | minion 吴起变法 / fajia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/dangshizhishu.webp` | qwen-image-2.1-turbo | spell 挡矢之术 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mojiadizi.webp` | qwen-image-2.1-turbo | minion 墨家弟子 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| F016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yifazhiguo.webp` | qwen-image-2.1-turbo | spell 以法治国 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shangyang.webp` | qwen-image-2.1-turbo | minion 商鞅 / fajia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/moshouchenggui.webp` | qwen-image-2.1-turbo | spell 墨守成规 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiguannushou.webp` | qwen-image-2.1-turbo | minion 机关弩手 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shouchenggongbing.webp` | qwen-image-2.1-turbo | minion 守城工兵 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiguanshou.webp` | qwen-image-2.1-turbo | minion 机关兽 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jianaifeigong.webp` | qwen-image-2.1-turbo | spell 兼爱非攻 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/futun.webp` | qwen-image-2.1-turbo | minion 腹䵍 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/feilefeiming.webp` | qwen-image-2.1-turbo | spell 非乐非命 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| MW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/mojiajiguannu.webp` | qwen-image-2.1-turbo | weapon 墨家机关弩 / mojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| M004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/huchengnubing.webp` | qwen-image-2.1-turbo | minion 护城弩兵 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/tianzhiminggui.webp` | qwen-image-2.1-turbo | spell 天志明鬼 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qinhuali.webp` | qwen-image-2.1-turbo | minion 禽滑厘 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jieyongjiezang.webp` | qwen-image-2.1-turbo | spell 节用节葬 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/tianjiu.webp` | qwen-image-2.1-turbo | minion 田鸠 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| MW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/gongshuchi.webp` | qwen-image-2.1-turbo | weapon 公输尺 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jiguanzhishu.webp` | qwen-image-2.1-turbo | spell 机关之术 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongshuban.webp` | qwen-image-2.1-turbo | minion 公输班 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongjiangdashi.webp` | qwen-image-2.1-turbo | minion 工匠大师 / mojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/shangxianshangtong.webp` | qwen-image-2.1-turbo | spell 尚贤尚同 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| M008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mozi.webp` | qwen-image-2.1-turbo | minion 墨子 / mojia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| M006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongchengjuxie.webp` | qwen-image-2.1-turbo | minion 攻城巨械 / mojia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/minbing.webp` | qwen-image-2.1-turbo | minion 民兵 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/chihou.webp` | qwen-image-2.1-turbo | minion 斥候 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/liulangzhe.webp` | qwen-image-2.1-turbo | minion 流浪者 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N029 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/diaobingqianjiang.webp` | qwen-image-2.1-turbo | spell 调兵遣将 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shiwei.webp` | qwen-image-2.1-turbo | minion 侍卫 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| NW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/qingtongjian.webp` | qwen-image-2.1-turbo | weapon 青铜剑 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yaoshi.webp` | qwen-image-2.1-turbo | minion 药师 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N030 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/simianchuge.webp` | qwen-image-2.1-turbo | spell 四面楚歌 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jianke.webp` | qwen-image-2.1-turbo | minion 剑客 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N031 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zhijizhibi.webp` | qwen-image-2.1-turbo | spell 知己知彼 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiashi.webp` | qwen-image-2.1-turbo | minion 甲士 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi.webp` | qwen-image-2.1-turbo | minion 谋士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gongshou.webp` | qwen-image-2.1-turbo | minion 弓手 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wushi.webp` | qwen-image-2.1-turbo | minion 武士 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N038 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/fangeyiji.webp` | qwen-image-2.1-turbo | spell 反戈一击 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N033 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yishaoshengduo.webp` | qwen-image-2.1-turbo | spell 以少胜多 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mengjiang.webp` | qwen-image-2.1-turbo | minion 猛将 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/duwei.webp` | qwen-image-2.1-turbo | minion 都尉 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mengma.webp` | qwen-image-2.1-turbo | minion 猛犸 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N035 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zengyuan.webp` | qwen-image-2.1-turbo | spell 增援 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mouzhu.webp` | qwen-image-2.1-turbo | minion 谋主 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N021 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiangjun.webp` | qwen-image-2.1-turbo | minion 将军 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N023 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zongshi.webp` | qwen-image-2.1-turbo | minion 宗师 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N022 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yongshi.webp` | qwen-image-2.1-turbo | minion 勇士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N037 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/hengsaoqianjun.webp` | qwen-image-2.1-turbo | spell 横扫千军 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N025 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhanshen.webp` | qwen-image-2.1-turbo | minion 战神 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N036 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jueshengju.webp` | qwen-image-2.1-turbo | spell 决胜局 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N024 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shangjiangjun.webp` | qwen-image-2.1-turbo | minion 上将军 / neutral / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N026 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/bawang.webp` | qwen-image-2.1-turbo | minion 霸王 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| NW003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/qinwangjian.webp` | qwen-image-2.1-turbo | weapon 秦王剑 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N028 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shenlong.webp` | qwen-image-2.1-turbo | minion 神龙 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N027 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/tiandi.webp` | qwen-image-2.1-turbo | minion 天帝 / neutral / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yueshi.webp` | qwen-image-2.1-turbo | minion 乐师 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yidefuren.webp` | qwen-image-2.1-turbo | spell 以德服人 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/rusheng.webp` | qwen-image-2.1-turbo | minion 儒生 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/sanxingwushen.webp` | qwen-image-2.1-turbo | spell 三省吾身 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/liguan.webp` | qwen-image-2.1-turbo | minion 礼官 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| R014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/liyuetongchun.webp` | qwen-image-2.1-turbo | spell 礼乐同春 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/youjiaowulei.webp` | qwen-image-2.1-turbo | spell 有教无类 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| RW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/rujiayugui.webp` | qwen-image-2.1-turbo | weapon 儒家玉圭 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fuzi.webp` | qwen-image-2.1-turbo | minion 夫子 / rujia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zilu.webp` | qwen-image-2.1-turbo | minion 子路 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/kejifuli.webp` | qwen-image-2.1-turbo | spell 克己复礼 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/dianyuguan.webp` | qwen-image-2.1-turbo | minion 典狱官 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/renzhenghuamin.webp` | qwen-image-2.1-turbo | spell 仁政化民 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/junzi.webp` | qwen-image-2.1-turbo | minion 君子 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jiaohuazhongsheng.webp` | qwen-image-2.1-turbo | spell 教化众生 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| R012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cengzi.webp` | qwen-image-2.1-turbo | minion 曾子 / rujia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xianren.webp` | qwen-image-2.1-turbo | minion 贤人 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xunzi.webp` | qwen-image-2.1-turbo | minion 荀子 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuxingdizi.webp` | qwen-image-2.1-turbo | minion 五行弟子 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| RW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/liqibianzhong.webp` | qwen-image-2.1-turbo | weapon 礼器编钟 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/kongzi.webp` | qwen-image-2.1-turbo | minion 孔子 / rujia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/renyizhishi.webp` | qwen-image-2.1-turbo | spell 仁义之师 / rujia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| R009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/mengzi.webp` | qwen-image-2.1-turbo | minion 孟子 / rujia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/furuixiangzhao.webp` | qwen-image-2.1-turbo | spell 符瑞祥兆 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuzhu.webp` | qwen-image-2.1-turbo | minion 巫祝 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Y016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zhanxingwenbu.webp` | qwen-image-2.1-turbo | spell 占星问卜 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zaiyiqiangao.webp` | qwen-image-2.1-turbo | spell 灾异谴告 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wuxingxiangsheng.webp` | qwen-image-2.1-turbo | spell 五行相生 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fengshuishi.webp` | qwen-image-2.1-turbo | minion 风水师 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhanbushi.webp` | qwen-image-2.1-turbo | minion 占卜师 / yinyangjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jisi.webp` | qwen-image-2.1-turbo | minion 祭司 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/anqisheng.webp` | qwen-image-2.1-turbo | minion 安期生 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xingxiangshi.webp` | qwen-image-2.1-turbo | minion 星象师 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| YW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/yinyangwuxingzhang.webp` | qwen-image-2.1-turbo | weapon 阴阳五行杖 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wudezhongshi.webp` | qwen-image-2.1-turbo | spell 五德终始 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Y011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/nangong.webp` | qwen-image-2.1-turbo | minion 南公 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yinyangtiaohe.webp` | qwen-image-2.1-turbo | spell 阴阳调和 / yinyangjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/tianxiangyibian.webp` | qwen-image-2.1-turbo | spell 天象异变 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshushi.webp` | qwen-image-2.1-turbo | minion 方术士 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shishen.webp` | qwen-image-2.1-turbo | minion 石申 / yinyangjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/gande.webp` | qwen-image-2.1-turbo | minion 甘德 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| YW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zhanxingluopan.webp` | qwen-image-2.1-turbo | weapon 占星罗盘 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Y017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/dajiuzhoushuo.webp` | qwen-image-2.1-turbo | spell 大九州说 / yinyangjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/lianheng.webp` | qwen-image-2.1-turbo | spell 连横 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| ZW001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zonghengjiaduanjian.webp` | qwen-image-2.1-turbo | weapon 纵横家短剑 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Y008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zouyan.webp` | qwen-image-2.1-turbo | minion 邹衍 / yinyangjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/bianshi.webp` | qwen-image-2.1-turbo | minion 辩士 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/hezong.webp` | qwen-image-2.1-turbo | spell 合纵 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z019 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/kongchengji.webp` | qwen-image-2.1-turbo | spell 空城计 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/wanbiguizhao.webp` | qwen-image-2.1-turbo | spell 完璧归赵 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| ZW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/hezonglianhengshu.webp` | qwen-image-2.1-turbo | weapon 合纵连横书 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/ceshi.webp` | qwen-image-2.1-turbo | minion 策士 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shuoke.webp` | qwen-image-2.1-turbo | minion 说客 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/shizhe.webp` | qwen-image-2.1-turbo | minion 使者 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Z020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/diaohulishan.webp` | qwen-image-2.1-turbo | spell 调虎离山 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/waijiaoguan.webp` | qwen-image-2.1-turbo | minion 外交官 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/linxiangru.webp` | qwen-image-2.1-turbo | minion 蔺相如 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi.webp` | qwen-image-2.1-turbo | minion 谋士 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fanju.webp` | qwen-image-2.1-turbo | minion 范雎 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/lijianji.webp` | qwen-image-2.1-turbo | spell 离间计 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/zonghengbaihe.webp` | qwen-image-2.1-turbo | spell 纵横捭阖 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z008 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/suqin.webp` | qwen-image-2.1-turbo | minion 苏秦 / zonghengjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/zhangyi.webp` | qwen-image-2.1-turbo | minion 张仪 / zonghengjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/guiguzi.webp` | qwen-image-2.1-turbo | minion 鬼谷子 / zonghengjia / legendary | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| Z015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/yuanjiaojingong.webp` | qwen-image-2.1-turbo | spell 远交近攻 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| B010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/sunbin.webp` | qwen-image-2.1-turbo | minion 孙膑 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/pofuchenzhou.webp` | qwen-image-2.1-turbo | spell 破釜沉舟 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/churuizu.webp` | qwen-image-2.1-turbo | minion 楚锐卒 / bingjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/qinzeiqinwang.webp` | qwen-image-2.1-turbo | spell 擒贼擒王 / bingjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/wuqi.webp` | qwen-image-2.1-turbo | minion 吴起 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| B016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/anduchencang.webp` | qwen-image-2.1-turbo | spell 暗度陈仓 / bingjia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/daotong.webp` | qwen-image-2.1-turbo | minion 道童 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/xingmingzhifa.webp` | qwen-image-2.1-turbo | spell 刑名之法 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D015 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/shangshanruoshui.webp` | qwen-image-2.1-turbo | spell 上善若水 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| F004 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/lvlingguan.webp` | qwen-image-2.1-turbo | minion 律令官 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D020 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/paodingjieniu.webp` | qwen-image-2.1-turbo | spell 庖丁解牛 / daojia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F018 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jiangligengzhan.webp` | qwen-image-2.1-turbo | spell 奖励耕战 / fajia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/likui.webp` | qwen-image-2.1-turbo | minion 李悝 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F017 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/lianzuozhifa.webp` | qwen-image-2.1-turbo | spell 连坐之法 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N010 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/qibing.webp` | qwen-image-2.1-turbo | minion 骑兵 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| F009 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/hanfei.webp` | qwen-image-2.1-turbo | minion 韩非 / fajia / epic | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| FW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/xingding.webp` | qwen-image-2.1-turbo | weapon 刑鼎 / fajia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N012 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/yishi.webp` | qwen-image-2.1-turbo | minion 医师 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N032 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/jianbiqingye.webp` | qwen-image-2.1-turbo | spell 坚壁清野 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N034 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/spells/qixi.webp` | qwen-image-2.1-turbo | spell 奇袭 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| NW002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/weapons/zhangji.webp` | qwen-image-2.1-turbo | weapon 长戟 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N013 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/jiangling.webp` | qwen-image-2.1-turbo | minion 将领 / neutral / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N014 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/xiaowei.webp` | qwen-image-2.1-turbo | minion 校尉 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi.webp` | qwen-image-2.1-turbo | minion 谋士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi.webp` | qwen-image-2.1-turbo | minion 方士 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike.webp` | qwen-image-2.1-turbo | minion 刺客 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi.webp` | qwen-image-2.1-turbo | minion 谋士 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 重构卡牌立绘 v2（身份锚点 + 类型分离，全英文提示词）

| 卡牌 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| N006 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi_neutral.webp` | qwen-image-2.1-turbo | minion 谋士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| D007 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi_daojia.webp` | qwen-image-2.1-turbo | minion 方士 / daojia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N011 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/fangshi_neutral.webp` | qwen-image-2.1-turbo | minion 方士 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| N016 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike_neutral.webp` | qwen-image-2.1-turbo | minion 刺客 / neutral / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/cike_zonghengjia.webp` | qwen-image-2.1-turbo | minion 刺客 / zonghengjia / common | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| Z005 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/minions/moushi_zonghengjia.webp` | qwen-image-2.1-turbo | minion 谋士 / zonghengjia / rare | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 英雄立绘重构（v2 身份锚点，21 位具名历史人物）

| 英雄 ID | 文件名 | 模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| H_B003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/lianpo.webp` | qwen-image-2.1-turbo | hero 廉颇 / bingjia / 赵 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_D001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/laozi.webp` | qwen-image-2.1-turbo | hero 老子 / daojia / 楚 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_B001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/sunbin.webp` | qwen-image-2.1-turbo | hero 孙膑 / bingjia / 齐 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_B002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/wuqi.webp` | qwen-image-2.1-turbo | hero 吴起 / bingjia / 卫 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_D002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/zhuangzi.webp` | qwen-image-2.1-turbo | hero 庄子 / daojia / 宋 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_D003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/liezi.webp` | qwen-image-2.1-turbo | hero 列子 / daojia / 郑 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_F001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/shangyang.webp` | qwen-image-2.1-turbo | hero 商鞅 / fajia / 秦 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_F002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/hanfei.webp` | qwen-image-2.1-turbo | hero 韩非 / fajia / 韩 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_F003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/shenbuhai.webp` | qwen-image-2.1-turbo | hero 申不害 / fajia / 韩 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_M001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/mozi.webp` | qwen-image-2.1-turbo | hero 墨子 / mojia / 宋 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_M002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/gongshuban.webp` | qwen-image-2.1-turbo | hero 公输班 / mojia / 鲁 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_M003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/qinhuali.webp` | qwen-image-2.1-turbo | hero 禽滑厘 / mojia / 卫 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_R001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/kongzi.webp` | qwen-image-2.1-turbo | hero 孔子 / rujia / 鲁 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_R002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/mengzi.webp` | qwen-image-2.1-turbo | hero 孟子 / rujia / 邹 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_R003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/xunzi.webp` | qwen-image-2.1-turbo | hero 荀子 / rujia / 赵 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_Y002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/gande.webp` | qwen-image-2.1-turbo | hero 甘德 / yinyangjia / 齐 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_Y001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/zouyan.webp` | qwen-image-2.1-turbo | hero 邹衍 / yinyangjia / 齐 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_Y003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/shishen.webp` | qwen-image-2.1-turbo | hero 石申 / yinyangjia / 魏 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_Z001 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/suqin.webp` | qwen-image-2.1-turbo | hero 苏秦 / zonghengjia / 周 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_Z002 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/zhangyi.webp` | qwen-image-2.1-turbo | hero 张仪 / zonghengjia / 魏 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |
| H_Z003 | `/Users/liguoyu/Documents/code_s/zg_card/godot_client/assets/art/heroes/guiguzi.webp` | qwen-image-2.1-turbo | hero 鬼谷子 / zonghengjia / 卫 | 2026-12-25 | PNG→WebP 88% 341×512 | 本地自部署生成，待人工复核商用授权 |

## 背景重制（去除百叶窗横纹）

| 资产 | 用途 | 生成模型 | 提示词要点 | 日期 | 后处理 | 授权状态 |
|---|---|---|---|---|---|---|
| `assets/ui/bg_battlefield.webp` | 全站平滑战场背景（1280×720） | qwen-image-2.1-turbo | Dark fantasy Warring States battlefield panorama, misty mountains, fortress banners in fog, slate blue / charcoal / bronze, smooth continuous watercolor wash, **no horizontal lines, no stripes, no banding**, no text/characters | 2026-12-25 | PNG→WebP 88% 1280×720 | 本地自部署生成，待人工复核商用授权 |

配套代码：`scripts/ui/backdrop.gd` 用单个 CanvasItem shader 做片元级连续压暗/暗角，彻底替代旧 52 段 `draw_rect` 造成的百叶窗接缝。

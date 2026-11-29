#!/bin/sh
# 验证 app-ads.txt 已正确发布到开发者网站根目录
# 用法: sh scripts/verify_app_ads.sh
# 可通过 APP_ADS_URL 覆盖目标地址（默认 https://wscard.games/app-ads.txt）

EXPECTED='google.com, pub-8497428839827677, DIRECT, f08c47fec0942fa0'
URL="${APP_ADS_URL:-https://wscard.games/app-ads.txt}"

echo "==> 检查线上文件: $URL"
BODY=$(curl -fsSL --max-time 15 "$URL" 2>/dev/null)
if [ $? -ne 0 ]; then
  echo "✗ 无法获取 $URL （404 / 网络错误 / 尚未部署）"
  exit 1
fi

# 去掉 CR（Windows 换行）与首尾空白后比对
CLEAN=$(printf '%s' "$BODY" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
if [ "$CLEAN" = "$EXPECTED" ]; then
  echo "✓ app-ads.txt 内容正确且可访问"
  echo "  $CLEAN"
else
  echo "✗ app-ads.txt 内容不符！"
  echo "  期望: $EXPECTED"
  echo "  实际: $CLEAN"
  exit 1
fi

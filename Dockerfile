# 战国卡牌 Web 前端镜像 — 多阶段构建
# 阶段 1：在镜像内安装 Flutter SDK 并构建 web 产物
# 阶段 2：nginx 托管静态产物
#
# 本镜像供 Railway（GitHub 集成）/ Docker 直接构建，无需本机 flutter build。
# 如需本地自定义 API 地址，可在构建参数中传入：
#   docker build --build-arg API_BASE_URL=https://wscard.games --build-arg API_HOST=wscard.games .
FROM ghcr.io/cirruslabs/flutter:3.44.0 AS build
WORKDIR /app

# 复制 pubspec 依赖清单（利用构建缓存）
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

# 复制全部源码
COPY . .
# 移除本地旧构建产物，避免混入
RUN rm -rf build

# 构建 web（无 dart-define 时 Flutter 用默认值；有则覆盖）
ARG API_BASE_URL
ARG API_HOST
# Xsolla Login 客户端参数（编译期注入，缺省则按钮/静默登录不可用）
ARG XSOLLA_CLIENT_ID=895277
ARG XSOLLA_PROJECT_ID=6db50f41-6a0a-4b9f-a033-8fd7bfaab372
# 构建号：l10n 请求会带 ?b=<BUILD_ID> 绕开 nginx 的 immutable 缓存。
# 不传则用构建时间，保证每次构建唯一（否则旧语言文件会一直命中缓存，
# 新代码引用的新 key 会在界面上显示成 key 名）。
ARG BUILD_ID=""
RUN BUILD_ID="${BUILD_ID:-$(date +%Y%m%d%H%M%S)}"; \
    export BUILD_ID; \
    if [ -n "$API_BASE_URL" ]; then \
      flutter build web --release --wasm \
        --dart-define=BUILD_ID="$BUILD_ID" \
        --dart-define=API_BASE_URL=$API_BASE_URL \
        --dart-define=API_HOST=$API_HOST \
        --dart-define=XSOLLA_CLIENT_ID=$XSOLLA_CLIENT_ID \
        --dart-define=XSOLLA_PROJECT_ID=$XSOLLA_PROJECT_ID; \
    else \
      flutter build web --release --wasm \
        --dart-define=BUILD_ID="$BUILD_ID" \
        --dart-define=XSOLLA_CLIENT_ID=$XSOLLA_CLIENT_ID \
        --dart-define=XSOLLA_PROJECT_ID=$XSOLLA_PROJECT_ID; \
    fi

# -------------------------------------------------------------------
# 阶段 2：Godot 新客户端（重构版），产物挂到 /g/ 子路径
#
# 为什么同一镜像里塞两个版本：
#   Railway 一个 service 只能绑一个域名，没有按权重分流的原生能力。
#   灰度的可行做法是「同一域名下的子路径」，于是老 Flutter 留在根路径，
#   Godot 版放 /g/，两套产物共用一台服务、一份构建流水线。
# -------------------------------------------------------------------
FROM debian:bookworm-slim AS godot-build

# Godot 版本必须与 godot_client/project.godot 的 config/version 一致，
# 否则导出模板对不上、打出来的 pck 会在浏览器里报版本不符。
ARG GODOT_VERSION=4.7.2
ARG GODOT_REL=${GODOT_VERSION}-stable

ENV GODOT=/usr/local/bin/godot
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl unzip python3 python3-pil \
    && rm -rf /var/lib/apt/lists/*

# 引擎本体 + 导出模板（web 打包必须要 release 模板）。
# 注意模板目录要先建出 "<版本>.<status>" 这一层：Godot 就是按这个名字找的，
# 只 mkdir 到 export_templates 的话下面那条 mv 会因为目标不存在而直接失败。
RUN set -eux; \
    base="https://github.com/godotengine/godot/releases/download/${GODOT_REL}"; \
    curl -fsSL -o /tmp/godot.zip "${base}/Godot_v${GODOT_REL}_linux.x86_64.zip"; \
    unzip -q -o /tmp/godot.zip -d /usr/local/bin; \
    mv "/usr/local/bin/Godot_v${GODOT_REL}_linux.x86_64" "$GODOT"; \
    chmod +x "$GODOT"; \
    curl -fsSL -o /tmp/templates.tpz "${base}/Godot_v${GODOT_REL}_export_templates.tpz"; \
    tpl_dir="/root/.local/share/godot/export_templates/${GODOT_VERSION}.stable"; \
    mkdir -p "$tpl_dir"; \
    unzip -q -o /tmp/templates.tpz -d /tmp/tpl; \
    mv /tmp/tpl/templates/* "$tpl_dir/"; \
    rm -rf /tmp/godot.zip /tmp/templates.tpz /tmp/tpl; \
    "$GODOT" --version

WORKDIR /src
COPY godot_client/ ./

# 产物写进 build/web；.gitignore 里 build/ 不入库，所以必须在这里现构建。
# --headless：容器里没有 X11；先 --import 再导出，否则首次导出缺 .godot 缓存。
# 末尾补的 icon.png 不是 Godot 导出的产物（导出预设里 html/export_icon=false），
# 而是启动页 HTML 里 <img class="mf-icon" src="icon.png"> 直接引用的文件，
# 不补这一步线上启动页就是个裂图。
# 体积上限：1.2.0 起美术资源翻倍（21 张英雄立绘/头像、5 张章节主视觉、
# 商店与段位素材），本地实测 pck 35MB。旧的 20MB 断言会让构建直接失败
# （12/28 那次 push 就是死在这条上，线上 /g/ 一直停在 12/26 的旧包）。
# 60MB 只是防呆上限：真跑飞了（比如把 .godot 缓存或原始大图打进包）还能拦住。
RUN set -eux; \
    "$GODOT" --headless --path . --import || true; \
    mkdir -p build/web; \
    "$GODOT" --headless --path . --export-release "Web" build/web/index.html; \
    test -s build/web/index.pck; \
    test -s build/web/index.wasm; \
    mkdir -p build/web/pay-return; \
    cp tools/web_static/pay-return.html build/web/pay-return/index.html; \
    test -s build/web/pay-return/index.html; \
    echo "pck=$(stat -c%s build/web/index.pck) bytes"; \
    test "$(stat -c%s build/web/index.pck)" -lt 60000000; \
    python3 -c "from PIL import Image; Image.open('icon.png').convert('RGB').resize((256, 256), Image.LANCZOS).save('build/web/icon.png', optimize=True)"; \
    test -s build/web/icon.png

FROM nginx:alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
COPY --from=build /app/build/web /usr/share/nginx/html
# Godot 新版挂到 /g/，与根路径的 Flutter 版并存
COPY --from=godot-build /src/build/web /usr/share/nginx/html/g
# 把 Godot 导出的 brotli 预压缩件转成 gzip 预压缩件。
#
# nginx:alpine 没有 brotli 模块（要另行编译），所以原包里那些
# index.wasm.br / index.pck.br 谁也不会去读 —— 线上实测 index.wasm
# 一直是 39.5MB 裸传给浏览器，弱网要等两分钟，首屏就像卡死。
# 这里解出来重新压成 .gz，配合 nginx.conf 的 gzip_static 直接命中：
#   index.wasm  39.5MB -> 9.6MB
# 源 .br 用完即删，不让它白白占镜像层。
RUN set -eu; \
    apk add --no-cache brotli; \
    find /usr/share/nginx/html -name '*.br' | while read -r f; do \
        brotli -d -c "$f" | gzip -9 -c > "${f%.br}.gz"; \
        rm -f "$f"; \
    done; \
    for f in $(find /usr/share/nginx/html -name 'index.pck' -o -name 'index.wasm'); do \
        [ -f "$f.gz" ] || gzip -9 -c "$f" > "$f.gz"; \
    done; \
    test -s /usr/share/nginx/html/g/index.pck.gz; \
    apk del brotli
# 修正静态文件权限
RUN chmod -R a+r /usr/share/nginx/html
EXPOSE 80
CMD ["/entrypoint.sh"]

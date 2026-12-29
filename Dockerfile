# 战国卡牌 Web 前端镜像
#
# 2026-12-29 起：根路径直接托管 Godot 新客户端，原来的 /g/ 灰度子路径下线，
# Flutter 老客户端的产物不再构建 —— 网页端就是同一个 wscard.games 链接，
# 打开即进新客户端并直接登录，不再需要 /g/ 前缀。
#
# 静态站（多语言落地页 / 攻略 / 法务 / 下载 / 截图）继续保留，
# 直接从仓库 web/ 进镜像，不再经过 flutter build。
#
# 本镜像供 Railway（GitHub 集成）/ Docker 直接构建。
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
    # 老 Flutter SW 的自毁脚本：没有它，老访客的浏览器会一直用缓存的旧界面
    cp tools/web_static/flutter_service_worker.js build/web/flutter_service_worker.js; \
    test -s build/web/flutter_service_worker.js; \
    echo "pck=$(stat -c%s build/web/index.pck) bytes"; \
    test "$(stat -c%s build/web/index.pck)" -lt 60000000; \
    python3 -c "from PIL import Image; Image.open('icon.png').convert('RGB').resize((256, 256), Image.LANCZOS).save('build/web/icon.png', optimize=True)"; \
    test -s build/web/icon.png; \
    # 首页现在是这台客户端，Godot 导出的 head 只有 title，得补回 canonical/description/og
    python3 tools/web_static/inject_seo_head.py build/web/index.html; \
    grep -q 'rel="canonical"' build/web/index.html

FROM nginx:alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
# Godot 客户端直接进根路径：wscard.games 打开即新客户端
COPY --from=godot-build /src/build/web /usr/share/nginx/html
# 静态站（落地页 / 攻略 / 法务 / 下载 / 截图 / robots / sitemap）从仓库覆盖进来。
# 这两个文件是 Flutter 专属的入口，必须丢掉，否则会把 Godot 首页顶掉：
#   index.html            Flutter 模板首页
#   flutter_bootstrap.js  Flutter 启动引导
COPY web/ /tmp/static/
RUN set -eu; \
    rm -f /tmp/static/index.html /tmp/static/flutter_bootstrap.js; \
    cp -a /tmp/static/. /usr/share/nginx/html/; \
    rm -rf /tmp/static; \
    test -s /usr/share/nginx/html/index.html; \
    test -s /usr/share/nginx/html/index.pck; \
    test ! -f /usr/share/nginx/html/flutter_bootstrap.js; \
    test -s /usr/share/nginx/html/landing.html; \
    test -s /usr/share/nginx/html/sitemap.xml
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
    test -s /usr/share/nginx/html/index.pck.gz; \
    apk del brotli
# 修正静态文件权限
RUN chmod -R a+r /usr/share/nginx/html
EXPOSE 80
CMD ["/entrypoint.sh"]

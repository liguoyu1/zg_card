# 战国卡牌 Web 前端镜像 — 多阶段构建
# 阶段 1：在镜像内安装 Flutter SDK 并构建 web 产物
# 阶段 2：nginx 托管静态产物
#
# 本镜像供 Railway（GitHub 集成）/ Docker 直接构建，无需本机 flutter build。
#
# 为什么自己装 SDK 而不用 ghcr.io/cirruslabs/flutter 镜像：
# 该镜像最新只到 3.44.0，落后本地开发环境（3.50.1）。版本不一致会导致
# 「本地构建通过、线上构建失败」的隐性偏差，且线上产物与本地无法对比。
# 这里直接从官方发布地址下载指定版本，一处参数即可对齐。
#
# 中国大陆本地构建（速度差约 200 倍，实测 61KB/s vs 18MB/s）：
#   docker build \
#     --build-arg FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn \
#     --build-arg PUB_HOSTED_URL=https://pub.flutter-io.cn \
#     --build-arg APT_MIRROR=mirrors.aliyun.com .
# Railway 构建机在海外，保持默认官方源最快。
FROM debian:bookworm-slim AS build

ARG FLUTTER_VERSION=3.50.1
ARG FLUTTER_STORAGE_BASE_URL=https://storage.googleapis.com
ARG PUB_HOSTED_URL=https://pub.dev
ARG APT_MIRROR=""

# git 是 flutter 命令的硬依赖（SDK 版本检测走 git describe）；
# xz-utils 用于解压 tar.xz；libglu1-mesa 供部分图形工具链接。
RUN if [ -n "$APT_MIRROR" ]; then \
      sed -i "s|deb.debian.org|${APT_MIRROR}|g" /etc/apt/sources.list.d/debian.sources 2>/dev/null || true; \
    fi; \
    apt-get update && apt-get install -y --no-install-recommends \
      curl ca-certificates git unzip xz-utils zip libglu1-mesa \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    curl -fsSL -o /tmp/flutter.tar.xz \
      "${FLUTTER_STORAGE_BASE_URL}/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"; \
    tar -xf /tmp/flutter.tar.xz -C /opt; \
    rm /tmp/flutter.tar.xz; \
    git config --global --add safe.directory /opt/flutter

ENV PATH="/opt/flutter/bin:${PATH}"
# 关闭统计上报，避免构建期联网等待
ENV FLUTTER_SUPPRESS_ANALYTICS=true
# pub 包源：国内构建时由 build-arg 覆盖
ENV PUB_HOSTED_URL=${PUB_HOSTED_URL}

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
RUN if [ -n "$API_BASE_URL" ]; then \
      flutter build web --release --wasm \
        --dart-define=API_BASE_URL=$API_BASE_URL \
        --dart-define=API_HOST=$API_HOST \
        --dart-define=XSOLLA_CLIENT_ID=$XSOLLA_CLIENT_ID \
        --dart-define=XSOLLA_PROJECT_ID=$XSOLLA_PROJECT_ID; \
    else \
      flutter build web --release --wasm \
        --dart-define=XSOLLA_CLIENT_ID=$XSOLLA_CLIENT_ID \
        --dart-define=XSOLLA_PROJECT_ID=$XSOLLA_PROJECT_ID; \
    fi

FROM nginx:alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
COPY --from=build /app/build/web /usr/share/nginx/html
# 修正静态文件权限
RUN chmod -R a+r /usr/share/nginx/html
EXPOSE 80
CMD ["/entrypoint.sh"]

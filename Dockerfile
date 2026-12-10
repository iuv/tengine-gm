# syntax=docker/dockerfile:1

# ============================================================
# 构建阶段：编译 Tengine + Tongsuo
# ============================================================
FROM alpine:3.22 AS builder

ARG TENGINE_VERSION=3.1.0
ARG TONGSUO_VERSION=8.4.0

RUN apk add --no-cache \
    build-base \
    cmake \
    perl \
    perl-dev \
    curl \
    ca-certificates \
    linux-headers \
    openssl-dev \
    pcre2-dev \
    zlib-dev

WORKDIR /tmp/build

RUN curl -fsSL "https://github.com/alibaba/tengine/archive/refs/tags/${TENGINE_VERSION}.tar.gz" \
        -o tengine.tar.gz \
    && curl -fsSL "https://github.com/Tongsuo-Project/Tongsuo/archive/refs/tags/${TONGSUO_VERSION}.tar.gz" \
        -o tongsuo.tar.gz \
    && tar xzf tengine.tar.gz \
    && tar xzf tongsuo.tar.gz

# ---------- 安装 Tongsuo 命令行工具到 /usr/local/tongsuo ----------
WORKDIR /tmp/build/Tongsuo-${TONGSUO_VERSION}
RUN ./config \
        --prefix=/usr/local/tongsuo \
        --api=1.1.1 \
        enable-ntls \
        enable-sm2 \
        enable-sm3 \
        enable-sm4 \
    && make -j"$(nproc)" \
    && make install_sw

# ---------- 编译 Tengine（复用同一份 Tongsuo 源码） ----------
WORKDIR /tmp/build/tengine-${TENGINE_VERSION}
RUN ./configure \
    --prefix=/usr/local/nginx \
    --add-module=modules/ngx_tongsuo_ntls \
    --with-openssl=/tmp/build/Tongsuo-${TONGSUO_VERSION} \
    --with-openssl-opt='--api=1.1.1 enable-ntls enable-sm2 enable-sm3 enable-sm4' \
    --with-http_ssl_module \
    --with-http_v2_module \
    --with-stream \
    --with-stream_ssl_module \
    --with-stream_sni \
    --with-cc-opt="-Wno-error" \
    && make -j"$(nproc)" \
    && make install

# ============================================================
# 运行阶段：包含 Nginx + Tongsuo/OpenSSL 工具
# ============================================================
FROM alpine:3.22 AS runtime

RUN apk add --no-cache \
    pcre2 \
    zlib \
    libstdc++ \
    ca-certificates

# ---------- 复制 Tengine 安装树 ----------
COPY --from=builder /usr/local/nginx /usr/local/nginx

# ---------- 复制 Tongsuo 完整安装树 ----------
COPY --from=builder /usr/local/tongsuo /usr/local/tongsuo

# ---------- 设置 PATH 与动态库路径（musl 依赖 LD_LIBRARY_PATH） ----------
ENV PATH="/usr/local/tongsuo/bin:/usr/local/nginx/sbin:${PATH}"
ENV LD_LIBRARY_PATH="/usr/local/tongsuo/lib64:/usr/local/tongsuo/lib:${LD_LIBRARY_PATH}"

# 创建 tongsuo 软链接（如果只有 openssl 可执行文件）
RUN if [ -x /usr/local/tongsuo/bin/openssl ] && [ ! -e /usr/local/tongsuo/bin/tongsuo ]; then \
        ln -s /usr/local/tongsuo/bin/openssl /usr/local/tongsuo/bin/tongsuo; \
    fi

# 验证 openssl 命令可正常执行
RUN openssl version

# 证书工作目录
RUN mkdir -p /usr/local/nginx/conf/certs

EXPOSE 80 443
STOPSIGNAL SIGTERM

CMD ["nginx", "-g", "daemon off;"]

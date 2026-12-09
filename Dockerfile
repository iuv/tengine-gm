# ---------- 构建阶段 ----------
FROM --platform=$BUILDPLATFORM alpine:3.22 AS builder

COPY --from=tonistiigi/xx / /

ENV CC=xx-clang \
    CXX=xx-clang++ \
    TENGINE_VERSION="3.1.0" \
    TONGSUO_VERSION="8.4.0"

RUN apk add --no-cache \
    build-base \
    cmake \
    perl \
    perl-dev \
    curl \
    ca-certificates \
    linux-headers \
    clang \
    lld

RUN xx-apk add --no-cache \
    gcc \
    musl-dev \
    openssl-dev \
    pcre2-dev \
    zlib-dev

WORKDIR /tmp/build

RUN curl -fsSL https://github.com/alibaba/tengine/archive/refs/tags/${TENGINE_VERSION}.tar.gz -o tengine.tar.gz \
    && curl -fsSL https://github.com/Tongsuo-Project/Tongsuo/archive/refs/tags/${TONGSUO_VERSION}.tar.gz -o tongsuo.tar.gz \
    && tar xzf tengine.tar.gz \
    && tar xzf tongsuo.tar.gz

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
    && make -j$(nproc) \
    && make install

# ---------- 运行阶段 ----------
FROM alpine:3.22

RUN apk add --no-cache \
    pcre2 \
    zlib \
    ca-certificates

COPY --from=builder /usr/local/nginx /usr/local/nginx

# 把 Tongsuo 命令和相关工具带进来
COPY --from=builder /tmp/build/Tongsuo-8.4.0/apps/openssl /usr/local/bin/openssl
COPY --from=builder /tmp/build/Tongsuo-8.4.0/apps/tongsuo /usr/local/bin/tongsuo

RUN chmod +x /usr/local/bin/openssl /usr/local/bin/tongsuo \
    && mkdir -p /usr/local/nginx/conf/certs \
    && mkdir -p /usr/local/nginx/html \
    && echo "ntls ok" > /usr/local/nginx/html/index.html

ENV PATH=/usr/local/nginx/sbin:/usr/local/bin:$PATH

EXPOSE 80 443
STOPSIGNAL SIGTERM

CMD ["nginx", "-g", "daemon off;"]

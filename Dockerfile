# syntax=docker/dockerfile:1.7

ARG ALPINE_VERSION=3.22
ARG TENGINE_VERSION=3.1.0
ARG TONGSUO_VERSION=8.4.0

FROM --platform=$BUILDPLATFORM alpine:${ALPINE_VERSION} AS builder

COPY --from=tonistiigi/xx / /

ARG TENGINE_VERSION
ARG TONGSUO_VERSION
ARG TARGETPLATFORM
ARG TARGETARCH

ENV CC=xx-clang \
    CXX=xx-clang++ \
    AR=xx-ar \
    RANLIB=xx-ranlib \
    STRIP=xx-strip \
    PKG_CONFIG=xx-pkg-config

RUN apk add --no-cache \
    build-base \
    perl \
    perl-dev \
    curl \
    ca-certificates \
    linux-headers \
    clang \
    lld \
    file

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

WORKDIR /tmp/build/Tongsuo-${TONGSUO_VERSION}
RUN ./config \
    --prefix=/usr/local/tongsuo \
    --openssldir=/usr/local/tongsuo/ssl \
    --libdir=lib \
    --api=1.1.1 \
    enable-ntls enable-sm2 enable-sm3 enable-sm4 \
    && make -j"$(nproc)" \
    && make install_sw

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

RUN file /usr/local/tongsuo/bin/tongsuo /usr/local/tongsuo/bin/openssl /usr/local/nginx/sbin/nginx

FROM alpine:${ALPINE_VERSION}

RUN apk add --no-cache \
    pcre2 \
    zlib \
    ca-certificates \
    libgcc

COPY --from=builder /usr/local/nginx /usr/local/nginx
COPY --from=builder /usr/local/tongsuo /usr/local/tongsuo

RUN ln -sf /usr/local/tongsuo/bin/openssl /usr/local/bin/openssl \
    && ln -sf /usr/local/tongsuo/bin/tongsuo /usr/local/bin/tongsuo \
    && mkdir -p /usr/local/nginx/conf/certs \
    && mkdir -p /usr/local/nginx/html \
    && echo "ntls ok" > /usr/local/nginx/html/index.html

ENV PATH=/usr/local/nginx/sbin:/usr/local/tongsuo/bin:/usr/local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

EXPOSE 80 443
STOPSIGNAL SIGTERM

CMD ["/usr/local/nginx/sbin/nginx", "-g", "daemon off;"]

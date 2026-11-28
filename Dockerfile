FROM node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS node

FROM node AS llrt
RUN apk add --no-cache build-base clang cmake curl linux-headers perl python3 rustup yarn zstd
WORKDIR /src/llrt
ARG LLRT_VERSION=v0.10.0-beta
ARG LLRT_SHA256=f1d6d68a77ca924d20e08a9991135f8924e8ef28371870fcca2fc4171d7dd371
RUN curl -fsSL --retry 3 "https://codeload.github.com/awslabs/llrt/tar.gz/refs/tags/${LLRT_VERSION}" -o /tmp/llrt.tar.gz && \
    echo "${LLRT_SHA256}  /tmp/llrt.tar.gz" | sha256sum -c - && \
    tar -xzf /tmp/llrt.tar.gz --strip-components=1 && rm /tmp/llrt.tar.gz
ENV PATH="/root/.cargo/bin:${PATH}"
# Use the release's Rust nightly and build the no-SDK runtime for the native musl target.
RUN nightly=$(awk '$1 == "RUST_VERSION" && $2 == "=" { print $3; exit }' Makefile) && \
    rustup-init -y --no-modify-path --profile minimal --default-toolchain "${nightly:?}" --component rust-src
RUN yarn install --frozen-lockfile && SDK_BUNDLE_MODE=NONE make js
# snmalloc links -lgcc_s even for static musl. Alpine ships that runtime as two archives.
RUN echo 'GROUP ( -lgcc -lgcc_eh )' > /usr/local/lib/libgcc_s.a
RUN target=$(rustc -vV | awk '/^host:/ { print $2 }') && \
    cargo build --locked --release --target "${target:?}" --bin llrt \
        -p llrt -p llrt_tls --features llrt_tls/native-roots && \
    install -Dm755 "target/${target}/release/llrt" /tools/llrt

FROM node AS build
RUN apk add --no-cache curl git
WORKDIR /work

ARG CF_REV=90aaf73ac72f5c57d4c544afb451e5b25e06be76
ARG CF_SHA256=ece94636ea62911a377c5348e75a5e32a921c78453e305e0b546de5ebe4a241c
RUN curl -fsSL --retry 3 "https://codeload.github.com/cloudflare/cf/tar.gz/${CF_REV}" -o /tmp/cf.tar.gz && \
    echo "${CF_SHA256}  /tmp/cf.tar.gz" | sha256sum -c - && \
    tar -xzf /tmp/cf.tar.gz --strip-components=1 \
        "cf-${CF_REV}/packages/cli/src" "cf-${CF_REV}/packages/cli/package.json" \
        "cf-${CF_REV}/LICENSE-APACHE" "cf-${CF_REV}/LICENSE-MIT"

COPY package*.json ./
RUN npm ci --no-audit --no-fund
COPY patches/llrt-compat.patch /tmp/
RUN git apply --whitespace=error /tmp/llrt-compat.patch
COPY native/ packages/cli/native/
WORKDIR /work/packages/cli
COPY --from=llrt /tools/llrt /tools/llrt
ARG CF_NATIVE_DENY=""
RUN node native/build.mjs && /tools/llrt compile native.mjs /tmp/cf --executable

FROM scratch AS binary
COPY --from=build /tmp/cf /cf
USER 65532:65532
RUN ["/cf", "--version"]
COPY --from=build /work/LICENSE-* /licenses/cf/
COPY licenses/llrt/ /licenses/llrt/
COPY --from=llrt /root/.cargo/registry/src/*/rustls-native-certs-*/LICENSE-ISC /licenses/rustls-native-certs/LICENSE-ISC
COPY --from=llrt /root/.cargo/registry/src/*/openssl-probe-*/LICENSE-MIT /licenses/openssl-probe/LICENSE-MIT
COPY --from=build /work/node_modules/yargs/LICENSE /licenses/yargs/
COPY --from=build /work/node_modules/yargs-parser/LICENSE.txt /licenses/yargs-parser/
COPY --from=build /work/node_modules/cliui/LICENSE.txt /licenses/cliui/
COPY --from=build /work/node_modules/dequal/license /licenses/dequal/
ENTRYPOINT ["/cf"]

FROM node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS build
RUN apk add --no-cache curl git unzip
WORKDIR /work

ARG CF_REV=90aaf73ac72f5c57d4c544afb451e5b25e06be76
ARG CF_SHA256=ece94636ea62911a377c5348e75a5e32a921c78453e305e0b546de5ebe4a241c
RUN curl -fsSL --retry 3 "https://codeload.github.com/cloudflare/cf/tar.gz/${CF_REV}" -o /tmp/cf.tar.gz && \
    echo "${CF_SHA256}  /tmp/cf.tar.gz" | sha256sum -c - && \
    tar -xzf /tmp/cf.tar.gz --strip-components=1 \
        "cf-${CF_REV}/packages/cli/src" "cf-${CF_REV}/packages/cli/package.json" \
        "cf-${CF_REV}/LICENSE-APACHE" "cf-${CF_REV}/LICENSE-MIT"

ARG TARGETARCH
ARG LLRT_VERSION=v0.10.0-beta
RUN case "${TARGETARCH}" in \
        amd64) arch=x64; sha=1d7588a0727cf914b8eb0d0987572d3db0081e96e2dd2f8bd77cd11213d2100d ;; \
        arm64) arch=arm64; sha=115999b93f1e03df25a67c9d8c16a186632eb60d48a4a82d26c00c2fad991dee ;; \
        *) echo "Unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac && \
    curl -fsSL --retry 3 "https://github.com/awslabs/llrt/releases/download/${LLRT_VERSION}/llrt-linux-${arch}-no-sdk.zip" -o /tmp/llrt.zip && \
    echo "${sha}  /tmp/llrt.zip" | sha256sum -c - && unzip -q /tmp/llrt.zip -d /tools

COPY package*.json ./
RUN npm ci --no-audit --no-fund
COPY patches/llrt-compat.patch /tmp/
RUN git apply --whitespace=error /tmp/llrt-compat.patch
COPY native/ packages/cli/native/
WORKDIR /work/packages/cli
ARG CF_NATIVE_DENY=""
RUN node native/build.mjs && /tools/llrt compile native.mjs /tmp/cf --executable

FROM scratch AS binary
COPY --from=build /tmp/cf /cf
USER 65532:65532
RUN ["/cf", "--version"]
COPY --from=build /work/LICENSE-* /licenses/cf/
COPY licenses/llrt/ /licenses/llrt/
COPY --from=build /work/node_modules/yargs/LICENSE /licenses/yargs/
COPY --from=build /work/node_modules/yargs-parser/LICENSE.txt /licenses/yargs-parser/
COPY --from=build /work/node_modules/cliui/LICENSE.txt /licenses/cliui/
COPY --from=build /work/node_modules/dequal/license /licenses/dequal/
ENTRYPOINT ["/cf"]

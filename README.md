# cf-llrt

A single, statically linked Linux executable for Cloudflare API commands. It embeds Amazon's LLRT runtime and the generated command handlers from Cloudflare's `cf`. You can run it on amd64 or arm64 without installing Node.js.

## Install a release

Use the GitHub CLI authenticated with access to `ViglaOps/cf-llrt`. Run this in an empty directory to install the latest amd64 release. Use `arm64` for an AArch64 host.

```sh
arch=amd64
gh release download --repo ViglaOps/cf-llrt \
  --pattern "cf-linux-$arch.tar.gz" --pattern SHA256SUMS &&
sha256sum --check --ignore-missing SHA256SUMS &&
tar -xzf "cf-linux-$arch.tar.gz" cf &&
install -Dm755 cf "$HOME/.local/bin/cf"
```

## Use cf

Set `CLOUDFLARE_API_TOKEN` to a token with permissions for the operation. Account-scoped commands also need `CLOUDFLARE_ACCOUNT_ID`. For zone-scoped commands, pass `--zone` or set `CLOUDFLARE_ZONE_ID`. Commands that need a Worker name take it explicitly.

```sh
cf zones list --name example.com
cf o11y telemetry query --help
cf o11y telemetry query --body @query.json
cf --list-excluded
```

At the pinned revision the default binary includes 2,752 of 3,031 catalog entries. Hand-written workflows such as OAuth login and local development are excluded, along with generated handlers that require raw responses, passthrough requests, or multipart uploads. `--list-excluded` reports the command and reason for each omission. The runtime uses environment credentials and skips project configuration and interactive prompts. Operations that require confirmation need `--force`.

To use a compatible API endpoint, set `CLOUDFLARE_API_BASE_URL` to its base URL including the API prefix. The binary trusts bundled public roots and reads the Linux trust store. To select a PEM trust bundle or certificate directory, set `SSL_CERT_FILE` or `SSL_CERT_DIR`.

## Build from source

Docker Buildx fetches and verifies the pinned Cloudflare and LLRT sources. A separate stage builds the static LLRT runtime with native certificate support. The build applies a small compatibility patch, bundles the generated commands and their parser, then compiles the bundle with LLRT. The final build stage runs the binary in a scratch image.

```sh
docker buildx build --platform linux/amd64 --output type=local,dest=dist .
```

This writes `dist/cf` and its license files. Use `linux/arm64` for the arm64 binary. On a matching Linux host, run the HTTPS smoke test with `python3 tests/smoke.py dist/cf` (requires OpenSSL). To run the scratch image directly, build with `docker build -t cf-llrt .` and run `docker run --rm cf-llrt --version`.

For a smaller binary, pass `--build-arg 'CF_NATIVE_DENY=dns/records zones/list'` to the build. Each space-separated path excludes a command or group. Unknown paths fail the build.

## Releases and updates

The GitHub Actions workflow builds and tests both architectures on pull requests and pushes to `main`. Pushing a `v*` tag also publishes both tested archives and `SHA256SUMS` to a GitHub Release. Each archive contains an executable named `cf` and its licenses.

The tag versions this distribution. `cf --version` reports the upstream CLI version. The initial build uses Cloudflare `cf` at `90aaf73ac` (1.0.0-rc.6) and LLRT v0.10.0-beta. When updating Cloudflare, change the source revision and archive checksum in the Dockerfile, review the compatibility patch and align esbuild and yargs in the npm lockfile with upstream. When updating LLRT, update the tag, its source archive checksum, and its notices in `licenses/llrt/`.

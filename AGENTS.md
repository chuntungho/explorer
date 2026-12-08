# Agent Guide

This file provides guidance to agents when working with code in this repository.

## Commands

- `./gradlew bootRun` — run locally; the `local` profile is active by default (`APP_ENV`).
- `./gradlew test` — run all tests.
- `./gradlew test --tests 'com.chuntung.explorer.util.CustomFileTypeDetectorTest'` — run one test class (append `.probeContentType` to target a method).
- `./gradlew build` — compile, test, and package.
- `./gradlew bootJar && docker build -t explorer .` — layered JVM image.
- `./gradlew bootBuildImage` — native-image container via paketobuildpacks; this is what CI runs.
- `./gradlew nativeCompile` — local GraalVM native binary (requires GraalVM JDK 25).

There is no lint, format, or static-analysis task: the OpenRewrite plugin is commented out in `build.gradle`, so `test`/`build` are the only gates.

The UI is served at `http://localhost:8080`. `application-local.yml` sets `explorer.assets-path: src/main/resources/static`, and `AssetManager` prefers files on disk over the classpath, so edits to `static/` are picked up without restarting.

Toolchain is Java 25 (`build.gradle`); CI uses GraalVM Community 25. The `Dockerfile` still targets Temurin 21 — note this if you build through it rather than `bootBuildImage`/`bootJar`+JRE.

## What this is

A Spring Boot 4 reverse proxy that renders arbitrary sites inside a tabbed browser UI. The target host is encoded into the subdomain rather than passed as a parameter:

`https://www-google-com.localhost/search?q=x` → proxies `https://www.google.com/search?q=x`

Encoding (`util/UrlUtil`): `.` → `-`, literal `-` → `--`, port appended as `-<port>`. Encoded labels longer than the 63-char DNS limit are stored as `md5-<hash>` in `UrlUtil.hostCache` and substituted back on the next request.

It also doubles as a Docker Hub registry mirror (the README's `registry-mirrors` setup). That use case is why `ProxyManager.trimHeaders` rewrites the `Bearer realm="https://auth.docker.io/token"` challenge in `www-authenticate` through `UrlUtil.proxyUrl` — it is deliberate, not dead code.

## Request flow

Two entry points, selected by the `Host` header:

1. `filter/ExplorerFilter` (`@Order(1)`) — runs when `Host == explorer.host`. Serves the built-in UI (`static/browser.html`, `/robots.txt`, other assets) and handles `?url=...&direct=true`; without `direct` it 302-redirects to the wildcard-domain equivalent of the URL.
2. `controller/ProxyController` (`/**`) — every other host is treated as a proxied site. `UrlUtil.splitUris` splits the request into the remote URI and the proxy-host URI, then `ProxyManager.proxy` fetches it.

`manager/ProxyManager` is the core: it trims/transforms headers (`explorer.proxy-headers`, `excluded-headers`, `transform-headers`), runs request blocks, rewrites 3xx `Location` back through `UrlUtil.proxyUrl`, and hands `text/html` bodies to `HtmlResolver`. The `RestTemplate` is a custom `StreamRestTemplate` (no redirect following, deferred response close) so non-HTML responses stream rather than buffer fully.

`manager/HtmlResolver` uses jsoup to rewrite URL-bearing attributes on elements and form actions into proxied URLs, optionally strips scripts/media, then runs `BlockManager.postHandle` before re-encoding. Per-page options come from query params parsed by `ExplorerSetting`: `cs` (charset), `re` (readable mode), `ba` (block ads), `rs` (remove scripts), `rmr` (media types to remove).

## Blocking and page rewriting

`manager/BlockManager` collects every `handler/BlockHandler` bean from the Spring context and calls it for matching URIs:

- `BlockRuleHandler` — YAML rules from `explorer.block-rules`; `host-pattern` and `block-paths` are regexes, `block-contents` are jsoup selectors with `action: REMOVE | HIDE | CUSTOM` plus attribute/replace/prepend/append edits.
- `DomainBlackListHandler` — rejects whole domains listed in `explorer.domain-black-list`.
- `BrowserInterceptor` — injects `<meta>` tags and `interceptor.js` into every proxied HTML page.

`static/interceptor.js` is the client half: it rewrites `fetch`, `XMLHttpRequest`, `Image` src, link clicks, and newly created nodes so pages keep working on a proxied domain, and posts `load`/`unload` messages to the parent frame. `static/browser.js` is the tab/iframe shell that consumes those messages.

To change behavior, add another `BlockHandler` bean (auto-registered) or a YAML block rule in `application*.yml`.

## Configuration

`config/ExplorerProperties` binds `explorer.*`; it is registered as a `@Bean` in `WebConfig`, so new settings must be added there as fields with getters/setters.

- `explorer.host` / `explorer.url` — address of the explorer UI.
- `explorer.wildcard-host` — wildcard domain used for proxied URLs (falls back to the request host).
- `explorer.host-mappings` — short aliases such as `google: www.google.com`; a bare label otherwise defaults to `<label>.com`.
- `explorer.proxy` — optional upstream SOCKS/HTTP proxy.
- `server.tomcat.*` in `application.yml` relaxes query-char/header limits for real-world URLs; keep these when touching Tomcat config.

Profiles: `application.yml` (shared), `application-local.yml` (dev defaults bound to localhost), `docker/application-prod.yml` (prod placeholders). `spring.profiles.active` defaults to `local`. List-valued settings do not merge across profiles: `explorer.block-rules` under `local` replaces the base list wholesale (hence the "override built-in rules" comment).

## Gotchas

- Dispatch is purely by `Host` header. Testing a proxied host manually means sending, e.g., `Host: baidu.localhost:8080`, not a path prefix.
- Default `explorer.excluded-headers` strips `Content-Security-Policy` and `X-Frame-Options`; proxied pages will not render in the browser iframe without this.
- HTML responses are always re-encoded as gzip, even when the origin used brotli.
- `UrlUtil.hostCache` is in-memory and per-process, so restarting or scaling replicas breaks previously issued links to long hostnames.
- `BlockHandler` ordering is whatever the Spring context returns — do not rely on it.

## Deployment

Production requires wildcard DNS and a wildcard TLS certificate. `docker/docker-compose.yml` runs nginx (TLS termination for `your-domain.com` and `*.your-domain.com`) in front of the explorer container; `docker/nginx-explorer.conf` and `docker/application-prod.yml` contain the placeholders to fill in. CI (`.github/workflows/workflow.yaml`) builds the native image with GraalVM 25 via `gradle bootBuildImage`, pushes `sha-<commit>` and `latest`, then runs `kubectl rollout restart deployment explorer`. `build.gradle` configures `graalvmNative` build args (`-H:+AddAllCharsets`, excludes `application-local.yml` from the image).

## Tests

`ExplorerControllerTest` is an end-to-end MockMvc test that proxies a multipart upload to `baidu.localhost` (i.e. `baidu.com`), so it needs outbound network access and asserts against a live third-party site. `CustomFileTypeDetectorTest` covers the MIME overrides registered via `META-INF/services/java.nio.file.spi.FileTypeDetector` (`.ico`/`.js`), which the default JDK detector misses. Note that CI runs `bootBuildImage`, which does not depend on `test`, so tests are effectively advisory — run `./gradlew test` locally before pushing.
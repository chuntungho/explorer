# Explorer

**Explore the world wide web customized to your wish.**

[![Build](https://github.com/chuntungho/explorer/actions/workflows/workflow.yaml/badge.svg)](https://github.com/chuntungho/explorer/actions/workflows/workflow.yaml)
[![Java](https://img.shields.io/badge/Java-25-orange)](https://openjdk.org/)
[![Spring Boot](https://img.shields.io/badge/Spring%20Boot-4-6DB33F)](https://spring.io/projects/spring-boot)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Explorer is a self-hosted web proxy that opens any website inside a tabbed browser UI. Instead of passing the target site as a query parameter, Explorer mirrors every host under a wildcard domain — so links, forms, scripts, and assets keep working while the whole browsing session stays inside the proxy.

## Online Demo

[https://x.chuntung.com](https://x.chuntung.com)

## Features

- **Tabbed browsing** — visit multiple sites side by side, each in its own iframe tab.
- **Transparent host mirroring** — subdomains encode the real host, so relative URLs and redirects work naturally.
- **Automatic rewriting** — HTML links, form actions, `fetch`/XHR calls, images, and dynamically created nodes are redirected through the proxy.
- **Blocking rules** — block request paths, rewrite or remove headers, and edit HTML with CSS selectors.
- **Domain blacklist** — refuse to proxy domains you don't want users to reach.
- **Per-page options** — strip scripts or media, and override the HTML charset on demand.
- **Docker Hub mirror** — optionally use your Explorer instance as a Docker registry mirror.

## How It Works

Explorer turns a hostname into a subdomain: `.` becomes `-`, a literal `-` becomes `--`, and a port is appended as `-<port>`.

```
GET http://www-google-com.localhost:8080/search?q=explorer
                      │
                      ▼  decode subdomain: www-google-com → www.google.com
GET https://www.google.com/search?q=explorer
                      │
                      ▼  fetch, then rewrite links and assets through the proxy
Response rendered inside the Explorer tab
```

A wildcard DNS record and wildcard certificate make every mirrored host resolve to the same instance.

## Quick Start

### Run with Docker

```bash
docker run --name explorer -p 8080:8080 chuntungho/explorer
```

### Run from source

Requires JDK 25.

```bash
./gradlew bootRun
```

Then open <http://localhost:8080> and type a URL into the address bar. To open a site directly, use its mirrored host, for example:

```
http://www-google-com.localhost:8080
```

### Page options

Append these query parameters to a proxied URL:

| Parameter    | Effect                                                                 |
| ------------ | ---------------------------------------------------------------------- |
| `rs=true`    | Remove all `<script>` elements from the page.                          |
| `rmr=gif`    | Remove media whose URL ends with the given extension (default: `gif`, `swf`). |
| `cs=gbk`     | Override the charset used to parse HTML when the origin omits one.    |
| `direct=true` | With `?url=...`, stream the response directly instead of redirecting to the mirrored subdomain. |

## Use as a Docker Mirror

Edit `/etc/docker/daemon.json`:

```json
{
  "registry-mirrors": ["https://docker.x.chuntung.com"]
}
```

Restart Docker to apply the change, then log in with a Docker Hub [Personal access token](https://docs.docker.com/security/access-tokens/):

```bash
docker login docker.x.chuntung.com -u <your-account>
```

## Configuration

Settings live in `src/main/resources/application.yml`; `application-local.yml` and `docker/application-prod.yml` override them per environment.

```yaml
explorer:
  # Host header that opens the Explorer UI (exact match, including the port,
  # without a scheme). Every other host is handled as a proxied site.
  host: localhost:8080

  # Base host (again host:port, no scheme) that proxied pages are served from:
  # https://www.google.com/search?q=x becomes
  # http://www-google-com.<wildcard-host>/search?q=x
  wildcard-host: localhost:8080

  host-mappings:
    google: www.google.com       # lets you type "google" instead of the full host
```

`host` and `wildcard-host` are usually the same. They differ when the UI and proxied pages live on different domains — for example, serving the UI at `explorer.example.com` while proxied pages use `*.example.com` (so `host: explorer.example.com`, `wildcard-host: example.com`). If `wildcard-host` is left empty, the incoming request's host is used instead.

`explorer.block-rules` can block paths, set or remove response headers, and modify HTML elements with jsoup selectors. See `application-local.yml` for working examples.

## Deployment

> **Prerequisites:** a wildcard DNS record (for example `*.your-domain.com`) and a wildcard TLS certificate.

The `docker/` directory contains a ready-to-adapt deployment:

- `docker/docker-compose.yml` — nginx (TLS termination) in front of Explorer.
- `docker/nginx-explorer.conf` — reverse-proxy configuration.
- `docker/application-prod.yml` — domain placeholders to fill in.

## Development

```bash
./gradlew test     # run the test suite
./gradlew build    # compile, test, and package
```

`./gradlew bootBuildImage` builds the native-image container used by CI (GraalVM 25).

## License

[MIT](LICENSE)
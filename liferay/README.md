# ai-liferay

Java / Liferay development kit. Part of [AI Development Containers](../README.md); shared run
model, persistence and GUI plumbing live in [docs/TECHNICAL.md](../docs/TECHNICAL.md). Builds
`FROM localhost/ai-aibase`, so all of base's tools ([AI CLIs, GUI apps, …](../aibase/README.md)) are
here too. Run **`tools`** inside the container to list its commands.

## Technical

- `FROM localhost/ai-aibase`; adds Temurin **JDK 17/21/25** via SDKMAN (`/opt/sdkman`, default 21),
  Gradle and Maven, and the **Blade CLI** (a system-wide `/opt/blade/blade.jar` + `blade`
  wrapper). SDKMAN's JDKs register as `17/21/25-sys` (the apt-installed Temurin builds).
- **fnm** with Node **18 / 20 / 22 / 24** preinstalled (default 22) in `FNM_DIR=/opt/fnm`, plus an
  **`nvm`** shell alias backed by fnm — see [Node selection](#node-selection).
- **IntelliJ IDEA Ultimate** and **Zed** (newest release at build time) under `/opt`; **PostgreSQL** and **MinIO** run as the container
  user with data under `$HOME`; **SQLLine** (JDBC client) + the Postgres JDBC driver.
- The **Liferay command set** (`liferay-common.sh`, `liferay-env-create`, `liferay-start`,
  `liferay-stop`, `liferay-up`, `liferay-down`, `liferay-status`,
  `liferay-env-define`, `liferay-env-undefine`, `liferay-env-list`, `proxy-start`, `proxy-stop`,
  `liferay-log`, `liferay-tomcat-log`, `liferay-db-schema`, `liferay-db-backup`, `stop-all`) is baked into `/usr/local/bin`
  by `liferay/Containerfile`. The build helper `scripts/install-liferay-envs.sh` only generates
  `liferay-download` + the shared bundle resolver (`/usr/local/lib/liferay-bundle.sh`); the
  Containerfile COPYs the canonical scripts over the top. Their internals (design, exit codes,
  port sets) are documented in **[scripts/README.md](scripts/README.md)**.
- **Search is Liferay's own embedded Elasticsearch sidecar** — each environment boots its own on
  a per-env port (staging 20201, live 21201). There is no standalone Elasticsearch service.

## JDK selection

```bash
sdk use java 25-sys        # switch JDK for this shell
sdk default java 17-sys    # persist the default
```

## Node selection

For Liferay front-end work (themes, JS portlets, `liferay-npm-scripts`, client extensions) that
needs a specific Node/npm. Every interactive shell activates the default (22) and **auto-switches
on `cd`** into a directory with `.nvmrc` / `.node-version`.

```bash
nvm ls                     # installed versions (18, 20, 22, 24)
nvm use 18                 # switch this shell (node + npm)
nvm install                # install + use the version from ./.nvmrc
nvm install 16             # add another version (persists in /opt/fnm for this container)
nvm alias default 20       # default for new shells
nvm exec 18 npm ci         # one command under another version
```

`nvm` here is a small shell function over **fnm** (same version store, same `.nvmrc` support);
`fnm` itself works too. Real nvm isn't used because it refuses to run while
`NPM_CONFIG_PREFIX` is set, and the base image sets that to `/opt/npm` for the AI CLIs — those keep
using the base Node regardless of what `nvm use` selects. Liferay Workspace's Gradle node plugin
downloads its own Node (`node.version` in `gradle.properties`) and is unaffected.

## IntelliJ IDEA Ultimate

Launch with `idea` (open the project on `/work`). It needs a JetBrains subscription (30-day
trial otherwise); add the Liferay plugin from the IDE Marketplace. Its JBR uses X11, so a
**named** liferay sandbox (`connect-sandboxed.sh`) already gets `--gui --x11` automatically; for
one-shot use run `run-sandboxed.sh --gui --x11 --persist-work liferay ~/proj idea`.

## Zed

Launch with `zed /work` (or `zed <file>`). Zed is GPU-accelerated (Vulkan) and Wayland-native, so
`--gui` is enough — no `--x11`. The image installs the **newest stable release** at build time
(`build.sh` looks up the latest tag; pin one with `ZED_VERSION=v1.30.2 ./build.sh liferay`); the
installed tag is in `/opt/zed.app/VERSION`. In-app auto-update is off — rebuild to update.

- **TypeScript / JavaScript** — built in (vtsls/typescript-language-server, ESLint, Prettier);
  Zed downloads the language servers on first use.
- **Java** — Zed's `java` extension (Eclipse **jdtls**), auto-installed on first launch, running
  on JDK 25 (`/opt/sdkman/candidates/java/25-sys`; current jdtls needs 25+, independent of `sdk use`
  — projects still build with whatever JDK their build selects).
  Gradle/Maven projects (Liferay Workspace, Blade modules) are imported by jdtls.

Folders open **trusted** (`"session": { "trust_all_worktrees": true }`), so language servers start
immediately instead of waiting for Zed's "Trust" banner — the sandbox container is the boundary.
Set it to `false` in your settings to get Zed's restricted mode back.

On first launch `zed` copies the template `/etc/ai-dev/zed/settings.json` to
`~/.config/zed/settings.json` (only if that file doesn't exist — edit it freely). Extensions and
language servers live under `~/.local/share/zed`, so with `--persist-work` they download once per
project; an ephemeral sandbox fetches them again each run (needs network).

## Databases: PostgreSQL, MinIO, SQLLine

```bash
podman/run-sandboxed.sh --persist-work --host-network liferay ~/projects/portal
# inside the container:
pg-start        # PostgreSQL  :5432   data in /work/.local/share/postgres
minio-start     # MinIO S3 :9000 / console :9001 (minioadmin/minioadmin)
pg-sql lportal  # SQLLine (JDBC) shell on the local DB
```

- `pg-sql [db]` opens a **SQLLine** JDBC shell on the running PostgreSQL (`\q`/`!quit` to exit);
  raw form: `sqlline -u jdbc:postgresql://localhost:5432/<db> -n ubuntu`.
- With `--persist-work` everything lives under `<project>/` and survives the run; `--host-network`
  makes the services reachable from the host at `localhost:<port>`.

## Liferay: services and remote publishing

**Environments.** `staging` (port base 20) and `live` (21) are built in. Define more — e.g. a
`uat` or a second dev portal — with `liferay-env-define`; each gets its own port set, database
`lportal_<name>`, sidecar port and hostnames, and every `liferay-*` command (up/down/status/log/
db-*) accepts it:

```bash
liferay-env-list                        # defined envs: base, URL, installed, running
liferay-env-define uat                  # next free base (22) -> http://localhost:22080
liferay-env-define perf --base 30       # explicit base (22–59) -> :30080
liferay-env-create "$BUNDLE" uat        # install it like any other env
liferay-up uat
liferay-env-undefine uat                # only after liferay-down uat && rm -rf ~/liferay/uat
```

Definitions live in `~/liferay/environments` (`<project>/liferay/environments` under
`--persist-work`), one `name base` pair per line. Names are lowercase `a-z` then `a-z0-9` (max
20) because they end up in a hostname and a database name. Undefining keeps the database (it
prints the `dropdb` command).

**Hostname aliases.** A liferay sandbox resolves `staging.local`, `live.local`, `liferay.local`
and `<env>.local` for every env in `<project>/liferay/environments` to `127.0.0.1` (added via
podman `--add-host` when the sandbox is **created** — recreate the sandbox after defining a new env
to get its `.local` name; `<env>.localhost` needs no alias, see below). Reach an environment by its
port under the matching name — `staging.local:20080`, `live.local:21080` — which gives each env
**separate cookie domains**, so you can stay logged into both portals at once without their
`localhost` sessions colliding. Override the set with `AI_HOST_ALIASES="a.local b.local"` (or
`AI_HOST_ALIASES=""` to disable). Note: these just make the names resolve; to *map a Liferay
site* to one of them you'd also set `virtual.hosts.valid.hosts` in the portal config, but plain
access + cookie separation needs nothing extra.

**Reverse proxy (port 80).** `proxy-start` runs a small Caddy proxy that maps hostnames to the
envs on **:80**, so you can browse them portless. Its config is generated from the defined envs
on every start (re-run `proxy-start` after `liferay-env-define`; it restarts a running proxy):

| URL | → env |
|-----|-------|
| `http://staging.local` / `http://liferay.local` (or `.localhost`) | staging (`localhost:20080`) |
| `http://live.local` / `http://live.localhost` | live (`localhost:21080`) |
| `http://<env>.local` / `http://<env>.localhost` | `<env>` (`localhost:<base>080`) |

`*.localhost` resolves to loopback in browsers without any `/etc/hosts` entry, so a freshly
defined env is reachable at `http://<env>.localhost` immediately.

```bash
proxy-start     # (re)start the :80 proxy   |   proxy-stop to stop it
```

Because binding `:80` needs the container's **own** network namespace, run the liferay sandbox
**without `--host-network`** (the default) and browse from the **in-container** Chrome/WebStorm/
IDEA — `run-sandboxed.sh` gives the liferay kit the `net.ipv4.ip_unprivileged_port_start=0` sysctl so
the unprivileged user can bind `:80` (skipped under `--host-network`, where `proxy-start` will
tell you to drop that flag). Envs created by `liferay-env-create` set `virtual.hosts.valid.hosts=*`
so Liferay accepts the proxied Host; **existing** envs need that line added to `portal-ext.properties`
(or recreate them). If you want Liferay's own absolute redirects to drop the `:20080` port too, add
a Tomcat `RemoteIpValve` (or `web.server.http.port=80`) — optional; plain navigation works without
it.

Liferay connects as DB user **`liferay`** / password **`admin`** (each `lportal_<env>` DB is
owned by that role). Override with `LIFERAY_DB_USER` / `LIFERAY_DB_PASSWORD` before
`liferay-env-create`. Local PostgreSQL is trust-auth, so the password isn't enforced for
localhost connections; connect as this user with
`sqlline -u jdbc:postgresql://localhost:5432/<db> -n liferay -p admin`.

### Remote publishing (staging → live)

The built-in environments run side by side on distinct port sets (user-defined envs follow the
same `<base>NNN` pattern — see `liferay-env-list`):

| Env     | HTTP  | Shutdown | SSL redirect | Gogo shell | ES sidecar | Database          |
|---------|-------|----------|--------------|------------|------------|-------------------|
| staging | 20080 | 20005    | 20443        | 20311      | 20201      | `lportal_staging` |
| live    | 21080 | 21005    | 21443        | 21311      | 21201      | `lportal_live`    |

```bash
BUNDLE=$(liferay-download dxp)          # fetch the bundle .tar.gz, prints its path (once)
liferay-env-create "$BUNDLE"            # install staging (default env) FROM that tarball
liferay-env-create "$BUNDLE" live       # install live from the same tarball
liferay-up staging                      # http://localhost:20080  (test@liferay.com / test)
liferay-up live                         # http://localhost:21080
liferay-status                          # health of both envs + PostgreSQL
liferay-down staging                    # stop (reliably; force-kills a stuck JVM)
```

**Lifecycle commands.** `liferay-up <env>` is the recommended start — it brings up PostgreSQL if
needed, creates/repairs the DB role & database, and waits until the portal actually serves HTTP
(add `--restart` to recycle a wedged instance, `--timeout N` to change the boot wait). Search
needs no separate step — Liferay boots its embedded Elasticsearch sidecar itself. `liferay-down
<env>` stops it reliably; `liferay-status [env]` is a read-only health report. These wrap the
low-level `liferay-start`/`liferay-stop` (which just call Tomcat's start/shutdown), and
`pg-start` still works standalone.

**`stop-all`** stops every running service in one go — every Liferay env, the Caddy proxy,
MinIO, then PostgreSQL last (it's what the Liferay JVMs use). It's idempotent: anything already
stopped is just reported.

**Logs.** `liferay-log [env]` follows the portal log (newest `~/liferay/<env>/logs/liferay.*.log`);
`liferay-tomcat-log [env]` follows Tomcat's `catalina.out`. Env defaults to staging; any extra
arguments go to `tail` (default `-n 200`), e.g. `liferay-log live -n 1000`.

**Database dumps.** Credentials and DB name are read from the env's `portal-ext.properties`
(default `liferay`/`admin`, `lportal_<env>`); PostgreSQL must be running.

```bash
liferay-db-schema staging               # structure only -> ~/liferay/backups/staging-schema-<ts>.sql
liferay-db-backup live                  # full backup    -> ~/liferay/backups/live-<ts>.dump
liferay-db-backup live /work/live.dump  # explicit output file
pg_restore -h localhost -U liferay -d lportal_live --no-owner --clean --if-exists /work/live.dump
```

The schema dump is plain SQL (`--schema-only --no-owner --no-privileges`, diffable); the full
backup is pg_dump custom format (compressed, restore with `pg_restore`). Dumps are written to a
`.partial` file and renamed on success, so a failed run never leaves a truncated file.

**Download vs install.** `liferay-download [dxp|ce] [release]` is the only step that hits the
repository — it caches the bundle in `~/liferay/downloads` and prints the tarball path.
`liferay-env-create <path-to-bundle.tar.gz> [env]` then **installs from that explicit
path** (it never downloads and never guesses a directory). The env name is optional and defaults
to **staging** — pass `live` or any env defined with `liferay-env-define`. Give it any tarball — a
`liferay-download` result, or your own custom/offline build from anywhere on the filesystem.

**Product is detected, not selected** — `liferay-env-create` reads the product (DXP vs CE) and
release straight off the unpacked bundle (`.liferay-version`, with the filename as a fallback),
so there is no product/release argument. `liferay-download [dxp|ce] [release]` still chooses what
to *fetch*:

- Default download is **DXP** (EE) at a pinned quarterly release (`2026.q2.11`; bump
  `DEFAULT_DXP_RELEASE` in `scripts/install-liferay-envs.sh` to move). A release override is the
  third argument, e.g. `liferay-download dxp 2026.q1.5`.
- `liferay-download ce` fetches Portal CE 7.4 GA132.
- `LIFERAY_BUNDLE_URL` overrides the download URL.
- Both environments must be the **same product+release** for remote publishing — env-create
  warns if they differ (tracked in `<project>/liferay/<env>/.product`).

**DXP activation key (EE subscription):** download the key XML from
[support.liferay.com](https://support.liferay.com) (Account → Activation Keys) into
`<project>/liferay/licenses/` once — env-create copies every XML there into the new env's
`deploy/` folder automatically (also hot-deployable into `<project>/liferay/<env>/deploy/` while
running).

Bundles live under `<project>/liferay/<env>` and survive the run. All environments share
`<project>/liferay/tunnel-secret` (`tunneling.servlet.shared.secret`), so remote publishing works
out of the box: in staging, enable staging for the site under **Publishing → Staging → Remote
Live** with host `localhost`, port `21080`, and the live site's ID. Note: two Liferays need
~5–6 GB free RAM.

---

For the design and internals of the `liferay-*` scripts (authority split, exit codes, port sets,
the embedded-sidecar configuration), see **[scripts/README.md](scripts/README.md)**.

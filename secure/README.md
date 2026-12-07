# secure kit — `localhost/ai-secure`

A minimal private-browsing image. It is **standalone** (`FROM debian:trixie`, no AI tools,
not based on aibase) and contains:

- **Chromium** (`chromium`): Debian's official package (stable channel, Debian security
  updates), Wayland-native. Debian is the base because Ubuntu's `chromium` is a snap stub that
  doesn't run in containers.
- **ArtCraft apps** ([getartcraft.com](https://getartcraft.com/apps), Apache-2.0/MIT, native Rust
  with wgpu, no Electron/GTK). The newest release of each is installed at build time:
  - `photocraft`: image editor (layers, masks, adjustment layers, PSD). Early alpha.
  - `filmcraft`: video editor (timeline, trimming, color grading). In development.
  - `pdfcraft`: PDF workbench (read, organize, combine, split, encrypt). Early alpha.
  - `wordcraft`: word processor (.docx, track changes). In development.

  Each app also ships a command-line tool (`photocraft-cli`, `pdfcraft-cli`, and so on).
  Their open and save dialogs go through xdg-desktop-portal, so the image has the portal with
  its LXQt backend (the same Qt file dialog as PCManFM-Qt). Each app launch gets a private
  session bus, and the portal starts on it on demand.
- **File manager and image viewer**: `files` (PCManFM-Qt) shows image and video thumbnails,
  and double-clicking opens a file in the right app: images in `lximage-qt`, PDFs in PdfCraft,
  .docx/.odt in WordCraft, videos in FilmCraft, HTML in Chromium. Both are Qt apps, because
  Debian trixie's GTK4 crashes on KDE Plasma 6.8. Each launch gets its own private D-Bus, which
  LXQt apps need and sandboxes don't get from the host. Thumbnails are cached in
  `~/.cache/thumbnails`, inside the encrypted home.
- **Archive manager**: `archiver` (LXQt Archiver, also `lxqt-archiver`) opens and creates
  7z, zip and tar.* archives, including **password-protected** ones. It asks for the password,
  and also handles 7z archives whose file names are encrypted (`-mhe`). Double-clicking an
  archive in `files` opens it, and the file manager's right-click Compress… / Extract here
  use it. On the command line: `7z x -p archive.7z` (asks for the password) and
  `7z a -p -mhe=on out.7z files…` (encrypts names too). RAR isn't supported, because Debian's
  7zip is built without it.
- **An encrypted home**: `$HOME` (`/home/ubuntu`) is a [gocryptfs](https://nuetzlich.net/gocryptfs/)
  directory stored in the sandbox dir.
- **Cloudflare DNS**: the container resolves only through 1.1.1.1 / 1.0.0.1, and Chromium's
  DNS-over-HTTPS is pinned to Cloudflare by managed policy.
- **Sound** (under `--gui`): Chromium and the other apps play through the host's PipeWire/PulseAudio.

```bash
./build.sh secure
podman/run-sandboxed.sh --gui secure ~/sandboxes/private chromium   # one-shot
podman/connect-sandboxed.sh private                                  # named sandbox (kit: secure)
```

## Encrypted home

| Where | What |
|---|---|
| `<sandbox-dir>/.home.gocryptfs/` (host) = `/work/.home.gocryptfs` | ciphertext: file contents **and names** encrypted |
| `/home/ubuntu` (container only) | plaintext view, a FUSE mount that exists only while unlocked |
| `<sandbox-dir>/` = `/work` | the rest of the dir, **plain**, for files you want to exchange with the host |

- **First start** asks you to choose a password. gocryptfs then prints a **master key**: store
  it safely, because it is the only way to recover the data if you forget the password.
- **Every start** asks for the password. Each start of a one-shot run does this, as does each
  attach to a named sandbox; a stopped and restarted sandbox has lost the mount.
- **`secure-lock` / `secure-unlock`** lock and unlock the home by hand. Close the GUI apps
  before locking.
- **The GUI apps (`chromium` and the Craft apps) refuse to start while the home is locked**, so nothing is written
  unencrypted into the container layer. This covers exported menu launchers (`sb export`) too:
  attach in a terminal first (`sb <name>`) to unlock.
- The plaintext never reaches the host filesystem. While the home is unlocked it is visible
  only inside the container, and the key lives in that container's gocryptfs process.
  Protecting a running sandbox is still up to you.
- Back up `.home.gocryptfs/` like any directory. Its `gocryptfs.conf` holds the
  password-wrapped key, so keep it with the data.

## DRM video (Widevine)

Chromium plays DRM-protected video (Netflix, Spotify, Prime Video and similar). Debian can't ship
Google's proprietary Widevine CDM, so the build takes it from Google Chrome's apt-signed package.
That package is downloaded and verified by apt but not installed. The CDM is bundled at
`/usr/lib/chromium/WidevineCdm/`, and the Google repo, key and package are removed afterwards.
`build.sh` keys this layer on the current Chrome version, so a rebuild picks up new CDMs. It is
Widevine L3 (software decryption), so streaming services limit the resolution, typically to
720p or 1080p. Check it at `chrome://components` or on a Widevine demo page.

## Network and DNS

- `lib-sandbox.sh` gives this kit `--dns 1.1.1.1 --dns 1.0.0.1` and refuses `--host-network`,
  because the host network would use the host's resolver.
- Chromium additionally enforces DNS-over-HTTPS to `https://cloudflare-dns.com/dns-query`
  (`/etc/chromium/policies/managed/secure-dns.json`; check it at `chrome://policy`).

## Container privileges

The gocryptfs mount needs FUSE, so this kit runs with `--device /dev/fuse --cap-add SYS_ADMIN`.
Under rootless podman that capability is confined to the container's user namespace. It lets
the container mount filesystems inside its own namespace and nothing on the host. The usual
containment still applies: the only host mount is the sandbox dir, plus the Wayland socket
under `--gui`. `--persist-work` makes no difference here: HOME is always the encrypted
directory, so state always persists.

## Versions

`./build.sh secure` looks up, on the host, the current Debian trixie(-security) Chromium version
and the newest release of each Craft app. The image is rebuilt only when one of them changes,
and then apt installs the newest Chromium. Rebuild regularly to pick up Chromium security
updates. To pin an app, set `PHOTOCRAFT_VERSION=v0.23.1`, `FILMCRAFT_VERSION`,
`PDFCRAFT_VERSION` or `WORDCRAFT_VERSION`. Chromium is apt-signed by Debian. Each Craft `.deb`
is checked against the sha256 digest GitHub publishes for it.

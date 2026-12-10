# blender kit — `localhost/ai-blender`

3D design with AI agents. It is built on `ai-aibase`, so Claude Code, Codex and the other AI
tools are included, and it adds:

- **Blender**: the official Linux build from download.blender.org, the newest release at build
  time (sha256-checked), in `/opt/blender`.
- **[Blender MCP](https://www.blender.org/lab/mcp-server/)**: Blender Lab's official MCP server
  ([source](https://projects.blender.org/lab/blender_mcp), GPL-3.0). It is already registered
  with Claude Code and Codex as `blender`, so the agent can drive the open Blender: inspect the
  scene, run `bpy` code to model, take screenshots and render.
- **[SolidCraft](https://github.com/tangency-labs/solidcraft)**: open-source parametric CAD
  (Apache-2.0/MIT, pure Rust): sketches with constraints, a feature timeline, sheet metal, and
  STEP/IGES/3MF/STL/OBJ/GLB/USD export. Its built-in MCP server is registered as `solidcraft`,
  so the agent can design precise, dimensioned parts. See [SolidCraft](#solidcraft).

```
claude / codex  ⇐ MCP (stdio) ⇒  blender-mcp  ⇐ TCP localhost:9876 ⇒  Blender add-on "mcp"
```

```bash
./build.sh blender
podman/run-sandboxed.sh --gui --persist-work blender ~/sandboxes/3d    # or: podman/connect-sandboxed.sh 3d
# inside:
blender                     # opens on the host desktop; its MCP bridge starts by itself
claude "use the blender MCP to model a low-poly house with a red roof, then show me a screenshot"
```

## How it is wired

- **Add-on.** The add-on is unpacked into Blender's system extensions repo
  (`/opt/blender/<ver>/extensions/system/mcp`). A startup script enables it in every profile,
  so it works whatever `$HOME` is, including `--persist-work` where HOME is `/work`. A few
  seconds after the window opens, the add-on starts its bridge on `localhost:9876`. You can
  configure it under Edit → Preferences → Add-ons → MCP.
- **Online mode.** The add-on only starts when Blender's *online access* is allowed, so the
  `blender` launcher passes `--online-mode`. The bridge itself listens on localhost only, but
  online mode also lets Blender reach extensions.blender.org.
- **Registration.** The first interactive shell in each HOME runs `blender-mcp-setup`, which
  runs `claude mcp add --scope user blender -- blender-mcp` and `codex mcp add blender -- blender-mcp`.
  Run `blender-mcp-setup` again at any time; it is idempotent. Check the connection with
  `claude mcp list`.
- **Without a window.** `blender -b --online-mode -c blender_mcp` starts a headless Blender that
  serves MCP, for scripted or batch work and for rendering without `--gui`.

## Animations to video

Video export is built into Blender: the official build bundles its own FFmpeg. In the UI, go to
Output Properties, set **File Format** to *FFmpeg Video*, then pick the **Container**
(MPEG-4, MPEG-2, WebM, Matroska and others) and the **Codec** (H.264, H.265, AV1, MPEG-2, VP9,
ProRes and others). Then use Render → Render Animation.

For a headless render, the kit adds a helper:

```bash
blender-render-video scene.blend                    # → scene.mp4 (H.264), scene's frame range and fps
blender-render-video scene.blend out.mpg --codec mpeg2
blender-render-video scene.blend --codec webm --fps 30 --start 1 --end 120
```

The codec is one of `h264` (default), `h265`, `av1`, `mpeg2` or `webm`. The helper adds an audio
track only when the scene has sound strips, and prints `ffprobe` details of the result.

The kit also has:
- `ffmpeg` / `ffprobe` to check and convert results. For example, `ffmpeg -i out.mp4 -vf fps=12,scale=480:-1 out.gif`
  makes a GIF, and `ffmpeg -framerate 24 -i frame_%04d.png -c:v libx264 -pix_fmt yuv420p out.mp4`
  joins an image sequence.
- `mpv out.mp4` to watch a result (needs `--gui`).

Agents can render through MCP with `execute_blender_code`, setting `scene.render.image_settings`
and `scene.render.ffmpeg`, or just call `blender-render-video` from the shell.

Without GPU access (for example a plain `run-sandboxed.sh` without `--gpu`/`--gui`), rendering
runs on the CPU: EEVEE then uses software OpenGL and is slow. See [GPU rendering](#gpu-rendering-amd).

## GPU rendering (AMD)

Blender renders on an AMD Radeon GPU (RDNA 1–4, including Strix Halo's Radeon 8050S/8060S):

- **Cycles** uses HIP. The official Blender build ships the GPU kernels, and the image adds
  AMD's HIP runtime from the ROCm apt repo (`hip-runtime-amd`, runtime only). A startup script
  selects **HIP** under Preferences → System → Cycles Render Devices when nothing was chosen
  yet. A scene still renders on the GPU only when its **Render Properties → Device** is
  **GPU Compute**. Headless, `blender -b x.blend -a -- --cycles-device HIP` forces it.
- **EEVEE and the viewport** use the GPU through Mesa (radeonsi), with no setup.
- **The sandbox needs the devices.** The kit's profile in `podman/sandbox.conf` has the `gpu`
  flag (`blender = gui gpu`), which passes `/dev/kfd` (ROCm compute) and `/dev/dri`. Named
  sandboxes get it when created, so for an existing one run **`sb update <name>`**. One-shot
  runs need `--gpu`: `podman/run-sandboxed.sh --gpu --gui blender <dir>`.
- **Check it:** `rocminfo | grep gfx` shows the GPU (for example `gfx1151`), and in Blender the
  Preferences → System → HIP tab lists it.
- `blender-render-video` takes `--device auto|gpu|cpu`. The default `auto` uses the GPU when
  the sandbox has it, and the option affects Cycles scenes only.

HIP-RT (hardware ray tracing) is bundled but off by default in Blender. Turn it on under
Preferences → System → HIP → "HIP RT" if you want to try it. NVIDIA (CUDA/OptiX) isn't set up in
this kit.

## SolidCraft

```
claude / codex  ⇐ MCP (stdio) ⇒  solidcraft-cli mcp  ⇐ control channel localhost:27878 ⇒  SolidCraft window
                                       └─ no window running → models headless (same tools)
```

```bash
solidcraft                  # opens on the host desktop (needs --gui), control channel on
claude "use the solidcraft MCP to design a 40 mm cable clip, then export STEP and STL to /work"
```

- **Live or headless.** The `solidcraft` launcher starts the app with `--control 27878`, which
  is off by default in SolidCraft, so agents see and edit the open window. With no window
  running, `solidcraft-cli mcp` works on its own headless document. The agent can still open,
  save, export and take screenshots.
- **Registration.** `blender-mcp-setup` registers
  `solidcraft-cli mcp --allow-path /work --all-tools` as `solidcraft` with Claude Code and
  Codex. `--allow-path /work` lets it read and write designs in the project dir, and
  `--all-tools` lists screenshot, export, open and save next to the default tools. SolidCraft
  can also add itself to AI apps at startup (Settings → Assistant). It uses the same name, so the
  two don't duplicate.
- **Exports** go to `/work`, for example a `.step` for other CAD tools or an `.stl` or `.3mf`
  for 3D printing. To bring a part into Blender, export `glb` or `obj` and import it there,
  either by hand or by the agent through the blender MCP.
- **File dialogs** use xdg-desktop-portal with the LXQt chooser on a private session bus, the
  same setup as the secure kit's ArtCraft apps.
- `solidcraft-cli` is also a headless command runner. Run `solidcraft-cli --help`, and
  `solidcraft-cli gpu` to list graphics adapters.

## Security

The MCP server lets the agent **run arbitrary Python inside Blender**, and Blender's Python can
do anything the container user can. That is the point of it, and the sandbox is the boundary:
the agent sees only `/work` and the container. The bridge listens on `127.0.0.1` inside the
container's own network namespace. Under `--host-network` it is on the host's loopback, where
other local processes could reach it.

SolidCraft's control channel follows the same rule: it listens on `127.0.0.1:27878` inside the
container, and each launch gets a fresh token that only the container user can read. Its MCP
server reads and writes files only in `/work` and its own scratch folder.

SolidCraft's anonymous usage statistics (on by default upstream) and its update check are turned
off in the image with `SOLIDCRAFT_NO_TELEMETRY=1` and `SOLIDCRAFT_UPDATE_CHECK=0`. Updates come
from rebuilding the image.

## Versions

`./build.sh blender` looks up the newest ROCm release (for the HIP runtime, `ROCM_VERSION` pins it), the newest Blender release, the newest Blender MCP release tag and
the newest SolidCraft release, skipping nightlies. The image is rebuilt only when one of them
changes. To pin them, set `BLENDER_VERSION=5.3.0`, `BLENDER_MCP_VERSION=v1.0.3` or
`SOLIDCRAFT_VERSION=v0.58.3`. The SolidCraft `.deb` is checked against the sha256 digest GitHub
publishes for it. The add-on needs Blender 5.1 or newer.

# blender kit — `localhost/ai-blender`

3D design with AI agents. It is built on `ai-aibase`, so Claude Code, Codex and the other AI
tools are included, and it adds:

- **Blender**: the official Linux build from download.blender.org, the newest release at build
  time (sha256-checked), in `/opt/blender`.
- **[Blender MCP](https://www.blender.org/lab/mcp-server/)**: Blender Lab's official MCP server
  ([source](https://projects.blender.org/lab/blender_mcp), GPL-3.0). It is already registered
  with Claude Code and Codex as `blender`, so the agent can drive the open Blender: inspect the
  scene, run `bpy` code to model, take screenshots and render.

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

Rendering runs on the CPU in a sandbox without a GPU: EEVEE then uses software OpenGL and is
slow. For quick previews, use the Workbench engine or lower the resolution.

## Security

The MCP server lets the agent **run arbitrary Python inside Blender**, and Blender's Python can
do anything the container user can. That is the point of it, and the sandbox is the boundary:
the agent sees only `/work` and the container. The bridge listens on `127.0.0.1` inside the
container's own network namespace. Under `--host-network` it is on the host's loopback, where
other local processes could reach it.

## Versions

`./build.sh blender` looks up the newest Blender release and the newest Blender MCP release tag.
The image is rebuilt only when one of them changes. To pin them, set `BLENDER_VERSION=5.3.0` or
`BLENDER_MCP_VERSION=v1.0.3`. The add-on needs Blender 5.1 or newer.

# ai-dev (blender kit): register the blender + solidcraft MCP servers with Claude Code / Codex once per HOME
# (HOME may be ephemeral or /work under --persist-work). Fast path: a marker file.
if [ -n "${PS1:-}" ] && [ -w "${HOME:-/nonexistent}" ] && [ ! -e "$HOME/.config/ai-dev/blender-mcp-registered-v2" ]; then
    blender-mcp-setup -q && { mkdir -p "$HOME/.config/ai-dev"; : > "$HOME/.config/ai-dev/blender-mcp-registered-v2"; }
fi

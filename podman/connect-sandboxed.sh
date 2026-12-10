#!/bin/bash
# Connect to a named, persistent sandbox — or create it (asking a few questions) if it
# doesn't exist yet. Unlike run-sandboxed.sh (one-shot --rm), the container stays alive
# so you can reconnect more terminals and its state persists across stops.
#
# Usage: connect-sandboxed.sh [<name>]
#        connect-sandboxed.sh --update [-y] [<name>]
#   Workdirs default under $SANDBOX_ROOT (default ~/sandboxes). Named sandboxes always
#   use --persist-work (state in <workdir> itself, which is HOME).
#   --update (-u) recreates the sandbox from the current image with the same kit, GUI choice and
#   workdir (other flags and settings as for a new sandbox); files in the workdir are kept,
#   anything else changed inside the old container is lost. -y: don't ask for confirmation.
set -euo pipefail

SELF_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib-sandbox.sh
source "$SELF_DIR/lib-sandbox.sh"

SANDBOX_ROOT="${SANDBOX_ROOT:-$HOME/sandboxes}"

[[ "${1:-}" == "--help" || "${1:-}" == "-h" ]] && {
    sed -n '2,14p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0; }

# TTY for the exec (interactive when run from a terminal; -i alone for scripts).
TEXEC=(-i); [[ -t 0 ]] && TEXEC=(-it)

UPDATE=0 YES=0 NAME=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --update|-u) UPDATE=1 ;;
        -y|--yes)    YES=1 ;;
        -*)          sb_die "unknown option: $1" ;;
        *)           NAME="$1" ;;
    esac
    shift
done
if [[ -z "$NAME" ]]; then
    echo "Known sandboxes:"
    sandbox_list | sed 's/^/  /' || true
    read -rp "Sandbox name: " NAME || true
    [[ -n "$NAME" ]] || sb_die "no name given"
fi
CN="${SANDBOX_PREFIX}${NAME}"

# Creation in two steps, so --update can build (and validate) the new container's args before
# it removes the old one. Inputs: globals NAME CN KIT IMAGE GUI PROJECT_DIR.
# Named sandboxes always persist. Auto-flags come from the kit's profile in sandbox.conf:
# x11 only applies with GUI, kvm only if /dev/kvm exists. Prompt/title show the sandbox name.
build_create_args() {
    PERSIST_WORK=1 DRY_RUN=0
    X11=0;       if [[ $GUI -eq 1 ]] && sandbox_kit_flag "$KIT" x11; then X11=1; fi
    KVM=0;       if sandbox_kit_flag "$KIT" kvm && [[ -e /dev/kvm ]]; then KVM=1; fi
    GPU=0;       if sandbox_kit_flag "$KIT" gpu; then GPU=1; fi
    HOST_NET=0;  if sandbox_kit_flag "$KIT" host-network; then HOST_NET=1; fi
    HOST_DBUS=0; if sandbox_kit_flag "$KIT" host-dbus; then HOST_DBUS=1; fi
    AI_KIT_NAME="$NAME"

    sandbox_build_args
    sandbox_check_kit_marker
    # secure kit: start detached without the password prompt; unlock on attach (below).
    [[ "$KIT" == secure ]] && SANDBOX_ARGS+=(-e AI_SECURE_DEFER=1)
    return 0
}

run_and_attach() {
    local verb="$1"
    podman run -d --name "$CN" --stop-timeout 2 "${SANDBOX_ARGS[@]}" "$IMAGE" sleep infinity >/dev/null
    echo "$verb sandbox '$NAME' (kit=$KIT gui=$GUI x11=$X11 kvm=$KVM gpu=$GPU hostnet=$HOST_NET, workdir=$PROJECT_DIR)"
    if [[ "$KIT" == secure ]]; then
        podman exec "${TEXEC[@]}" "$CN" secure-unlock -q || exit 1
    fi
    exec podman exec "${TEXEC[@]}" "$CN" bash
}

# --update: recreate from the current image with the creation answers read from the container.
if [[ $UPDATE -eq 1 ]]; then
    podman container exists "$CN" || sb_die "no sandbox '$NAME' (create it with: sb $NAME)"
    _img=$(podman inspect -f '{{.ImageName}}' "$CN")
    KIT="${_img#localhost/ai-}"; KIT="${KIT%%:*}"
    sb_is_kit "$KIT" || sb_die "sandbox '$NAME' uses image $_img, which is not a known kit"
    IMAGE=$(sb_image "$KIT")
    podman image exists "$IMAGE" || sb_die "image $IMAGE not found - build it with: ./build.sh $KIT"
    WORK=$(podman inspect -f '{{range .Mounts}}{{if eq .Destination "/work"}}{{.Source}}{{end}}{{end}}' "$CN")
    [[ -n "$WORK" ]] || sb_die "cannot find the workdir (/work mount) of sandbox '$NAME'"
    PROJECT_DIR=$(realpath -e -- "$WORK") || sb_die "workdir $WORK of sandbox '$NAME' no longer exists"
    GUI=0
    podman inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$CN" | grep -q '^WAYLAND_DISPLAY=' && GUI=1

    if [[ "$(podman inspect -f '{{.Image}}' "$CN")" == "$(podman image inspect -f '{{.Id}}' "$IMAGE")" ]]; then
        echo "'$NAME' already uses the newest $IMAGE; recreating applies the current sandbox settings."
    else
        echo "'$NAME': a newer $IMAGE is available."
    fi
    sandbox_load_profiles
    build_create_args      # validated before anything is removed (e.g. GUI without Wayland dies here)

    if [[ $YES -ne 1 && -t 0 ]]; then
        echo "Recreate '$NAME' (kit=$KIT gui=$GUI, workdir=$PROJECT_DIR)?"
        echo "  Its open shells and apps are closed. Files in the workdir are kept; changes made"
        read -rp "  elsewhere in the container (e.g. apt installs) are lost. [Y/n] " _ans || _ans=n
        [[ "${_ans:-Y}" == [Yy]* ]] || sb_die "aborted"
    fi
    # rm -f stops it first (sleep infinity ignores SIGTERM, so it is killed after the timeout)
    podman rm -f -t 2 "$CN" >/dev/null 2>&1 || sb_die "could not remove the old container $CN"
    run_and_attach recreated
fi

# Already exists -> start if stopped, then attach (no questions).
if podman container exists "$CN"; then
    [[ "$(podman inspect -f '{{.State.Running}}' "$CN")" == true ]] || podman start "$CN" >/dev/null
    # secure kit: the encrypted home is (re)unlocked on attach — a restart drops the mount.
    if [[ "$(podman inspect -f '{{.ImageName}}' "$CN")" == */ai-secure:* ]]; then
        podman exec "${TEXEC[@]}" "$CN" secure-unlock -q || exit 1
    fi
    exec podman exec "${TEXEC[@]}" "$CN" bash
fi

# Create: ask kit / gui / workdir.
read -rp "Container type [${KITS[*]}] (default dev): " KIT || true
KIT="${KIT:-dev}"
sb_is_kit "$KIT" || sb_die "unknown kit '$KIT' (expected one of: ${KITS[*]})"
IMAGE=$(sb_image "$KIT")
podman image exists "$IMAGE" || sb_die "image $IMAGE not found - build it with: ./build.sh $KIT"

sandbox_load_profiles
if sandbox_kit_flag "$KIT" gui; then _def=Y; else _def=n; fi
read -rp "GUI? [Y/n] (default $_def) " _g || true
case "${_g:-$_def}" in [Nn]*) GUI=0 ;; *) GUI=1 ;; esac

CAND="$SANDBOX_ROOT/$NAME"
if [[ -d "$CAND" ]]; then
    WORK="$CAND"
else
    read -rp "Workdir [$CAND]: " WORK || true
    WORK="${WORK:-$CAND}"
fi
mkdir -p "$WORK"
PROJECT_DIR=$(realpath -e -- "$WORK") || sb_die "cannot resolve workdir: $WORK"

build_create_args
run_and_attach created

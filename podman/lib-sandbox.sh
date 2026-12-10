#!/bin/bash
# Shared helpers for the sandbox runners (run-sandboxed.sh = one-shot, connect-sandboxed.sh
# = named/persistent, stop-sandboxed.sh). Source after `set -euo pipefail`.

KITS=(aibase liferay dev android node secure blender)
SANDBOX_PREFIX=aidev-
_LIB_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

sb_die() { echo "error: $*" >&2; exit 1; }
sb_is_kit() { case " ${KITS[*]} " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
sb_image() { printf 'localhost/ai-%s:latest' "$1"; }

# Per-kit flag profiles: which auto-flags (gui x11 kvm host-network host-dbus) a kit gets in
# connect-sandboxed.sh. Read from podman/sandbox.conf, then overridden per kit by an optional
# user file ($SANDBOX_CONF or ~/.config/ai-dev/sandbox.conf).
declare -gA SANDBOX_KIT_PROFILE=()
sandbox_load_profiles() {
    SANDBOX_KIT_PROFILE=()
    local f line kit flags
    for f in "$_LIB_DIR/sandbox.conf" "${SANDBOX_CONF:-$HOME/.config/ai-dev/sandbox.conf}"; do
        [[ -r "$f" ]] || continue
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line%%#*}"                        # strip comments
            [[ "$line" == *=* ]] || continue
            kit="${line%%=*}"; flags="${line#*=}"
            read -r kit <<<"$kit"                     # trim
            flags="$(printf '%s' "$flags" | xargs)"   # collapse/trim
            [[ -n "$kit" ]] && SANDBOX_KIT_PROFILE["$kit"]="$flags"
        done < "$f"
    done
    return 0
}

# True if <kit> has <flag> in its profile (unlisted kit defaults to "gui").
sandbox_kit_flag() {
    local prof="${SANDBOX_KIT_PROFILE[$1]:-gui}"
    [[ " $prof " == *" $2 "* ]]
}

# List existing sandboxes as "<name>\t<status>" (prefix stripped).
sandbox_list() {
    podman ps -a --filter "name=^${SANDBOX_PREFIX}" \
        --format '{{.Names}}	{{.Status}}' 2>/dev/null | sed "s/^${SANDBOX_PREFIX}//"
}

# Remember which kit a sandbox directory was first started with (<project>/.ai-sandbox-kit) and
# warn when it is later started with a different one — kit-specific state (e.g. ~/liferay DBs,
# AVDs) lives there under --persist-work. On a TTY the user must confirm; otherwise warn only.
# Inputs: globals KIT PROJECT_DIR DRY_RUN. AI_SKIP_KIT_CHECK=1 skips it.
SANDBOX_KIT_MARKER=.ai-sandbox-kit
sandbox_check_kit_marker() {
    [[ "${AI_SKIP_KIT_CHECK:-0}" == 1 ]] && return 0
    local marker="$PROJECT_DIR/$SANDBOX_KIT_MARKER" old="" line ans
    if [[ ! -e "$marker" ]]; then
        [[ ${DRY_RUN:-0} -eq 1 ]] && return 0
        printf '# Written by the ai-dev sandbox on first start (%s); delete to reset.\nkit=%s\n' \
            "$(date -Iseconds)" "$KIT" > "$marker" 2>/dev/null \
            || echo "note: could not write $marker (kit check disabled for this dir)" >&2
        return 0
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == kit=* ]] && { old="${line#kit=}"; break; }
    done < "$marker"
    [[ "$old" == "$KIT" ]] && return 0
    {
        echo "warning: $PROJECT_DIR was first used with kit '${old:-?}', now starting '$KIT'."
        echo "         Its state (tools, services, data) may not match this image."
        echo "         To switch for good: echo kit=$KIT > $marker   (or delete the file)"
    } >&2
    if [[ -t 0 && ${DRY_RUN:-0} -ne 1 ]]; then
        read -rp "Continue anyway? [y/N] " ans || ans=""
        [[ "$ans" == [Yy]* ]] || sb_die "aborted (kit mismatch)"
    fi
    return 0
}

# Populate the global SANDBOX_ARGS array with everything BETWEEN `podman run <mode>` and the
# image (mounts, env, --gui plumbing, persistence, network, devices). Inputs are globals:
#   KIT PROJECT_DIR GUI X11 PERSIST_WORK HOST_NET HOST_DBUS KVM DRY_RUN, optional GPU
#   optional AI_KIT_NAME (prompt/title name; defaults to KIT).
#   optional AI_HOST_ALIASES (override the per-kit /etc/hosts aliases; "" disables).
sandbox_build_args() {
    local uid gid container_user=ubuntu home_target="" host_aliases _h
    local -a _aliases
    uid=$(id -u); gid=$(id -g)
    local env_name="${AI_KIT_NAME:-$KIT}"

    # HOME inside the container: --persist-work sets it to /work (the mounted project dir itself)
    # so all state (services, AVDs, ~/.claude, ~/liferay) persists in the project; otherwise HOME
    # is the image default (ephemeral).
    # The secure kit never does this: its HOME is the gocryptfs-encrypted dir stored in the
    # project dir (/work/.home.gocryptfs, unlocked inside the container), so it always persists.
    if [[ $PERSIST_WORK -eq 1 && "$KIT" != secure ]]; then
        home_target=/work
    fi

    # label=disable: SELinux separation off (the Wayland socket bind fails under strict
    # :Z-only labeling); userns + single /work mount stay the containment boundary.
    # USER: podman doesn't set it, but wrappers need it to equal the container passwd name
    # (initdb superuser, libpq default role, liferay JDBC user must all agree).
    SANDBOX_ARGS=(
        --userns=keep-id
        --user "${uid}:${gid}"
        -e "USER=$container_user"
        -e "AI_KIT=$env_name"
        --security-opt label=disable
        --shm-size=1g
        -v "$PROJECT_DIR:/work:Z"
        -w /work
    )
    [[ -n "$home_target" ]] && SANDBOX_ARGS+=(-e "HOME=$home_target")

    if [[ $GUI -eq 1 ]]; then
        [[ -n "${WAYLAND_DISPLAY:-}" ]] \
            || sb_die "--gui needs \$WAYLAND_DISPLAY set (are you in a Wayland session?)"
        local rundir="/run/user/${uid}" wl
        wl="$rundir/$WAYLAND_DISPLAY"
        [[ -S "$wl" ]] || sb_die "--gui: Wayland socket not found at $wl"
        SANDBOX_ARGS+=(
            # Writable XDG_RUNTIME_DIR (mode=1777, sticky like /tmp) so dconf/GSettings work;
            # the socket binds land inside this tmpfs (podman mounts it first).
            --tmpfs "$rundir:rw,mode=1777"
            -e "WAYLAND_DISPLAY=$WAYLAND_DISPLAY"
            -e "XDG_RUNTIME_DIR=$rundir"
            -v "$wl:$wl"
            --device /dev/dri
            # Electron apps default to X11 Ozone and exit; force Wayland.
            -e "ELECTRON_OZONE_PLATFORM_HINT=auto"
            # Drop inherited KDE GTK-module list (host-only modules missing in the image).
            -e "GTK_MODULES="
        )
        # Host session D-Bus OFF by default so GUI file dialogs browse the CONTAINER fs
        # (native chooser) not the host portal. --host-dbus opts into host integration.
        # Bind ONLY the bus socket, never the runtime dir (holds the podman socket = escape).
        if [[ $HOST_DBUS -eq 1 && -S "$rundir/bus" ]]; then
            SANDBOX_ARGS+=(-v "$rundir/bus:$rundir/bus" -e "DBUS_SESSION_BUS_ADDRESS=unix:path=$rundir/bus")
        fi
        # Audio (low-risk): PipeWire / PulseAudio-compat sockets if present.
        [[ -S "$rundir/pipewire-0" ]] && SANDBOX_ARGS+=(-v "$rundir/pipewire-0:$rundir/pipewire-0")
        # PULSE_SERVER: the runtime-dir tmpfs is root-owned, and libpulse refuses a runtime dir
        # it doesn't own ("XDG_RUNTIME_DIR ... is not owned by us") and so never finds the
        # socket on its own — point it at the socket directly (browsers' sound goes this way).
        [[ -S "$rundir/pulse/native" ]] && SANDBOX_ARGS+=(
            -v "$rundir/pulse/native:$rundir/pulse/native"
            -e "PULSE_SERVER=unix:$rundir/pulse/native"
        )
    fi

    if [[ $X11 -eq 1 ]]; then
        SANDBOX_ARGS+=(-e "DISPLAY=${DISPLAY:-:0}" -v /tmp/.X11-unix:/tmp/.X11-unix)
    fi

    # Hostname aliases -> 127.0.0.1. Podman regenerates /etc/hosts and the container is
    # unprivileged, so --add-host (applied at creation) is the only way to add them. The liferay kit
    # ships staging.local/live.local/liferay.local so Liferay environments get separate cookie
    # domains (reach them by port, e.g. staging.local:20080), plus <env>.local for every env the
    # project defined with liferay-env-define (<project>/liferay/environments, read only under
    # --persist-work where that is the container's ~/liferay). Override with
    # AI_HOST_ALIASES="a.local b.local", or AI_HOST_ALIASES="" to disable.
    if [[ -n "${AI_HOST_ALIASES+x}" ]]; then
        host_aliases="$AI_HOST_ALIASES"
    else
        case "$KIT" in
            liferay)
                host_aliases="staging.local live.local liferay.local"
                local envs_file="$PROJECT_DIR/liferay/environments" _n _rest
                if [[ $PERSIST_WORK -eq 1 && -f "$envs_file" ]]; then
                    # Project data: accept only names matching liferay-common.sh's ENV_NAME_RE.
                    while read -r _n _rest; do
                        [[ "$_n" =~ ^[a-z][a-z0-9]{0,19}$ ]] || continue
                        [[ " $host_aliases " == *" $_n.local "* ]] || host_aliases+=" $_n.local"
                    done < "$envs_file"
                fi
                ;;
            *)    host_aliases="" ;;
        esac
    fi
    read -ra _aliases <<<"$host_aliases"
    for _h in "${_aliases[@]}"; do SANDBOX_ARGS+=(--add-host "$_h:127.0.0.1"); done

    # Let the liferay kit's reverse proxy (proxy-start) bind :80 as the unprivileged container user.
    # This is a namespaced sysctl, so it needs the container's own netns — skip it under
    # --host-network (podman can't set it there, and :80 would be the host's privileged port).
    [[ "$KIT" == liferay && $HOST_NET -ne 1 ]] \
        && SANDBOX_ARGS+=(--sysctl net.ipv4.ip_unprivileged_port_start=0)

    # secure kit: FUSE for the in-container gocryptfs home (CAP_SYS_ADMIN is confined to the
    # rootless user namespace) and Cloudflare DNS only — so it can't share the host network
    # (that would use the host's resolver instead).
    if [[ "$KIT" == secure ]]; then
        [[ $HOST_NET -eq 1 ]] \
            && sb_die "the secure kit uses Cloudflare DNS (1.1.1.1) and can't use --host-network"
        SANDBOX_ARGS+=(--device /dev/fuse --cap-add SYS_ADMIN --dns 1.1.1.1 --dns 1.0.0.1)
    fi

    [[ $HOST_NET -eq 1 ]] && SANDBOX_ARGS+=(--network host)
    [[ $KVM -eq 1 ]] && SANDBOX_ARGS+=(--device /dev/kvm)

    # GPU compute (blender kit: Cycles on AMD via HIP/ROCm): the render nodes also without --gui,
    # plus /dev/kfd (ROCm's compute interface). keep-groups keeps the user's host groups (e.g.
    # `render`) for hosts whose device nodes aren't world-accessible.
    if [[ ${GPU:-0} -eq 1 ]]; then
        [[ $GUI -eq 1 ]] || SANDBOX_ARGS+=(--device /dev/dri)
        [[ -e /dev/kfd ]] && SANDBOX_ARGS+=(--device /dev/kfd)
        SANDBOX_ARGS+=(--group-add keep-groups)
    fi
    return 0
}

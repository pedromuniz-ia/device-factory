#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
STATE=$ROOT/state
# Default image: Android 15, libndk + LiteGApps (tested on WSL2, 2026-12-18).
# Official redroid tag alternative: redroid/redroid:15.0.0_64only-latest (no GApps).
REDROID_IMAGE=${REDROID_IMAGE:-erstt/redroid:15.0.0_ndk_litegapps_AVD}

die() { printf '%s\n' "$*" >&2; exit 1; }
declare -A props=()

select_instance() {
    [[ $1 =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "Invalid instance name: $1"
    [[ $1 != template ]] || die "Reserved instance name: template"
    name=$1
    container=df-$name
    volume=$container-data
    network=$container-net
    vpn_container=$container-vpn
    file=$STATE/$name.env
}

# Read data literally. Never execute state or use it to choose deletion targets.
field() {
    awk -v key="$2" 'index($0,key "=")==1 {print substr($0,length(key)+2); exit}' "$1"
}

load_state() {
    [[ -f $file && ! -L $file ]] || die "No regular state file for $name"
    profile=$(field "$file" PROFILE)
    port=$(field "$file" ADB_PORT)
    image=$(field "$file" REDROID_IMAGE)
    [[ -n $image ]] || image=$REDROID_IMAGE
    [[ $port =~ ^[1-9][0-9]{3,4}$ && $port -le 65535 ]] || die "Invalid port in $file"
}

allocate_port() {
    local path used
    local -A reserved=()
    for path in "$STATE"/*.env; do
        [[ -f $path ]] || continue
        used=$(field "$path" ADB_PORT)
        [[ $used =~ ^[0-9]+$ ]] || die "Invalid port in $path"
        reserved[$used]=1
    done
    # 6555+ avoids adb's 5555-5585 emulator auto-scan range.
    port=6555
    while [[ ${reserved[$port]-} ]] || port_in_use "$port"; do port=$((port+1)); done
    (( port <= 65535 )) || die "No free ADB ports"
}

port_in_use() {
    command -v ss >/dev/null 2>&1 || return 1
    ss -Htln "sport = :$1" 2>/dev/null | grep -q .
}

# Flat scalar YAML only. Keep embedded colons and spaces in fingerprints/models.
read_profile() {
    [[ $profile =~ ^[a-zA-Z0-9_-]+$ ]] || die "Invalid profile"
    local path=$ROOT/devices/$profile.yaml key value
    [[ -f $path ]] || die "Missing profile: $path"
    for key in model brand manufacturer device product fingerprint locale timezone resolution dpi; do
        value=$(awk -v k="$key" '$1 == k ":" {
            sub(/^[^:]+:[[:space:]]*/, "")
            sub(/[[:space:]]+$/, "")
            if (/^".*"$/ || /^\047.*\047$/) print substr($0,2,length($0)-2)
            else print
            exit
        }' "$path")
        [[ -n $value ]] || die "Missing $key in $path"
        props[$key]=$value
    done
    [[ ${props[resolution]} =~ ^[1-9][0-9]*x[1-9][0-9]*$ && ${props[dpi]} =~ ^[1-9][0-9]*$ ]] ||
        die "Expected WIDTHxHEIGHT and numeric dpi in $path"
}

# Rebuild props from the state file so reset does not drift with the YAML.
props_from_state() {
    local key
    props[model]=$(field "$file" MODEL)
    props[brand]=$(field "$file" BRAND)
    props[manufacturer]=$(field "$file" MANUFACTURER)
    props[device]=$(field "$file" DEVICE)
    props[product]=$(field "$file" PRODUCT)
    props[fingerprint]=$(field "$file" FINGERPRINT)
    props[locale]=$(field "$file" LOCALE)
    props[timezone]=$(field "$file" TIMEZONE)
    props[resolution]="$(field "$file" WIDTH)x$(field "$file" HEIGHT)"
    props[dpi]=$(field "$file" DPI)
    for key in model brand manufacturer device product fingerprint locale timezone dpi; do
        [[ -n ${props[$key]} ]] || die "Missing $key in $file"
    done
    [[ ${props[resolution]} =~ ^[1-9][0-9]*x[1-9][0-9]*$ ]] || die "Invalid resolution in $file"
}

launch() {
    local resolution=${props[resolution]} prop
    local -a env_args=() args=(
        "ro.product.model=${props[model]}"
        "ro.product.brand=${props[brand]}"
        "ro.product.manufacturer=${props[manufacturer]}"
        "ro.product.device=${props[device]}"
        "ro.product.name=${props[product]}"
        "ro.build.fingerprint=${props[fingerprint]}"
        "ro.product.locale=${props[locale]}"
        "persist.sys.timezone=${props[timezone]}"
        "ro.serialno=$container"
        "androidboot.redroid_width=${resolution%x*}"
        "androidboot.redroid_height=${resolution#*x}"
        "androidboot.redroid_dpi=${props[dpi]}"
        "androidboot.use_memfd=true"
        # host GPU (Mesa) boot-loops SurfaceFlinger on this WSL2 kernel; guest = SwiftShader.
        "androidboot.redroid_gpu_mode=${REDROID_GPU_MODE:-guest}"
        "androidboot.redroid_fps=${REDROID_FPS:-30}"
    )
    # On x86_64 hosts the ARM apps need the libndk native bridge; redroid's
    # own prop may point at a missing lib (e.g. libnb.so in litegapps images).
    if [[ $(uname -m) == x86_64 ]]; then
        args+=(
            "ro.dalvik.vm.native.bridge=libndk_translation.so"
            "ro.enable.native.bridge.exec=1"
        )
    fi
    # Supply both env and redroid boot arguments. Image init may lock ro.*
    # properties. Leave gralloc to the image's GPU mode.
    for prop in "${args[@]}"; do env_args+=(-e "$prop"); done
    # Host needs binder_linux with binderfs. Privileged redroid mounts its
    # own binderfs, so no shared host binder devices or directory mounts.
    docker "$@" --privileged --restart unless-stopped --name "$container" --network "$network" \
        -p "127.0.0.1:$port:5555" -v "$volume:/data" "${env_args[@]}" \
        "$image" "${args[@]}"
}

status() {
    local running
    running=$(docker inspect --type container -f '{{.State.Running}}' "$container" 2>/dev/null) || return 1
    if [[ $running == true ]]; then echo running; else echo stopped; fi
}

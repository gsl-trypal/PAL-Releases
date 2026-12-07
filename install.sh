#!/bin/sh
#
# PAL's one entrypoint, `pal run` (docs/install-process-plan.md), for the
# production build and the debug one. It is served as
# https://trypal.ai/updates/install.sh, bundled in the Mac app as pal-install.sh,
# and linked as ./pal at the root of a checkout:
#
#   curl -fsSL https://trypal.ai/updates/install.sh | sh     production
#   curl -fsSL https://trypal.ai/updates/install.sh | sh -s -- --channel internal --yes-eula
#   ./pal run                                                 debug, from this checkout
#   ./pal run --detect [--json]                               which configuration this machine is
#
# The mode says only where the code comes from (the signed release, or this
# checkout); the machine's configuration (hardware/platforms.json, its
# dependency list hardware/<profile>/dependencies.json), the stages and the
# app's setup are the same in both. The machine is matched to a configuration
# (docs/hardware-backends-plan.md): exact (one tested on this hardware) runs
# it; near (one built for it that nobody has run yet, or the closest with
# something different) runs it all the same, warned and marked untested ("PAL
# hasn't been tested on this hardware yet"): if something then fails, the app
# shows what to install yourself, or lets you give PAL your own model servers.
# Only none (no configuration for this system and processor at all) stops.
# --profile runs a configuration of your choosing, marked untested. A machine
# that runs PAL already keeps its configuration.
#
# Run it as yourself; it asks for your password (sudo) where it must.
#
#   Ubuntu, x86_64, AMD graphics (the EVO-X2 profile): Docker from Docker's apt
#     repository, then PAL under /opt/pal-releases/<version>/, /opt/pal linked
#     to it, scripts/up.sh --release, and pal-update for the overnight updates.
#     On a NEW box only what pairing needs is assembled and started (--stage
#     pairing: bootstrap and the gateway, a few minutes). pal-update then
#     downloads the rest of PAL in the background and starts it once the app
#     has chosen the setup; the app shows how far it has got, with the
#     models (scripts/box/README.md, "Two stages").
#   An Apple Silicon Mac (the macos profile): the release unpacked under
#     $PAL_MAC_DIR/releases/<version>/ (default /Users/Shared/PAL), then its
#     hardware/macos/host/install.sh, which sets the Mac up (Homebrew,
#     the model servers, the Lima VM) and runs this script again inside the VM
#     (--in-vm) to install the release there; then pal-update's agent for the
#     Mac's side.
#   Any other Linux machine (hardware/platforms.json's other profiles: NVIDIA,
#     Radeon, Intel, ROCm, Jetson, DGX Spark, WSL2, virtual machines, arm64
#     boards): the same as the EVO-X2, with its own backend for the models
#     (hardware/backends.json); untested ones are warned about, not refused.
#   Anything else (no configuration for its system and processor): it stops
#     and says so, having changed nothing.
#
# Steps: the profile and its memory; the licence (type yes); what the machine needs; the
# channel pointer (channels/<channel>.json) and the release's manifest, each
# checked against PAL's release key with the minisign verifier inside this
# script; the bundle for this machine, checked against the manifest's sha256;
# unpacked; the setup the PAL app will recommend for this memory (the
# release's hardware/setups.json, as information: the choice is made in the
# app's setup, before any model downloads); scripts/box/assemble.sh (our
# images, from their public pinned sources; on a new box its pairing stage
# only); /opt/pal linked; RELEASE.json; up.sh --release (--stage pairing on a
# new box); pal-update; and the pairing code, the QR (the pal://pair link, which
# the app scans) and where to get the app.
#
# Safe to run again: each step checks before it acts, a release already
# unpacked from the same bundle is kept, and nothing that runs changes until
# the new release is assembled.
#
# A box that runs PAL from a source checkout (George's `make up`, /opt/pal a
# real folder; on a Mac, its VM's) is not installed over. The installer says
# so and asks whether to SWITCH it to the production build instead (default
# no; --switch-from-source answers yes without asking): the release is fetched,
# checked and unpacked as for an install, then the box's own pal-update
# switches it (pal-update switch-to-release; docs/releasing.md, "Switching a
# development box to production"), keeping every person's files, chats,
# settings, the .env's secrets and the models, and going back to the
# development build by itself if anything fails. On a Mac the Mac's side is
# kept to put back too ($PAL_MAC_DIR/src-source-<stamp>).
#
# Options (and environment):
#   run                    (the verb; ./pal run …)
#   --debug | --production where the code comes from: this checkout, or the signed release
#                          (default: debug when run as ./pal, production otherwise)
#   --profile ID           run this configuration instead of the one detected, marked untested
#   --yes-untested         on hardware PAL hasn't been tested on, install without asking
#   --only client          (debug, a Mac) build and launch the PAL app only
#   --client-if-locked     (debug, a Mac; pal-desktop/run.sh --with-pal passes it) when no
#                          configuration runs on this Mac, build and launch the app alone instead of
#                          stopping: the lock is about installing PAL here, not the app
#   --json                 with --detect: as JSON (the Mac app reads it)
#   --yes-eula             accept the licence without being asked (the release-test Mac mini)
#   --switch-from-source   on a box that runs PAL from a source checkout, switch it to the
#                          production build without asking (above)
#   --channel NAME         PAL_CHANNEL: beta (default) or internal
#   --updates-url URL      PAL_UPDATES_URL: default https://trypal.ai/updates
#   --dry-run              say what it would do, change nothing, fetch nothing
#   --detect               print this machine's profile and stop
#   --in-vm --from DIR     (the Mac's install.sh) install the release in DIR inside the VM
#   --app                  run by the Mac app ("Run PAL on this Mac", the Free tier; it
#                          bundles this file): the macos profile on this Mac, the
#                          licence already accepted in the app (recorded, with
#                          PAL_EULA_ACCEPTED_AT), nothing asked in a terminal (macOS's
#                          own administrator dialog instead of sudo), and lines the app
#                          reads on stdout:
#                            PAL-PROGRESS <step> <n>/<total> <text>   at each step:
#                              prepare release download unpack tools models servers vm
#                              deploy updater done (tools to deploy come from the
#                              Mac's install.sh, which prints them too)
#                            PAL-PAIRING {"link","code","host","user","box_url"}   at the end
#                          and how it ended in $PAL_MAC_DIR/state/install-result.json,
#                          the file the Mac's install.sh keeps ({running, pid}, then
#                          {exit, step, code, text}); exit 3 is a paused download.
#                          On a Linux box (the Mac app's "Set up PAL on a computer on
#                          your network", over SSH): run as root in a systemd unit, with
#                          PAL_FIRST_ADMIN the account signed in with; the same lines,
#                          for the steps prepare release download unpack assemble
#                          start updater done, and install-result.json in
#                          $PAL_APP_STATE (default /var/lib/pal/setup-app).
#   PAL_RELEASE_PUBKEY     the release key's base64 line, instead of the one built in
#   PAL_MAC_DIR            where the Mac keeps PAL (default /Users/Shared/PAL)
#   PAL_MEMORY_BYTES       the memory, instead of asking the machine (tests)
#   PAL_PROFILE            --profile, from the environment (PAL_PROFILE=macos ./pal-desktop/run.sh --with-pal)
#   PAL_APP_PAGE           where people get the app (default https://trypal.ai/install)
#   PAL_FIRST_ADMIN        the first admin's Linux user (default: you)
#   PAL_FIRST_ADMIN_NAME   what to call them (default: the user's full name)
#   PAL_TTY                where the switch question is answered (default /dev/tty)
set -eu

# The release script writes keys/pal-release.pub's key line here when it
# publishes this file. Empty: this copy can't check anything, and stops.
PAL_RELEASE_PUBKEY_BUILTIN="RWSuVqd4w8/Nq0Q4g46KOraQu4NPrhZgU5O9poOB02JlhyV/ZNlvIIE7"
# release/eula.json's, written by the release script too.
PAL_EULA_VERSION="0.1-draft"
PAL_EULA_URL="https://trypai.ai/legal/eula"
# Where releases are served (release.env's PAL_UPDATES_URL), written in by the release
# script and by the Mac app's build, like the key; --updates-url overrides it.
DEFAULT_UPDATES_URL="https://trypal.ai/updates"
# pal-update's own default (pal-update/pal_update/channel.py): a box whose address is
# anything else gets PAL_UPDATES_URL in its .env, so it looks for updates there.
PAL_UPDATE_BUILTIN_URL="https://trypal.ai/updates"
RELEASES=/opt/pal-releases
OPT=/opt/pal
NOTES_DIR=/srv/pal/system/release-notes
# Where a box keeps its accounts and its stage (PAL_SYSTEM_DIR: the tests').
REGISTRY="${PAL_SYSTEM_DIR:-/srv/pal/system}/cells/registry.json"
STAGE_MARKER="${PAL_SYSTEM_DIR:-/srv/pal/system}/setup/install.json"
APP_PAGE="${PAL_APP_PAGE:-https://trypal.ai/install}"

say() { printf '[pal] %s\n' "$*"; }
die() { DIE_TEXT="$*"; printf '[pal] %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# What this script installs itself, pinned (hardware/macos/host/tools.lock
# carries the same lines; hardware/test/mac_tools_test.py keeps them equal).
# Docker: its apt key by fingerprint, then each package at this version, which
# apt checks against Docker's signed index ("~ubuntu.<release>~<codename>" is
# added for this box's Ubuntu). zstd, on a Mac: Meta's source release, by sha256.
DOCKER_APT_KEY="https://download.docker.com/linux/ubuntu/gpg 9DC858229FC7DD38854AE2D88D81803C0EBFCD88"
DOCKER_PKGS="docker-ce=5:29.9.3-1 docker-ce-cli=5:29.9.3-1 containerd.io=2.4.2-4 docker-buildx-plugin=0.39.1-1 docker-compose-plugin=5.8.0-1"
ZSTD_PIN="1.6.0 https://github.com/meta/zstd/releases/download/v1.6.0/zstd-1.6.0.tar.gz 2ba599ae2a257976278e7e71e998433a387bfd18aa7b78678229fd5d84f5e9b8"
as_root() { if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi; }

# --- the Mac app (--app) -----------------------------------------------------------
# What it reads: a PAL-PROGRESS line at each step, and install-result.json.
APP="" APP_STATE="" APP_STEP="" HOST_RESULT="" DIE_TEXT="" WORK="" SWITCH="" MAC_SAVED=""
APP_STEPS="prepare release download unpack tools models servers vm deploy updater done"
# A Linux box the Mac app sets up over SSH ("Set up PAL on a computer on your
# network"): its own steps, the same lines.
APP_STEPS_LINUX="prepare release download unpack assemble start updater done"

progress() {  # step text
  APP_STEP="$1"
  [ -n "$APP" ] || return 0
  _pi=0 _pn=0
  for _ps in $APP_STEPS; do
    _pi=$((_pi + 1))
    [ "$_ps" != "$1" ] || _pn=$_pi
  done
  printf 'PAL-PROGRESS %s %s/%s %s\n' "$1" "$_pn" "$_pi" "$2"
}

json_str() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr '\n\t\r' '   '; }
utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

app_result() {  # the JSON, written whole
  [ -n "$APP_STATE" ] || return 0
  mkdir -p "$APP_STATE" 2>/dev/null || return 0
  printf '%s\n' "$1" > "$APP_STATE/install-result.json.tmp" 2>/dev/null \
    && mv -f "$APP_STATE/install-result.json.tmp" "$APP_STATE/install-result.json" 2>/dev/null || true
}

# The problem code the app shows a stop under (as the Mac's install.sh's result_code).
app_code() {
  case "$1" in
    prepare) echo tools ;;
    release|download) echo network ;;
    ""|unpack) echo install ;;
    *) echo "$1" ;;
  esac
}

# How the run ended. Not when the Mac's install.sh stopped it: that one
# already wrote where and why, and this run exits with its code.
app_finished() {  # exit code
  [ -n "$APP" ] && [ -z "$HOST_RESULT" ] || return 0
  _code=""
  [ "$1" -eq 0 ] || _code="$(app_code "$APP_STEP")"
  app_result "$(printf '{"running":false,"exit":%s,"step":"%s","code":"%s","text":"%s","app":true,"finished_at":"%s"}' \
    "$1" "${APP_STEP:-prepare}" "$_code" "$(json_str "$DIE_TEXT")" "$(utc_now)")"
}

on_exit() {  # exit code
  [ -z "$WORK" ] || rm -rf "$WORK"
  rm -f "$NVSMI_DEAD" 2>/dev/null || true
  app_finished "$1"
}

# One word for a shell, single-quoted: what mac_admin's scripts are built from.
shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
# Root on a Mac for a moment: a few commands as one sh script, and why. Run by
# the Mac app (no terminal), macOS's own administrator dialog asks, once for
# the script (do shell script … with administrator privileges): it goes by the
# admin group, not /etc/sudoers, takes an administrator's own name and password
# on a standard account, and the password never passes through PAL. (sudo's
# askpass, which this used to set, was never asked: sudo takes it only with -A
# or a DISPLAY.) From a terminal, sudo. The Mac's install.sh has its own, as_admin.
mac_admin() {  # why, sh script
  if [ -n "$APP" ]; then
    _out="$(osascript -e 'on run argv' \
      -e 'do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges without altering line endings' \
      -e 'end run' "$2" "PAL is setting up this Mac: $1.")" || return 1
    [ -z "$_out" ] || printf '%s\n' "$_out"
  else
    as_root /bin/sh -c "$2"
  fi
}

# When the licence was accepted, as a JSON-safe UTC time: the app's
# (PAL_EULA_ACCEPTED_AT), or now.
eula_time() {
  case "${PAL_EULA_ACCEPTED_AT:-}" in
    ""|*[!0-9A-Za-z:.+-]*) utc_now ;;
    *) printf '%s\n' "$PAL_EULA_ACCEPTED_AT" ;;
  esac
}

# --- the machine: its facts, and which configuration it is -------------------------
# hardware/platforms.json, as `python3 hardware/platforms.py sh-table` writes it
# (hardware/test/platforms_test.py keeps the two equal). One profile a line:
# profile os arch accel gpu_vendor distros min_os min_memory_gb floor_bytes
# machine tested label backend board min_vram_gb max_vram_gb min_gpus max_gpus
# wsl virt.
platforms_table() {
  cat <<'PAL_PLATFORMS'
amd-apu	linux	amd64	vulkan-amd	amd	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, AMD Ryzen with Radeon 700M/800M graphics	vulkan-amd	phoenix,hawk point,rembrandt,krackan,740m,760m,780m,860m,880m,890m	-	-	-	-	0	-
arm64-server	linux	arm64	cpu	none	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, arm64, no graphics PAL can use	cpu	-	-	-	-	-	0	-
dgx-spark	linux	arm64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, NVIDIA GB10 (DGX Spark and its relatives)	cuda13	gb10,dgx spark,ascent gx10,pro max gb10,thinkstation pgx	-	-	-	-	0	-
evo-x2	linux	amd64	vulkan-amd	amd	ubuntu:24.04	-	16	13200000000	nas	1	Ubuntu, x86_64, AMD Strix Halo	vulkan-amd	strix halo,8060s,8050s,ryzen ai max	-	-	-	-	0	-
intel-arc	linux	amd64	vulkan-other	intel	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, Intel Arc graphics card	vulkan	dg2,battlemage,alchemist,arc a3,arc a5,arc a7,arc b5,arc pro b	-	-	-	-	0	-
intel-igpu	linux	amd64	vulkan-other	intel	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, Intel Core Ultra or other Intel graphics	vulkan	-	-	-	-	-	0	-
jetson	linux	arm64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, NVIDIA Jetson	cuda13	jetson,tegra	-	-	-	-	0	-
linux-cpu	linux	amd64	cpu	none	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, x86_64, no graphics PAL can use	cpu	-	-	-	-	-	0	0
linux-vm	linux	amd64	cpu	none	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux in a virtual machine, no graphics passed through	cpu	-	-	-	-	-	0	1
macos	darwin	arm64	metal	apple	-	14.0	16	13770000000	mac	1	macOS, Apple silicon	metal-host	-	-	-	-	-	-	-
nvidia-blackwell	linux	amd64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, NVIDIA RTX 50-series or RTX PRO Blackwell	cuda13	gb202,gb203,gb205,gb206,gb207,rtx 50,rtx pro 6000,rtx pro 5000,rtx pro 4000	-	-	-	-	0	-
nvidia-multi	linux	amd64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, two or more NVIDIA cards	cuda	-	-	-	2	-	0	-
nvidia-rtx-12	linux	amd64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, one NVIDIA card with 8–19 GB	cuda	-	-	19	-	1	0	-
nvidia-rtx-24	linux	amd64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, one NVIDIA card with 20–47 GB	cuda	-	20	47	-	1	0	-
nvidia-workstation	linux	amd64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, one NVIDIA card with 48 GB or more	cuda	-	48	-	-	1	0	-
radeon	linux	amd64	vulkan-amd	amd	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, AMD Radeon graphics card	vulkan-amd	-	8	-	-	-	0	-
radeon-pro-rocm	linux	amd64	vulkan-amd	amd	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Linux, AMD Radeon Pro or Instinct (ROCm)	rocm	radeon pro w,instinct,aldebaran,arcturus,aqua vanjaram	-	-	-	-	0	-
raspberry-pi	linux	arm64	cpu	none	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Raspberry Pi and other arm64 boards	cpu	raspberry pi,rockchip,rk3588,orange pi	-	-	-	-	0	-
strix-halo	linux	amd64	vulkan-amd	amd	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13,fedora:42,fedora:43	-	16	13200000000	nas	0	Linux, AMD Strix Halo, any distribution	vulkan-amd	strix halo,8060s,8050s,ryzen ai max	-	-	-	-	0	-
wsl-nvidia	linux	amd64	cuda	nvidia	ubuntu:22.04,ubuntu:24.04,ubuntu:25.10,ubuntu:26.04,debian:12,debian:13	-	16	13200000000	nas	0	Windows 11 with an NVIDIA card, through WSL2	cuda	-	-	-	-	-	1	-
PAL_PLATFORMS
}

# The graphics lines of lspci -nn: by the PCI class (0300 VGA, 0302 3D, 0380
# display), not by words, since "3d" or "display" turn up in other devices'
# IDs and names (an Intel [8086:a73d], a "DisplayPort" controller).
display_lines() {
  { lspci -nn 2>/dev/null || true; } | grep -E '\[03(00|02|80)\]:' || true
}

# nvidia-smi, given 20 s: a driver in a bad state can hang it, and this runs
# before anything is said. Once it hasn't answered, it isn't asked again this
# run (a file, since most calls are in a subshell), and the person is told.
# Its answer counts only when it exits 0 (one that can't reach the driver
# says so on standard output and exits 9).
NVSMI_DEAD="${TMPDIR:-/tmp}/pal-nvidia-smi-hung.$$"
nvsmi() {
  have nvidia-smi || return 127
  [ ! -e "$NVSMI_DEAD" ] || return 124
  have timeout || { nvidia-smi "$@"; return $?; }
  _nvrc=0
  timeout 20 nvidia-smi "$@" || _nvrc=$?
  if [ "$_nvrc" -eq 124 ]; then
    : > "$NVSMI_DEAD" 2>/dev/null || true
    printf "[pal] WARNING: nvidia-smi didn't answer in 20 s: NVIDIA's driver isn't working. Going on without it.\n" >&2
  fi
  return "$_nvrc"
}
nvsmi_out() {  # nvidia-smi's output when it answered, else nothing
  _nvo="$(nvsmi "$@" 2>/dev/null)" || return 1
  printf '%s\n' "$_nvo"
}

# nvidia | amd | intel | none, from nvidia-smi, lspci or /sys. An NVIDIA card
# first: beside it, a Ryzen's or Core's own graphics is not where the models go.
# A Jetson has no PCI graphics; its NVIDIA release file says what it is.
gpu_vendor_linux() {
  if nvsmi -L >/dev/null 2>&1; then echo nvidia; return 0; fi
  _l="$(display_lines)"
  printf '%s' "$_l" | grep -Eqi '\[10de:|nvidia' && { echo nvidia; return 0; }
  [ -r "${PAL_TEGRA_RELEASE:-${PAL_FACTS_ROOT:-}/etc/nv_tegra_release}" ] && { echo nvidia; return 0; }
  printf '%s' "$_l" | grep -Eqi '\[1002:|advanced micro devices|amd/ati' && { echo amd; return 0; }
  printf '%s' "$_l" | grep -Eqi '\[8086:|intel' && { echo intel; return 0; }
  for v in "${PAL_DRM:-${PAL_FACTS_ROOT:-}/sys/class/drm}"/card*/device/vendor; do
    [ -r "$v" ] || continue
    case "$(cat "$v")" in 0x10de) echo nvidia; return 0 ;; 0x1002) echo amd; return 0 ;; 0x8086) echo intel; return 0 ;; esac
  done
  echo none
}

# The graphics cards' own memory, in bytes: NVIDIA's from nvidia-smi, else each
# card's mem_info_vram_total (an AMD APU's carve-out). 0 when none says.
gpu_memory_linux() {
  # NVIDIA's from nvidia-smi alone: with no driver answering, the other cards'
  # in /sys (a Ryzen's own graphics) aren't the NVIDIA card's.
  if [ "$F_GPU_VENDOR" = nvidia ]; then
    { nvsmi_out --query-gpu=memory.total --format=csv,noheader,nounits || true; } \
      | awk '$1 ~ /^[0-9.]+$/ { s += $1 } END { printf "%.0f\n", s * 1048576 }'
    return 0
  fi
  _t=0
  for _v in "${PAL_DRM:-${PAL_FACTS_ROOT:-}/sys/class/drm}"/card*/device/mem_info_vram_total; do
    [ -r "$_v" ] || continue
    _card="${_v%/device/mem_info_vram_total}"
    case "${_card##*/}" in *-*) continue ;; esac
    _n="$(cat "$_v" 2>/dev/null)"
    case "$_n" in ""|*[!0-9]*) continue ;; esac
    _t=$(( _t + _n ))
  done
  echo "$_t"
}

# How many graphics cards of the vendor the models run on.
gpu_count_linux() {
  case "$F_GPU_VENDOR" in
    nvidia)
      _n="$(nvsmi_out -L | grep -c '^GPU' || true)"; [ "${_n:-0}" -gt 0 ] && { echo "$_n"; return 0; }
      _n="$(display_lines | grep -Eic '\[10de:|nvidia' || true)" ;;
    amd) _n="$(display_lines | grep -Eic '\[1002:|advanced micro devices|amd/ati' || true)" ;;
    intel) _n="$(display_lines | grep -Eic '\[8086:|intel' || true)" ;;
    *) _n=0 ;;
  esac
  [ "${_n:-0}" -gt 0 ] || { [ "$F_GPU_VENDOR" = none ] && _n=0 || _n=1; }
  echo "$_n"
}

# F_OS F_ARCH F_DISTRO F_DVER F_PRETTY F_OSVER F_ACCEL F_GPU_VENDOR F_GPU F_CPU F_MEM F_DISK,
# and for the rigs (hardware/platforms.json's match): F_GPUS (cards), F_VRAM (their own
# memory, bytes), F_BOARD (the graphics, processor and board names, lower case), F_WSL
# and F_VIRT (1 or 0).
collect_facts() {
  F_OS="" F_ARCH="" F_DISTRO="" F_DVER="" F_PRETTY="" F_OSVER="" F_ACCEL=cpu F_GPU_VENDOR=none F_GPU="" F_CPU="" F_DISK=0
  F_GPUS=0 F_VRAM=0 F_BOARD="" F_WSL=0 F_VIRT=0
  _os="$(uname -s 2>/dev/null || echo unknown)"
  _m="$(uname -m 2>/dev/null || echo unknown)"
  case "$_os" in
    Darwin)
      F_OS=darwin
      # Apple silicon even in a shell under Rosetta, whose uname says x86_64.
      if [ "$_m" = arm64 ] || [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then
        F_ARCH=arm64 F_ACCEL=metal F_GPU_VENDOR=apple
      else
        F_ARCH=amd64 F_GPU_VENDOR=intel
      fi
      F_OSVER="$(sw_vers -productVersion 2>/dev/null || true)"
      F_PRETTY="macOS${F_OSVER:+ $F_OSVER}"
      F_CPU="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || true)"
      F_GPU="$F_CPU"
      [ "$F_GPU_VENDOR" = apple ] && F_GPUS=1
      F_BOARD="$(printf '%s %s' "$F_CPU" "$(sysctl -n hw.model 2>/dev/null || true)" | tr 'A-Z' 'a-z')"
      F_DISK="$(df -k "${PAL_MAC_DIR:-/Users/Shared}" 2>/dev/null | awk 'NR==2 {print $4 * 1024}' || echo 0)" ;;
    Linux)
      F_OS=linux
      case "$_m" in x86_64|amd64) F_ARCH=amd64 ;; aarch64|arm64) F_ARCH=arm64 ;; *) F_ARCH="$_m" ;; esac
      _osr="${PAL_OS_RELEASE:-${PAL_FACTS_ROOT:-}/etc/os-release}"
      F_DISTRO="$( [ -r "$_osr" ] && . "$_osr" && printf '%s' "${ID:-}" || true)"
      F_DVER="$( [ -r "$_osr" ] && . "$_osr" && printf '%s' "${VERSION_ID:-}" || true)"
      F_PRETTY="$( [ -r "$_osr" ] && . "$_osr" && printf '%s' "${PRETTY_NAME:-}" || true)"
      [ -n "$F_PRETTY" ] || F_PRETTY="Linux"
      F_GPU_VENDOR="$(gpu_vendor_linux)"
      case "$F_GPU_VENDOR" in amd) F_ACCEL=vulkan-amd ;; nvidia) F_ACCEL=cuda ;; intel) F_ACCEL=vulkan-other ;; esac
      F_GPU="$( { lspci 2>/dev/null || true; } | grep -E '^[0-9a-fA-F:.]+ (VGA compatible controller|3D controller|Display controller)( \[03[0-9a-fA-F]{2}\])?: ' \
        | head -n1 | sed -E 's/^[0-9a-fA-F:.]+ [^:]*: //; s/ \(rev [^)]*\)//' )"
      if [ "$F_GPU_VENDOR" = nvidia ]; then
        _nv="$(nvsmi_out --query-gpu=name --format=csv,noheader | head -n1 || true)"
        [ -z "$_nv" ] || F_GPU="$_nv"
      fi
      F_CPU="$(sed -n 's/^model name[[:space:]]*: //p' "${PAL_FACTS_ROOT:-}/proc/cpuinfo" 2>/dev/null | head -n1 || true)"
      F_GPUS="$(gpu_count_linux)"
      F_VRAM="$(gpu_memory_linux)"
      case "$F_VRAM" in ""|*[!0-9]*) F_VRAM=0 ;; esac
      # Braced: bash (Fedora's and Arch's sh) reports a missing file before 2> applies.
      _model="$( { tr '\000' ' ' < "${PAL_DT_MODEL:-${PAL_FACTS_ROOT:-}/proc/device-tree/model}"; } 2>/dev/null || true)"
      _product="$(cat "${PAL_DMI_PRODUCT:-${PAL_FACTS_ROOT:-}/sys/class/dmi/id/product_name}" 2>/dev/null || true)"
      _nvnames="$( { [ "$F_GPU_VENDOR" = nvidia ] && nvsmi_out --query-gpu=name --format=csv,noheader; } || true)"
      F_BOARD="$(printf '%s %s %s %s %s' "$(display_lines)" "$_nvnames" "$F_CPU" "$_product" "$_model" | tr '\n' ' ' | tr 'A-Z' 'a-z')"
      grep -qi 'microsoft' "${PAL_PROC_VERSION:-${PAL_FACTS_ROOT:-}/proc/version}" 2>/dev/null && F_WSL=1
      if [ -n "${PAL_VIRT:-}" ]; then
        F_VIRT="$PAL_VIRT"
      elif have systemd-detect-virt && [ "$(systemd-detect-virt --vm 2>/dev/null || true)" != none ] \
          && [ -n "$(systemd-detect-virt --vm 2>/dev/null || true)" ]; then
        F_VIRT=1
      fi
      F_DISK="$(df -k / 2>/dev/null | awk 'NR==2 {print $4 * 1024}' || echo 0)" ;;
    *)
      F_OS="$(printf '%s' "$_os" | tr 'A-Z' 'a-z')" F_ARCH="$_m" F_PRETTY="$_os" ;;
  esac
  F_MEM="${PAL_MEMORY_BYTES:-$(memory_bytes)}"
  case "$F_MEM" in ""|*[!0-9]*) F_MEM=0 ;; esac
}

# The configuration this machine is (docs/install-process-plan.md, "Choosing
# the profile"; hardware/platforms.py match is the same rule in Python, and
# hardware/test/platforms_test.py runs both on the same machines): D_RESULT
# exact | near | none; for exact and near, the profile (D_PROFILE, D_LABEL,
# D_MIN_GB, D_MACHINE, D_TESTED, D_BACKEND) and how it differs (D_DIFFS, one a
# line). The candidates are this system and processor's profiles, ranked by
# the weight of what differs (graphics and the machine's name 8, WSL 6, the
# distribution and the OS version 4, memory, graphics memory and cards and a
# virtual machine 2, not yet run 1); on a tie a tested one, then the one whose
# match says the most (a board's words count 4, every other field 1), then the
# name. With a name, only that profile (what a
# run forced onto it differs in).
match_profile() {  # [profile]
  D_RESULT=none D_PROFILE="" D_LABEL="" D_MIN_GB="" D_MACHINE="" D_TESTED="" D_DIFFS="" D_BACKEND=""
  # The machine's own words (its names, its os-release) through the
  # environment: awk -v reads backslash escapes in them, and gawk says so.
  _out="$(platforms_table | PAL_M_DISTRO="$F_DISTRO" PAL_M_DVER="$F_DVER" PAL_M_OSVER="$F_OSVER" \
      PAL_M_BOARD="${F_BOARD:-}" awk -F'\t' -v os="$F_OS" -v arch="$F_ARCH" -v accel="$F_ACCEL" -v gpu="$F_GPU_VENDOR" \
      -v mem="$F_MEM" -v vram="${F_VRAM:-0}" \
      -v gpus="${F_GPUS:-0}" -v wsl="${F_WSL:-0}" -v virt="${F_VIRT:-0}" -v only="${1:-}" '
    function vname(v) {
      return v == "amd" ? "AMD" : v == "nvidia" ? "NVIDIA" : v == "intel" ? "Intel" : v == "apple" ? "Apple" : "no graphics chip"
    }
    function cap(x) { return toupper(substr(x, 1, 1)) substr(x, 2) }
    function older(a, b,   x, y, n, i) {   # a < b, as dotted versions
      n = split(a, x, "."); split(b, y, ".")
      for (i = 1; i <= 3; i++) { if ((x[i] + 0) < (y[i] + 0)) return 1; if ((x[i] + 0) > (y[i] + 0)) return 0 }
      return 0
    }
    function has_word(list, text,   n, i, W) {
      n = split(list, W, ",")
      for (i = 1; i <= n; i++) if (W[i] != "" && index(text, W[i]) > 0) return 1
      return 0
    }
    BEGIN { best = -1; distro = ENVIRON["PAL_M_DISTRO"]; dver = ENVIRON["PAL_M_DVER"]; osver = ENVIRON["PAL_M_OSVER"]
            board = ENVIRON["PAL_M_BOARD"] }
    $2 == os && $3 == arch && (only == "" || $1 == only) {
      w = 0; d = ""; spec = 2
      if ($4 != "-") { spec++; if ($4 != accel) { w += 8; d = d "\n" "graphics (" vname(gpu) ", not " vname($5) ")" } }
      if ($5 != "-") spec++
      if ($14 != "-") {
        spec += 4   # a machine named is worth more, on a tie, than any range
        if (!has_word($14, board)) {
          n = split($14, B, ","); w += 8
          d = d "\n" "the machine (not " B[1] (n > 1 ? " / " B[2] : "") (n > 2 ? " / " B[3] : "") ")"
        }
      }
      if ($19 != "-") { spec++; if ($19 != wsl) { w += 6; d = d "\n" ($19 == "1" ? "not in WSL2" : "in WSL2") } }
      if ($6 != "-") {
        spec++
        ok = 0; n = split($6, L, ",")
        for (i = 1; i <= n; i++) if (L[i] == distro ":" dver) ok = 1
        if (!ok) {
          split(L[1], T, ":"); w += 4
          if (distro == T[1]) d = d "\n" cap(distro) " " dver ", not " T[2]
          else d = d "\n" (distro == "" ? "this Linux" : cap(distro) " " dver) ", not " cap(T[1]) " " T[2]
        }
      }
      if ($7 != "-") { spec++; if (osver != "" && older(osver, $7)) { w += 4; d = d "\n" "macOS " osver ", not " $7 " or later" } }
      if ($8 + 0 > 0) spec++
      gb = int(mem / 1073741824 + 0.5)
      if (mem + 0 < $9 + 0) { w += 2; d = d "\n" "memory (" gb " GB, less than the smallest setup needs)" }
      else if (gb < $8 + 0) { w += 2; d = d "\n" "memory (" gb " GB, not " $8 " GB or more)" }
      vgb = int(vram / 1073741824 + 0.5)
      if ($15 != "-") { spec++; if (vgb < $15 + 0) { w += 2; d = d "\n" "graphics memory (" vgb " GB, not " $15 " GB or more)" } }
      if ($16 != "-") { spec++; if (vgb > $16 + 0) { w += 2; d = d "\n" "graphics memory (" vgb " GB, not " $16 " GB or less)" } }
      if ($17 != "-") { spec++; if (gpus + 0 < $17 + 0) { w += 2; d = d "\n" "graphics cards (" gpus ", not " $17 " or more)" } }
      if ($18 != "-") { spec++; if (gpus + 0 > $18 + 0) { w += 2; d = d "\n" "graphics cards (" gpus ", not " $18 ")" } }
      if ($20 != "-") { spec++; if ($20 != virt) { w += 2; d = d "\n" (virt == "1" ? "a virtual machine" : "not a virtual machine") } }
      if ($11 != "1") { w += 1; d = d "\n" "not yet run end to end on real hardware" }
      ut = ($11 == "1") ? 0 : 1
      if (best < 0 || w < best || (w == best && (ut < but || (ut == but && spec > bspec)))) {
        best = w; but = ut; bspec = spec; bp = $1; bl = $12; bm = $8; bmach = $10; bt = $11; bb = $13; bd = d
      }
    }
    END {
      if (best < 0) { print "RESULT\tnone"; exit }
      print "RESULT\t" (best == 0 ? "exact" : "near")
      print "PROFILE\t" bp; print "LABEL\t" bl; print "MIN_GB\t" bm; print "MACHINE\t" bmach; print "TESTED\t" bt
      print "BACKEND\t" bb
      n = split(substr(bd, 2), D, "\n")
      for (i = 1; i <= n; i++) if (D[i] != "") print "DIFF\t" D[i]
    }')"
  _tab="$(printf '\t')"
  while IFS="$_tab" read -r _k _v; do
    case "$_k" in
      RESULT) D_RESULT="$_v" ;;
      PROFILE) D_PROFILE="$_v" ;;
      LABEL) D_LABEL="$_v" ;;
      MIN_GB) D_MIN_GB="$_v" ;;
      MACHINE) D_MACHINE="$_v" ;;
      TESTED) D_TESTED="$_v" ;;
      BACKEND) D_BACKEND="$_v" ;;
      DIFF) D_DIFFS="${D_DIFFS:+$D_DIFFS
}$_v" ;;
    esac
  done <<EOF
$_out
EOF
}

# The machine, as the message and the app say it.
found_text() {
  _arch="$F_ARCH"; [ "$_arch" = amd64 ] && _arch=x86_64
  _gpu="$F_GPU"
  [ -n "$_gpu" ] || case "$F_GPU_VENDOR" in amd) _gpu="AMD graphics" ;; nvidia) _gpu="NVIDIA graphics" ;; intel) _gpu="Intel graphics" ;; apple) _gpu="Apple silicon" ;; *) _gpu="no graphics chip" ;; esac
  printf '%s, %s, %s, %s GB' "$F_PRETTY" "$_arch" "$_gpu" "$(gib "$F_MEM")"
}

oneline() { printf '%s' "$1" | paste -sd ';' - | sed 's/;/; /g'; }

# The one warning for a machine PAL hasn't been tested on, the same in the
# terminal, the Mac app's Run and the app's setup screen. It installs all the
# same: what PAL does when something then fails is the app's (docs/hardware-
# backends-plan.md: what to install yourself, or your own model servers).
untested_text() {
  printf "PAL hasn't been tested on this hardware yet.\n"
  printf 'Found: %s.\n' "$(found_text)"
  printf 'PAL installs its %s configuration (%s)' "$D_PROFILE" "$D_LABEL"
  if [ -n "$D_DIFFS" ]; then printf ', which differs in: %s.\n' "$(oneline "$D_DIFFS")"; else printf '.\n'; fi
  printf "If something doesn't work, the PAL app shows what to install yourself, or you can run the model servers yourself and give PAL their addresses (Settings > Models > Advanced). PAL reports the problem, with this machine's details and its install logs, so an update can support it.\n"
}

# The message for a machine no configuration can run on: nothing is installed.
none_text() {
  printf "PAL can't be installed on this machine by itself.\n"
  printf 'Found: %s.\n' "$(found_text)"
  if [ "$F_OS" = darwin ]; then
    printf "PAL's Mac install needs Apple silicon. Run PAL on a Linux computer on your network (./pal run there), and use the PAL app on this Mac with it.\n"
  else
    printf 'No PAL configuration runs on %s %s yet. Run PAL on a Linux computer with an x86_64 or arm64 processor, and use this one through the PAL app.\n' "$F_OS" "$F_ARCH"
  fi
}

# Either message, as the result calls for (the app shows it as it is).
detect_text() {
  case "$D_RESULT" in
    exact) ;;
    near) untested_text ;;
    *) none_text ;;
  esac
}

detect_json() {
  _diffs="$(printf '%s\n' "$D_DIFFS" | while IFS= read -r _d; do [ -z "$_d" ] || printf '"%s",' "$(json_str "$_d")"; done)"
  _msg="$(detect_text)"
  _support=none
  case "$D_RESULT" in exact) _support=tested ;; near) _support=untested ;; esac
  printf '{"result":"%s","profile":"%s","candidate":"%s","candidate_label":"%s","machine":"%s","backend":"%s","support":"%s","found":"%s","differences":[%s],"message":"%s",' \
    "$D_RESULT" "$( [ "$D_RESULT" != none ] && printf '%s' "$D_PROFILE" )" "$D_PROFILE" "$(json_str "$D_LABEL")" "$D_MACHINE" \
    "$D_BACKEND" "$_support" "$(json_str "$(found_text)")" "${_diffs%,}" "$(json_str "$_msg")"
  printf '"untested":%s,"facts":{"os":"%s","arch":"%s","distro":"%s","distro_version":"%s","os_version":"%s","accel":"%s","gpu_vendor":"%s","gpu":"%s","cpu":"%s","memory_bytes":%s,"disk_free_bytes":%s,"gpus":%s,"gpu_memory_bytes":%s,"board":"%s","wsl":%s,"virt":%s}}\n' \
    "$( { [ -n "${UNTESTED:-}" ] || [ "$D_RESULT" = near ]; } && echo true || echo false )" "$F_OS" "$F_ARCH" "$(json_str "$F_DISTRO")" "$(json_str "$F_DVER")" \
    "$(json_str "$F_OSVER")" "$F_ACCEL" "$F_GPU_VENDOR" "$(json_str "$F_GPU")" "$(json_str "$F_CPU")" "${F_MEM:-0}" "${F_DISK:-0}" \
    "${F_GPUS:-0}" "${F_VRAM:-0}" "$(json_str "$F_BOARD")" "$( [ "${F_WSL:-0}" = 1 ] && echo true || echo false )" \
    "$( [ "${F_VIRT:-0}" = 1 ] && echo true || echo false )"
}

# A profile's older names (hardware/platforms.json's aliases), as `python3
# hardware/platforms.py sh-aliases` writes them (hardware/test/platforms_test.py
# keeps the two equal): old <tab> profile, one a line.
platforms_aliases() {
  cat <<'PAL_ALIASES'
mac-mini-24	macos
PAL_ALIASES
}

# canon_profile NAME — the profile NAME means: itself, or the profile it is an
# older name of (a Mac installed as mac-mini-24 is macos).
canon_profile() {
  _canon="$(platforms_aliases | awk -F'\t' -v n="$1" '$1 == n {print $2; exit}')"
  printf '%s' "${_canon:-$1}"
}

# The backends (hardware/backends.json) and the script each runs on the
# machine itself, its `installer` ("-": none; a container backend's work is
# up.sh's and its overlay's), as `python3 hardware/platforms.py sh-backends`
# writes them (hardware/test/platforms_test.py keeps the two equal).
backends_table() {
  cat <<'PAL_BACKENDS'
cpu	-
cuda	-
cuda13	-
metal-host	hardware/macos/host/install.sh
rocm	-
vulkan	-
vulkan-amd	-
PAL_BACKENDS
}

# host_installer PROFILE — the host-side script its backend runs (relative to
# the tree: hardware/macos/host/install.sh on every Mac), or nothing. pal run
# knows the backend, not the hardware under it.
host_installer() {
  _hb="$(platforms_table | awk -F'\t' -v p="$1" '$1 == p {print $13; exit}')"
  backends_table | awk -F'\t' -v b="$_hb" '$1 == b && $2 != "-" {print $2; exit}'
}

# host_script TREE PROFILE — sets host_install (the host installer in TREE)
# and HOST_REL (its folder, relative to TREE: hardware/macos/host), or stops.
host_script() {
  _hi="$(host_installer "$2")"
  [ -n "$_hi" ] || die "the $2 configuration runs nothing on the machine itself (its backend has no installer in hardware/backends.json)"
  [ -x "$1/$_hi" ] || die "$1 has no $_hi"
  host_install="$1/$_hi"
  HOST_REL="${_hi%/*}"
}

# A machine that runs PAL already keeps its configuration (and is told when it
# no longer looks like it): its recorded profile, else (one from before this
# was recorded) the closest.
recorded_profile() {
  for _f in "${PAL_SYSTEM_DIR:-/srv/pal/system}/setup/platform.json" "$OPT/RELEASE.json"; do
    [ -r "$_f" ] || continue
    _p="$(sed -n 's/.*"profile": *"\([A-Za-z0-9._-]*\)".*/\1/p' "$_f" | head -n1)"
    [ -n "$_p" ] && { canon_profile "$_p"; return 0; }
  done
  _p="$(cat "${PAL_MAC_DIR:-/Users/Shared/PAL}/state/profile" 2>/dev/null || true)"
  [ -n "$_p" ] && { canon_profile "$_p"; return 0; }
  return 0
}

runs_pal_already() {
  if [ "$F_OS" = darwin ]; then
    [ -e "${PAL_MAC_DIR:-/Users/Shared/PAL}/models/setup.json" ] || [ -e "${PAL_MAC_DIR:-/Users/Shared/PAL}/state/profile" ] \
      || [ -e "${PAL_MAC_DIR:-/Users/Shared/PAL}/state/setup-host/whole.json" ]
    return $?
  fi
  ! new_box
}

# PROFILE, ARCH, UNTESTED (1: hardware PAL hasn't been tested on, or a run
# forced onto a profile) and DIFFS, or stops (no configuration for this system
# and processor), having changed nothing.
resolve_profile() {
  collect_facts
  match_profile
  ARCH="$F_ARCH" UNTESTED="" DIFFS="" PROFILE=""
  if runs_pal_already; then
    PROFILE="$(recorded_profile)"
    [ -n "$PROFILE" ] || PROFILE="$D_PROFILE"
    if [ -n "$PROFILE" ]; then
      if [ "$D_RESULT" != exact ] || [ "$D_PROFILE" != "$PROFILE" ]; then
        say "WARNING: this machine runs PAL as $PROFILE, and no longer matches it exactly ($(found_text)); it keeps $PROFILE"
      fi
      # Untested (and how) as this machine is against the profile it keeps: up.sh
      # records it (setup/platform.json), and an empty answer there says "tested".
      match_profile "$PROFILE"
      [ "$D_RESULT" = exact ] || UNTESTED=1 DIFFS="$D_DIFFS"
      return 0
    fi
  fi
  if [ -n "$FORCED_PROFILE" ]; then
    platforms_table | awk -F'\t' -v p="$FORCED_PROFILE" -v os="$F_OS" -v arch="$F_ARCH" \
      '$1 == p && $2 == os && $3 == arch {f = 1} END {exit !f}' \
      || die "$FORCED_PROFILE is built for another system or processor, so it can't run here ($(found_text)). Nothing was changed."
    _closest="$D_PROFILE" _result="$D_RESULT"
    PROFILE="$FORCED_PROFILE"
    if [ "$_result" != exact ] || [ "$_closest" != "$PROFILE" ]; then
      match_profile "$PROFILE"
      UNTESTED=1 DIFFS="$D_DIFFS"
      [ "$_closest" = "$PROFILE" ] || DIFFS="${DIFFS:+$DIFFS
}chosen by hand (--profile), not the configuration detected ($_closest)"
      say "untested hardware: running the $PROFILE configuration ($(oneline "$DIFFS"))"
    fi
    return 0
  fi
  case "$D_RESULT" in
    exact) PROFILE="$D_PROFILE"; return 0 ;;
    near) PROFILE="$D_PROFILE" UNTESTED=1 DIFFS="$D_DIFFS"; warn_untested; return 0 ;;
  esac
  locked
}

# Hardware PAL hasn't been tested on: the warning, then on with the install. A
# person at a terminal is asked first (Enter goes on); the app has shown the
# same warning on its own screen, and --yes-untested answers ahead.
warn_untested() {
  untested_text | while IFS= read -r _line; do say "WARNING: $_line"; done
  [ -z "$APP$YES_UNTESTED$DRY" ] || return 0
  ( : </dev/tty ) 2>/dev/null || { say "(no terminal to ask: installing anyway; --yes-untested says so ahead)"; return 0; }
  printf '[pal] Install PAL on it anyway? [Y/n] ' >/dev/tty
  _answer=""
  read -r _answer </dev/tty || _answer=""
  case "$_answer" in
    n|N|no|No|NO) die "Not installed. Nothing was changed." ;;
  esac
}

# A machine no configuration runs on: stop, having changed nothing. That is
# about installing PAL on it, not about the app, so a debug run from
# pal-desktop/run.sh --with-pal (--client-if-locked) on a Mac goes on to build
# and open the app alone, for a box elsewhere.
locked() {
  if [ -n "$CLIENT_IF_LOCKED" ] && [ "$MODE" = debug ] && [ "$F_OS" = darwin ] \
    && [ -n "$ROOT" ] && [ -x "$ROOT/pal-desktop/run.sh" ]; then
    say "$(none_text)"
    say "PAL is not installed on this Mac, only the app: building and opening it alone (pal-desktop/run.sh --client-only), for a box elsewhere"
    [ -z "$DRY" ] || exit 0
    exec "$ROOT/pal-desktop/run.sh" --client-only
  fi
  die "$(none_text)
Nothing was changed."
}



# --- the memory, and the setup for it ---------------------------------------------
# What hardware/setups.py counts (bootstrap and the app count the same): a
# Mac's hw.memsize; on Linux MemTotal plus each GPU's own memory, since an AMD
# APU's carve-out is missing from MemTotal and is where the models live.
memory_bytes() {
  if [ "$(uname -s 2>/dev/null)" = Darwin ]; then
    sysctl -n hw.memsize 2>/dev/null || echo 0
    return 0
  fi
  _kb="$(sed -n 's/^MemTotal:[[:space:]]*\([0-9][0-9]*\) kB$/\1/p' "${PAL_MEMINFO:-${PAL_FACTS_ROOT:-}/proc/meminfo}" 2>/dev/null | head -n1)"
  _total=$(( ${_kb:-0} * 1024 ))
  for _v in "${PAL_DRM:-${PAL_FACTS_ROOT:-}/sys/class/drm}"/card*/device/mem_info_vram_total; do
    [ -r "$_v" ] || continue
    _card="${_v%/device/mem_info_vram_total}"
    case "${_card##*/}" in *-*) continue ;; esac   # card0-DP-1: a connector, not a card
    _n="$(cat "$_v" 2>/dev/null)"
    case "$_n" in ""|*[!0-9]*) continue ;; esac
    _total=$(( _total + _n ))
  done
  # An NVIDIA card's own memory isn't in /sys (hardware/setups.py counts it too).
  if _nv="$(nvsmi_out --query-gpu=memory.total --format=csv,noheader,nounits)"; then
    _nv="$(printf '%s\n' "$_nv" | awk '$1 ~ /^[0-9.]+$/ { s += $1 } END { printf "%.0f\n", s * 1048576 }')"
    case "$_nv" in ""|*[!0-9]*) ;; *) _total=$(( _total + _nv )) ;; esac
  fi
  echo "$_total"
}

gib() { awk -v b="$1" 'BEGIN { printf "%.0f", b / 1073741824 }'; }

# say_setup DIR MACHINE — information only: the memory found, and the setup the
# PAL app will recommend for it, from the release in DIR (its hardware/setups.py).
# Nothing here chooses: the app asks, before any model downloads.
say_setup() {
  _setups="$1/hardware/setups.py"
  [ -f "$_setups" ] || return 0
  _mem="${F_MEM:-$(memory_bytes)}"
  _sum="$(py "$_setups" recommend --machine "$2" --memory-bytes "$_mem" --json 2>/dev/null || true)"
  [ -n "$_sum" ] || return 0
  _rec="$(printf '%s' "$_sum" | py -c 'import json, sys; print(json.load(sys.stdin)["recommended"] or "")' 2>/dev/null || true)"
  _gb="$(printf '%s' "$_sum" | py -c 'import json, sys; print(json.load(sys.stdin)["memory_gb"])' 2>/dev/null || gib "$_mem")"
  if [ -n "$_rec" ]; then
    say "memory: ${_gb} GB. The PAL app will recommend: $(py "$_setups" describe "$_rec" 2>/dev/null || echo "$_rec")"
    say "  (you choose in the app's setup, before any model downloads)"
  else
    _floor="$(printf '%s' "$_sum" | py -c 'import json, sys; print(json.load(sys.stdin)["smallest_gb"])' 2>/dev/null || echo 32)"
    say "WARNING: memory: ${_gb} GB. PAL needs at least ${_floor} GB here; the app can still install its smallest setup, but it won't fit well."
  fi
}


# --- the licence ---------------------------------------------------------------
accept_eula() {
  say "PAL's licence (EULA ${PAL_EULA_VERSION}): ${PAL_EULA_URL}"
  if [ -n "$APP" ]; then
    # Agreed on the app's own screen before it ran this; recorded below
    # ($PAL_MAC_DIR/state/eula.json) and in the VM, by "app".
    EULA_AT="$(eula_time)" EULA_BY=app
    say "accepted in the PAL app ($EULA_AT)"
    return 0
  fi
  if [ -n "$YES_EULA" ]; then
    say "accepted (--yes-eula)"
  else
    ( : </dev/tty ) 2>/dev/null \
      || die "Read the licence at ${PAL_EULA_URL}, then run this in a terminal (or add --yes-eula)."
    printf '[pal] Type yes to accept it and install PAL: ' >/dev/tty
    answer=""
    read -r answer </dev/tty || answer=""
    [ "$answer" = yes ] || die "Not installed: the licence wasn't accepted (type yes to accept it)."
  fi
  EULA_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}

# --- fetching and checking -----------------------------------------------------
fetch() {  # url dest
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 -o "$2" "$1" \
    || die "can't reach $1 — check the network, then run this again"
}

py() { python3 -I "$@"; }

jget() {  # file key.path — one value from a JSON file ("" when it isn't there)
  py - "$1" "$2" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
for k in sys.argv[2].split("."):
    d = d.get(k) if isinstance(d, dict) else None
print("" if d is None else (json.dumps(d) if isinstance(d, (dict, list)) else d))
PY
}

relpath_ok() {  # a manifest's URLs are paths under the updates root, nothing else
  case "$1" in ""|/*|*..*|*[!A-Za-z0-9._/-]*) return 1 ;; esac
}

the_key() {
  key="${PAL_RELEASE_PUBKEY:-$PAL_RELEASE_PUBKEY_BUILTIN}"
  [ -n "$key" ] || die "this copy of the installer has no release key built in, so it can't check what it downloads. Use the one from https://trypal.ai/install."
  printf '%s\n' "$key" > "$WORK/pal-release.pub"
}

verify() {  # file — its .minisig beside it, against the release key
  py "$WORK/minisign_verify.py" -q -p "$WORK/pal-release.pub" -m "$1" -x "$1.minisig" \
    || die "$(basename "$1") is not signed by PAL's release key: nothing from it was used."
}

# CHANNEL_FILE, MANIFEST, VERSION, BUNDLE_URL, BUNDLE_SHA, BUNDLE_SIZE
find_release() {
  fetch "$URL/channels/$CHANNEL.json" "$WORK/channel.json"
  fetch "$URL/channels/$CHANNEL.json.minisig" "$WORK/channel.json.minisig"
  verify "$WORK/channel.json"
  [ "$(jget "$WORK/channel.json" channel)" = "$CHANNEL" ] || die "channels/$CHANNEL.json is another channel's pointer."
  VERSION="$(jget "$WORK/channel.json" version)"
  rel="$(jget "$WORK/channel.json" manifest)"
  relpath_ok "$rel" || die "the channel pointer names an odd manifest path: $rel"
  MANIFEST="$WORK/manifest.json"
  fetch "$URL/$rel" "$MANIFEST"
  fetch "$URL/$rel.minisig" "$MANIFEST.minisig"
  verify "$MANIFEST"
  [ "$(jget "$MANIFEST" schema)" = 1 ] || die "this installer doesn't read that manifest (schema $(jget "$MANIFEST" schema)); get the current one from https://trypal.ai/install"
  [ "$(jget "$MANIFEST" version)" = "$VERSION" ] || die "the manifest is not the release the channel points at."
  # The box bundle's own release: an app-only release carries an earlier one.
  box_v="$(jget "$MANIFEST" box.version)"
  [ -n "$box_v" ] && VERSION="$box_v"
  case "$VERSION" in ""|*[!0-9A-Za-z.+-]*) die "odd version: $VERSION" ;; esac
  BUNDLE_URL="$(jget "$MANIFEST" "box.bundles.$ARCH.url")"
  BUNDLE_SHA="$(jget "$MANIFEST" "box.bundles.$ARCH.sha256" | tr 'A-F' 'a-f' | sed 's/^sha256://')"
  BUNDLE_SIZE="$(jget "$MANIFEST" "box.bundles.$ARCH.size")"
  relpath_ok "$BUNDLE_URL" && [ -n "$BUNDLE_SHA" ] || die "PAL $VERSION has no $ARCH bundle."
  say "PAL $VERSION ($CHANNEL), signed and checked"
}

sha256() { py -c 'import hashlib, sys
h = hashlib.sha256()
with open(sys.argv[1], "rb") as f:
    for b in iter(lambda: f.read(1 << 20), b""):
        h.update(b)
print(h.hexdigest())' "$1"; }

download_bundle() {  # → BUNDLE
  BUNDLE="$WORK/$(basename "$BUNDLE_URL")"
  say "downloading PAL $VERSION ($(( ${BUNDLE_SIZE:-0} / 1048576 )) MB)"
  fetch "$URL/$BUNDLE_URL" "$BUNDLE"
  if [ -n "$BUNDLE_SIZE" ] && [ "$(wc -c < "$BUNDLE" | tr -d ' ')" != "$BUNDLE_SIZE" ]; then
    die "the download is not the size the manifest signed: run this again"
  fi
  [ "$(sha256 "$BUNDLE")" = "$BUNDLE_SHA" ] || die "the download is not the file the manifest signed (sha256): nothing from it was used. Run this again."
}

# unpack DEST [root]: the bundle, whole, into DEST (via DEST.partial). Kept as
# it is when it was unpacked from this very bundle before.
unpack() {
  dest="$1" sudo_="${2:-}"
  if [ -f "$dest/.pal-unpacked" ] && [ "$(cat "$dest/.pal-unpacked")" = "$BUNDLE_SHA" ]; then
    say "PAL $VERSION is already unpacked in $dest"
    return 0
  fi
  if [ -e "$dest" ] && [ "$(readlink "$OPT" 2>/dev/null || true)" = "$dest" ]; then
    die "$dest is running, and holds another build of $VERSION. Nothing was changed."
  fi
  ${sudo_:+as_root} rm -rf "$dest.partial"
  ${sudo_:+as_root} mkdir -p "$dest.partial"
  zstd -dcq "$BUNDLE" | ${sudo_:+as_root} tar -x -C "$dest.partial" --no-same-owner \
    || die "couldn't unpack the bundle"
  ${sudo_:+as_root} mkdir -p "$dest.partial/release"
  ${sudo_:+as_root} cp "$MANIFEST" "$MANIFEST.minisig" "$dest.partial/release/"
  printf '%s\n' "$BUNDLE_SHA" | ${sudo_:+as_root} tee "$dest.partial/.pal-unpacked" >/dev/null
  ${sudo_:+as_root} rm -rf "$dest"
  ${sudo_:+as_root} mv "$dest.partial" "$dest"
  say "unpacked to $dest"
}

# --- the box (Linux) -------------------------------------------------------------
prereqs_linux() {
  # scripts/lib/prereqs.sh's packages (up.sh checks them again), plus what
  # this script itself uses: zstd for the bundle, qrencode for the QR.
  missing=""
  for p in rsync:rsync openssl:openssl setfacl:acl nft:nftables python3:python3 curl:curl \
           zstd:zstd qrencode:qrencode; do
    have "${p%%:*}" || missing="$missing ${p#*:}"
  done
  if [ -n "$missing" ]; then
    have apt-get || die "PAL needs these, and installs them itself only with apt:$missing. Install them with this Linux's own package manager, then run this again: it carries on."
    say "installing:$missing"
    as_root env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    # shellcheck disable=SC2086 # one word per package
    as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates $missing >/dev/null
  fi
  if ! { have docker && as_root docker compose version >/dev/null 2>&1; }; then
    _distro="$(. "${PAL_OS_RELEASE:-${PAL_FACTS_ROOT:-}/etc/os-release}" && printf '%s' "${ID:-}")"
    case "$_distro" in
      ubuntu|debian) ;;
      *) die "PAL needs Docker with its compose plugin, and installs it itself only on Ubuntu and Debian. Install Docker Engine for ${_distro:-this Linux} (https://docs.docker.com/engine/install/), check that 'sudo docker compose version' answers, then run this again: it carries on." ;;
    esac
    say "installing Docker from Docker's apt repository (docs.docker.com/engine/install/$_distro), at the pinned versions"
    codename="$(. "${PAL_OS_RELEASE:-${PAL_FACTS_ROOT:-}/etc/os-release}" && printf '%s' "${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}")"
    release="$(. "${PAL_OS_RELEASE:-${PAL_FACTS_ROOT:-}/etc/os-release}" && printf '%s' "${VERSION_ID:-}")"
    have gpg || as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq gpg >/dev/null
    key_url="$(printf '%s' "${DOCKER_APT_KEY% *}" | sed "s#/linux/ubuntu/#/linux/$_distro/#")"
    key_fpr="${DOCKER_APT_KEY#* }"
    curl -fsSL "$key_url" -o "$WORK/docker.asc" || die "couldn't fetch Docker's apt key ($key_url)"
    fpr="$(gpg --show-keys --with-colons "$WORK/docker.asc" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')"
    [ "$fpr" = "$key_fpr" ] || die "Docker's apt key is not the pinned one (fingerprint ${fpr:-none}, pinned $key_fpr)"
    as_root install -m 0755 -d /etc/apt/keyrings
    as_root install -m 0644 "$WORK/docker.asc" /etc/apt/keyrings/docker.asc
    printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/%s %s stable\n' \
      "$(dpkg --print-architecture)" "$_distro" "$codename" | as_root tee /etc/apt/sources.list.d/docker.list >/dev/null
    as_root env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    pkgs=""
    for p in $DOCKER_PKGS; do pkgs="$pkgs $p~$_distro.$release~$codename"; done
    # shellcheck disable=SC2086 # one word per package
    as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $pkgs >/dev/null
    as_root systemctl enable --now docker >/dev/null 2>&1 || true
  fi
  # The graphics the model servers use is the backend's to check (up.sh,
  # scripts/lib/hardware.sh): one that isn't ready falls back to the next,
  # down to the processor, and says why. Nothing here stops for it.
  :
}

not_source_box() {
  if source_box; then
    die "This machine runs PAL from a source checkout ($OPT is a folder, kept up to date with make up). The installer leaves it alone."
  fi
}

# --- a source box: the switch to the production build ------------------------------
# /opt/pal a real folder with PAL in it: PAL runs from a checkout (make up).
# One with nothing in it but an .env is not a checkout: a Mac's install
# records the VM's address there (host/vm-lan-address) before the release is
# linked in, and link_release takes that .env with it.
source_box() { [ -e "$OPT" ] && [ ! -L "$OPT" ] && ! opt_only_env; }
opt_only_env() {
  [ -d "$OPT" ] && [ ! -L "$OPT" ] && [ -r "$OPT" ] && [ -x "$OPT" ] \
    && [ -z "$(ls -A "$OPT" | grep -vx -e '\.env' -e '\.env\.tmp' || true)" ]
}

# The Mac's VM runs PAL from a checkout (hardware/macos/host/install.sh
# without a release): its /opt/pal is a folder there, with more in it than
# the .env the Mac's install records the VM's address in.
mac_vm_source() {
  _lc="${MAC_DIR:-${PAL_MAC_DIR:-/Users/Shared/PAL}}/bin/limactl"
  [ -x "$_lc" ] || _lc="$(command -v limactl 2>/dev/null || true)"
  [ -n "$_lc" ] || return 1
  "$_lc" list -q 2>/dev/null | grep -qx "${PAL_VM_NAME:-pal}" || return 1
  "$_lc" shell "${PAL_VM_NAME:-pal}" sh -c \
    'test -d /opt/pal && ! test -L /opt/pal && ls -A /opt/pal | grep -qvx -e "\.env" -e "\.env\.tmp"' 2>/dev/null
}

# decide_switch PROFILE — on a source box: SWITCH=1 (--switch-from-source, or
# a yes to the question), else stop having changed nothing. Elsewhere SWITCH
# stays empty and the install goes on as it always has.
decide_switch() {
  _src=""
  # A backend that runs on the machine itself (a Mac's) keeps its source
  # checkout in its VM; any other keeps it at /opt/pal.
  if [ -n "$(host_installer "$1")" ]; then
    mac_vm_source && _src=1
  else
    source_box && _src=1
  fi
  if [ -z "$_src" ]; then
    [ -z "$SWITCH" ] || say "this machine doesn't run PAL from a source checkout, so there is nothing to switch: installing"
    SWITCH=""
    return 0
  fi
  if [ -n "$APP" ]; then
    die "This Mac runs PAL from a source checkout. Switch it to the production build from the PAL app (Settings › Updates), or in Terminal with --switch-from-source. Nothing was changed."
  fi
  if [ -n "$SWITCH" ]; then
    say "This machine runs PAL from a source checkout: switching it to the production build (--switch-from-source)."
    say "Your files, people, chats, settings and models stay."
    return 0
  fi
  _tty="${PAL_TTY:-/dev/tty}"
  ( : <"$_tty" ) 2>/dev/null \
    || die "This machine runs PAL from a source checkout ($OPT is a folder, kept up to date with make up). The installer leaves it alone: to switch it to the production build, run this in a terminal, or add --switch-from-source."
  printf '[pal] This machine runs PAL from a source checkout. Switch it to the production build? Your files, people, chats, settings and models stay. [y/N] '
  _answer=""
  read -r _answer <"$_tty" || _answer=""
  case "$_answer" in
    y|Y|yes|Yes|YES) SWITCH=1 ;;
    *) say "Not switched: nothing was changed."; exit 0 ;;
  esac
}

# The box's own pal-update (its source checkout's) runs the switch; one from
# before the switch existed can't.
switch_runner() {  # tree — prints its pal-update
  _pu="$1/pal-update/bin/pal-update"
  if [ ! -f "$_pu" ] || ! grep -q 'switch-to-release' "$1/pal-update/pal_update/cli.py" 2>/dev/null; then
    die "This PAL's source checkout is from before the switch to the production build: update it (git pull, then make up), then run this again. Nothing was changed."
  fi
  printf '%s\n' "$_pu"
}

# switch_release DIR [--no-host-side] — the box's pal-update switches it to the
# release unpacked and checked in DIR, keeping everything; it goes back by
# itself if anything fails (its own lines say each step).
switch_release() {
  _pu="$(switch_runner "$OPT")"
  _rc=0
  as_root python3 -I "$_pu" switch-to-release --release-dir "$1" --channel "$CHANNEL" --updates-url "$URL" \
    --pubkey "$(cat "$WORK/pal-release.pub")" ${2:+"$2"} || _rc=$?
  case "$_rc" in
    0) ;;
    4) die "Not switched: the lines above say why. Nothing was changed." ;;
    1) die "It went back to the development build (the lines above say why). Nothing else was changed." ;;
    3) die "This machine already runs the production build." ;;
    *) die "The switch failed and going back to the development build didn't finish cleanly either: the lines above say where (sudo pal-update status)." ;;
  esac
}

# switch_linux — a source box to the production build: the release found,
# checked, downloaded and unpacked exactly as for an install, then switched to.
switch_linux() {
  the_key
  find_release
  download_bundle
  dest="$RELEASES/$VERSION"
  as_root mkdir -p "$RELEASES"
  unpack "$dest" root
  switch_release "$dest"
  updater
  say "PAL now runs the production build, PAL $VERSION. Your phones and Macs stay paired."
}

# The Mac's side, kept before a switch so a failed one puts it back: the copy
# its jobs run ($PAL_MAC_DIR/src; copied, not moved, since the VM mounts it),
# the com.pal.* launchd jobs (com.pal.host, PAL Host, on a Mac set up since
# 2026-12-06; one per server before) and PAL Host's services
# ($PAL_MAC_DIR/state/host/services). MAC_SAVED is where.
mac_save_host() {
  MAC_SAVED="$MAC_DIR/src-source-$(date -u +%Y%m%d-%H%M%S)"
  say "keeping this Mac's side of the development build in $MAC_SAVED (the way back)"
  mkdir -p "$MAC_SAVED/LaunchAgents" "$MAC_SAVED/LaunchDaemons"
  if [ -d "$MAC_DIR/src" ]; then cp -Rp "$MAC_DIR/src" "$MAC_SAVED/src"; fi
  for _f in "$HOME"/Library/LaunchAgents/com.pal.*.plist; do
    [ -f "$_f" ] && cp -p "$_f" "$MAC_SAVED/LaunchAgents/"
  done
  [ ! -f /Library/LaunchDaemons/com.pal.lan.plist ] || cp -p /Library/LaunchDaemons/com.pal.lan.plist "$MAC_SAVED/LaunchDaemons/"
  if [ -d "$MAC_DIR/state/host/services" ]; then cp -Rp "$MAC_DIR/state/host/services" "$MAC_SAVED/host-services"; fi
}

# Everything mac_save_host kept, put back: the copy, the jobs as they were
# (restarted on it), and no pal-update agent the switch added.
mac_restore_host() {
  [ -n "${MAC_SAVED:-}" ] && [ -d "$MAC_SAVED" ] || return 0
  say "putting this Mac's side of the development build back ($MAC_SAVED)"
  if [ -d "$MAC_SAVED/src" ]; then
    mkdir -p "$MAC_DIR/src"
    rsync -a --delete "$MAC_SAVED/src/" "$MAC_DIR/src/" 2>/dev/null || cp -Rp "$MAC_SAVED/src/." "$MAC_DIR/src/"
  fi
  # PAL Host's services as they were (it takes them up when it is started
  # again, below), or none when the Mac had no PAL Host.
  rm -rf "$MAC_DIR/state/host/services"
  if [ -d "$MAC_SAVED/host-services" ]; then
    mkdir -p "$MAC_DIR/state/host"
    cp -Rp "$MAC_SAVED/host-services" "$MAC_DIR/state/host/services"
  fi
  _uid="$(id -u)"
  for _f in "$MAC_SAVED"/LaunchAgents/*.plist; do
    [ -f "$_f" ] || continue
    _dest="$HOME/Library/LaunchAgents/${_f##*/}"
    if ! cmp -s "$_f" "$_dest"; then
      launchctl bootout "gui/$_uid/$(basename "$_f" .plist)" 2>/dev/null || true
      cp -p "$_f" "$_dest"
      launchctl bootstrap "gui/$_uid" "$_dest" 2>/dev/null || true
    fi
  done
  for _f in "$HOME"/Library/LaunchAgents/com.pal.*.plist; do
    [ -f "$_f" ] && [ ! -f "$MAC_SAVED/LaunchAgents/${_f##*/}" ] || continue
    launchctl bootout "gui/$_uid/$(basename "$_f" .plist)" 2>/dev/null || true
    rm -f "$_f"
  done
  if [ -f "$MAC_SAVED/LaunchDaemons/com.pal.lan.plist" ] \
     && ! cmp -s "$MAC_SAVED/LaunchDaemons/com.pal.lan.plist" /Library/LaunchDaemons/com.pal.lan.plist; then
    as_root launchctl bootout system/com.pal.lan 2>/dev/null || true
    as_root install -m 0644 "$MAC_SAVED/LaunchDaemons/com.pal.lan.plist" /Library/LaunchDaemons/com.pal.lan.plist
    as_root launchctl bootstrap system /Library/LaunchDaemons/com.pal.lan.plist 2>/dev/null || true
  fi
  for _f in "$MAC_SAVED"/LaunchAgents/*.plist; do
    [ -f "$_f" ] || continue
    launchctl kickstart -k "gui/$_uid/$(basename "$_f" .plist)" 2>/dev/null || true
  done
}

env_put() {  # file key value — replace the line, or add it; the file stays 0600
  as_root python3 -I - "$1" "$2" "$3" <<'PY'
import os, sys
path, key, value = sys.argv[1:]
lines = open(path, encoding="utf-8").read().splitlines() if os.path.exists(path) else []
out, done = [], False
for line in lines:
    if line.startswith(key + "="):
        if not done:
            out.append(f"{key}={value}")
            done = True
        continue
    out.append(line)
if not done:
    out.append(f"{key}={value}")
fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w", encoding="utf-8") as fh:
    fh.write("\n".join(out) + "\n")
os.chmod(path, 0o600)
PY
}

# The release's .env: the running one's carried over (it holds the box's
# secrets), and what the updater reads from it.
release_env() {  # dir profile
  dir="$1"
  current="$(readlink "$OPT" 2>/dev/null || true)"
  if [ ! -e "$dir/.env" ] && [ -n "$current" ] && [ "$current" != "$dir" ] && [ -f "$current/.env" ]; then
    as_root cp -p "$current/.env" "$dir/.env"
  elif [ -z "$current" ] && opt_only_env && [ -f "$OPT/.env" ]; then
    # What was recorded before there was a release to hold it (a Mac's VM:
    # its address on the network, host/vm-lan-address), newest wins.
    as_root cat "$OPT/.env" | while IFS= read -r _line; do
      case "$_line" in
        [A-Za-z_]*=*) env_put "$dir/.env" "${_line%%=*}" "${_line#*=}" ;;
      esac
    done
  fi
  env_put "$dir/.env" PAL_UPDATE_MODE release
  env_put "$dir/.env" PAL_CHANNEL "$CHANNEL"
  [ "$URL" = "$PAL_UPDATE_BUILTIN_URL" ] || env_put "$dir/.env" PAL_UPDATES_URL "$URL"
  [ "$2" = evo-x2 ] || env_put "$dir/.env" PAL_HARDWARE "$2"
}

# A box nobody has signed up on yet (no account in the cell registry), or one
# whose first install stopped at its pairing stage: it gets the two stages.
# Any other box (installed before, updated by pal-update) is whole already,
# and so is one whose registry can't be read: the install it always had.
# (up.sh decides again, and starts everything on a box that has accounts.)
new_box() {
  if [ -f "$STAGE_MARKER" ] && grep -q '"stage": *"pairing"' "$STAGE_MARKER" 2>/dev/null; then return 0; fi
  [ -e "$REGISTRY" ] || return 0
  [ -r "$REGISTRY" ] || return 1
  py -c 'import json, sys
sys.exit(1 if json.load(open(sys.argv[1])).get("users") else 0)' "$REGISTRY" 2>/dev/null
}

assemble() {  # dir [stage] [profile]
  [ -x "$1/scripts/box/assemble.sh" ] || die "the bundle has no scripts/box/assemble.sh"
  if [ "${2:-}" = pairing ]; then
    say "assembling what pairing needs from its public sources (the app brings in the rest)"
    set -- "$1" --stage pairing --profile "${3:-$PROFILE}"
  else
    say "assembling PAL's images from their public sources (the first time takes a while)"
    set -- "$1"
  fi
  _dir="$1"; shift
  ( cd "$_dir" && as_root env PAL_RELEASE_DIR="$_dir" ./scripts/box/assemble.sh "$@" ) \
    || die "assembling stopped (the lines above say why). Nothing that runs was changed: run this again later."
}

link_release() {  # dir — /opt/pal at it, in one rename
  [ "$(readlink "$OPT" 2>/dev/null || true)" = "$1" ] && return 0
  # A new link renamed over the old one (os.replace): never a moment with no
  # /opt/pal, and never the new link moved INTO the folder the old one names.
  # A folder with only an .env in it (release_env carried it over) goes
  # first: nothing runs from it. One with anything else in it stays.
  as_root python3 -I -c 'import os, sys
t, link = sys.argv[1], sys.argv[2]
if os.path.isdir(link) and not os.path.islink(link):
    names = os.listdir(link)
    if set(names) - {".env", ".env.tmp"}:
        sys.exit(f"{link} is a folder with PAL in it, not a link: not replaced")
    for n in names:
        os.unlink(os.path.join(link, n))
    os.rmdir(link)
if os.path.lexists(link + ".next"):
    os.unlink(link + ".next")
os.symlink(t, link + ".next")
os.replace(link + ".next", link)' "$1" "$OPT" \
    || die "couldn't point $OPT at $1 (the line above says why)"
  say "$OPT -> $1"
}

write_release() {  # dir manifest profile
  as_root python3 -I - "$1" "$2" "$CHANNEL" "$3" <<'PY'
import json, os, sys, time
d, manifest, channel, profile = sys.argv[1:]
m = json.load(open(manifest, encoding="utf-8"))
box = m.get("box") or {}
# The box bundle's own release (box.version), else the manifest's.
rec = {"version": box.get("version") or m["version"],
       "build": int((box.get("build") if box.get("build") is not None else m.get("build")) or 0),
       "git_rev": box.get("git_rev") or m.get("git_rev") or "unknown",
       "channel": channel, "edition": m.get("edition") or "free", "profile": profile,
       "installed_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
       "min_app": box.get("min_app") or {"android": "0.0.0", "mac": "0.0.0", "ios": "0.0.0"},
       "data_epoch": int(m.get("data_epoch") or 0), "opencode": box.get("opencode") or ""}
tmp = os.path.join(d, ".RELEASE.json.tmp")
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(rec, fh, indent=2, sort_keys=True)
    fh.write("\n")
os.chmod(tmp, 0o644)
os.replace(tmp, os.path.join(d, "RELEASE.json"))
PY
  notes="$1/release/notes/$VERSION.md"
  if [ -f "$notes" ]; then
    as_root mkdir -p "$NOTES_DIR"
    as_root install -m 0644 "$notes" "$NOTES_DIR/$VERSION.md"
  fi
}

up_release() {  # profile [stage]
  _stage="${2:-}"
  if [ "$1" = evo-x2 ]; then set -- --release; else set -- --release --hardware "$1"; fi
  [ -z "$_stage" ] || set -- "$@" --stage "$_stage"
  say "starting PAL (scripts/up.sh $*)"
  as_root env PAL_UNTESTED="${UNTESTED:-}" PAL_DIFFERENCES="${DIFFS:-}" \
    ${PAL_FIRST_ADMIN:+PAL_FIRST_ADMIN="$PAL_FIRST_ADMIN"} \
    ${PAL_FIRST_ADMIN_NAME:+PAL_FIRST_ADMIN_NAME="$PAL_FIRST_ADMIN_NAME"} "$OPT/scripts/up.sh" "$@" \
    || die "PAL didn't start (the [up] lines above say where). Fix that, then run this again; it carries on."
}

updater() {
  if [ -f "$OPT/pal-update/systemd/pal-update.service" ]; then
    # install-host.sh (run by up.sh) installs the unit on a release box; this
    # makes sure, and starts it.
    as_root install -m 644 "$OPT/pal-update/systemd/pal-update.service" /etc/systemd/system/pal-update.service
    as_root ln -sf "$OPT/pal-update/bin/pal-update" /usr/local/bin/pal-update
    as_root systemctl daemon-reload
    as_root systemctl enable pal-update >/dev/null 2>&1 || true
    as_root systemctl start pal-update || say "WARNING: pal-update didn't start (journalctl -u pal-update)"
    say "pal-update installed: PAL updates itself overnight (sudo pal-update status)"
  else
    say "WARNING: this release has no pal-update; it won't update itself"
  fi
  as_root mkdir -p /var/lib/pal/update
  # Inside a Mac's VM the licence was accepted on the Mac (by the installer
  # in Terminal, or in the PAL app): its time and who come in the environment.
  if [ -z "${EULA_AT:-}" ] && [ -n "${PAL_EULA_ACCEPTED_AT:-}" ]; then EULA_AT="$(eula_time)"; fi
  case "${PAL_EULA_BY:-}" in app) by=app ;; *) by=installer ;; esac
  printf '{"eula": {"version": "%s", "accepted_at": "%s", "by": "%s"}, "channel": "%s", "version": "%s"}\n' \
    "$PAL_EULA_VERSION" "${EULA_AT:-}" "${EULA_BY:-$by}" "$CHANNEL" "$VERSION" | as_root tee /var/lib/pal/update/install.json >/dev/null
}

# --- the pairing code ------------------------------------------------------------
# What Setup's "pair a phone" shows (pal-api onboarding_core.pair_code): the
# pal://pair link the QR carries, with a six-digit code beside it to compare.
# The app's own scanner reads that link (pal_app/lib/setup/pair_link.dart), and
# an Android phone's camera opens the app with it. Where to get the app
# ($APP_PAGE, trypal.ai/install) is a line of its own: the install page says to
# scan the QR in the app.
pairing() {  # box_url lan_host user [stage]
  status=""
  i=0
  while [ "$i" -lt 30 ]; do
    status="$(curl -fsS --max-time 3 "$1/api/discovery/status" 2>/dev/null || true)"
    [ -n "$status" ] && break
    i=$((i + 1)); sleep 2
  done
  link="$(py - "$2" "$status" <<'PY' 2>/dev/null || true
import json, sys
from urllib.parse import quote, urlencode
host = sys.argv[1]
try:
    s = json.loads(sys.argv[2] or "{}")
except ValueError:
    s = {}
params = {"host": host}
if s.get("nasId"):
    params["id"] = s["nasId"]
params["name"] = s.get("name") or "PAL"
print("pal://pair?" + urlencode(params, quote_via=quote))
PY
)"
  [ -n "$link" ] || link="pal://pair?host=$2"
  # The first line only: macOS's od ends with a blank one, which made twelve digits.
  code="$(od -An -N4 -tu4 /dev/urandom | tr -d ' ' | awk 'NF {printf "%06d", $1 % 1000000; exit}')"
  echo
  echo "──────────────────────────────────────────────────────────────────────"
  if [ "${4:-}" = pairing ]; then
    echo "  PAL is ready to pair. Get the PAL app on your phone or Mac and connect"
    echo "  it. The app suggests the setup for this machine (you can change it) and"
    echo "  brings in the rest of PAL as each step needs it. You can close this window."
  else
    echo "  PAL is installed. Open the PAL app on your phone or Mac."
  fi
  echo
  if have qrencode; then
    qrencode -t ANSIUTF8 -m 1 "$link" 2>/dev/null | sed 's/^/  /' || true
    echo "  Scan it in the PAL app."
    echo
  fi
  echo "  Get the app   ${APP_PAGE}"
  echo "  Pairing code  ${code%???} ${code#???}   (check the app shows the same)"
  echo "  Or open       $link"
  echo "  Sign in as    $3, with that account's password"
  echo "  Updates       overnight, 03:00–05:00 (sudo pal-update status)"
  echo "──────────────────────────────────────────────────────────────────────"
  # The same, as one line the Mac app reads.
  if [ -n "$APP" ]; then
    printf 'PAL-PAIRING %s\n' "$(py -c 'import json, sys
print(json.dumps(dict(zip(("link", "code", "host", "user", "box_url"), sys.argv[1:])), separators=(",", ":")))' \
      "$link" "$code" "$2" "$3" "$1")"
  fi
}

first_admin() { printf '%s' "${PAL_FIRST_ADMIN:-${SUDO_USER:-$(id -un)}}"; }

install_linux() {
  if [ -n "$SWITCH" ]; then
    prereqs_linux
    switch_linux
    return 0
  fi
  not_source_box
  progress prepare "Getting this computer ready"
  prereqs_linux
  progress release "Finding the newest PAL"
  the_key
  find_release
  progress download "Downloading PAL $VERSION ($(( ${BUNDLE_SIZE:-0} / 1048576 )) MB)"
  download_bundle
  dest="$RELEASES/$VERSION"
  as_root mkdir -p "$RELEASES"
  progress unpack "Unpacking PAL $VERSION"
  unpack "$dest" root
  release_catalogue "$dest" root
  say_setup "$dest" "$(PAL_RELEASE_ROOT="$dest" py "$dest/hardware/platforms.py" machine "$PROFILE" 2>/dev/null || echo nas)"
  release_env "$dest" "$PROFILE"
  # A new box: only what pairing needs now; the app brings in the rest, one
  # part at a time (docs/install-process-plan.md).
  stage=""
  if new_box; then stage=pairing; fi
  progress assemble "Building PAL's services"
  assemble "$dest" "$stage" "$PROFILE"
  link_release "$dest"
  write_release "$dest" "$dest/release/manifest.json" "$PROFILE"
  progress start "Starting PAL"
  up_release "$PROFILE" "$stage"
  progress updater "Setting up PAL's overnight updates"
  updater
  lan="$(sed -n 's/^NAS_LAN_IP=//p' "$OPT/.env" 2>/dev/null | tail -n1)"
  [ -n "$lan" ] || lan="$(hostname -I 2>/dev/null | awk '{print $1}')"
  pairing http://127.0.0.1:3000 "${lan:-$(hostname)}" "$(first_admin)" "$stage"
  progress done "PAL is ready to pair"
}

# --- debug: from this checkout ---------------------------------------------------
# The same stages from the code in this checkout: scripts/up.sh copies it to
# /opt/pal and starts the pairing entries (a new box) or everything (one that
# runs PAL already). The app then brings in the rest as on a release box.
install_linux_debug() {
  [ -n "$ROOT" ] || die "--debug runs from a checkout (./pal run); this copy of the installer is not in one"
  stage=""
  if new_box; then stage=pairing; fi
  say "running PAL from this checkout ($ROOT) as $PROFILE${stage:+: its pairing stage}"
  as_root env PAL_UNTESTED="${UNTESTED:-}" PAL_DIFFERENCES="${DIFFS:-}" \
    ${PAL_FIRST_ADMIN:+PAL_FIRST_ADMIN="$PAL_FIRST_ADMIN"} \
    ${PAL_FIRST_ADMIN_NAME:+PAL_FIRST_ADMIN_NAME="$PAL_FIRST_ADMIN_NAME"} \
    "$ROOT/scripts/up.sh" --hardware "$PROFILE" ${stage:+--stage "$stage"} \
    || die "PAL didn't start (the [up] lines above say where). Fix that, then run this again; it carries on."
  if [ -n "$stage" ]; then
    lan="$(sed -n 's/^NAS_LAN_IP=//p' "$OPT/.env" 2>/dev/null | tail -n1)"
    [ -n "$lan" ] || lan="$(hostname -I 2>/dev/null | awk '{print $1}')"
    pairing http://127.0.0.1:3000 "${lan:-$(hostname)}" "$(first_admin)" pairing
  fi
}

# The Mac's facts and how it was matched, where the VM's bootstrap reads them
# (setup/host/detect.json, the folder they share): the setup it suggests is
# for the Mac's memory, not the VM's.
write_mac_detect() {  # mac dir
  mkdir -p "$1/state/setup-host"
  detect_json > "$1/state/setup-host/detect.json.tmp" && mv -f "$1/state/setup-host/detect.json.tmp" "$1/state/setup-host/detect.json"
  printf '%s\n' "$PROFILE" > "$1/state/profile"
}

new_mac() {  # mac dir — this Mac is not whole yet: its pairing stage (again)
  # Whole: the VM said so in the folder they share (scripts/lib/deps.sh), or a
  # Mac installed before this (a setup and no profile recorded by pal run).
  [ -e "$1/state/setup-host/whole.json" ] && return 1
  [ -e "$1/models/setup.json" ] && [ ! -e "$1/state/profile" ] && return 1
  return 0
}

install_mac_debug() {
  [ -n "$ROOT" ] || die "--debug runs from a checkout (./pal run); this copy of the installer is not in one"
  [ "$(id -u)" -ne 0 ] || die "run this as yourself (an administrator of this Mac), not as root"
  MAC_DIR="${PAL_MAC_DIR:-/Users/Shared/PAL}"
  case "$MAC_DIR" in *" "*) die "PAL_MAC_DIR must not contain spaces: $MAC_DIR" ;; esac
  host_script "$ROOT" "$PROFILE"
  stage=""
  if new_mac "$MAC_DIR"; then stage=pairing; fi
  progress prepare "Getting this Mac ready"
  mkdir -p "$MAC_DIR/state" 2>/dev/null \
    || mac_admin "making PAL's folder, $MAC_DIR" "install -d -m 0775 -o $(id -u) $(shq "$MAC_DIR/state")" \
    || die "couldn't make $MAC_DIR/state, and no administrator said yes to making it"
  write_mac_detect "$MAC_DIR"
  say "running PAL on this Mac from this checkout ($ROOT) as $PROFILE${stage:+: its pairing stage}"
  tty=/dev/null
  [ -n "$APP" ] || { ( : </dev/tty ) 2>/dev/null && tty=/dev/tty; } || true
  host_rc=0
  env PAL_MAC_DIR="$MAC_DIR" PAL_UNTESTED="${UNTESTED:-}" PAL_DIFFERENCES="${DIFFS:-}" \
    PAL_EULA_ACCEPTED_AT="${EULA_AT:-}" PAL_EULA_BY="${EULA_BY:-installer}" \
    ${APP:+"PAL_PROGRESS_STEPS=$APP_STEPS"} \
    "$host_install" ${stage:+--stage "$stage"} ${APP:+--app} <"$tty" || host_rc=$?
  [ "$host_rc" -eq 0 ] || host_stopped "$host_rc"
  if [ -n "$stage" ]; then
    lan="$("$MAC_DIR/src/$HOST_REL/pal-address" --print "${PAL_VM_NETWORK:-forward}" "${PAL_VM_NAME:-pal}" 2>/dev/null || true)"
    port="$(sed -n 's/^PAL_HOST_PORT_BOX=//p' "$ROOT/${HOST_REL%/*}/hardware.env" | tail -n1)"
    pairing "http://127.0.0.1:${port:-13000}" "${lan:-$(ipconfig getifaddr en0 2>/dev/null || hostname)}" \
      "${PAL_VM_USER:-$(id -un | tr 'A-Z' 'a-z')}" pairing
  fi
  progress done "PAL is ready to pair"
  # The app on this Mac (its `client` entry): built from this checkout and
  # opened, unless the app itself started this run.
  if [ -z "$APP" ] && [ -x "$ROOT/pal-desktop/run.sh" ]; then
    say "building and opening PAL Desktop Debug (pal-desktop/run.sh --client-only)"
    "$ROOT/pal-desktop/run.sh" --client-only || say "WARNING: the app didn't build (above); open it later with ./pal-desktop/run.sh --client-only"
  fi
}

# --- the Mac mini ------------------------------------------------------------------
# Apple's command line tools, unattended, the way Homebrew's installer fetched
# them: the one thing not pinned (Apple offers only the current tools for each
# macOS, and signs them).
mac_command_line_tools() {
  if xcode-select -p >/dev/null 2>&1 && /usr/bin/xcrun --find make >/dev/null 2>&1; then return 0; fi
  say "installing Apple's command line tools (from Apple's software update; an administrator's password once)"
  # The flag that makes software update offer them: anyone may make it, and
  # listing them needs no password, so the one ask is for the install itself.
  local flag=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress label
  touch "$flag" 2>/dev/null || true
  label="$(softwareupdate -l 2>/dev/null | grep -B 1 -E 'Command Line Tools' \
    | awk -F'*' '/^ *\*/ {print $2}' | sed -e 's/^ *Label: //' -e 's/^ *//' | sort -V | tail -n1)"
  if [ -z "$label" ]; then
    rm -f "$flag" 2>/dev/null || true
    die "Apple's software update offers no command line tools right now: run xcode-select --install, then this again."
  fi
  mac_admin "installing Apple's command line tools (a compiler, make and git) from Apple's software update" \
    "softwareupdate -i $(shq "$label"); rc=\$?; rm -f $(shq "$flag"); [ \"\$rc\" -eq 0 ] && xcode-select --switch /Library/Developer/CommandLineTools" \
    || { rm -f "$flag" 2>/dev/null || true; die "Apple's command line tools did not install ($label)"; }
}

# zstd, to unpack the bundle: the pinned source release (ZSTD_PIN), checked by
# sha256, built once into $MAC_DIR/opt and linked into $MAC_DIR/bin. One this
# Mac already has is used as it is.
mac_zstd() {
  have zstd && return 0
  local ver url sha file dir src
  set -- $ZSTD_PIN
  ver="$1" url="$2" sha="$3"
  dir="$MAC_DIR/opt/zstd-$ver"
  if [ ! -x "$dir/zstd" ]; then
    mkdir -p "$MAC_DIR/opt/dl"
    file="$MAC_DIR/opt/dl/${url##*/}"
    if ! { [ -f "$file" ] && [ "$(shasum -a 256 "$file" | cut -d' ' -f1)" = "$sha" ]; }; then
      say "downloading zstd $ver ($url)"
      curl -fL --retry 5 --retry-delay 5 -o "$file.part" "$url" || die "couldn't download zstd ($url)"
      [ "$(shasum -a 256 "$file.part" | cut -d' ' -f1)" = "$sha" ] \
        || { rm -f "$file.part"; die "zstd from $url is not the pinned file (its sha256 differs)"; }
      mv -f "$file.part" "$file"
    fi
    src="$MAC_DIR/opt/src/zstd-$ver"
    rm -rf "$src"
    mkdir -p "$src"
    tar -xzf "$file" -C "$src" --strip-components 1
    make -C "$src/programs" -j "$(sysctl -n hw.ncpu)" zstd >/dev/null 2>&1 || die "zstd $ver did not build"
    mkdir -p "$dir"
    install -m 0755 "$src/programs/zstd" "$dir/zstd"
    rm -rf "$src"
  fi
  mkdir -p "$MAC_DIR/bin"
  ln -sfn "$dir/zstd" "$MAC_DIR/bin/zstd"
  PATH="$MAC_DIR/bin:$PATH"
  export PATH
}

install_mac() {
  [ "$(id -u)" -ne 0 ] || die "run this as yourself (an administrator of this Mac), not as root"
  MAC_DIR="${PAL_MAC_DIR:-/Users/Shared/PAL}"
  case "$MAC_DIR" in *" "*) die "PAL_MAC_DIR must not contain spaces: $MAC_DIR" ;; esac
  progress prepare "Getting this Mac ready"
  # Apple's command line tools (python3, and a compiler for zstd), from Apple's
  # own software update; then zstd, pinned. No Homebrew: it installed whatever
  # was current that day. (The QR is printed when qrencode is already here.)
  mac_command_line_tools
  mac_zstd
  python3 -c '' 2>/dev/null || die "python3 doesn't run on this Mac yet: install Apple's command line tools (xcode-select --install), then run this again."
  if [ -n "$APP" ]; then
    # The licence the app showed, accepted there: kept beside the install's state.
    mkdir -p "$MAC_DIR/state"
    printf '{"version": "%s", "url": "%s", "accepted_at": "%s", "by": "app"}\n' \
      "$(json_str "$PAL_EULA_VERSION")" "$(json_str "$PAL_EULA_URL")" "$EULA_AT" > "$MAC_DIR/state/eula.json"
  fi
  progress release "Finding the newest PAL"
  the_key
  find_release
  progress download "Downloading PAL $VERSION ($(( ${BUNDLE_SIZE:-0} / 1048576 )) MB)"
  download_bundle
  dest="$MAC_DIR/releases/$VERSION"
  mkdir -p "$MAC_DIR/releases"
  progress unpack "Unpacking PAL $VERSION"
  unpack "$dest"
  in_vm_installer "$dest"
  release_catalogue "$dest"
  host_script "$dest" "$PROFILE"
  # A new Mac: its pairing stage only (the app brings in the rest, models
  # included); a Mac that runs PAL already: everything, as ever.
  mac_stage=""
  if [ -z "$SWITCH" ] && new_mac "$MAC_DIR"; then mac_stage=pairing; fi
  write_mac_detect "$MAC_DIR"
  say "setting up this Mac and its VM ($host_install${mac_stage:+ --stage pairing})"
  # Its own steps' PAL-PROGRESS lines come from it (tools … deploy), numbered
  # in this run's list.
  tty=/dev/null
  [ -n "$APP" ] || { ( : </dev/tty ) 2>/dev/null && tty=/dev/tty; } || true
  # A switch from source: the Mac's side kept first, and put back if this stops
  # (the VM's own switch goes back by itself).
  [ -z "$SWITCH" ] || mac_save_host
  host_rc=0
  env PAL_RELEASE_VERSION="$VERSION" PAL_CHANNEL="$CHANNEL" PAL_UPDATES_URL="$URL" \
    PAL_RELEASE_PUBKEY="${PAL_RELEASE_PUBKEY:-$PAL_RELEASE_PUBKEY_BUILTIN}" PAL_MAC_DIR="$MAC_DIR" \
    PAL_EULA_ACCEPTED_AT="${EULA_AT:-}" PAL_EULA_BY="${EULA_BY:-installer}" \
    ${APP:+"PAL_PROGRESS_STEPS=$APP_STEPS"} ${SWITCH:+PAL_SWITCH_FROM_SOURCE=1} \
    "$host_install" ${mac_stage:+--stage "$mac_stage"} ${APP:+--app} <"$tty" || host_rc=$?
  if [ "$host_rc" -ne 0 ]; then
    if [ -n "$SWITCH" ]; then
      mac_restore_host
      die "It went back to the development build (the lines above say why). The Mac's side is as it was."
    fi
    host_stopped "$host_rc"
  fi
  progress updater "Setting up PAL's overnight updates"
  # pal-update's Mac agent, on macOS's own Python: the release's source copy
  # (host/macos/pal-update; its pal-update/ is the box's, compiled for the VM).
  _agent="$dest/host/macos/pal-update/bin/pal-update"
  if [ -f "$_agent" ]; then
    /usr/bin/python3 -I "$_agent" mac-install --from "$dest" --vm "${PAL_VM_NAME:-pal}" \
      --mac-dir "$MAC_DIR" || say "WARNING: pal-update's Mac agent didn't install; the Mac's side won't update itself"
  else
    say "WARNING: PAL $VERSION has no Mac agent for pal-update (host/macos/pal-update); the Mac's side won't update itself"
  fi
  if [ -n "$SWITCH" ]; then
    say "PAL now runs the production build, PAL $VERSION. Your phones and Macs stay paired."
    say "The development build's Mac side is kept in $MAC_SAVED (the VM keeps its own in /opt/pal-source-<stamp>)."
    progress done "PAL is ready"
    return 0
  fi
  lan="$("$MAC_DIR/src/$HOST_REL/pal-address" --print "${PAL_VM_NETWORK:-forward}" "${PAL_VM_NAME:-pal}" 2>/dev/null || true)"
  port="$(sed -n 's/^PAL_HOST_PORT_BOX=//p' "$dest/${HOST_REL%/*}/hardware.env" | tail -n1)"
  pairing "http://127.0.0.1:${port:-13000}" "${lan:-$(ipconfig getifaddr en0 2>/dev/null || hostname)}" \
    "${PAL_VM_USER:-$(id -un | tr 'A-Z' 'a-z')}" "$mac_stage"
  progress done "PAL is ready"
}

# What the Mac's install.sh runs inside the VM (--in-vm): the release's own
# release/install.sh. A bundle built before it carried one (0.9.4 and
# earlier) gets this installer's copy, which the app runs from its file. So
# does one without its dependency list (release/dependencies.json, 0.9.5 and
# earlier): its own installer can't give the VM's copy of the release one, and
# a VM that unpacked it before keeps that copy.
in_vm_installer() {  # release dir
  [ -f "$1/release/install.sh" ] && [ -f "$1/release/dependencies.json" ] && return 0
  if [ -f "$0" ] && grep -q '^install_in_vm() {' "$0" 2>/dev/null; then
    mkdir -p "$1/release"
    if [ -f "$1/release/install.sh" ]; then
      say "PAL $VERSION's installer for its VM can't give it a dependency list: it gets this one"
    else
      say "PAL $VERSION has no installer for its VM: it gets this one"
    fi
    cp "$0" "$1/release/install.sh"
    return 0
  fi
  [ -f "$1/release/install.sh" ] && return 0
  die "PAL $VERSION has no installer for its VM (release/install.sh), and this one can't give it its own: download install.sh and run it as a file (sh install.sh), not through a pipe."
}

# The catalogue hardware/platforms.py reads (release/dependencies.json), which
# scripts/box/assemble.sh asks what a stage needs. A bundle built without it
# (0.9.5 and earlier) gets this installer's copy (write_catalogue, below).
release_catalogue() {  # release dir [root]
  [ -f "$1/release/dependencies.json" ] && return 0
  ${2:+as_root} mkdir -p "$1/release"
  write_catalogue | ${2:+as_root} tee "$1/release/dependencies.json" >/dev/null
  say "PAL $VERSION has no dependency list (release/dependencies.json): it gets this installer's"
}

# The Mac's install.sh stopped. From the app, its install-result.json already
# says at which step and why, and its exit code (3: the download was paused)
# is this run's too.
host_stopped() {  # its exit code
  if [ -n "$APP" ]; then
    HOST_RESULT=1
    exit "$1"
  fi
  die "setting up the Mac stopped (the lines above say where). Run this again; it carries on."
}

# Inside the Mac's VM, run by hardware/macos/host/install.sh (as root,
# through limactl shell): the release the Mac unpacked and checked, seen
# here at FROM (its read-only mount), installed like a box's.
install_in_vm() {
  [ "$(id -u)" -eq 0 ] || die "--in-vm runs as root"
  [ -f "$FROM/release/manifest.json" ] || die "--from $FROM holds no release (release/manifest.json)"
  if [ -n "$SWITCH" ] && source_box; then
    # The switch's runner must be here before anything is copied.
    switch_runner "$OPT" >/dev/null
  else
    not_source_box
  fi
  MANIFEST="$FROM/release/manifest.json"
  if [ -n "${PAL_RELEASE_PUBKEY:-$PAL_RELEASE_PUBKEY_BUILTIN}" ]; then
    the_key
    verify "$MANIFEST"
  fi
  VERSION="$(jget "$MANIFEST" box.version)"
  [ -n "$VERSION" ] || VERSION="$(jget "$MANIFEST" version)"
  case "$VERSION" in ""|*[!0-9A-Za-z.+-]*) die "odd version: $VERSION" ;; esac
  BUNDLE_SHA="$(cat "$FROM/.pal-unpacked" 2>/dev/null || echo copied)"
  dest="$RELEASES/$VERSION"
  mkdir -p "$RELEASES"
  if [ "$(cat "$dest/.pal-unpacked" 2>/dev/null || true)" != "$BUNDLE_SHA" ] || [ "$BUNDLE_SHA" = copied ]; then
    rm -rf "$dest.partial"
    mkdir -p "$dest.partial"
    # The Mac's copy, without what is the Mac's own (install.sh's REVISION) or a box's (.env).
    (cd "$FROM" && tar -cf - --exclude ./.env .) | tar -x -C "$dest.partial" --no-same-owner
    printf '%s\n' "$BUNDLE_SHA" > "$dest.partial/.pal-unpacked"
    [ "$(readlink "$OPT" 2>/dev/null || true)" = "$dest" ] && [ -f "$dest/.env" ] && cp -p "$dest/.env" "$dest.partial/.env"
    rm -rf "$dest"
    mv "$dest.partial" "$dest"
  fi
  if [ -n "$SWITCH" ] && source_box; then
    # The Mac's install.sh does the Mac's side itself (and puts it back on a stop).
    [ -n "${PAL_RELEASE_PUBKEY:-$PAL_RELEASE_PUBKEY_BUILTIN}" ] || die "no release key to check the release with"
    switch_release "$dest" --no-host-side
    updater
    return 0
  fi
  vm_profile="$(canon_profile "${PAL_HARDWARE:-macos}")"
  release_env "$dest" "$vm_profile"
  # A copy made before the Mac gave the release its dependency list has none.
  release_catalogue "$dest"
  assemble "$dest" "$STAGE_ARG" "$vm_profile"
  link_release "$dest"
  write_release "$dest" "$MANIFEST" "$vm_profile"
  up_release "$vm_profile" "$STAGE_ARG"
  updater
}

# --- the plan, for --dry-run -----------------------------------------------------
plan() {
  say "dry run: nothing is changed or fetched"
  say "this machine: $PROFILE ($ARCH), $(gib "$F_MEM") GB of memory, $MODE${UNTESTED:+, untested}"
  n=0
  step() { n=$((n + 1)); say "  $n. $*"; }
  if [ "$MODE" = debug ]; then
    :   # this checkout: no licence to accept
  elif [ -n "$APP" ]; then
    step "the licence ($PAL_EULA_URL): accepted in the PAL app, recorded in ${PAL_MAC_DIR:-/Users/Shared/PAL}/state/eula.json"
  else
    step "show the licence ($PAL_EULA_URL) and ask for yes"
  fi
  if [ -n "$SWITCH" ] || { [ "$PROFILE" = evo-x2 ] && source_box; }; then
    step "this machine runs PAL from a source checkout: ask, or with --switch-from-source go straight on, to switch it to the production build"
    step "fetch $URL/channels/$CHANNEL.json and its manifest; check both with PAL's release key; download and check the $ARCH bundle; unpack it to $RELEASES/<version>/"
    step "the box's own pal-update switches to it, keeping everything: the version check, assemble.sh, a snapshot, $OPT set aside as $OPT-source-<stamp>, $OPT linked to the release, the .env carried over, RELEASE.json, up.sh --release and the health checks; back to the development build by itself if anything fails"
    return 0
  fi
  if [ "$MODE" = debug ]; then
    if [ "$F_OS" = darwin ]; then
      step "run this checkout's $(host_installer "$PROFILE")$(new_mac "${PAL_MAC_DIR:-/Users/Shared/PAL}" && printf ' --stage pairing'): this Mac's pairing parts, the VM, and PAL in it from this checkout"
      step "build and open PAL Desktop Debug (pal-desktop/run.sh --client-only)"
    else
      step "run this checkout's scripts/up.sh --hardware $PROFILE$(new_box && printf ' --stage pairing')"
    fi
    step "print the pairing code and QR; the app suggests the setup and brings in the rest, one part at a time"
    return 0
  fi
  case "$F_OS" in
    linux)
      step "install what is missing (rsync, openssl, acl, nftables, python3, curl, zstd, qrencode) and Docker from Docker's apt repository (its key by fingerprint, pinned versions)"
      step "fetch $URL/channels/$CHANNEL.json and its manifest; check both with PAL's release key"
      step "download the $ARCH bundle and check its sha256 against the manifest"
      step "unpack it to $RELEASES/<version>/"
      step "say the setup the PAL app will recommend for this memory (its hardware/setups.json)"
      if new_box; then
        step "run its scripts/box/assemble.sh --stage pairing: only what the app needs to find this box and sign in"
      else
        step "run its scripts/box/assemble.sh"
      fi
      step "link $OPT to it and write $OPT/RELEASE.json"
      if new_box; then
        step "run $OPT/scripts/up.sh --release --stage pairing (bootstrap and the gateway)"
      else
        step "run $OPT/scripts/up.sh --release"
      fi
      step "install and start pal-update$(new_box && printf ', which downloads the rest of PAL straight away and starts it once the app has chosen the setup')"
      step "print the pairing code and QR, and where to get the PAL app" ;;
    darwin)
      step "install Apple's command line tools if there are none, then zstd (pinned, built from its source release)"
      step "fetch $URL/channels/$CHANNEL.json and its manifest; check both with PAL's release key"
      step "download the $ARCH bundle and check its sha256 against the manifest"
      step "unpack it to ${PAL_MAC_DIR:-/Users/Shared/PAL}/releases/<version>/"
      if new_mac "${PAL_MAC_DIR:-/Users/Shared/PAL}"; then
        step "run its $(host_installer "$PROFILE") --stage pairing: this Mac's pairing parts, the Lima VM, and this release's pairing stage inside it (--in-vm --stage pairing); the app brings in the rest, models included"
      else
        step "run its $(host_installer "$PROFILE"): the Mac's tools, models and servers, the Lima VM, and this release installed inside the VM (--in-vm)"
      fi
      step "install pal-update's Mac agent (launchd)"
      step "print the pairing code and QR, and 'Open the PAL app'" ;;
  esac
}

# --- the embedded minisign verifier (release/lib/minisign_verify.py, verbatim) ---
write_verifier() {
  cat > "$1" <<'PAL_MINISIGN_VERIFY_PY'
#!/usr/bin/env python3
"""Verify minisign signatures with nothing but Python's standard library.

What signs PAL's releases (docs/shipping-plan.md §3.4, docs/shipping-interfaces.md
§4): the channel pointers and the manifest are signed with minisign (Ed25519),
and a box checks them before it trusts a byte. A fresh host has only `python3`,
so this has no dependencies: Ed25519 is done here in plain integers (RFC 8032),
SHA-512 and BLAKE2b come from hashlib. It is slow next to libsodium (tens of
milliseconds a signature), which is fine for the few files a release has.

Both signature algorithms minisign writes:

  * `Ed` — the legacy one: the signature is over the file itself.
  * `ED` — prehashed (minisign's default since 0.9): over BLAKE2b-512 of the file.

and the trusted comment's global signature, over the file's signature followed
by the trusted comment, so the comment (minisign puts a timestamp and the file
name there) can't be swapped either. The key id in the signature must be the
public key's.

As a module:

    import minisign_verify as mv
    key = mv.load_public_key(open("pal-release.pub").read())
    comment = mv.verify(key, data, open("manifest.json.minisig").read())   # raises mv.VerifyError

As a command, with minisign's own flags:

    python3 minisign_verify.py -p pal-release.pub -m manifest.json [-x manifest.json.minisig]
    python3 minisign_verify.py -P RWQ… -m manifest.json

exit 0 when the signature and the comment's signature both check, 1 when not
(the reason on stderr), 2 for a usage error.
"""
from __future__ import annotations

import base64
import binascii
import hashlib
import sys
from dataclasses import dataclass

__all__ = ["PublicKey", "Signature", "VerifyError", "load_public_key", "parse_signature",
           "verify", "verify_file", "ed25519_verify", "main"]

# ----------------------------------------------------------------- Ed25519
# RFC 8032 §5.1, points in extended coordinates (X, Y, Z, T) with x = X/Z,
# y = Y/Z and x*y = T/Z. Verification only needs public data, so nothing
# here has to run in constant time.
_P = 2 ** 255 - 19
_L = 2 ** 252 + 27742317777372353535851937790883648493
_D = -121665 * pow(121666, _P - 2, _P) % _P
_SQRT_M1 = pow(2, (_P - 1) // 4, _P)


def _inv(x: int) -> int:
    return pow(x, _P - 2, _P)


def _recover_x(y: int, sign: int) -> int | None:
    if y >= _P:
        return None
    x2 = (y * y - 1) * _inv(_D * y * y + 1) % _P
    if x2 == 0:
        return None if sign else 0
    x = pow(x2, (_P + 3) // 8, _P)
    if (x * x - x2) % _P:
        x = x * _SQRT_M1 % _P
    if (x * x - x2) % _P:
        return None
    if (x & 1) != sign:
        x = _P - x
    return x


def _add(a: tuple, b: tuple) -> tuple:
    x1, y1, z1, t1 = a
    x2, y2, z2, t2 = b
    pa = (y1 - x1) * (y2 - x2) % _P
    pb = (y1 + x1) * (y2 + x2) % _P
    pc = 2 * t1 * t2 * _D % _P
    pd = 2 * z1 * z2 % _P
    e, f, g, h = pb - pa, pd - pc, pd + pc, pb + pa
    return (e * f % _P, g * h % _P, f * g % _P, e * h % _P)


def _mul(s: int, point: tuple) -> tuple:
    q = (0, 1, 1, 0)  # the neutral element
    while s > 0:
        if s & 1:
            q = _add(q, point)
        point = _add(point, point)
        s >>= 1
    return q


def _same(a: tuple, b: tuple) -> bool:
    return (a[0] * b[2] - b[0] * a[2]) % _P == 0 and (a[1] * b[2] - b[1] * a[2]) % _P == 0


def _compress(point: tuple) -> bytes:
    zi = _inv(point[2])
    x, y = point[0] * zi % _P, point[1] * zi % _P
    return (y | ((x & 1) << 255)).to_bytes(32, "little")


def _decompress(raw: bytes) -> tuple | None:
    if len(raw) != 32:
        return None
    y = int.from_bytes(raw, "little")
    sign = y >> 255
    y &= (1 << 255) - 1
    x = _recover_x(y, sign)
    if x is None:
        return None
    return (x, y, 1, x * y % _P)


_GY = 4 * _inv(5) % _P
_G = (_recover_x(_GY, 0), _GY, 1, _recover_x(_GY, 0) * _GY % _P)


def _hash_int(data: bytes) -> int:
    return int.from_bytes(hashlib.sha512(data).digest(), "little") % _L


def ed25519_verify(public: bytes, message: bytes, signature: bytes) -> bool:
    """RFC 8032 Ed25519 verification: True when `signature` is `public`'s over
    `message`. Never raises on bad input; anything malformed is False."""
    if len(public) != 32 or len(signature) != 64:
        return False
    a = _decompress(public)
    r = _decompress(signature[:32])
    if a is None or r is None:
        return False
    s = int.from_bytes(signature[32:], "little")
    if s >= _L:
        return False
    h = _hash_int(signature[:32] + public + message)
    return _same(_mul(s, _G), _add(r, _mul(h, a)))


# ---------------------------------------------------------------- minisign
class VerifyError(Exception):
    """The signature, the key or the file is not what it should be."""


@dataclass(frozen=True)
class PublicKey:
    key_id: bytes   # 8 bytes, as minisign writes it (little-endian on the wire)
    key: bytes      # 32 bytes, the Ed25519 public key

    @property
    def key_id_hex(self) -> str:
        """The id the way `minisign -V` prints it (the bytes reversed, hex)."""
        return self.key_id[::-1].hex().upper()


@dataclass(frozen=True)
class Signature:
    algorithm: bytes          # b"Ed" (legacy) or b"ED" (prehashed with BLAKE2b-512)
    key_id: bytes
    signature: bytes          # 64 bytes
    trusted_comment: str
    global_signature: bytes   # 64 bytes, over signature + trusted comment
    untrusted_comment: str = ""


_UNTRUSTED = "untrusted comment:"
_TRUSTED = "trusted comment: "


def _b64(text: str, what: str) -> bytes:
    try:
        return base64.b64decode(text.strip(), validate=True)
    except (binascii.Error, ValueError):
        raise VerifyError(f"{what} is not base64") from None


def load_public_key(text: str) -> PublicKey:
    """A minisign public key: the file's two lines, or the base64 line alone
    (what `minisign -P` takes)."""
    lines = [ln.strip() for ln in str(text).splitlines() if ln.strip()]
    if lines and lines[0].lower().startswith(_UNTRUSTED):
        lines = lines[1:]
    if len(lines) != 1:
        raise VerifyError("a public key is one base64 line (after its untrusted comment)")
    raw = _b64(lines[0], "the public key")
    if len(raw) != 42 or raw[:2] != b"Ed":
        raise VerifyError("not a minisign Ed25519 public key")
    return PublicKey(key_id=raw[2:10], key=raw[10:])


def parse_signature(text: str) -> Signature:
    """A `.minisig` file: untrusted comment, signature, trusted comment, global signature."""
    lines = [ln.rstrip("\r") for ln in str(text).split("\n")]
    while lines and not lines[-1].strip():
        lines.pop()
    if len(lines) < 4:
        raise VerifyError("a minisign signature has four lines")
    untrusted, sig_line, trusted_line, global_line = lines[:4]
    if not untrusted.lower().startswith(_UNTRUSTED):
        raise VerifyError("the signature's first line is not its untrusted comment")
    raw = _b64(sig_line, "the signature")
    if len(raw) != 74 or raw[:2] not in (b"Ed", b"ED"):
        raise VerifyError("not a minisign Ed25519 signature")
    if not trusted_line.startswith(_TRUSTED):
        raise VerifyError("the signature has no trusted comment")
    global_sig = _b64(global_line, "the trusted comment's signature")
    if len(global_sig) != 64:
        raise VerifyError("the trusted comment's signature is the wrong length")
    return Signature(algorithm=raw[:2], key_id=raw[2:10], signature=raw[10:],
                     trusted_comment=trusted_line[len(_TRUSTED):], global_signature=global_sig,
                     untrusted_comment=untrusted[len(_UNTRUSTED):].strip())


def _check(key: PublicKey, sig: Signature, signed: bytes) -> str:
    if sig.key_id != key.key_id:
        raise VerifyError(f"signed with another key (id {sig.key_id[::-1].hex().upper()}, "
                          f"expected {key.key_id_hex})")
    if not ed25519_verify(key.key, signed, sig.signature):
        raise VerifyError("signature verification failed")
    comment = sig.trusted_comment.encode("utf-8")
    if not ed25519_verify(key.key, sig.signature + comment, sig.global_signature):
        raise VerifyError("comment signature verification failed")
    return sig.trusted_comment


def verify(key: PublicKey | str, data: bytes, signature: Signature | str, *,
           allow_legacy: bool = True) -> str:
    """Check `signature` over `data` with `key`. Returns the trusted comment;
    raises VerifyError otherwise."""
    if isinstance(key, str):
        key = load_public_key(key)
    if isinstance(signature, str):
        signature = parse_signature(signature)
    if signature.algorithm == b"ED":
        signed = hashlib.blake2b(data, digest_size=64).digest()
    elif allow_legacy:
        signed = bytes(data)
    else:
        raise VerifyError("legacy (non-prehashed) signatures are not accepted here")
    return _check(key, signature, signed)


def verify_file(key: PublicKey | str, path: str, sig_path: str | None = None, *,
                allow_legacy: bool = True) -> str:
    """`verify` for a file on disk (its signature at `<path>.minisig` unless
    said). A prehashed signature is checked without reading the file whole."""
    if isinstance(key, str):
        key = load_public_key(key)
    with open(sig_path or f"{path}.minisig", encoding="utf-8") as fh:
        signature = parse_signature(fh.read())
    if signature.algorithm == b"ED":
        h = hashlib.blake2b(digest_size=64)
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
        return _check(key, signature, h.digest())
    if not allow_legacy:
        raise VerifyError("legacy (non-prehashed) signatures are not accepted here")
    with open(path, "rb") as fh:
        return _check(key, signature, fh.read())


# ------------------------------------------------------------------ the CLI
_USAGE = """usage: minisign_verify.py (-p PUBKEY_FILE | -P PUBKEY) -m FILE [-x SIGFILE] [-q] [-Q]

  -p FILE   public key file (default ./minisign.pub)
  -P KEY    public key, as its base64 line
  -m FILE   the file that was signed
  -x FILE   its signature (default FILE.minisig)
  -q        quiet: print nothing on success
  -Q        print only the trusted comment
  -l        refuse legacy (non-prehashed) signatures"""


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    opts: dict[str, str] = {}
    flags: set[str] = set()
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("-p", "-P", "-m", "-x"):
            if i + 1 >= len(args):
                print(_USAGE, file=sys.stderr)
                return 2
            opts[a] = args[i + 1]
            i += 2
        elif a in ("-q", "-Q", "-l", "-V"):   # -V: minisign's verify mode, which this always is
            flags.add(a)
            i += 1
        elif a in ("-h", "--help"):
            print(_USAGE)
            return 0
        else:
            print(f"unknown argument: {a}\n{_USAGE}", file=sys.stderr)
            return 2
    if "-m" not in opts:
        print(_USAGE, file=sys.stderr)
        return 2
    try:
        if "-P" in opts:
            key = load_public_key(opts["-P"])
        else:
            with open(opts.get("-p", "minisign.pub"), encoding="utf-8") as fh:
                key = load_public_key(fh.read())
        comment = verify_file(key, opts["-m"], opts.get("-x"), allow_legacy="-l" not in flags)
    except (OSError, VerifyError) as exc:
        print(f"minisign_verify: {exc}", file=sys.stderr)
        return 1
    if "-Q" in flags:
        print(comment)
    elif "-q" not in flags:
        print("Signature and comment signature verified")
        print(f"Trusted comment: {comment}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
PAL_MINISIGN_VERIFY_PY
}

# --- the embedded dependency list (release/dependencies.json, verbatim) ---
# For a bundle built without one (release_catalogue).
write_catalogue() {
  cat <<'PAL_DEPENDENCIES_JSON'
{
  "schema": 1,
  "about": "What PAL needs, by function, in install order: the same on every device and in every product (docs/install-process-plan.md, \"The dependency catalogue\"). Each device says how it provides each entry in hardware/<profile>/dependencies.json; nothing here changes per device. stage: pairing (installed before the app pairs, by `pal run`) or setup (after, by the box, in this order). needed_by: the setup steps that can't be finished without it (the app's step table mirrors this; Home needs every entry that isn't optional). after_choice: waits for the setup chosen in \"Your setup\". switch: the row of hardware/setups.json that turns it on or off (off: skipped). ready: the checks bootstrap runs before it counts as in (bootstrap/services/InstallPlan.js defaultChecks; health:<service> is that container's own Docker healthcheck). An entry whose checks never pass is stuck after 25 minutes, with how to set it up yourself.",
  "steps": ["install", "name", "knowYou", "dictation", "folders", "reading", "organised", "firstAnswer", "finishSetup", "home"],
  "deps": [
    {"id": "client", "label": "The PAL app on this machine", "stage": "pairing", "optional": true, "needed_by": []},
    {"id": "runtime", "label": "Containers", "stage": "pairing", "needed_by": []},
    {"id": "accounts", "label": "Accounts", "stage": "pairing", "needed_by": []},
    {"id": "setup-service", "label": "PAL's setup", "stage": "pairing", "needed_by": []},
    {"id": "gateway", "label": "Sign-in", "stage": "pairing", "needed_by": []},
    {"id": "assistant", "label": "PAL's assistant", "stage": "setup", "needed_by": ["install", "name", "folders"], "ready": ["cell"]},
    {"id": "voice", "label": "PAL's voice", "stage": "setup", "after_choice": true, "switch": "voice", "needed_by": ["name", "knowYou", "reading", "finishSetup"], "ready": ["tts"], "stall_minutes": 50},
    {"id": "speech", "label": "Speech recognition", "stage": "setup", "switch": "speech", "needed_by": ["name", "knowYou", "reading", "firstAnswer", "finishSetup"], "ready": ["whisper"]},
    {"id": "model-server", "label": "The model server", "stage": "setup", "needed_by": ["knowYou", "firstAnswer", "finishSetup"]},
    {"id": "everyday-model", "label": "PAL's mind", "stage": "setup", "after_choice": true, "switch": "everyday", "needed_by": ["knowYou", "firstAnswer", "finishSetup"], "ready": ["slot:main"]},
    {"id": "file-search", "label": "Search inside your files", "stage": "setup", "switch": "search", "needed_by": ["reading", "organised"], "ready": ["embed"]},
    {"id": "web-search", "label": "Web search", "stage": "setup", "needed_by": [], "ready": ["health:searxng"]},
    {"id": "connectors", "label": "Connections to your accounts", "stage": "setup", "needed_by": [], "ready": ["health:nango-server"]},
    {"id": "desktop", "label": "The NAS desktop", "stage": "setup", "optional": true, "after_choice": true, "switch": "desktop", "needed_by": []},
    {"id": "photo-search", "label": "Photo search", "stage": "setup", "optional": true, "after_choice": true, "switch": "photos", "needed_by": [], "ready": ["health:llamacpp-mm"]},
    {"id": "reranker", "label": "Better search ranking", "stage": "setup", "optional": true, "after_choice": true, "switch": "rerank", "needed_by": [], "ready": ["health:llamacpp-rerank"]},
    {"id": "thinking-model", "label": "Deep thinking", "stage": "setup", "optional": true, "after_choice": true, "switch": "thinking", "needed_by": [], "ready": ["slot:heavy"]},
    {"id": "fast-model", "label": "Quick answers", "stage": "setup", "optional": true, "after_choice": true, "switch": "fast", "needed_by": [], "ready": ["slot:fast"]},
    {"id": "messages", "label": "Messages", "stage": "setup", "optional": true, "edition": "pro", "needed_by": []},
    {"id": "music", "label": "Music", "stage": "setup", "optional": true, "edition": "pro", "needed_by": []},
    {"id": "android", "label": "Android apps", "stage": "setup", "optional": true, "edition": "pro", "needed_by": []},
    {"id": "made-apps", "label": "Apps you make", "stage": "setup", "optional": true, "edition": "pro", "needed_by": []}
  ]
}
PAL_DEPENDENCIES_JSON
}

main() {
  YES_EULA="" DRY="" DETECT="" IN_VM="" FROM="" SWITCH="" JSON="" ONLY="" STAGE_ARG="" MODE="" CLIENT_IF_LOCKED=""
  YES_UNTESTED=""
  # PAL_PROFILE: --profile from the environment (./pal-desktop/run.sh --with-pal passes only --client-if-locked).
  FORCED_PROFILE="${PAL_PROFILE:-}"
  CHANNEL="${PAL_CHANNEL:-beta}"
  URL="${PAL_UPDATES_URL:-$DEFAULT_UPDATES_URL}"
  # ./pal at a checkout's root (a link to this file): debug, from that checkout.
  ROOT=""
  _self="$(cd "$(dirname "$0")" 2>/dev/null && pwd -P || true)"
  if [ -n "$_self" ]; then
    if [ -f "$_self/scripts/up.sh" ] && [ -e "$_self/.git" ]; then ROOT="$_self"
    elif [ -f "$_self/../scripts/up.sh" ] && [ -e "$_self/../.git" ]; then ROOT="$(cd "$_self/.." && pwd -P)"
    fi
  fi
  [ "$(basename "$0")" = pal ] && [ -n "$ROOT" ] && MODE=debug
  [ "${1:-}" = run ] && shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --debug) MODE=debug ;;
      --production) MODE=production ;;
      --profile|--hardware) FORCED_PROFILE="${2:-}"; shift ;;
      --only) ONLY="${2:-}"; shift ;;
      --client-if-locked) CLIENT_IF_LOCKED=1 ;;
      --json) JSON=1 ;;
      --stage) STAGE_ARG="${2:-}"; shift ;;
      --yes-eula) YES_EULA=1 ;;
      --yes-untested) YES_UNTESTED=1 ;;
      --dry-run) DRY=1 ;;
      --detect) DETECT=1 ;;
      --in-vm) IN_VM=1 ;;
      --from) FROM="${2:-}"; shift ;;
      --channel) CHANNEL="${2:-}"; shift ;;
      --updates-url) URL="${2:-}"; shift ;;
      --app) APP=1 ;;
      --switch-from-source) SWITCH=1 ;;
      -h|--help) sed -n '2,/^set -eu$/p' "$0" 2>/dev/null | sed '$d' || say "see https://trypal.ai/install"; return 0 ;;
      *) die "unknown option: $1 (try --help)" ;;
    esac
    shift
  done
  URL="${URL%/}"
  MODE="${MODE:-production}"
  [ -z "$FORCED_PROFILE" ] || FORCED_PROFILE="$(canon_profile "$FORCED_PROFILE")"
  case "$STAGE_ARG" in ""|pairing) ;; *) die "--stage is pairing" ;; esac
  trap 'on_exit $?' EXIT
  # From the Mac app: it reads how this run goes in install-result.json, from
  # the first line on (a stop before the download included).
  if [ -n "$APP" ] && [ -z "$DETECT$DRY$IN_VM" ]; then
    if [ "$(uname -s 2>/dev/null)" = Darwin ]; then
      case "${PAL_MAC_DIR:-/Users/Shared/PAL}" in
        *" "*) ;;   # install_mac stops on it, with nowhere to say so
        *) APP_STATE="${PAL_MAC_DIR:-/Users/Shared/PAL}/state" ;;
      esac
    else
      # A box the Mac app set up over SSH: the app runs this as root in a
      # systemd unit of its own and reads how it went here, so a Mac that
      # slept or lost the connection finds the answer when it comes back.
      APP_STATE="${PAL_APP_STATE:-/var/lib/pal/setup-app}"
      APP_STEPS="$APP_STEPS_LINUX"
    fi
    app_result "$(printf '{"running":true,"pid":%s,"app":true,"installer":"release","started_at":"%s"}' "$$" "$(utc_now)")"
  fi
  case "$CHANNEL" in ""|*[!a-z0-9-]*) die "a channel is a name like beta: $CHANNEL" ;; esac

  if [ -n "$IN_VM" ]; then
    [ -n "$FROM" ] || die "--in-vm needs --from <the release folder>"
    WORK="$(mktemp -d)"
    write_verifier "$WORK/minisign_verify.py"
    install_in_vm
    return 0
  fi

  if [ -n "$DETECT" ]; then
    collect_facts
    match_profile
    if [ -n "$JSON" ]; then
      detect_json
    elif [ "$D_RESULT" = exact ]; then
      printf 'exact: %s %s (%s)\n' "$D_PROFILE" "$F_ARCH" "$D_LABEL"
    else
      printf '%s: ' "$D_RESULT"
      detect_text
      [ "$D_RESULT" = none ] || printf 'profile: %s %s, backend %s\n' "$D_PROFILE" "$F_ARCH" "$D_BACKEND"
    fi
    # 0: PAL installs here (exact, or near: untested); 1: it can't.
    [ "$D_RESULT" != none ]
    return $?
  fi
  [ "$ONLY" = "" ] || [ "$ONLY" = client ] || die "--only client is the one part a run can take on its own"
  if [ "$ONLY" = client ]; then
    [ "$MODE" = debug ] && [ -n "$ROOT" ] && [ -x "$ROOT/pal-desktop/run.sh" ] \
      || die "--only client builds the app from a checkout: ./pal run --debug --only client, on a Mac"
    exec "$ROOT/pal-desktop/run.sh" --client-only
  fi
  resolve_profile
  # The app runs PAL on the Mac it is on, or on a Linux box it reached over
  # SSH, as root there and with the first admin named (PAL_FIRST_ADMIN: the
  # account the person signed in with, not root).
  if [ -n "$APP" ] && [ "$F_OS" != darwin ] && [ -z "$DRY" ]; then
    [ "$(id -u)" -eq 0 ] && [ -n "${PAL_FIRST_ADMIN:-}" ] \
      || die "The PAL app runs this on a Linux box as root, with PAL_FIRST_ADMIN set. Nothing was changed."
  fi
  if [ -n "$DRY" ]; then
    plan
    return 0
  fi
  say "installing PAL on this machine ($PROFILE, $(gib "$F_MEM") GB of memory, ${MODE})"
  if [ "$MODE" = debug ]; then
    # From a checkout: the developer's own build, so no licence to accept.
    [ -z "$SWITCH" ] || die "--switch-from-source is a production run"
    case "$F_OS" in
      darwin) install_mac_debug ;;
      *) install_linux_debug ;;
    esac
    return 0
  fi
  decide_switch "$PROFILE"
  accept_eula
  WORK="$(mktemp -d)"
  write_verifier "$WORK/minisign_verify.py"
  case "$F_OS" in
    darwin) install_mac ;;
    *) install_linux ;;
  esac
}

# Last, so a download cut off half way runs nothing at all.
main "$@"

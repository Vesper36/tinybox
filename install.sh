#!/usr/bin/env bash
# TinyBox bootstrap installer.
#   bash <(curl -fsSL https://raw.githubusercontent.com/Vesper36/tinybox/main/install.sh)
# Without arguments a terminal is asked once: 1 quick (default, after 15 s) or 2 custom (wizard).
#   bash <(curl -fsSL .../install.sh) --custom          # wizard
#   bash <(curl -fsSL .../install.sh) --quick           # fully automatic, no questions
# Any other arguments are passed to "tinybox install" (scripted install, no questions), e.g.:
#   bash <(curl -fsSL .../install.sh) --protocols reality,hy2,vmess --name UK-Tiny --sub-port random
# SPDX-License-Identifier: MIT

set -euo pipefail

REPO_OWNER="Vesper36"
REPO_NAME=tinybox
REPO_REF=${TB_REF:-main}
TB_DIR=${TB_DIR:-/etc/tinybox}

red() { printf '\033[31m%s\033[0m\n' "$*" >&2; }
say() { printf '\033[36m[*]\033[0m %s\n' "$*"; }

[[ ${EUID:-$(id -u)} -eq 0 ]] || { red "Please run as root / 请使用 root 运行"; exit 1; }
[[ $(uname -s) == Linux ]] || { red "Linux only"; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

bootstrap_deps() {
    local need=()
    have curl || need+=(curl)
    have tar || need+=(tar)
    have gzip || need+=(gzip)
    [[ ${#need[@]} -eq 0 ]] && return 0
    say "Installing ${need[*]}"
    if have apt-get; then apt-get update -qq >/dev/null 2>&1 || true; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${need[@]}" ca-certificates >/dev/null
    elif have dnf; then dnf install -y -q "${need[@]}" ca-certificates >/dev/null
    elif have yum; then yum install -y -q "${need[@]}" ca-certificates >/dev/null
    elif have apk; then apk add --no-cache -q "${need[@]}" ca-certificates >/dev/null
    elif have pacman; then pacman -Sy --noconfirm --needed "${need[@]}" ca-certificates >/dev/null
    elif have zypper; then zypper -n -q install "${need[@]}" ca-certificates >/dev/null
    else red "Please install: ${need[*]}"; exit 1; fi
}

bootstrap_deps

src=''
self_dir=''
if [[ -n ${BASH_SOURCE[0]:-} && -f ${BASH_SOURCE[0]} ]]; then
    self_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fi

if [[ -n $self_dir && -f $self_dir/tinybox.sh && -d $self_dir/lib ]]; then
    # running from a local clone
    src=$self_dir
else
    if [[ $REPO_OWNER == "__""OWNER__" ]]; then
        red "REPO_OWNER is not set in install.sh; clone the repository and run ./install.sh instead."
        exit 1
    fi
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    url="https://github.com/${REPO_OWNER}/${REPO_NAME}/archive/refs/heads/${REPO_REF}.tar.gz"
    say "Downloading TinyBox ($REPO_REF)"
    curl -fsSL --retry 2 --connect-timeout 10 -o "$tmp/tinybox.tgz" "$url" || { red "Download failed: $url"; exit 1; }
    tar -xzf "$tmp/tinybox.tgz" -C "$tmp"
    src=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n1)
    [[ -f $src/tinybox.sh ]] || { red "Unexpected archive layout"; exit 1; }
fi

bash -n "$src/tinybox.sh" || { red "Syntax check failed"; exit 1; }

# hand over to the main script; it copies itself to $TB_DIR/script and links /usr/local/bin/tinybox and tb
bash "$src/tinybox.sh" install "$@"

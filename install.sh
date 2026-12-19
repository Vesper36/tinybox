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
REPO_REF=${TB_REF:-}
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
    local rc=0
    if have apt-get; then apt-get update -qq >/dev/null 2>&1 || true; DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${need[@]}" ca-certificates >/dev/null || rc=$?
    elif have dnf; then dnf install -y -q "${need[@]}" ca-certificates >/dev/null || rc=$?
    elif have yum; then yum install -y -q "${need[@]}" ca-certificates >/dev/null || rc=$?
    elif have apk; then apk add --no-cache -q "${need[@]}" ca-certificates >/dev/null || rc=$?
    elif have pacman; then pacman -Sy --noconfirm --needed "${need[@]}" ca-certificates >/dev/null || rc=$?
    elif have zypper; then zypper -n -q install "${need[@]}" ca-certificates >/dev/null || rc=$?
    else red "No supported package manager found. Please install ${need[*]} first. / 未找到支持的包管理器，请先手动安装：${need[*]}"; exit 1; fi
    if [[ $rc -ne 0 ]]; then
        red "Could not install ${need[*]} (package manager exit code $rc)."
        red "Check the network, DNS and package sources (for example apt-get update), or wait for another package manager process to finish, then install them manually and run this script again."
        red "无法安装 ${need[*]}（包管理器返回 $rc）。请检查网络、DNS 与软件源（如 apt-get update），或等待其他包管理进程结束，手动安装后重新运行本脚本。"
        exit 1
    fi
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
    # the latest release by default; TB_REF=main (or another branch / tag) picks a different ref
    if [[ -z $REPO_REF ]]; then
        REPO_REF=$(curl -fsSI --proto '=https' -m 20 "https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/latest" 2>/dev/null \
            | tr -d '\r' | awk -F/ 'tolower($0) ~ /^location:/ {print $NF}') || true
        [[ $REPO_REF =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || REPO_REF=main
    fi
    url="https://github.com/${REPO_OWNER}/${REPO_NAME}/archive/${REPO_REF}.tar.gz"
    say "Downloading TinyBox ($REPO_REF)"
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 10 -o "$tmp/tinybox.tgz" "$url" \
        || { red "Download failed: $url"; exit 1; }
    tar -xzf "$tmp/tinybox.tgz" -C "$tmp"
    src=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n1)
    [[ -f $src/tinybox.sh ]] || { red "Unexpected archive layout"; exit 1; }
fi

bash -n "$src/tinybox.sh" || { red "Syntax check failed"; exit 1; }

# hand over to the main script; it copies itself to $TB_DIR/script and links /usr/local/bin/tinybox and tb
bash "$src/tinybox.sh" install "$@"

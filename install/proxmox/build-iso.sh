#!/usr/bin/env bash
# Builds the unattended Proxmox install ISO for pve from answer.toml.
#   bash build-iso.sh <proxmox-ve.iso> <output.iso> [ssh-public-key]
# Asks for the root password. Its hash ends up in the output ISO, so treat that
# file and the USB stick as secret.
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <proxmox-ve.iso> <output.iso> [ssh-public-key]" >&2
  exit 2
fi
source_iso=$1
output_iso=$2
public_key=${3:-$HOME/.ssh/homelab_ansible.pub}
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

for tool in proxmox-auto-install-assistant xorriso openssl ssh-keygen; do
  command -v "$tool" >/dev/null || { echo "$tool isn't installed, see install/README.md" >&2; exit 1; }
done
[[ -r $source_iso ]] || { echo "can't read $source_iso" >&2; exit 1; }
[[ ! -e $output_iso ]] || { echo "$output_iso already exists" >&2; exit 1; }
# Refuse a private key passed by mistake.
[[ $public_key == *.pub ]] || { echo "$public_key isn't a .pub file" >&2; exit 1; }
ssh-keygen -l -f "$public_key" >/dev/null

umask 077
work=$(mktemp -d)
trap 'rm -f "$work/answer.toml"; rmdir "$work"' EXIT

echo "Root password for pve (save it in the password manager):"
hash=$(openssl passwd -6)
key=$(<"$public_key")

answer=$(<"$here/answer.toml")
answer=${answer//@ROOT_PASSWORD_HASH@/"$hash"}
answer=${answer//@SSH_PUBLIC_KEY@/"$key"}
printf '%s\n' "$answer" >"$work/answer.toml"

proxmox-auto-install-assistant validate-answer "$work/answer.toml"
proxmox-auto-install-assistant prepare-iso "$source_iso" \
  --fetch-from iso --answer-file "$work/answer.toml" --output "$output_iso"

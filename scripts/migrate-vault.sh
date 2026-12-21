#!/usr/bin/env bash
# Migrate VMs and Monero blockchain off /nvme1 (encrypted root) onto /data
# (secondary SSD), creating a LUKS vault for the VMs along the way.
#
#   /data/vault.img (LUKS2, 700 GiB, auto-unlocked from /root/data.key)
#     -> /vault/VMs/{win11,MicrosoftCorp,Personal}.qcow2
#   /data/var/monero         (plaintext, public blockchain)
#
# Design rules enforced here:
#   1. Nothing destructive runs without CONFIRM=1 in the environment.
#   2. Each phase is idempotent and can be re-run safely.
#   3. Source data is never deleted until an explicit --cleanup pass
#      after you have verified the VMs boot and monerod syncs.
#   4. Keyfile gets a passphrase slot added as a fallback (prompted).
#   5. Script must be run with sudo (uses cryptsetup, mkfs, mount, rsync).

set -euo pipefail

VAULT_IMG="/data/vault.img"
VAULT_SIZE="700G"
KEYFILE="/root/data.key"
MAPPER="vault"
MOUNT="/vault"
MONERO_SRC="/var/lib/monero"
MONERO_DST="/data/var/monero"
VM_SRC="/var/lib/libvirt/images"
PERSONAL_SRC="/data/VMs/Personal.qcow2"
VM_DST="$MOUNT/VMs"

CONFIRM="${CONFIRM:-0}"

log()  { printf '\033[1;34m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
err()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }
run()  {
  if [[ "$CONFIRM" == "1" ]]; then
    printf '\033[0;32m $\033[0m %s\n' "$*"
    eval "$@"
  else
    printf '\033[0;90m   would run:\033[0m %s\n' "$*"
  fi
}

require_root() { [[ $EUID -eq 0 ]] || err "run with sudo"; }

phase_header() { printf '\n\033[1;36m=== %s ===\033[0m\n' "$*"; }

# -------- phase 0: preflight --------
preflight() {
  phase_header "Phase 0: preflight"

  require_root

  # VMs must be off. If they're not, abort.
  if command -v virsh >/dev/null; then
    local running
    running=$(virsh list --state-running --name 2>/dev/null | grep -v '^$' || true)
    if [[ -n "$running" ]]; then
      err "VMs still running: $running  (virsh shutdown <name> and wait, or virsh destroy if you just want them off)"
    fi
    log "no VMs running"
  fi

  # monerod must be stopped.
  if systemctl is-active --quiet monero.service; then
    err "monero.service is active. systemctl stop monero  (do not disable it)"
  fi
  log "monero.service inactive"

  # Required binaries.
  for b in cryptsetup mkfs.ext4 rsync virt-xml stat df blkid; do
    command -v "$b" >/dev/null || err "missing binary: $b"
  done
  log "required binaries present"

  # Free space checks.
  local data_free_g data_needed_g
  data_free_g=$(df -BG --output=avail /data | tail -1 | tr -dc 0-9)
  log "/data free: ${data_free_g} GiB"

  # vault.img (if not yet created) needs ${VAULT_SIZE}, approx 700 GiB sparse.
  # During rsync, we also hold the Personal.qcow2 source (306 GiB) until cleanup.
  data_needed_g=1050
  if [[ ! -f "$VAULT_IMG" && "$data_free_g" -lt "$data_needed_g" ]]; then
    warn "want ${data_needed_g} GiB free on /data, have ${data_free_g}. Did you rm /data/colibri-models yet?"
    warn "  (that one is ~479 GiB and the plan assumes it's gone)"
    [[ "$CONFIRM" == "1" ]] && err "aborting on insufficient /data headroom"
  fi

  # Expected VM sources.
  for src in "$VM_SRC/win11.qcow2" "$VM_SRC/MicrosoftCorp.qcow2" "$PERSONAL_SRC"; do
    [[ -f "$src" ]] || warn "expected source missing: $src"
  done

  log "preflight OK"
}

# -------- phase 1: delete colibri-models (gated, large) --------
free_colibri() {
  phase_header "Phase 1: free /data by removing colibri-models"
  if [[ -d /data/colibri-models ]]; then
    local sz; sz=$(du -shx /data/colibri-models 2>/dev/null | awk '{print $1}')
    warn "about to delete /data/colibri-models (${sz}). This is destructive."
    run "rm -rf /data/colibri-models"
  else
    log "already gone"
  fi
}

# -------- phase 2: keyfile --------
make_keyfile() {
  phase_header "Phase 2: generate LUKS keyfile at $KEYFILE"
  if [[ -s "$KEYFILE" ]]; then
    log "keyfile already exists, keeping it"
    run "chmod 600 $KEYFILE"
    run "chown root:root $KEYFILE"
    return
  fi
  run "install -m 600 -o root -g root /dev/null $KEYFILE"
  run "head -c 64 /dev/urandom > $KEYFILE"
  warn "back up $KEYFILE off-box NOW. If lost, the vault is unrecoverable."
}

# -------- phase 3: create vault container --------
create_vault() {
  phase_header "Phase 3: create $VAULT_IMG ($VAULT_SIZE LUKS2)"
  if [[ -f "$VAULT_IMG" ]]; then
    log "$VAULT_IMG exists; skipping create"
  else
    run "truncate -s $VAULT_SIZE $VAULT_IMG"
    run "chmod 600 $VAULT_IMG"
    run "cryptsetup luksFormat --type luks2 --batch-mode --key-file $KEYFILE $VAULT_IMG"
    log "LUKS2 header written. Adding passphrase fallback slot (interactive) ..."
    if [[ "$CONFIRM" == "1" ]]; then
      cryptsetup luksAddKey --key-file "$KEYFILE" "$VAULT_IMG" || warn "passphrase slot add failed, continuing"
    else
      printf '\033[0;90m   would run:\033[0m cryptsetup luksAddKey --key-file %s %s  (interactive passphrase)\n' "$KEYFILE" "$VAULT_IMG"
    fi
  fi
}

# -------- phase 4: open + format + mount --------
open_and_format() {
  phase_header "Phase 4: unlock, format ext4, mount $MOUNT"
  if [[ ! -b "/dev/mapper/$MAPPER" ]]; then
    run "cryptsetup open --key-file $KEYFILE $VAULT_IMG $MAPPER"
  else
    log "/dev/mapper/$MAPPER already open"
  fi

  if ! blkid "/dev/mapper/$MAPPER" 2>/dev/null | grep -q 'TYPE="ext4"'; then
    run "mkfs.ext4 -L vault /dev/mapper/$MAPPER"
  else
    log "ext4 already present"
  fi

  run "mkdir -p $MOUNT"
  if ! mountpoint -q "$MOUNT"; then
    run "mount /dev/mapper/$MAPPER $MOUNT"
  else
    log "$MOUNT already mounted"
  fi

  run "mkdir -p $VM_DST $MONERO_DST"
}

# -------- phase 5: rsync (non-destructive copy) --------
copy_data() {
  phase_header "Phase 5: rsync VMs and Monero blockchain"

  for src in "$VM_SRC/win11.qcow2" "$VM_SRC/MicrosoftCorp.qcow2" "$PERSONAL_SRC"; do
    [[ -f "$src" ]] || { warn "skipping missing source: $src"; continue; }
    local dst="$VM_DST/$(basename "$src")"
    if [[ -f "$dst" && "$(stat -c%s "$src")" == "$(stat -c%s "$dst")" ]]; then
      log "same-size dest already at $dst, skipping copy"
      continue
    fi
    run "rsync -aHAX --sparse --info=progress2 '$src' '$dst'"
  done

  if [[ -d "$MONERO_SRC" ]]; then
    run "rsync -aHAX --sparse --info=progress2 '$MONERO_SRC/' '$MONERO_DST/'"
    run "chown -R monero:monero $MONERO_DST"
  fi
}

# -------- phase 6: verify (size check) --------
verify() {
  phase_header "Phase 6: verify sizes match"
  local fail=0
  for src in "$VM_SRC/win11.qcow2" "$VM_SRC/MicrosoftCorp.qcow2" "$PERSONAL_SRC"; do
    [[ -f "$src" ]] || continue
    local dst="$VM_DST/$(basename "$src")"
    local s d
    s=$(stat -c%s "$src" 2>/dev/null || echo -1)
    d=$(stat -c%s "$dst" 2>/dev/null || echo -2)
    if [[ "$s" == "$d" ]]; then
      log "OK size $(basename "$src"): $s bytes"
    else
      warn "MISMATCH $(basename "$src"): src=$s dst=$d"
      fail=1
    fi
  done
  if [[ -d "$MONERO_SRC" ]]; then
    local s d
    s=$(du -sb --apparent-size "$MONERO_SRC" | awk '{print $1}')
    d=$(du -sb --apparent-size "$MONERO_DST" | awk '{print $1}')
    log "monero: src=$s dst=$d  (small deltas are normal if lmdb was ever touched)"
  fi
  [[ $fail -eq 0 ]] || err "size verification failed, stop and investigate before proceeding"
}

# -------- phase 7: point VMs at new paths --------
repoint_vms() {
  phase_header "Phase 7: update libvirt domain XMLs"
  # The script knows these three domain -> file pairs from the host.
  declare -A MAP=(
    [Casabaland]="$VM_DST/win11.qcow2"
    [MicrosoftCorp]="$VM_DST/MicrosoftCorp.qcow2"
    [Personal]="$VM_DST/Personal.qcow2"
  )
  for dom in "${!MAP[@]}"; do
    local new="${MAP[$dom]}"
    [[ -f "$new" ]] || { warn "skip $dom: $new not on vault"; continue; }
    run "virt-xml $dom --edit --disk path=$new"
  done
}

# -------- phase 8: nix config switch --------
enable_nix() {
  phase_header "Phase 8: enable vault + relocate monero.dataDir in NixOS config"
  local host="/home/confect1on/nixos-dev/hosts/confect1on/default.nix"
  if grep -q 'my.storage.vault.enable = true' "$host" 2>/dev/null; then
    log "already enabled in $host"
  else
    cat <<EOF

To finish, add these lines to $host (under 'my.services' block or at top level):

    my.storage.vault.enable = true;
    my.services.monero.dataDir = "/data/var/monero";

Then:
    # register the new file with git so nix flake sees it (does NOT stage content):
    (cd /home/confect1on/nixos-dev && git add -N modules/storage.nix)

    # rsync into /etc/nixos (matches your nrs alias behavior) and rebuild:
    sudo rsync -a --delete /home/confect1on/nixos-dev/ /etc/nixos/
    sudo nixos-rebuild test --flake /etc/nixos#confect1on

If 'test' is good, run 'nixos-rebuild switch'. Then virsh start each VM and
confirm they boot. Then start monero.service and watch it pick up the moved
blockchain (journalctl -fu monero).
EOF
  fi
}

# -------- optional cleanup pass --------
cleanup_sources() {
  phase_header "CLEANUP: delete source copies (ONLY after everything is verified running)"
  warn "this phase deletes source data. Only run it with CONFIRM=1 AND after:"
  warn "  - all 3 VMs started cleanly from the vault"
  warn "  - monerod synced from /data/var/monero"
  warn "  - at least one reboot verified /vault auto-unlocks"
  for src in "$VM_SRC/win11.qcow2" "$VM_SRC/MicrosoftCorp.qcow2" "$PERSONAL_SRC"; do
    [[ -f "$src" ]] || continue
    run "rm -f $src"
  done
  run "rm -rf $MONERO_SRC"
}

usage() {
  cat <<EOF
Usage: sudo CONFIRM=0|1 $0 <phase>

  Phases (idempotent, safe to re-run):
    preflight     check VMs down, monerod down, binaries, space
    free-colibri  rm -rf /data/colibri-models  (DESTRUCTIVE but harmless)
    keyfile       generate /root/data.key
    create-vault  create /data/vault.img, luksFormat, add passphrase slot
    open          open + ext4 + mount /vault
    copy          rsync VMs and monero blockchain into new homes
    verify        byte-size sanity check
    repoint       virt-xml to new disk paths
    enable-nix    print NixOS config instructions
    cleanup       (ONLY after everything confirmed working) delete source copies

  all           run preflight -> ... -> enable-nix (does NOT run cleanup)
  help          show this

Set CONFIRM=1 to actually execute. Default is dry-run.
EOF
}

case "${1:-help}" in
  preflight)     preflight ;;
  free-colibri)  preflight; free_colibri ;;
  keyfile)       preflight; make_keyfile ;;
  create-vault)  preflight; make_keyfile; create_vault ;;
  open)          preflight; make_keyfile; create_vault; open_and_format ;;
  copy)          preflight; open_and_format; copy_data ;;
  verify)        verify ;;
  repoint)       preflight; repoint_vms ;;
  enable-nix)    enable_nix ;;
  cleanup)       preflight; cleanup_sources ;;
  all)
    preflight
    free_colibri
    make_keyfile
    create_vault
    open_and_format
    copy_data
    verify
    repoint_vms
    enable_nix
    ;;
  help|-h|--help) usage ;;
  *) usage; exit 1 ;;
esac

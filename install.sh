#!/usr/bin/env bash
# Bootstrap / apply this repo to an Arch install.
#
#   ./install.sh [--dry-run] [step...]
#
# Steps (default: all, in this order):
#   packages  install paru (if missing), every package list and pkgbuilds/*
#   etc       copy etc/ (+ hosts/<host>/etc/) into /etc and apply system tweaks
#   home      symlink home/* into ~ with GNU stow
#   services  enable the units in services/*.txt
#   status    show drift: unlisted packages, changed /etc files, broken links
#   secureboot  (only when named) sbctl keys, signing and key enrollment
#
# Safe to run again: packages use --needed, existing files are backed up
# before being replaced, enabled services are skipped.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOST="${ARCHFILES_HOST:-$(cat /etc/hostname 2>/dev/null || echo unknown)}"
HOSTDIR="$REPO/hosts/$HOST"
BACKUP="$HOME/.local/state/archfiles/backup/$(date +%Y%m%d-%H%M%S)"
DRY=0

# --- helpers ----------------------------------------------------------------

info() { printf '\033[1;34m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }

# Run a command, or only print it with --dry-run.
run() {
  if (( DRY )); then
    printf '   [dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

# Print a list file without comments and blank lines.
read_list() {
  [[ -f $1 ]] || return 0
  sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "$1"
}

package_lists() {
  ls "$REPO"/packages/*.txt
  [[ -f $HOSTDIR/packages.txt ]] && echo "$HOSTDIR/packages.txt"
  return 0
}

listed_packages() {
  package_lists | xargs cat | sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' | sort -u
}

# Local PKGBUILDs (pkgbuilds/<name>/PKGBUILD), as "dir<TAB>pkgname<TAB>ver-rel".
pkgbuilds() {
  local dir
  for dir in "$REPO"/pkgbuilds/*/; do
    [[ -f $dir/PKGBUILD ]] || continue
    ( source "$dir/PKGBUILD" && printf '%s\t%s\t%s-%s\n' "${dir%/}" "$pkgname" "$pkgver" "$pkgrel" )
  done
}

# Files under etc/ and hosts/<host>/etc/, as "source<TAB>/etc/target".
etc_files() {
  local root
  for root in "$REPO/etc" "$HOSTDIR/etc"; do
    [[ -d $root ]] || continue
    (cd "$root" && find . -type f -printf '%P\n') | while read -r rel; do
      printf '%s\t/etc/%s\n' "$root/$rel" "$rel"
    done
  done
}

# Stow package dirs shared by all machines, then the ones for this host.
home_packages() {
  local dir
  for dir in "$REPO"/home/*/ "$HOSTDIR"/home/*/; do
    [[ -d $dir ]] && echo "${dir%/}"
  done
  return 0
}

# An encrypted root cannot boot without an encrypt hook, so refuse to install
# mkinitcpio HOOKS that lack it.
check_encrypt_hook() {
  [[ $(lsblk -nso TYPE "$(findmnt -nvo SOURCE /)") == *crypt* ]] || return 0
  local src dst
  while IFS=$'\t' read -r src dst; do
    [[ $dst == /etc/mkinitcpio.conf* ]] || continue
    if grep -q '^HOOKS=' "$src" && ! grep -q '^HOOKS=.*encrypt' "$src"; then
      warn "root is encrypted but $src has no encrypt hook: it would not boot. Nothing changed in /etc."
      return 1
    fi
    # Each hook reads its own kernel parameter; a mismatch cannot unlock root.
    local cmdline="$HOSTDIR/etc/kernel/cmdline"
    [[ -f $cmdline ]] || cmdline=/etc/kernel/cmdline
    if grep -q '^HOOKS=.*sd-encrypt' "$src" && ! grep -q 'rd\.luks\.' "$cmdline"; then
      warn "$src uses sd-encrypt but $cmdline has no rd.luks.* parameter: it would not boot. Nothing changed in /etc."
      return 1
    fi
    if grep -qE '^HOOKS=.*[( ]encrypt' "$src" && ! grep -q 'cryptdevice=' "$cmdline"; then
      warn "$src uses encrypt but $cmdline has no cryptdevice= parameter: it would not boot. Nothing changed in /etc."
      return 1
    fi
  done < <(etc_files)
}

# Keep the image we booted from as a second boot menu entry. Skipped when it was
# rebuilt since boot or another entry is running: then it is not known to work.
backup_boot_image() {
  local uki=/boot/EFI/Linux/arch-linux.efi
  # Captured first: `grep -q` on the pipe would trip pipefail and skip the backup.
  local status
  status="$(bootctl status --no-pager 2>/dev/null || true)"
  [[ $status == *"Current Entry: arch-linux.efi"* ]] || return 0
  if (( ! DRY )) && [[ -z $(sudo find "$uki" ! -newermt "$(uptime -s)" 2>/dev/null) ]]; then
    return 0
  fi
  info "Backing up the working boot image to arch-linux-prev.efi"
  run sudo cp "$uki" "${uki%.efi}-prev.efi"
}

# --- steps ------------------------------------------------------------------

# Steam and lib32-* packages come from [multilib], off in the stock pacman.conf.
enable_multilib() {
  listed_packages | grep -qE '^(steam|lib32-.*)$' || return 0
  grep -q '^\[multilib\]' /etc/pacman.conf && return 0
  info "pacman.conf: enable [multilib]"
  run sudo sed -i '/^#\[multilib\]$/{s/^#//;n;s/^#//}' /etc/pacman.conf
  run sudo pacman -Syu  # never -Sy alone: installing after it is a partial upgrade
}

step_packages() {
  info "Packages"
  enable_multilib
  if ! command -v paru >/dev/null; then
    info "Installing paru"
    run sudo pacman -S --needed --noconfirm base-devel git
    if (( DRY )); then
      run makepkg -si  # in a fresh clone of https://aur.archlinux.org/paru-bin.git
    else
      local tmp
      tmp="$(mktemp -d)"
      git clone https://aur.archlinux.org/paru-bin.git "$tmp/paru-bin"
      (cd "$tmp/paru-bin" && makepkg -si --noconfirm)
      rm -rf "$tmp"
    fi
  fi
  # Only install what is missing; upgrading is `paru -Syu`'s job (passing
  # installed AUR packages to paru -S would upgrade them as a side effect).
  local missing
  # -T honours "provides", so paru-bin satisfies paru. Exits 127 if any is missing.
  missing="$(pacman -T $(listed_packages) || true)"
  if [[ -z $missing ]]; then
    info "All listed packages are installed (host: $HOST)"
  else
    info "Installing: $(echo $missing)"
    run paru -S --needed $missing
  fi

  # Packages that are in no repo and not (correctly) in the AUR. Built when
  # missing or when the installed version differs from the PKGBUILD's.
  local dir name want have tmp rebuilt_splash=0
  # The list is read on fd 3: on stdin it would swallow pacman's [Y/n] prompts.
  while IFS=$'\t' read -r -u 3 dir name want; do
    have="$(pacman -Q "$name" 2>/dev/null | cut -d' ' -f2 || true)"
    [[ $have == "$want" ]] && continue
    info "Building $name $want from pkgbuilds/ (installed: ${have:-none})"
    if (( DRY )); then
      run makepkg -si  # in a temp copy of ${dir#$REPO/}
    else
      tmp="$(mktemp -d)"
      cp -a "$dir"/. "$tmp"
      (cd "$tmp" && makepkg -si)
      rm -rf "$tmp"
    fi
    [[ $name == plymouth-theme-* ]] && rebuilt_splash=1
  done 3< <(pkgbuilds)

  # The splash theme is copied into the boot image, so rebuild it as well.
  if (( rebuilt_splash )); then
    backup_boot_image
    info "Rebuilding initramfs/UKI (new splash theme)"
    run sudo mkinitcpio -P
  fi
}

step_etc() {
  info "System files (/etc)"
  check_encrypt_hook || return 1
  local src dst changed_initramfs=0 changed_units=0 changed_journald=0 changed_sysctl=0

  while IFS=$'\t' read -r src dst; do
    if cmp -s "$src" "$dst" 2>/dev/null; then
      continue
    fi
    info "update $dst"
    if [[ -e $dst && ! -e $dst.archfiles.bak ]]; then
      run sudo cp -a "$dst" "$dst.archfiles.bak"
    fi
    run sudo install -D -m 644 "$src" "$dst"
    case $dst in
      /etc/mkinitcpio* | /etc/initcpio/* | /etc/kernel/cmdline | /etc/plymouth/*) changed_initramfs=1 ;;
      /etc/systemd/journald.conf.d/*) changed_journald=1 ;;
      /etc/systemd/*) changed_units=1 ;;
      /etc/sysctl.d/*) changed_sysctl=1 ;;
      /etc/nftables.conf) warn "$dst changed: not reloaded automatically; run 'sudo systemctl restart nftables'" ;;
    esac
  done < <(etc_files)

  # Tweaks to package-owned files that have no drop-in directory.
  if grep -q '^#Color$' /etc/pacman.conf; then
    info "pacman.conf: enable Color"
    run sudo sed -i 's/^#Color$/Color/' /etc/pacman.conf
  fi

  local locale
  for locale in "sl_SI.UTF-8 UTF-8"; do
    if ! grep -q "^${locale}" /etc/locale.gen; then
      info "locale.gen: enable $locale"
      run sudo sed -i "s/^#${locale}/${locale}/" /etc/locale.gen
      run sudo locale-gen
    fi
  done

  if ! grep -q '^KEYMAP=slovene$' /etc/vconsole.conf 2>/dev/null; then
    info "Keyboard: Slovenian console + X11 layout"
    run sudo localectl set-keymap slovene
    run sudo localectl set-x11-keymap si pc105 "" terminate:ctrl_alt_bksp
    changed_initramfs=1
  fi

  # Snapper configs use the stock template; create them if missing.
  if [[ $(findmnt -no FSTYPE /) == btrfs ]] && command -v snapper >/dev/null; then
    local name path
    for name in root:/ home:/home; do
      path=${name#*:} name=${name%%:*}
      if [[ ! -f /etc/snapper/configs/$name ]]; then
        info "snapper: create config '$name' for $path"
        run sudo snapper -c "$name" create-config "$path"
      fi
    done
  fi

  (( changed_units )) && run sudo systemctl daemon-reload
  (( changed_journald )) && run sudo systemctl restart systemd-journald
  (( changed_sysctl )) && run sudo sysctl -q --system
  if (( changed_initramfs )); then
    backup_boot_image
    info "Rebuilding initramfs/UKI"
    run sudo mkinitcpio -P
  fi
  return 0
}

step_home() {
  info "Home (stow, host: $HOST)"
  if ! command -v stow >/dev/null && (( ! DRY )); then
    warn "stow is not installed: run '$0 packages' first"
    return 1
  fi

  local dir pkg rel target
  for dir in $(home_packages); do
    pkg="$(basename "$dir")"
    # Move real files out of the way so stow can link (stow refuses to overwrite).
    while read -r rel; do
      target="$HOME/$rel"
      [[ $(readlink -f "$target") == "$dir/$rel" ]] && continue
      if [[ -e $target || -L $target ]]; then
        info "backup ~/$rel -> $BACKUP/$rel"
        (( DRY )) || mkdir -p "$(dirname "$BACKUP/$rel")"
        run mv "$target" "$BACKUP/$rel"
      fi
      info "link ~/$rel"
    done < <(cd "$dir" && find . -type f -printf '%P\n')
    # --no-folding: link files, never whole directories, so files that apps
    # generate next to ours (e.g. hypr/noctalia.lua) stay out of the repo.
    run stow --no-folding -d "$(dirname "$dir")" -t "$HOME" -R "$pkg"
  done

  # Per-machine key for Noctalia's clipboard/notification history ([storage] in
  # its settings.toml): 64 lowercase hex characters. Never regenerated.
  local key="$HOME/.local/share/noctalia-storage.key"
  if [[ ! -e $key ]]; then
    info "create $key"
    if (( ! DRY )); then
      mkdir -p "$(dirname "$key")"
      (umask 077 && od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$key")
    fi
  fi

  # GTK apps read their UI font from gsettings, not fontconfig.
  local font="'Inter 11'"
  if command -v gsettings >/dev/null &&
    [[ $(gsettings get org.gnome.desktop.interface font-name) != "$font" ]]; then
    info "GTK font: $font"
    run gsettings set org.gnome.desktop.interface font-name "$font"
  fi

  # GTK 3 apps only pick up Noctalia's colours (~/.config/gtk-3.0/noctalia.css)
  # with adw-gtk3. Noctalia's own GTK hook selects it on the next theme change;
  # set it here so it applies straight after installing adw-gtk-theme.
  if command -v gsettings >/dev/null && [[ -d /usr/share/themes/adw-gtk3-dark ]] &&
    [[ $(gsettings get org.gnome.desktop.interface gtk-theme) != \'adw-gtk3* ]]; then
    local gtk_theme=adw-gtk3-dark
    [[ $(gsettings get org.gnome.desktop.interface color-scheme) == "'prefer-light'" ]] && gtk_theme=adw-gtk3
    info "GTK theme: $gtk_theme"
    run gsettings set org.gnome.desktop.interface gtk-theme "$gtk_theme"
  fi
}

step_services() {
  info "Services"
  local unit
  while read -r unit; do
    if systemctl is-enabled -q "$unit" 2>/dev/null; then continue; fi
    info "enable $unit"
    run sudo systemctl enable "$unit"
  done < <(read_list "$REPO/services/system.txt"; read_list "$HOSTDIR/services.txt")

  while read -r unit; do
    if systemctl --user is-enabled -q "$unit" 2>/dev/null; then continue; fi
    info "enable --user $unit"
    run systemctl --user enable "$unit"
  done < <(read_list "$REPO/services/user.txt"; read_list "$HOSTDIR/user-services.txt")

  # Lets docker run without sudo (root-equivalent; takes effect at next login).
  if getent group docker >/dev/null && ! id -nG "$USER" | grep -qw docker; then
    info "add $USER to the docker group (log out and back in)"
    run sudo usermod -aG docker "$USER"
  fi
}

# Secure Boot with our own keys (plus Microsoft's, which the NVIDIA card's
# option ROM and firmware updates are signed with). Every boot file is signed
# and verified *before* the keys are enrolled, so turning Secure Boot on in the
# firmware afterwards cannot leave an unsigned bootloader or kernel behind.
# sbctl's pacman and mkinitcpio hooks re-sign them on every upgrade.
step_secureboot() {
  info "Secure Boot"
  if ! command -v sbctl >/dev/null; then
    warn "sbctl is not installed: add it to hosts/$HOST/packages.txt and run '$0 packages'"
    return 1
  fi
  local status
  status="$(sudo sbctl status 2>&1 || true)"
  echo "$status" | sed 's/^/   /'

  # "Installed: ✓" in sbctl status only means /var/lib/sbctl exists, not the keys.
  if ! sudo test -f /var/lib/sbctl/keys/db/db.key; then
    info "create Secure Boot keys"
    run sudo sbctl create-keys
  fi

  local f
  for f in /boot/EFI/Linux/arch-linux.efi /boot/EFI/Linux/arch-linux-prev.efi \
    /boot/EFI/systemd/systemd-bootx64.efi /boot/EFI/BOOT/BOOTX64.EFI; do
    sudo test -f "$f" && run sudo sbctl sign -s "$f"
  done
  # Sources that systemd-boot-update / bootctl and fwupd copy to the ESP: they
  # use the .signed file when one exists.
  run sudo sbctl sign -s -o /usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed \
    /usr/lib/systemd/boot/efi/systemd-bootx64.efi
  if [[ -f /usr/lib/fwupd/efi/fwupdx64.efi ]]; then
    run sudo sbctl sign -s -o /usr/lib/fwupd/efi/fwupdx64.efi.signed /usr/lib/fwupd/efi/fwupdx64.efi
  fi

  if (( ! DRY )) && sudo sbctl verify 2>&1 | grep -q '✗'; then
    sudo sbctl verify
    warn "some EFI files are unsigned: keys not enrolled"
    return 1
  fi

  if [[ $status == *"Setup Mode:"*"Enabled"* ]]; then
    info "enroll keys (with Microsoft's)"
    run sudo sbctl enroll-keys --microsoft
    info "Now reboot into the firmware setup (F2) and turn Secure Boot on."
    info "If it does not boot: turn Secure Boot off there again, nothing else changes."
  else
    info "not in Setup Mode: keys not enrolled (already done, or clear the firmware keys first)"
  fi
}

step_status() {
  local listed
  listed="$( (listed_packages; pkgbuilds | cut -f2) | sort -u)"

  info "Installed explicitly but not in any list (add or remove them):"
  comm -23 <(pacman -Qqe | sort) <(echo "$listed") | sed 's/^/   /'

  info "Listed but not installed:"
  { pacman -T $listed || true; } | sed 's/^/   /'

  info "pkgbuilds/ packages at a different version than their PKGBUILD:"
  local dir name want have
  while IFS=$'\t' read -r dir name want; do
    have="$(pacman -Q "$name" 2>/dev/null | cut -d' ' -f2 || true)"
    [[ -n $have && $have != "$want" ]] && echo "   $name $have (PKGBUILD: $want)"
  done < <(pkgbuilds)

  info "/etc files that differ from the repo:"
  local src dst
  while IFS=$'\t' read -r src dst; do
    cmp -s "$src" "$dst" 2>/dev/null || echo "   $dst"
  done < <(etc_files)

  info "Home files not linked to the repo (an app may have replaced the link):"
  local pkg rel target
  for pkg in $(home_packages); do
    while read -r rel; do
      target="$HOME/$rel"
      if [[ ! -L $target || $(readlink -f "$target") != "$pkg/$rel" ]]; then
        echo "   ~/$rel"
      fi
    done < <(cd "$pkg" && find . -type f -printf '%P\n')
  done
}

# --- main -------------------------------------------------------------------

steps=()
for arg in "$@"; do
  case $arg in
    -n | --dry-run) DRY=1 ;;
    -h | --help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    packages | etc | home | services | status | secureboot) steps+=("$arg") ;;
    *) warn "unknown argument: $arg"; exit 1 ;;
  esac
done
(( ${#steps[@]} )) || steps=(packages etc home services)

[[ $EUID -ne 0 ]] || { warn "run as your user, not root (sudo is used where needed)"; exit 1; }
[[ -d $HOSTDIR ]] || warn "no hosts/$HOST directory: only common settings apply"

for s in "${steps[@]}"; do "step_$s"; done

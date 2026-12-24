# archfiles

Settings for my Arch Linux + Hyprland + Noctalia install. The repo holds
**only my changes** on top of what packages ship.

## Use

```sh
git clone <this repo> ~/archfiles && cd ~/archfiles
./install.sh --dry-run      # show what would happen
./install.sh                # packages -> etc -> home -> services
./install.sh home           # run a single step
./install.sh status         # drift: unlisted packages, changed /etc, broken links
```

Run it as your user; it calls `sudo` itself. It is safe to re-run.

### Updating

```sh
paru -Syu        # system + AUR packages
mise upgrade     # dev tools from ~/.config/mise/config.toml (claude, codex, node, uv…)
```

`install.sh` never upgrades anything; it only installs what is missing.
The exception is `pkgbuilds/`: `paru -Syu` does not see those, so `install.sh packages`
rebuilds one whenever its PKGBUILD's version differs from the installed one.
To update one, bump `pkgver` (reset `pkgrel=1`), run `updpkgsums` in its folder,
then `./install.sh packages`.

## Machines

| Host | Hardware | Extras |
|---|---|---|
| `flanker` | ASUS TUF A15 laptop, AMD + NVIDIA, LUKS | keyboard RGB, Secure Boot |
| `felon` | MacBook, Intel | FacetimeHD webcam, Thunderbolt |
| `fulcrum` | Gaming desktop, AMD + NVIDIA | Steam, gamemode, MangoHud, gamescope, ollama (CUDA) |

The host is read from `/etc/hostname`; `ARCHFILES_HOST=<name>` overrides it.
Steam and `lib32-*` packages need `[multilib]`: `install.sh` turns it on in
`pacman.conf` when a host lists any of them.

## Layout

| Path | What | How it is applied |
|---|---|---|
| `packages/*.txt` | Curated package lists (repo + AUR) | `paru -S --needed` |
| `pkgbuilds/<name>/` | Packages in no repo (e.g. Omarchy's Folio) | `makepkg -si` in a temp copy |
| `etc/` | System files, mirrors `/etc` | copied with sudo, original kept as `*.archfiles.bak` |
| `home/<app>/` | One stow package per app, mirrors `~` | symlinked by `stow --no-folding` |
| `services/*.txt` | systemd units to enable | `systemctl enable` (not started) |
| `hosts/<hostname>/` | Per-machine packages, services, `user-services.txt`, `etc/`, `home/` | added on that host only |

Per-machine Hyprland settings are in `home/hypr/.config/hypr/hosts/<hostname>.lua`.

## How overrides work

- **Hyprland**: `hyprland.lua` loads the shipped `/usr/share/hypr/hyprland.lua`,
  then `overrides.lua`, then `hosts/<hostname>.lua`. To change a default bind:
  `hl.unbind("SUPER + C")` then `hl.bind(...)`. Check with
  `Hyprland --verify-config` and `hyprctl binds`.
  After a Hyprland upgrade, a changed upstream default can change behaviour
  (it is not visible in `git diff`, the change is in `/usr/share`). Run
  `Hyprland --verify-config` and watch for Hyprland's config error banner.
- **Noctalia**: loads every `~/.config/noctalia/*.toml` (tracked), then the GUI's
  `~/.local/state/noctalia/settings.toml` (not tracked). Changes made in the GUI
  are not in git until copied into `home/noctalia/.config/noctalia/settings.toml`.
- **makepkg / mkinitcpio**: drop-ins in `etc/*.conf.d/`, the package's main file stays stock.
- **pacman.conf, locale.gen, keyboard, snapper**: no drop-in support, so
  `install.sh` makes small idempotent edits (see `step_etc`).
- **Neovim**: LazyVim already works this way (`lua/plugins/*.lua` override LazyVim).

## Boot and login

Boot settings (mkinitcpio hooks, kernel command line, splash) are per host, in
`hosts/<hostname>/etc/`. On an encrypted machine the hooks **must** include
`encrypt`; `install.sh` refuses to rebuild the boot image otherwise.

`flanker`: Plymouth asks for the disk password (theme:
`pkgbuilds/plymouth-theme-omarchy-arch`), then `hyprland-autologin.service` starts
Hyprland. There is no greeter. If a new boot image fails, hold Space at power-on
and pick `arch-linux-prev.efi`, the image from before the last rebuild by `install.sh`
(it stops being useful once the kernel has been upgraded).

## Secure Boot

`./install.sh secureboot` (never part of a normal run) creates sbctl keys, signs the
UKIs, systemd-boot and fwupd, checks that nothing on the ESP is unsigned, and only
then enrolls the keys together with Microsoft's (the NVIDIA card's option ROM needs
them). The firmware must be in Setup Mode. Afterwards turn Secure Boot on in the
firmware (F2). sbctl's hooks re-sign everything on upgrades; `sudo sbctl verify`
checks. If a boot ever fails, turning Secure Boot off in the firmware undoes it.

## Firewall

`etc/nftables.conf` drops all incoming traffic except replies, loopback, ICMP and
LocalSend (port 53317, private networks only). It is loaded by `nftables.service`
at boot; `install.sh` copies the file but never reloads it for you.

```sh
sudo nft -c -f /etc/nftables.conf        # syntax check
sudo systemctl restart nftables          # apply
sudo systemctl stop nftables             # emergency off: flushes the ruleset
sudo nft list ruleset                    # what is active; the counters show drops
```

To expose a service, add e.g. `tcp dport 22 accept` to the input chain.

## Not tracked on purpose

- Browser/GIMP/Obsidian/Telegram/Thunderbird/OBS profiles: runtime state, use their own sync.
- Files Noctalia generates (themes, `hypr/noctalia.lua`, `nvim/lua/matugen.lua`, gtk/qt colours).
- `/etc/fstab`, `/etc/hostname`: created by the installer.
- Secrets. Git identity goes in `~/.gitconfig.local`.

## Gotchas

- Stow never links `.gitignore` files, so none are kept under `home/`.
- Some apps save by replacing the file, which turns the symlink into a plain file
  (e.g. `mimeapps.list`, `starship.toml` when Noctalia writes its palette).
  `./install.sh status` lists them. Copy the file into the repo, then `./install.sh home`.
- New package installed? `./install.sh status` shows it; add it to a list or remove it.

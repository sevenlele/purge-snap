# purge-snap

Completely remove Ubuntu Snap and prevent it from coming back.

## Why?

Snap is Ubuntu's universal package system, but many users prefer alternatives:

- **Slow first launch** (SquashFS mount overhead)
- **Automatic updates** you can't control
- **Centralized** store controlled by Canonical
- **Loopback mounts** cluttering `mount` output
- **Disk space** waste from snap revisions

This script cleanly removes Snap and sets up alternatives so your system keeps working.

## What it does

| Step | Action |
|------|--------|
| 1 | Stop all Snap services and unmount |
| 2 | Remove all Snap packages (including core) |
| 3 | Stop, disable, and mask snapd services |
| 4 | Purge snapd via APT |
| 5 | Clean up all Snap directories |
| 6 | Set APT pin to block snapd reinstall |
| 7 | Remove Snap APT sources |
| 8 | Fix .deb double-click install (installs gdebi or fallback) |

## Quick Start

```bash
# Download
git clone https://github.com/sevenlele/purge-snap.git
cd purge-snap

# Preview (dry run — shows what would happen)
sudo bash purge-snap.sh --dry-run

# Run it
sudo bash purge-snap.sh

# Run with Flatpak as alternative software source
sudo bash purge-snap.sh --with-flatpak

# Skip confirmation prompt
sudo bash purge-snap.sh --yes
```

## Options

| Option | Description |
|--------|-------------|
| `--with-flatpak` | Install Flatpak + Flathub as alternative |
| `--dry-run` | Preview changes without making them |
| `--yes`, `-y` | Skip confirmation prompt |
| `--restore` | Undo: reinstall snapd and remove APT pin |
| `--version`, `-v` | Show version |
| `--help`, `-h` | Show help |

## .deb Install Fix

Ubuntu's default .deb double-click installer is the Snap version of GNOME Software Center. After removing Snap, this breaks.

The script automatically installs a replacement with a 4-level fallback:

1. **gdebi** from APT (most Ubuntu versions)
2. **gdebi** downloaded from Ubuntu mirrors
3. **eddy** (elementary OS deb installer)
4. **DIY zenity installer** (always works)

## Undo / Restore

Changed your mind? One command to bring Snap back:

```bash
sudo bash purge-snap.sh --restore
```

## Compatibility

- ✅ Ubuntu 22.04 LTS
- ✅ Ubuntu 24.04 LTS
- ✅ Ubuntu 24.10
- ✅ Ubuntu 26.04 LTS
- ⚠️ Ubuntu-based distros (Mint, Pop!_OS, etc.) — should work, but not primary target
- ❌ Non-Ubuntu distros (Debian, Fedora, Arch, etc.) — not supported

## Safety

- **Dry-run mode**: Preview everything before committing
- **Confirmation prompt**: Destructive actions require explicit confirmation
- **Logging**: All operations logged to `/var/log/purge-snap.log`
- **Restore mode**: Easy undo if you change your mind
- **Distro check**: Warns if not running Ubuntu
- **Graceful failures**: Each step continues even if individual commands fail

## License

MIT

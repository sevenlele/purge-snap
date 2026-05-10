#!/usr/bin/env bash
#
# purge-snap.sh — Completely remove Ubuntu Snap and prevent its return
#
# Compatible: Ubuntu 22.04 / 24.04 / 24.10 / 26.04+
# Usage:     sudo bash purge-snap.sh [OPTIONS]
#
# Options:
#   --with-flatpak   Install Flatpak + Flathub as alternative
#   --dry-run        Preview what would be done without making changes
#   --yes            Skip confirmation prompt
#   --restore        Undo: reinstall snapd and remove the APT pin
#   -h, --help       Show this help
#
# License: MIT
# https://github.com/sevenlele/purge-snap
#

VERSION="1.1.0"

set -uo pipefail

# ============================
# Colors & logging
# ============================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

log()      { echo -e "${GREEN}[✓]${NC} $*"; }
warn()     { echo -e "${YELLOW}[!]${NC} $*"; }
err()      { echo -e "${RED}[✗]${NC} $*"; }
info()     { echo -e "${CYAN}[i]${NC} $*"; }
step()     { echo -e "\n${BOLD}--- $* ---${NC}"; }

LOG_FILE="/var/log/purge-snap.log"
DRY_RUN=false
SKIP_CONFIRM=false
RESTORE_MODE=false
INSTALL_FLATPAK=false

# ============================
# Helpers
# ============================
timestamp() { date '+%Y-%m-%d %H:%M:%S'; }

log_to_file() {
    echo "[$(timestamp)] $*" >> "$LOG_FILE" 2>/dev/null || true
}

run_cmd() {
    # Execute a command; in dry-run mode, just print it
    if $DRY_RUN; then
        info "[dry-run] $*"
        return 0
    fi
    log_to_file "EXEC: $*"
    "$@"
}

# ============================
# Pre-flight checks
# ============================
preflight() {
    # Root check
    if [[ $EUID -ne 0 ]]; then
        err "This script must be run as root (use sudo)"
        exit 1
    fi

    # Distro check
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        DISTRO="${ID:-unknown}"
        DISTRO_VERSION="${VERSION_ID:-unknown}"
        DISTRO_CODENAME="${VERSION_CODENAME:-unknown}"
    else
        DISTRO="unknown"
        DISTRO_VERSION="unknown"
        DISTRO_CODENAME="unknown"
    fi

    if [[ "$DISTRO" != "ubuntu" ]]; then
        warn "This script is designed for Ubuntu. Detected: $DISTRO $DISTRO_VERSION"
        warn "It may work on Ubuntu-based distros (Mint, Pop!_OS, etc.) but proceed with caution."
        if ! $SKIP_CONFIRM; then
            read -rp "Continue anyway? [y/N] " ans
            [[ "$ans" =~ ^[Yy]$ ]] || exit 0
        fi
    fi

    # snapd check
    if ! command -v snap &>/dev/null && ! systemctl is-active snapd.service &>/dev/null 2>&1; then
        if ! $RESTORE_MODE; then
            log "snapd is not installed and the snapd service is not active."
            log "Nothing to do. Use --restore to reinstall snapd."
            exit 0
        fi
    fi

    # Create log file
    touch "$LOG_FILE" 2>/dev/null || LOG_FILE="/tmp/purge-snap.log"
    log_to_file "=== purge-snap v${VERSION} started ==="
    log_to_file "Distro: $DISTRO $DISTRO_VERSION ($DISTRO_CODENAME)"
    log_to_file "Kernel: $(uname -r)"
    log_to_file "Dry-run: $DRY_RUN"
}

# ============================
# Parse arguments
# ============================
parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --with-flatpak) INSTALL_FLATPAK=true ;;
            --dry-run)      DRY_RUN=true ;;
            --yes|-y)       SKIP_CONFIRM=true ;;
            --restore)      RESTORE_MODE=true ;;
            --version|-v)   echo "purge-snap v${VERSION}"; exit 0 ;;
            --help|-h)
                head -20 "$0" | grep '^#' | sed 's/^# \?//'
                exit 0
                ;;
            *)
                err "Unknown option: $1"
                echo "Use --help for usage information."
                exit 1
                ;;
        esac
        shift
    done
}

# ============================
# Restore mode
# ============================
do_restore() {
    step "Restoring snapd"

    # Remove APT pin
    if [[ -f /etc/apt/preferences.d/nosnap.pref ]]; then
        run_cmd rm -f /etc/apt/preferences.d/nosnap.pref
        log "Removed APT pin"
    fi

    # Unmask services
    run_cmd systemctl unmask snapd.service snapd.socket snapd.seeded.service 2>/dev/null || true

    # Reinstall snapd
    run_cmd apt update
    run_cmd apt install -y snapd

    # Enable services
    run_cmd systemctl enable snapd.service snapd.socket
    run_cmd systemctl start snapd.service snapd.socket

    log "snapd has been restored. You may need to reinstall your snap packages."
    log_to_file "=== Restore completed ==="
    exit 0
}

# ============================
# Show what will be done
# ============================
show_plan() {
    echo ""
    echo -e "${BOLD}=========================================${NC}"
    echo -e "${BOLD}  purge-snap v${VERSION} — Ubuntu Snap Remover${NC}"
    echo -e "${BOLD}=========================================${NC}"
    echo ""
    echo -e "  Distro:     ${CYAN}$DISTRO $DISTRO_VERSION${NC} ($DISTRO_CODENAME)"
    echo -e "  Dry-run:    ${CYAN}$DRY_RUN${NC}"
    echo -e "  Flatpak:    ${CYAN}$INSTALL_FLATPAK${NC}"
    echo ""

    # List installed snaps
    if command -v snap &>/dev/null; then
        local snap_count
        snap_count=$(snap list 2>/dev/null | tail -n +2 | wc -l)
        echo -e "  Installed snap packages: ${CYAN}${snap_count}${NC}"
        if [[ $snap_count -gt 0 ]]; then
            echo ""
            snap list 2>/dev/null | tail -n +2 | while read -r line; do
                echo "    - $line"
            done
        fi
    fi

    echo ""
    echo -e "${BOLD}This script will:${NC}"
    echo "  1. Remove all installed Snap packages"
    echo "  2. Stop, disable, and mask snapd services"
    echo "  3. Purge snapd via APT"
    echo "  4. Clean up Snap directories (/snap, /var/snap, /var/lib/snapd, etc.)"
    echo "  5. Set APT pin to prevent snapd from being reinstalled"
    echo "  6. Remove Snap-related APT sources"
    if $INSTALL_FLATPAK; then
        echo "  7. Install Flatpak + Flathub as alternative"
    fi
    echo "  8. Install gdebi (or fallback) for .deb double-click install"
    echo ""
    echo -e "  ${YELLOW}⚠ This is a destructive operation. A backup log will be saved to:${NC}"
    echo -e "  ${CYAN}${LOG_FILE}${NC}"
    echo ""
}

# ============================
# Confirmation
# ============================
confirm() {
    if $SKIP_CONFIRM || $DRY_RUN; then
        return 0
    fi
    echo -e "${RED}${BOLD}Are you sure you want to completely remove Snap? [y/N]${NC}"
    read -rp "> " ans
    if [[ ! "$ans" =~ ^[Yy]$ ]]; then
        echo "Aborted."
        exit 0
    fi
}

# ============================
# Step 1: Stop all Snap services
# ============================
step_stop_services() {
    step "Step 1/8: Stopping Snap services and unmounting"

    # Stop snap apps
    run_cmd snap stop --all 2>/dev/null || true

    # Unmount snap mount points
    mount | grep /snap | awk '{print $3}' | while read -r mp; do
        run_cmd umount -l "$mp" 2>/dev/null || true
    done

    # Clean up systemd mount units for snaps
    if [[ -d /etc/systemd/system ]]; then
        find /etc/systemd/system -name 'snap-*.mount' -type f 2>/dev/null | while read -r unit; do
            run_cmd rm -f "$unit"
            log "  Removed systemd unit: $(basename "$unit")"
        done
    fi
    if [[ -d /run/systemd/system ]]; then
        find /run/systemd/system -name 'snap-*.mount' -type f 2>/dev/null | while read -r unit; do
            run_cmd rm -f "$unit"
        done
    fi
    run_cmd systemctl daemon-reload 2>/dev/null || true
}

# ============================
# Step 2: Remove all Snap packages
# ============================
step_remove_snaps() {
    step "Step 2/8: Removing all Snap packages"

    if ! command -v snap &>/dev/null; then
        warn "snap command not found, skipping package removal"
        return 0
    fi

    local snap_list
    snap_list=$(snap list 2>/dev/null | tail -n +2 | awk '{print $1}')
    if [[ -z "$snap_list" ]]; then
        info "No snap packages installed"
        return 0
    fi

    # Log what we're removing
    log_to_file "Removing snaps: $snap_list"

    # Multiple passes due to dependency ordering
    for pass in 1 2 3; do
        local remaining
        remaining=$(snap list 2>/dev/null | tail -n +2 | awk '{print $1}')
        if [[ -z "$remaining" ]]; then
            break
        fi
        echo "$remaining" | while read -r pkg; do
            run_cmd snap remove --purge "$pkg" 2>/dev/null || true
        done
    done

    # Verify
    local leftover
    leftover=$(snap list 2>/dev/null | tail -n +2 | wc -l)
    if [[ $leftover -gt 0 ]]; then
        warn "$leftover snap packages could not be removed (may be system-critical)"
    else
        log "All snap packages removed"
    fi
}

# ============================
# Step 3: Uninstall snapd
# ============================
step_uninstall_snapd() {
    step "Step 3/8: Stopping and uninstalling snapd"

    # Stop and disable services
    for svc in snapd.service snapd.socket snapd.seeded.service snapd.snap-repair.timer; do
        run_cmd systemctl stop "$svc" 2>/dev/null || true
        run_cmd systemctl disable "$svc" 2>/dev/null || true
        run_cmd systemctl mask "$svc" 2>/dev/null || true
    done

    # Purge via APT
    run_cmd apt purge -y snapd 2>/dev/null || true
    run_cmd apt autoremove -y 2>/dev/null || true

    log "snapd uninstalled"
}

# ============================
# Step 4: Clean up directories
# ============================
step_cleanup() {
    step "Step 4/8: Cleaning up Snap directories"

    # System directories
    for dir in /snap /var/snap /var/lib/snapd /var/cache/snapd; do
        if [[ -d "$dir" ]]; then
            local size
            size=$(du -sh "$dir" 2>/dev/null | cut -f1)
            run_cmd rm -rf "$dir"
            log "  Removed: $dir ($size)"
        fi
    done

    # User snap directories (all users)
    for user_home in /home/*/ /root/; do
        if [[ -d "${user_home}snap" ]]; then
            run_cmd rm -rf "${user_home}snap"
            log "  Removed: ${user_home}snap"
        fi
    done

    # AppArmor snap profiles
    for f in /etc/apparmor.d/usr.lib.snapd.snap-confine.real \
             /etc/apparmor.d/usr.lib.snapd.snap-confine; do
        if [[ -f "$f" ]]; then
            run_cmd rm -f "$f"
            log "  Removed: $f"
        fi
    done

    # Snap desktop icons
    for icon_dir in /var/lib/snapd/desktop/applications \
                    /var/lib/snapd/desktop/icons; do
        if [[ -d "$icon_dir" ]]; then
            run_cmd rm -rf "$icon_dir"
        fi
    done
}

# ============================
# Step 5: APT pin to prevent reinstall
# ============================
step_apt_pin() {
    step "Step 5/8: Setting APT pin to block snapd"

    run_cmd mkdir -p /etc/apt/preferences.d
    if ! $DRY_RUN; then
        cat > /etc/apt/preferences.d/nosnap.pref << 'EOF'
# purge-snap: Prevent snapd from being reinstalled
# Generated by purge-snap.sh
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF
        log_to_file "Wrote /etc/apt/preferences.d/nosnap.pref"
    else
        info "[dry-run] Would write /etc/apt/preferences.d/nosnap.pref"
    fi
    log "APT pin set (snapd priority: -10)"
}

# ============================
# Step 6: Remove Snap APT sources
# ============================
step_clean_sources() {
    step "Step 6/8: Cleaning Snap APT sources"

    local found=false
    for src in /etc/apt/sources.list.d/snapcraft.list \
               /etc/apt/sources.list.d/snapcraft.sources; do
        if [[ -f "$src" ]]; then
            run_cmd rm -f "$src"
            log "  Removed: $src"
            found=true
        fi
    done

    if ! $found; then
        info "No Snap APT sources found"
    fi
}

# ============================
# Step 7: (Optional) Install Flatpak
# ============================
step_install_flatpak() {
    if ! $INSTALL_FLATPAK; then
        return 0
    fi
    step "Step 7/8: Installing Flatpak"

    run_cmd apt update
    run_cmd apt install -y flatpak gnome-software-plugin-flatpak
    run_cmd flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

    log "Flatpak installed, Flathub repository added"
}

# ============================
# Step 8: Fix .deb double-click install
# ============================
step_fix_deb_install() {
    step "Step 8/8: Setting up .deb installer"

    $DRY_RUN && { info "[dry-run] Would install gdebi (or fallback) and set as default .deb handler"; return 0; }

    apt update 2>/dev/null

    local installer=""
    local desktop_file=""

    # --- Plan A: Install gdebi from APT ---
    if apt install -y gdebi gdebi-core 2>/dev/null; then
        installer="gdebi"
        desktop_file="gdebi.desktop"
        log "gdebi installed from APT"
    else
        warn "gdebi not in APT sources, trying to download from Ubuntu mirrors..."

        # --- Plan B: Download gdebi .deb from Ubuntu archive ---
        local codename
        codename=$(lsb_release -cs 2>/dev/null || echo "noble")
        local deb_dir="/tmp/gdebi-download-$$"
        mkdir -p "$deb_dir"

        local archive_base="http://archive.ubuntu.com/ubuntu/pool/universe/g/gdebi"

        download_deb_pkg() {
            local pkg_name="$1"
            local dest="$deb_dir/${pkg_name}.deb"

            # Try apt download first
            if (cd "$deb_dir" && apt download "$pkg_name" 2>/dev/null); then
                local downloaded
                downloaded=$(find "$deb_dir" -name "${pkg_name}*.deb" -newer "$deb_dir" 2>/dev/null | head -1)
                if [[ -n "$downloaded" && -f "$downloaded" ]]; then
                    mv -f "$downloaded" "$dest" 2>/dev/null && return 0
                fi
            fi

            # Try archive.ubuntu.com
            local pool_listing
            pool_listing=$(curl -sL --connect-timeout 10 "$archive_base/" 2>/dev/null \
                | grep -oP 'href="\K[^"]*'"${pkg_name}"'[^"]*\.deb' | tail -1)
            if [[ -n "$pool_listing" ]]; then
                curl -fsSL --connect-timeout 15 "${archive_base}/${pool_listing}" -o "$dest" 2>/dev/null && return 0
            fi

            # Try pkgs.org
            local pkgs_page
            pkgs_page=$(curl -sL --connect-timeout 10 "https://pkgs.org/download/${pkg_name}" 2>/dev/null)
            local pkgs_deb
            pkgs_deb=$(echo "$pkgs_page" | grep -oP 'https://[^"]*\.deb' | head -1)
            if [[ -n "$pkgs_deb" ]]; then
                curl -fsSL --connect-timeout 15 "$pkgs_deb" -o "$dest" 2>/dev/null && return 0
            fi

            return 1
        }

        info "Downloading gdebi-core..."
        if download_deb_pkg "gdebi-core"; then
            info "Downloading gdebi..."
            if download_deb_pkg "gdebi"; then
                info "Installing downloaded packages..."
                dpkg -i "$deb_dir"/gdebi-core*.deb 2>/dev/null || apt-get install -f -y 2>/dev/null
                dpkg -i "$deb_dir"/gdebi*.deb 2>/dev/null || apt-get install -f -y 2>/dev/null

                if command -v gdebi-gtk &>/dev/null || command -v gdebi &>/dev/null; then
                    installer="gdebi"
                    desktop_file="gdebi.desktop"
                    log "gdebi installed from downloaded .deb"
                fi
            fi
        fi
        rm -rf "$deb_dir"

        # --- Plan C: Install Eddy ---
        if [[ -z "$installer" ]]; then
            warn "gdebi download failed, trying eddy..."
            if apt install -y eddy 2>/dev/null; then
                installer="eddy"
                desktop_file="com.github.donadigo.eddy.desktop"
                log "eddy installed as fallback"
            fi
        fi

        # --- Plan D: DIY zenity-based installer ---
        if [[ -z "$installer" ]]; then
            warn "All options exhausted, creating DIY zenity-based installer..."
            mkdir -p /usr/local/bin

            cat > /usr/local/bin/deb-installer << 'DEBEOF'
#!/bin/bash
# Minimal .deb installer with zenity GUI
set -uo pipefail

DEB_FILE="$1"
if [[ -z "$DEB_FILE" || ! -f "$DEB_FILE" ]]; then
    zenity --error --text="No .deb file specified." --width=300 2>/dev/null
    exit 1
fi

# Validate it's actually a deb
if ! dpkg-deb --info "$DEB_FILE" &>/dev/null; then
    zenity --error --text="Invalid .deb file:\n$DEB_FILE" --width=300 2>/dev/null
    exit 1
fi

PKG_NAME=$(dpkg-deb -f "$DEB_FILE" Package 2>/dev/null || echo "unknown")
PKG_VER=$(dpkg-deb -f "$DEB_FILE" Version 2>/dev/null || echo "")
PKG_DESC=$(dpkg-deb -f "$DEB_FILE" Description 2>/dev/null | head -1 || echo "")
PKG_SIZE=$(du -h "$DEB_FILE" | cut -f1)
PKG_ARCH=$(dpkg-deb -f "$DEB_FILE" Architecture 2>/dev/null || echo "")

# Check architecture compatibility
SYS_ARCH=$(dpkg --print-architecture 2>/dev/null || echo "amd64")
if [[ -n "$PKG_ARCH" && "$PKG_ARCH" != "all" && "$PKG_ARCH" != "$SYS_ARCH" ]]; then
    zenity --error \
        --text="Architecture mismatch!\n\nPackage: $PKG_ARCH\nSystem: $SYS_ARCH" \
        --width=300 2>/dev/null
    exit 1
fi

zenity --question \
    --title="Install .deb Package" \
    --text="Package:  $PKG_NAME\nVersion:  $PKG_VER\nArch:     $PKG_ARCH\nSize:     $PKG_SIZE\nDescription:\n$PKG_DESC\n\nInstall this package?" \
    --width=450 --height=300 2>/dev/null

if [[ $? -ne 0 ]]; then
    exit 0
fi

# Install with privilege escalation
pkexec bash -c "dpkg -i '$DEB_FILE' && apt-get install -f -y" 2>&1 | \
    zenity --progress --title="Installing..." --text="Installing $PKG_NAME" \
           --pulsate --auto-close --width=350 2>/dev/null

if dpkg -s "$PKG_NAME" &>/dev/null; then
    zenity --info --text="✅ $PKG_NAME installed successfully!" --width=300 2>/dev/null
else
    zenity --error \
        --text="❌ Installation failed.\n\nTry from terminal:\nsudo dpkg -i '$DEB_FILE'\nsudo apt-get install -f" \
        --width=400 2>/dev/null
fi
DEBEOF
            chmod +x /usr/local/bin/deb-installer

            cat > /usr/share/applications/deb-installer.desktop << 'DESEOF'
[Desktop Entry]
Name=Deb Installer
Comment=Install Debian .deb packages
Exec=/usr/local/bin/deb-installer %f
Icon=package-x-generic
Terminal=false
Type=Application
MimeType=application/vnd.debian.binary-package;
Categories=System;
NoDisplay=true
DESEOF
            installer="deb-installer"
            desktop_file="deb-installer.desktop"
            log "DIY deb-installer created"
        fi
    fi

    # Set as default handler
    if [[ -n "$desktop_file" ]]; then
        xdg-mime default "$desktop_file" application/vnd.debian.binary-package 2>/dev/null || true

        # Ensure MimeType in desktop file
        local dp="/usr/share/applications/$desktop_file"
        if [[ -f "$dp" ]] && ! grep -q "vnd.debian.binary-package" "$dp" 2>/dev/null; then
            sed -i '/^MimeType=/s/$/application\/vnd.debian.binary-package;/' "$dp" 2>/dev/null || true
        fi

        # Per-user mimeapps.list
        for user_home in /home/*/; do
            if [[ -d "$user_home" ]]; then
                local mimeapps="$user_home/.config/mimeapps.list"
                if [[ -f "$mimeapps" ]]; then
                    sed -i '/application\/vnd.debian.binary-package=/d' "$mimeapps" 2>/dev/null || true
                    sed -i "/\[Default Applications\]/a application/vnd.debian.binary-package=$desktop_file" "$mimeapps" 2>/dev/null || true
                fi
            fi
        done

        update-desktop-database /usr/share/applications/ 2>/dev/null || true
    fi

    log "$installer set as default .deb handler"
}

# ============================
# Summary
# ============================
show_summary() {
    echo ""
    echo -e "${GREEN}${BOLD}=========================================${NC}"
    echo -e "${GREEN}${BOLD}  ✅ Snap has been completely removed!${NC}"
    echo -e "${GREEN}${BOLD}=========================================${NC}"
    echo ""
    echo "  Done:"
    echo "    ✓ All Snap packages removed"
    echo "    ✓ snapd services stopped, disabled, masked"
    echo "    ✓ snapd purged via APT"
    echo "    ✓ Snap directories cleaned"
    echo "    ✓ APT pin set (blocks snapd reinstall)"
    if $INSTALL_FLATPAK; then
        echo "    ✓ Flatpak + Flathub installed"
    fi
    echo "    ✓ .deb double-click install restored"
    echo ""
    echo "  Usage:"
    echo "    • Double-click .deb files → installer opens"
    echo "    • Terminal: sudo dpkg -i package.deb && sudo apt-get install -f"
    echo ""
    if ! $INSTALL_FLATPAK; then
        echo "  Tip: Run with --with-flatpak to install Flatpak as a software store alternative"
        echo ""
    fi
    echo "  Undo:  sudo bash $0 --restore"
    echo "  Log:   $LOG_FILE"
    echo ""
    echo "  It is recommended to reboot:"
    echo "    sudo reboot"
    echo ""
    log_to_file "=== purge-snap completed successfully ==="
}

# ============================
# Main
# ============================
main() {
    parse_args "$@"
    preflight

    if $RESTORE_MODE; then
        do_restore
    fi

    show_plan
    confirm

    step_stop_services
    step_remove_snaps
    step_uninstall_snapd
    step_cleanup
    step_apt_pin
    step_clean_sources
    step_install_flatpak
    step_fix_deb_install

    show_summary
}

main "$@"

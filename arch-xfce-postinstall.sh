#!/usr/bin/env bash
set -e

# Helper function for interactive Y/n prompts (defaults to Yes on Enter)
ask_yes_no() {
    local prompt="$1"
    local reply
    while true; do
        read -r -p "$prompt [Y/n]: " reply
        case "${reply:-Y}" in
            [Yy]* ) return 0 ;;
            [Nn]* ) return 1 ;;
            * ) echo "Please answer y or n." ;;
        esac
    done
}

# Ensure script is run as a regular user (makepkg cannot run as root)
if [ "$EUID" -eq 0 ]; then
    echo "Error: Please run this script as your regular user (with sudo privileges), not as root."
    exit 1
fi

clear
echo "=========================================================="
echo "   Interactive Minimal Xfce & Post-Install Setup (Arch)   "
echo "=========================================================="
echo "Detected OS: Arch Linux"
echo ""

if ! ask_yes_no "Do you want to proceed with the interactive setup?"; then
    echo "Setup cancelled."
    exit 0
fi

# --- 1. Pacman Tweaks & System Update ---
echo ""
echo "=== 1. Pacman Tweaks & System Update ==="
if ask_yes_no "Enable pacman Color/ParallelDownloads and run full system update?"; then
    sudo sed -i 's/^#Color/Color/' /etc/pacman.conf
    sudo sed -i 's/^#ParallelDownloads/ParallelDownloads/' /etc/pacman.conf
    sudo pacman -Syu --noconfirm
fi

# --- 2. Firmware, Microcode, ZRAM & Laptop Power Tools ---
echo ""
echo "=== 2. Firmware, Microcode, ZRAM & Laptop Power Tools ==="
if ask_yes_no "Install linux-firmware, CPU microcode, TLP, and zram-generator?"; then
    echo "Select CPU Microcode:"
    echo "  1) intel-ucode (Intel CPUs)"
    echo "  2) amd-ucode (AMD CPUs)"
    echo "  3) Skip microcode"
    read -r -p "Enter choice [1-3] (default: 1): " UCODE_CHOICE
    case "${UCODE_CHOICE:-1}" in
        1) UCODE_PKG="intel-ucode" ;;
        2) UCODE_PKG="amd-ucode" ;;
        *) UCODE_PKG="" ;;
    esac

    # shellcheck disable=SC2086
    sudo pacman -S --needed --noconfirm \
        linux-firmware \
        $UCODE_PKG \
        tlp \
        tlp-rdw \
        zram-generator

    sudo systemctl enable tlp

    sudo bash -c 'cat > /etc/systemd/zram-generator.conf << EOF
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF'
    sudo systemctl daemon-reload
    sudo systemctl start /dev/zram0 || true
fi

# --- 3. Minimal Xfce Core, PipeWire Audio & LightDM ---
echo ""
echo "=== 3. Minimal Xfce Core, PipeWire Audio & LightDM ==="
if ask_yes_no "Install Minimal Xfce desktop, LightDM, PipeWire audio & essentials?"; then
    sudo pacman -S --needed --noconfirm \
        xorg-server \
        xorg-xinit \
        xfce4 \
        xfce4-whiskermenu-plugin \
        xfce4-pulseaudio-plugin \
        xfce4-weather-plugin \
        xfce4-notifyd \
        xfce4-screenshooter \
        xfce4-screensaver \
        lightdm \
        lightdm-gtk-greeter \
        lightdm-gtk-greeter-settings \
        network-manager-applet \
        pipewire \
        pipewire-alsa \
        pipewire-pulse \
        wireplumber \
        pavucontrol \
        polkit-gnome \
        xdg-user-dirs \
        xdg-utils \
        noto-fonts \
        noto-fonts-emoji \
        menulibre \
        mugshot
fi

# --- 4. Personal CLI & GUI Apps ---
echo ""
echo "=== 4. Personal CLI & GUI Apps ==="
if ask_yes_no "Install your personal CLI & GUI apps (mpv, git, geany, gparted, etc.)?"; then
    sudo pacman -S --needed --noconfirm \
        base-devel \
        7zip \
        unrar \
        bleachbit \
        util-linux \
        conky \
        curl \
        flatpak \
        fzf \
        galculator \
        geany \
        github-cli \
        git \
        gparted \
        gvfs \
        gvfs-mtp \
        gvfs-smb \
        htop \
        jq \
        make \
        mpv \
        numlockx \
        redshift \
        thunar-volman \
        thunar-archive-plugin \
        tumbler \
        unzip \
        viewnior \
        xarchiver
fi

# --- 5. Optional AUR Helper (yay-bin) ---
echo ""
echo "=== 5. AUR Helper (yay) ==="
if ask_yes_no "Install yay (AUR helper) for AUR packages like firefox-esr-bin?"; then
    if ! command -v yay >/dev/null 2>&1; then
        sudo pacman -S --needed --noconfirm git base-devel
        TMP_YAY=$(mktemp -d)
        git clone https://aur.archlinux.org/yay-bin.git "$TMP_YAY/yay-bin"
        (cd "$TMP_YAY/yay-bin" && makepkg -si --noconfirm)
        rm -rf "$TMP_YAY"
    else
        echo "yay is already installed."
    fi
fi

# --- 6. Web Browsers ---
echo ""
echo "=== 6. Web Browsers ==="
echo "Select which browser(s) you would like to install:"
echo "  1) LibreWolf only (official extra repo)"
echo "  2) Firefox Release only (official extra repo)"
echo "  3) Firefox ESR only (firefox-esr-bin via AUR)"
echo "  4) LibreWolf + Firefox Release (official repos)"
echo "  5) LibreWolf + Firefox ESR"
echo "  6) Skip browser installation"
read -r -p "Enter your choice [1-6] (default: 4): " BROWSER_CHOICE
BROWSER_CHOICE="${BROWSER_CHOICE:-4}"

install_librewolf() {
    echo "-> Installing LibreWolf from official extra repo..."
    sudo pacman -S --needed --noconfirm librewolf
}

install_firefox_release() {
    echo "-> Installing Firefox Release from official extra repo..."
    sudo pacman -S --needed --noconfirm firefox
}

install_firefox_esr() {
    echo "-> Installing Firefox ESR (firefox-esr-bin) from AUR..."
    if command -v yay >/dev/null 2>&1; then
        yay -S --needed --noconfirm firefox-esr-bin
    else
        sudo pacman -S --needed --noconfirm git base-devel
        TMP_ESR=$(mktemp -d)
        git clone https://aur.archlinux.org/firefox-esr-bin.git "$TMP_ESR/firefox-esr-bin"
        (cd "$TMP_ESR/firefox-esr-bin" && makepkg -si --noconfirm)
        rm -rf "$TMP_ESR"
    fi
}

case "$BROWSER_CHOICE" in
    1) install_librewolf ;;
    2) install_firefox_release ;;
    3) install_firefox_esr ;;
    4) install_librewolf; install_firefox_release ;;
    5) install_librewolf; install_firefox_esr ;;
    6) echo "Skipping browser installation." ;;
    *) echo "Invalid choice. Skipping browser installation." ;;
esac

# --- 7. GitHub CLI Tools (pfetch & pmrp-ng) ---
echo ""
echo "=== 7. GitHub CLI Tools (pfetch & pmrp-ng) ==="
if ask_yes_no "Install pfetch and pmrp-ng from GitHub?"; then
    TMP_DIR=$(mktemp -d)
    cd "$TMP_DIR"

    if ask_yes_no "  -> Install pfetch and add it to ~/.bashrc?"; then
        git clone https://github.com/dylanaraps/pfetch.git
        sudo make -C pfetch install
        if ! grep -q "^pfetch$" ~/.bashrc 2>/dev/null; then
            echo "pfetch" >> ~/.bashrc
        fi
    fi

    if ask_yes_no "  -> Install pmrp-ng (terminal internet radio)?"; then
        git clone https://github.com/hakerdefo/pmrp-ng.git
        sudo install -m 755 pmrp-ng/pmrp-ng /usr/local/bin/pmrp-ng
    fi

    cd ~
    rm -rf "$TMP_DIR"
fi

# --- 8. mpv Enhancements (uosc & thumbfast) ---
echo ""
echo "=== 8. mpv Enhancements (uosc & thumbfast) ==="
if ask_yes_no "Install uosc UI and thumbfast thumbnailer for mpv?"; then
    mkdir -p ~/.config/mpv/scripts ~/.config/mpv/script-opts
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/tomasklaen/uosc/HEAD/installers/unix.sh)"
    curl -fsSL https://raw.githubusercontent.com/po5/thumbfast/master/thumbfast.lua -o ~/.config/mpv/scripts/thumbfast.lua
    curl -fsSL https://raw.githubusercontent.com/po5/thumbfast/master/thumbfast.conf -o ~/.config/mpv/script-opts/thumbfast.conf

    if ! grep -q "osd-bar=no" ~/.config/mpv/mpv.conf 2>/dev/null; then
        cat >> ~/.config/mpv/mpv.conf << 'EOF'
# uosc integration
osd-bar=no
border=no
EOF
    fi
fi

# --- 9. NetworkManager Configuration ---
echo ""
echo "=== 9. NetworkManager Configuration ==="
if ask_yes_no "Enable NetworkManager and disable Wi-Fi powersave?"; then
    sudo pacman -S --needed --noconfirm networkmanager
    sudo mkdir -p /etc/NetworkManager/conf.d
    sudo bash -c 'cat > /etc/NetworkManager/conf.d/10-wifi-powersave.conf << EOF
[device]
wifi.scan-rand-mac-address=no
wifi.powersave=2
EOF'
    sudo systemctl enable NetworkManager
fi

# --- 10. LightDM & NumLock Configuration ---
echo ""
echo "=== 10. LightDM, NumLock & User Directories ==="
if ask_yes_no "Enable LightDM display manager, greeter NumLock, and XDG user dirs?"; then
    sudo mkdir -p /etc/lightdm/lightdm.conf.d
    sudo bash -c 'cat > /etc/lightdm/lightdm.conf.d/50-numlock.conf << EOF
[Seat:*]
greeter-setup-script=/usr/bin/numlockx on
EOF'
    xdg-user-dirs-update
    sudo systemctl enable lightdm
fi

# --- 11. System Cleanup ---
echo ""
echo "=== 11. Cleanup ==="
if ask_yes_no "Clean up orphaned packages and pacman cache?"; then
    ORPHANS=$(pacman -Qdtq || true)
    if [ -n "$ORPHANS" ]; then
        # shellcheck disable=SC2086
        sudo pacman -Rns --noconfirm $ORPHANS
    fi
    sudo pacman -Sc --noconfirm
fi

# --- Final Reboot Prompt ---
echo ""
echo "=========================================================="
echo "                    Setup Complete!                       "
echo "=========================================================="
if ask_yes_no "Would you like to reboot now to enter your Minimal Xfce desktop?"; then
    sudo reboot
else
    echo "Please remember to run 'sudo reboot' when you are ready."
fi

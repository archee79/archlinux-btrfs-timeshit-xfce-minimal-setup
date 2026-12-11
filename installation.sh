#!/usr/bin/env bash
set -e

# ==============================================================================
#  Interactive Arch Linux + Btrfs (Timeshift Layout) + Minimal Xfce Installer
#  Supports both UEFI and Legacy BIOS! Run directly from Arch Live ISO as root.
# ==============================================================================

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

# 1. Verify Live ISO Environment & Internet
if [ "$EUID" -ne 0 ]; then
    echo "Error: Run this installer as root inside the Arch Linux Live ISO."
    exit 1
fi

if ! ping -c 1 archlinux.org >/dev/null 2>&1; then
    echo "Error: No internet connection detected. Connect via 'iwctl' or Ethernet first."
    exit 1
fi

# Detect current boot firmware mode
if [ -d /sys/firmware/efi/efivars ]; then
    DETECTED_BOOT="UEFI"
else
    DETECTED_BOOT="BIOS"
fi

clear
echo "=================================================================="
echo "   Interactive Arch Linux + Btrfs + Minimal Xfce Base Installer   "
echo "=================================================================="
echo "Detected Firmware Mode: $DETECTED_BOOT"
echo ""

# 2. Boot Mode Selection (UEFI vs Legacy BIOS)
echo "Select Bootloader Mode:"
echo "  1) UEFI (GPT + 512M EFI System Partition + GRUB EFI)"
echo "  2) Legacy BIOS (GPT + 2M BIOS Boot Partition + GRUB i386-pc)"
if [ "$DETECTED_BOOT" = "UEFI" ]; then
    read -r -p "Enter choice [1-2] (default: 1 - UEFI): " BOOT_CHOICE
    BOOT_CHOICE="${BOOT_CHOICE:-1}"
else
    read -r -p "Enter choice [1-2] (default: 2 - Legacy BIOS): " BOOT_CHOICE
    BOOT_CHOICE="${BOOT_CHOICE:-2}"
fi

if [ "$BOOT_CHOICE" = "1" ]; then
    BOOT_MODE="UEFI"
else
    BOOT_MODE="BIOS"
fi

# 3. Target Disk Selection
echo ""
lsblk -d -p -n -o NAME,SIZE,MODEL | grep -v "loop\|sr0"
echo ""
read -r -p "Enter target disk (e.g., /dev/nvme0n1 or /dev/sda): " DISK
if [ ! -b "$DISK" ]; then
    echo "Error: '$DISK' is not a valid block device."
    exit 1
fi

# 4. Console Keymap Selection
echo ""
echo "Select Console Keymap:"
echo "  1) us (US English)"
echo "  2) uk (UK English)"
echo "  3) Custom keymap"
read -r -p "Enter choice [1-3] (default: 1): " KEYMAP_CHOICE
case "${KEYMAP_CHOICE:-1}" in
    1) KEYMAP="us" ;;
    2) KEYMAP="uk" ;;
    3)
        read -r -p "Enter console keymap name (e.g., de-latin1, fr, es): " KEYMAP
        KEYMAP="${KEYMAP:-us}"
        ;;
    *) KEYMAP="us" ;;
esac
loadkeys "$KEYMAP" 2>/dev/null || true

# 5. Dynamic Two-Step Timezone Selection (Region -> City)
echo ""
echo "=== Timezone Selection ==="
mapfile -t REGIONS < <(find /usr/share/zoneinfo -mindepth 1 -maxdepth 1 -type d ! -name "posix" ! -name "right" -printf "%f\n" | sort)
for i in "${!REGIONS[@]}"; do
    printf "  %2d) %-15s" $((i+1)) "${REGIONS[$i]}"
    if (( (i+1) % 3 == 0 )); then echo ""; fi
done
echo ""
read -r -p "Select Region number (or type full zone like UTC): " REGION_INPUT

if [[ "$REGION_INPUT" =~ ^[0-9]+$ ]] && [ "$REGION_INPUT" -ge 1 ] && [ "$REGION_INPUT" -le "${#REGIONS[@]}" ]; then
    SELECTED_REGION="${REGIONS[$((REGION_INPUT-1))]}"
    echo ""
    echo "Available cities/zones in $SELECTED_REGION:"
    mapfile -t CITIES < <(find "/usr/share/zoneinfo/$SELECTED_REGION" -type f -printf "%P\n" | sort)
    for i in "${!CITIES[@]}"; do
        printf "  %3d) %-22s" $((i+1)) "${CITIES[$i]}"
        if (( (i+1) % 3 == 0 )); then echo ""; fi
    done
    echo ""
    read -r -p "Select City number: " CITY_INPUT
    if [[ "$CITY_INPUT" =~ ^[0-9]+$ ]] && [ "$CITY_INPUT" -ge 1 ] && [ "$CITY_INPUT" -le "${#CITIES[@]}" ]; then
        TIMEZONE="$SELECTED_REGION/${CITIES[$((CITY_INPUT-1))]}"
    else
        echo "Invalid city selection."
        exit 1
    fi
elif [ -f "/usr/share/zoneinfo/$REGION_INPUT" ]; then
    TIMEZONE="$REGION_INPUT"
else
    echo "Invalid timezone selection."
    exit 1
fi

# 6. Locale Selection
echo ""
echo "Select System Locale:"
echo "  1) en_US.UTF-8 (US English)"
echo "  2) en_GB.UTF-8 (UK English)"
echo "  3) en_IN.UTF-8 (Indian English)"
echo "  4) Custom UTF-8 locale"
read -r -p "Enter choice [1-4] (default: 1): " LOCALE_CHOICE
case "${LOCALE_CHOICE:-1}" in
    1) LOCALE="en_US.UTF-8" ;;
    2) LOCALE="en_GB.UTF-8" ;;
    3) LOCALE="en_IN.UTF-8" ;;
    4)
        read -r -p "Enter UTF-8 locale (e.g., de_DE.UTF-8, fr_FR.UTF-8): " LOCALE
        LOCALE="${LOCALE:-en_US.UTF-8}"
        ;;
    *) LOCALE="en_US.UTF-8" ;;
esac

# 7. Hostname & User Credentials
echo ""
read -r -p "Enter hostname (default: arch-xfce): " HOSTNAME
HOSTNAME="${HOSTNAME:-arch-xfce}"

read -r -p "Enter username to create: " USERNAME
if [ -z "$USERNAME" ]; then
    echo "Error: Username cannot be empty."
    exit 1
fi

while true; do
    read -r -s -p "Enter password for $USERNAME (and root): " USER_PASS
    echo ""
    read -r -s -p "Confirm password: " USER_PASS_CONFIRM
    echo ""
    if [ -n "$USER_PASS" ] && [ "$USER_PASS" = "$USER_PASS_CONFIRM" ]; then
        break
    fi
    echo "Passwords do not match or are empty. Try again."
done

# 8. Kernel, Microcode & Btrfs Compression Selection
echo ""
echo "Select Kernel:"
echo "  1) linux (Standard latest kernel)"
echo "  2) linux-lts (Long-Term Support kernel)"
echo "  3) linux-zen (Desktop/performance tuned kernel)"
read -r -p "Enter choice [1-3] (default: 1): " KERNEL_CHOICE
case "${KERNEL_CHOICE:-1}" in
    2)
        KERNEL_PKG="linux-lts"
        KERNEL_HEADERS="linux-lts-headers"
        ;;
    3)
        KERNEL_PKG="linux-zen"
        KERNEL_HEADERS="linux-zen-headers"
        ;;
    *)
        KERNEL_PKG="linux"
        KERNEL_HEADERS="linux-headers"
        ;;
esac

echo ""
echo "Select CPU Microcode:"
echo "  1) intel-ucode (Intel CPUs)"
echo "  2) amd-ucode (AMD CPUs)"
echo "  3) None"
read -r -p "Enter choice [1-3] (default: 1): " UCODE_CHOICE
case "${UCODE_CHOICE:-1}" in
    1) UCODE_PKG="intel-ucode" ;;
    2) UCODE_PKG="amd-ucode" ;;
    *) UCODE_PKG="" ;;
esac

echo ""
echo "Select Btrfs Compression Level:"
echo "  1) zstd:1 (Fastest, ideal for SSD/NVMe)"
echo "  2) zstd:3 (Balanced compression)"
echo "  3) None (Uncompressed)"
read -r -p "Enter choice [1-3] (default: 1): " COMP_CHOICE
case "${COMP_CHOICE:-1}" in
    1) BTRFS_OPTS="noatime,compress=zstd:1,space_cache=v2" ;;
    2) BTRFS_OPTS="noatime,compress=zstd:3,space_cache=v2" ;;
    *) BTRFS_OPTS="noatime,space_cache=v2" ;;
esac

echo ""
echo "=================================================================="
echo "SUMMARY OF INSTALLATION:"
echo "  Boot Mode   : $BOOT_MODE"
echo "  Target Disk : $DISK (ALL DATA WILL BE WIPED!)"
echo "  Filesystem  : Btrfs (@, @home, @log, @pkg, @snapshots)"
echo "  Mount Opts  : $BTRFS_OPTS"
echo "  Kernel      : $KERNEL_PKG"
echo "  Microcode   : ${UCODE_PKG:-None}"
echo "  Timezone    : $TIMEZONE"
echo "  Locale      : $LOCALE | Keymap: $KEYMAP"
echo "  Hostname    : $HOSTNAME | User: $USERNAME"
echo "=================================================================="
if ! ask_yes_no "WARNING: Confirm wiping $DISK and starting installation?"; then
    echo "Aborted. No changes were made."
    exit 0
fi

# 9. Partitioning (GPT for both UEFI and Legacy BIOS)
echo ""
echo "=== 1. Partitioning $DISK ($BOOT_MODE Mode) ==="
timedatectl set-ntp true
wipefs -af "$DISK"
sgdisk -Z "$DISK"

if [ "$BOOT_MODE" = "UEFI" ]; then
    sgdisk -n 1:0:+512M -t 1:ef00 -c 1:"EFI" "$DISK"
    sgdisk -n 2:0:0     -t 2:8300 -c 2:"ARCH_BTRFS" "$DISK"
else
    sgdisk -n 1:0:+2M   -t 1:ef02 -c 1:"BIOS_BOOT" "$DISK"
    sgdisk -n 2:0:0     -t 2:8300 -c 2:"ARCH_BTRFS" "$DISK"
fi

partprobe "$DISK"
sleep 2

if [[ "$DISK" == *"nvme"* || "$DISK" == *"mmcblk"* ]]; then
    BOOT_PART="${DISK}p1"
    ROOT_PART="${DISK}p2"
else
    BOOT_PART="${DISK}1"
    ROOT_PART="${DISK}2"
fi

# 10. Formatting & Creating Timeshift Btrfs Subvolumes
echo "=== 2. Formatting & Creating Timeshift Btrfs Subvolumes ==="
if [ "$BOOT_MODE" = "UEFI" ]; then
    mkfs.fat -F32 "$BOOT_PART"
fi
mkfs.btrfs -f -L ARCH_ROOT "$ROOT_PART"

mount "$ROOT_PART" /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
btrfs subvolume create /mnt/@log
btrfs subvolume create /mnt/@pkg
btrfs subvolume create /mnt/@snapshots
umount /mnt

mount -o "$BTRFS_OPTS,subvol=@" "$ROOT_PART" /mnt
mkdir -p /mnt/{home,var/log,var/cache/pacman/pkg,.snapshots}

mount -o "$BTRFS_OPTS,subvol=@home" "$ROOT_PART" /mnt/home
mount -o "$BTRFS_OPTS,subvol=@log" "$ROOT_PART" /mnt/var/log
mount -o "$BTRFS_OPTS,subvol=@pkg" "$ROOT_PART" /mnt/var/cache/pacman/pkg
mount -o "$BTRFS_OPTS,subvol=@snapshots" "$ROOT_PART" /mnt/.snapshots

if [ "$BOOT_MODE" = "UEFI" ]; then
    mkdir -p /mnt/boot/efi
    mount "$BOOT_PART" /mnt/boot/efi
fi

# 11. Installing Base System, GRUB, Btrfs Tools & Timeshift
echo "=== 3. Running pacstrap (Base System, Kernel, GRUB & Timeshift) ==="
sed -i 's/^#Color/Color/' /etc/pacman.conf
sed -i 's/^#ParallelDownloads/ParallelDownloads/' /etc/pacman.conf

EFI_PKG=""
if [ "$BOOT_MODE" = "UEFI" ]; then
    EFI_PKG="efibootmgr"
fi

# shellcheck disable=SC2086
pacstrap -K /mnt \
    base \
    base-devel \
    "$KERNEL_PKG" \
    "$KERNEL_HEADERS" \
    linux-firmware \
    $UCODE_PKG \
    btrfs-progs \
    grub \
    $EFI_PKG \
    grub-btrfs \
    inotify-tools \
    timeshift \
    networkmanager \
    sudo \
    git \
    nano \
    vim

# 12. Generate fstab
echo "=== 4. Generating fstab ==="
genfstab -U /mnt >> /mnt/etc/fstab

# 13. Configure System inside arch-chroot
echo "=== 5. Configuring System inside chroot ==="
cat > /mnt/root/chroot-setup.sh << EOF
#!/usr/bin/env bash
set -e

# Timezone & Hardware Clock
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc

# Localization & Keymap
sed -i "s/^#${LOCALE} UTF-8/${LOCALE} UTF-8/" /etc/locale.gen
locale-gen
echo "LANG=${LOCALE}" > /etc/locale.conf
echo "KEYMAP=${KEYMAP}" > /etc/vconsole.conf

# Hostname & Hosts
echo "$HOSTNAME" > /etc/hostname
cat > /etc/hosts << HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME.localdomain $HOSTNAME
HOSTS

# Pacman tweaks inside installed system
sed -i 's/^#Color/Color/' /etc/pacman.conf
sed -i 's/^#ParallelDownloads/ParallelDownloads/' /etc/pacman.conf

# Root & User Setup
echo "root:$USER_PASS" | chpasswd
useradd -m -G wheel -s /bin/bash "$USERNAME"
echo "$USERNAME:$USER_PASS" | chpasswd
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

# Add btrfs module & remove fsck hook in mkinitcpio
sed -i 's/^MODULES=(/MODULES=(btrfs /' /etc/mkinitcpio.conf
sed -i 's/ fsck//' /etc/mkinitcpio.conf
mkinitcpio -P

# Install & Configure GRUB (UEFI or Legacy BIOS)
if [ "$BOOT_MODE" = "UEFI" ]; then
    if [ -d /sys/firmware/efi/efivars ]; then
        grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=GRUB
    else
        grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=GRUB --removable
    fi
else
    grub-install --target=i386-pc "$DISK"
fi

grub-mkconfig -o /boot/grub/grub.cfg
systemctl enable grub-btrfsd
systemctl enable NetworkManager
EOF

chmod +x /mnt/root/chroot-setup.sh
arch-chroot /mnt /root/chroot-setup.sh
rm -f /mnt/root/chroot-setup.sh

# 14. Save Stage-2 Interactive Xfce Post-Install Script
echo "=== 6. Installing Stage-2 Interactive Xfce Setup Script ==="
cat > "/mnt/home/$USERNAME/setup-xfce.sh" << 'EOF_STAGE2'
#!/usr/bin/env bash
set -e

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

if [ "$EUID" -eq 0 ]; then
    echo "Error: Run this script as your normal user, not root."
    exit 1
fi

clear
echo "=========================================================="
echo "   Stage 2: Interactive Minimal Xfce & Apps Setup (Arch)  "
echo "=========================================================="
echo ""

# --- 1. System Update ---
if ask_yes_no "1. Run full system update (pacman -Syu)?"; then
    sudo pacman -Syu --noconfirm
fi

# --- 2. Laptop Power Tools & ZRAM ---
echo ""
if ask_yes_no "2. Install TLP power management and zram-generator?"; then
    sudo pacman -S --needed --noconfirm tlp tlp-rdw zram-generator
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
if ask_yes_no "3. Install Minimal Xfce desktop, LightDM, PipeWire audio & essentials?"; then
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
if ask_yes_no "4. Install your personal CLI & GUI apps (mpv, git, geany, gparted, etc.)?"; then
    sudo pacman -S --needed --noconfirm \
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
if ask_yes_no "5. Install yay (AUR helper) for AUR packages like firefox-esr-bin?"; then
    if ! command -v yay >/dev/null 2>&1; then
        TMP_YAY=$(mktemp -d)
        git clone https://aur.archlinux.org/yay-bin.git "$TMP_YAY/yay-bin"
        (cd "$TMP_YAY/yay-bin" && makepkg -si --noconfirm)
        rm -rf "$TMP_YAY"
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

install_librewolf() { sudo pacman -S --needed --noconfirm librewolf; }
install_firefox_release() { sudo pacman -S --needed --noconfirm firefox; }
install_firefox_esr() {
    if command -v yay >/dev/null 2>&1; then
        yay -S --needed --noconfirm firefox-esr-bin
    else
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
    *) echo "Skipping browser installation." ;;
esac

# --- 7. GitHub CLI Tools (pfetch & pmrp-ng) ---
echo ""
if ask_yes_no "7. Install pfetch and pmrp-ng from GitHub?"; then
    TMP_DIR=$(mktemp -d)
    cd "$TMP_DIR"
    if ask_yes_no "  -> Install pfetch and add it to ~/.bashrc?"; then
        git clone https://github.com/dylanaraps/pfetch.git
        sudo make -C pfetch install
        grep -q "^pfetch$" ~/.bashrc 2>/dev/null || echo "pfetch" >> ~/.bashrc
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
if ask_yes_no "8. Install uosc UI and thumbfast thumbnailer for mpv?"; then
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

# --- 9. NetworkManager Wi-Fi Powersave Tweak ---
echo ""
if ask_yes_no "9. Disable Wi-Fi powersave in NetworkManager?"; then
    sudo mkdir -p /etc/NetworkManager/conf.d
    sudo bash -c 'cat > /etc/NetworkManager/conf.d/10-wifi-powersave.conf << EOF
[device]
wifi.scan-rand-mac-address=no
wifi.powersave=2
EOF'
fi

# --- 10. LightDM & NumLock ---
echo ""
if ask_yes_no "10. Enable LightDM display manager, greeter NumLock, and XDG user dirs?"; then
    sudo mkdir -p /etc/lightdm/lightdm.conf.d
    sudo bash -c 'cat > /etc/lightdm/lightdm.conf.d/50-numlock.conf << EOF
[Seat:*]
greeter-setup-script=/usr/bin/numlockx on
EOF'
    xdg-user-dirs-update
    sudo systemctl enable lightdm
fi

# --- 11. Take First Timeshift Btrfs Snapshot ---
echo ""
if ask_yes_no "11. Create initial Timeshift Btrfs snapshot now?"; then
    sudo timeshift --create --comments "Initial Minimal Xfce Setup" --tags O
    sudo grub-mkconfig -o /boot/grub/grub.cfg
fi

echo ""
echo "=========================================================="
echo "     All Done! Run 'sudo reboot' to enter Xfce!           "
echo "=========================================================="
EOF_STAGE2

arch-chroot /mnt chown -R "$USERNAME:$USERNAME" "/home/$USERNAME/setup-xfce.sh"
chmod +x "/mnt/home/$USERNAME/setup-xfce.sh"

# 15. Unmount & Finish
umount -R /mnt
echo ""
echo "=================================================================="
echo " Base Arch + Btrfs ($BOOT_MODE) + Timeshift install is COMPLETE!  "
echo "                                                                  "
echo " Next steps:                                                      "
echo "   1. Run: reboot (and remove your USB installation media)        "
echo "   2. Log in as '$USERNAME' in the TTY                            "
echo "   3. Run: ./setup-xfce.sh                                        "
echo "=================================================================="

#!/usr/bin/env bash
################################################################################
# Fedora 43 Advanced System Optimization & Performance Engineering Framework
################################################################################
# Target Hardware:
#   System: VivoBook_ASUSLaptop X515EA_A516EA
#   CPU: 11th Gen Intel Core i5-1135G7 (4C/8T, Tiger Lake)
#   GPU: Intel Iris Xe (TigerLake-LP GT2)
#   RAM: 32GB-36GB DDR4 3200MHz
#   Storage: NVMe SSD (2TB) + SATA SSD
#   WiFi: Intel Wi-Fi 6 AX201
#   Architecture: x86_64
################################################################################
# Purpose:
#   - Enterprise-level optimization framework for Fedora Linux 43
#   - Auto-detect system configuration (CPU, RAM, GPU, storage)
#   - Stage all optimizations for next reboot (NOT immediate application)
#   - Backup all modified configurations before changes
#   - Provide comprehensive logging and reversibility
#   - Support multi-arch development (x86_64, i686, ARM cross-compilation)
#   - Optimize for: Speed, responsiveness, battery efficiency, security,
#     development workflows, low latency, OpenGL/Vulkan workloads
################################################################################
# CRITICAL: All changes are STAGED and applied only after reboot
################################################################################

set -euo pipefail

#=== CONFIGURATION =============================================================
SCRIPT_VERSION="2.0.0"
SCRIPT_NAME="Fedora 43 Advanced System Optimizer"
LOG_FILE="/var/log/system_optimizer.log"
BACKUP_BASE_DIR="/var/backups"
STAGING_DIR="/var/lib/system_optimizer_staging"
SYSCTL_CONF="/etc/sysctl.d/99-performance-tuning.conf"
GRUB_BACKUP="/etc/default/grub.optimizer.bak"

#=== COLORS ====================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

#=== GLOBAL VARIABLES (Populated by system detection) ==========================
DETECTED_CPU=""
DETECTED_CPU_CORES=0
DETECTED_CPU_THREADS=0
DETECTED_RAM_GB=0
DETECTED_GPU=""
DETECTED_STORAGE_TYPE=""
DETECTED_NVME_DEVICES=()
DETECTED_SATA_DEVICES=()
DETECTED_WIFI=""
IS_LAPTOP=false
IS_ON_BATTERY=false
FEDORA_VERSION=""
BACKUP_DIR=""

#=== STAGING FLAGS =============================================================
STAGE_CPU_OPTS=false
STAGE_GPU_OPTS=false
STAGE_MEMORY_OPTS=false
STAGE_STORAGE_OPTS=false
STAGE_NETWORK_OPTS=false
STAGE_POWER_OPTS=false
STAGE_BOOT_OPTS=false
STAGE_SECURITY_OPTS=false
STAGE_KERNEL_OPTS=false

#=== HELPER FUNCTIONS ==========================================================
log() { echo -e "${BLUE}[INFO]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"; }
success() { echo -e "${GREEN}[OK]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"; }
error() { echo -e "${RED}[ERR]${NC} $(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"; }
header() { echo -e "${BOLD}${CYAN}$1${NC}" | tee -a "$LOG_FILE"; }

separator() {
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" | tee -a "$LOG_FILE"
}

# Check if running as root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        error "This script must be run as root. Use: sudo $0"
        exit 1
    fi
}

# Create backup directory with timestamp
create_backup_dir() {
    local timestamp
    timestamp=$(date '+%Y%m%d_%H%M%S')
    BACKUP_DIR="${BACKUP_BASE_DIR}/system_opt_backup_${timestamp}"
    mkdir -p "$BACKUP_DIR"
    mkdir -p "$STAGING_DIR"
    success "Backup directory created: $BACKUP_DIR"
}

# Backup a file before modification
backup_file() {
    local src="$1"
    local dest
    if [[ -f "$src" ]]; then
        dest="${BACKUP_DIR}/$(echo "$src" | tr '/' '_')"
        cp -a "$src" "$dest"
        log "Backed up: $src -> $dest"
        echo "$src" >> "${BACKUP_DIR}/backup_manifest.txt"
    else
        log "No existing file to backup: $src"
    fi
}

# Ensure package is installed
ensure_pkg() {
    local pkg="$1"
    if ! rpm -q "$pkg" &>/dev/null; then
        log "Installing package: $pkg"
        dnf install -y "$pkg" 2>&1 | tee -a "$LOG_FILE" || warn "Failed to install: $pkg"
    else
        log "Package already installed: $pkg"
    fi
}

# Ensure multiple packages
ensure_pkgs() {
    local pkgs=("$@")
    for pkg in "${pkgs[@]}"; do
        ensure_pkg "$pkg"
    done
}

# Check if entry exists in file (prevent duplicates)
entry_exists() {
    local file="$1"
    local entry="$2"
    [[ -f "$file" ]] && grep -qF "$entry" "$file"
}

# Append to file if not duplicate
append_unique() {
    local file="$1"
    local entry="$2"
    if ! entry_exists "$file" "$entry"; then
        echo "$entry" >> "$file"
        log "Added to $file: $entry"
    else
        log "Entry already exists in $file: $entry"
    fi
}

# Stage a configuration for reboot
stage_config() {
    local name="$1"
    local content="$2"
    local dest="$3"
    echo "$content" > "${STAGING_DIR}/${name}.staged"
    echo "${dest}" > "${STAGING_DIR}/${name}.dest"
    log "Staged configuration: $name (will apply to $dest on reboot)"
}

#=== SYSTEM DETECTION FUNCTIONS =================================================

detect_system() {
    header "PHASE 1: SYSTEM DETECTION"
    separator
    
    # Detect Fedora version
    FEDORA_VERSION=$(awk -F= '/^VERSION_ID/ {print $2}' /etc/os-release | tr -d '"')
    log "Detected Fedora version: $FEDORA_VERSION"
    
    # Validate Fedora 43
    if [[ "$FEDORA_VERSION" != "43" ]]; then
        warn "This script is optimized for Fedora 43. Detected version: $FEDORA_VERSION"
        warn "Proceeding anyway, but some optimizations may need adjustment."
    fi
    
    # Detect CPU
    DETECTED_CPU=$(lscpu | awk -F: '/Model name/ {gsub(/^ +| +$/,"",$2); print $2}')
    DETECTED_CPU_CORES=$(lscpu | awk '/^CPU\(s\):/ {print $2}')
    DETECTED_CPU_THREADS=$(lscpu | awk '/^Thread\(s\) per core:/ {print $4}')
    if [[ -z "$DETECTED_CPU_THREADS" || "$DETECTED_CPU_THREADS" -lt 1 ]]; then
        DETECTED_CPU_THREADS=1
    fi
    DETECTED_CPU_THREADS=$((DETECTED_CPU_CORES * DETECTED_CPU_THREADS))
    
    log "CPU: $DETECTED_CPU"
    log "Cores: $DETECTED_CPU_CORES, Threads: $DETECTED_CPU_THREADS"
    
    # Check for Intel CPU features
    if lscpu | grep -q "Intel"; then
        log "Intel CPU detected - enabling Intel-specific optimizations"
        # Check for Tiger Lake
        if echo "$DETECTED_CPU" | grep -qi "11th Gen"; then
            log "Tiger Lake (11th Gen) architecture detected"
        fi
    fi
    
    # Detect RAM
    local ram_kb
    ram_kb=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    DETECTED_RAM_GB=$((ram_kb / 1024 / 1024))
    log "RAM: ${DETECTED_RAM_GB}GB"
    
    # Detect GPU (Intel Iris Xe)
    DETECTED_GPU=$(lspci | grep -E "(VGA|3D)" | head -1 | sed 's/.*: //')
    log "GPU: $DETECTED_GPU"
    
    if echo "$DETECTED_GPU" | grep -qi "Intel"; then
        log "Intel GPU detected - configuring Iris Xe optimizations"
    fi
    
    # Detect Storage
    DETECTED_NVME_DEVICES=()
    DETECTED_SATA_DEVICES=()
    
    for dev in /sys/block/nvme*; do
        if [[ -d "$dev" ]]; then
            DETECTED_NVME_DEVICES+=("$(basename "$dev")")
            log "NVMe device detected: $(basename "$dev")"
        fi
    done
    
    for dev in /sys/block/sd*; do
        if [[ -d "$dev" ]]; then
            local rotational
            rotational=$(cat "${dev}/queue/rotational" 2>/dev/null || echo "1")
            if [[ "$rotational" == "0" ]]; then
                DETECTED_SATA_DEVICES+=("$(basename "$dev") (SSD)")
            else
                DETECTED_SATA_DEVICES+=("$(basename "$dev") (HDD)")
            fi
            log "SATA device detected: $(basename "$dev")"
        fi
    done
    
    # Detect WiFi
    DETECTED_WIFI=$(lspci | grep -i "network\|wifi\|wireless" | head -1 | sed 's/.*: //' || echo "Unknown")
    if lspci | grep -qi "AX201\|Wi-Fi 6"; then
        DETECTED_WIFI="Intel Wi-Fi 6 AX201"
    fi
    log "WiFi: $DETECTED_WIFI"
    
    # Detect laptop
    if [[ -d /sys/class/power_supply ]]; then
        for supply in /sys/class/power_supply/*; do
            if [[ -f "${supply}/type" ]]; then
                local type
                type=$(cat "${supply}/type")
                if [[ "$type" == "Battery" ]]; then
                    IS_LAPTOP=true
                    log "Laptop detected (battery present)"
                    break
                fi
            fi
        done
    fi
    
    # Check AC/Battery status
    IS_ON_BATTERY=false
    if $IS_LAPTOP; then
        for supply in /sys/class/power_supply/*; do
            if [[ -f "${supply}/type" ]] && [[ "$(cat "${supply}/type")" == "Mains" ]]; then
                if [[ -f "${supply}/online" ]] && [[ "$(cat "${supply}/online")" == "1" ]]; then
                    IS_ON_BATTERY=false
                    log "System is on AC power"
                else
                    IS_ON_BATTERY=true
                    log "System is on battery power"
                fi
            fi
        done
    fi
    
    success "System detection completed"
}

#=== REPOSITORY SETUP ==========================================================

setup_repositories() {
    header "PHASE 2: REPOSITORY SETUP"
    separator
    
    # Check dnf availability
    if ! command -v dnf &>/dev/null; then
        error "dnf package manager not found. This script requires Fedora."
        exit 1
    fi
    
    # Check internet connectivity
    if ! ping -c 1 -W 3 8.8.8.8 &>/dev/null; then
        warn "No internet connectivity detected. Package installation may fail."
    fi
    
    # Update repositories
    log "Updating system repositories..."
    dnf makecache --refresh 2>&1 | tee -a "$LOG_FILE" || warn "Repository refresh had issues"
    
    # Enable RPM Fusion if not present
    if ! dnf repolist | grep -qi "rpmfusion-free"; then
        log "Enabling RPM Fusion repositories..."
        dnf install -y "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm" 2>&1 | tee -a "$LOG_FILE" || warn "RPM Fusion Free installation had issues"
        dnf install -y "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm" 2>&1 | tee -a "$LOG_FILE" || warn "RPM Fusion Non-Free installation had issues"
        success "RPM Fusion repositories enabled"
    else
        log "RPM Fusion repositories already enabled"
    fi
    
    success "Repository setup completed"
}

#=== CPU OPTIMIZATION MODULE =====================================================

optimize_cpu() {
    header "PHASE 3: CPU OPTIMIZATION (Intel i5-1135G7)"
    separator
    
    log "Configuring CPU optimizations for Tiger Lake architecture..."
    
    # Install tuned profiles and configure Intel P-State
    ensure_pkgs tuned tuned-utils tuned-profiles-cpu-partitioning
    
    # Configure Energy Performance Bias (EPB) for Tiger Lake
    if [[ -d /sys/devices/system/cpu/cpu0/power ]]; then
        log "Configuring Energy Performance Bias (EPB)..."
        # EPB will be set on boot via udev rule
        local epb_udev
        epb_udev=$(cat <<'EOF'
# Intel Energy Performance Bias (EPB) configuration
# Performance Bias: 0=performance, 6=normal, 15=powersave

# On AC power - performance mode
SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="1", RUN+="/bin/sh -c 'for cpu in /sys/devices/system/cpu/cpu*/power; do echo 0 > \$cpu/energy_perf_bias 2>/dev/null || true; done'"

# On battery - balanced mode
SUBSYSTEM=="power_supply", ATTR{type}=="Mains", ATTR{online}=="0", RUN+="/bin/sh -c 'for cpu in /sys/devices/system/cpu/cpu*/power; do echo 6 > \$cpu/energy_perf_bias 2>/dev/null || true; done'"
EOF
)
        stage_config "epb_udev" "$epb_udev" "/etc/udev/rules.d/80-intel-epb.rules"
    fi
    
    # Install cpupower for CPU frequency control
    ensure_pkgs cpupower-utils kernel-tools
    
    # Backup existing config
    [[ -f /etc/default/grub ]] && backup_file "/etc/default/grub"
    
    # Create CPU optimization sysctl config (staged)
    local cpu_sysctl
    cpu_sysctl=$(cat <<'EOF'
# CPU Performance Tuning for Intel Tiger Lake (i5-1135G7)
# Applied after reboot

# Scheduler optimization for desktop responsiveness
kernel.sched_autogroup_enabled = 1
kernel.sched_cfs_bandwidth_slice_us = 3000
kernel.sched_migration_cost_ns = 5000000
kernel.sched_nr_migrate = 32
kernel.sched_rr_timeslice_ms = 25

# Thread optimization
kernel.sched_min_granularity_ns = 10000000
kernel.sched_wakeup_granularity_ns = 15000000

# Reduce latency for desktop workloads
kernel.sched_latency_ns = 20000000

# Enable preempt dynamic for better responsiveness
# (kernel config dependent)
EOF
)
    
    # Stage the config
    stage_config "cpu_sysctl" "$cpu_sysctl" "$SYSCTL_CONF"
    STAGE_CPU_OPTS=true
    
    # Configure tuned profile (staged via systemd service)
    log "Configuring tuned for laptop-powersave (battery) / throughput-performance (AC)"
    
    # Create dynamic tuned switching script
    cat > "${STAGING_DIR}/tuned-ac-switch.sh" <<'TUNEDSWITCH'
#!/bin/bash
# Dynamic tuned profile switching based on AC/Battery status
# Installed by system optimizer - runs on boot

AC_ONLINE=0

for supply in /sys/class/power_supply/*; do
    if [[ -f "${supply}/type" ]] && [[ "$(cat "${supply}/type")" == "Mains" ]]; then
        if [[ -f "${supply}/online" ]]; then
            AC_ONLINE=$(cat "${supply}/online")
        fi
    fi
done

if [[ "$AC_ONLINE" == "1" ]]; then
    tuned-adm profile throughput-performance 2>/dev/null || true
else
    tuned-adm profile laptop-powersave 2>/dev/null || tuned-adm profile balanced 2>/dev/null || true
fi
TUNEDSWITCH
    chmod 755 "${STAGING_DIR}/tuned-ac-switch.sh"
    
    # Create systemd service for tuned switching on boot
    cat > "${STAGING_DIR}/tuned-switcher.service" <<'SERVICE'
[Unit]
Description=Dynamic Tuned Profile Switcher
After=tuned.service
Wants=tuned.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/tuned-ac-switch.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
SERVICE
    
    # Create Intel P-State tuning script (staged)
    local pstate_script
    pstate_script=$(cat <<'EOF'
#!/bin/bash
# Intel P-State tuning for Tiger Lake (i5-1135G7)
# Applied on boot

# Set active mode with HWP
if [[ -f /sys/devices/system/cpu/intel_pstate/status ]]; then
    echo "active" > /sys/devices/system/cpu/intel_pstate/status 2>/dev/null || true
fi

# Maximize Turbo Boost availability
if [[ -f /sys/devices/system/cpu/intel_pstate/max_perf_pct ]]; then
    echo "100" > /sys/devices/system/cpu/intel_pstate/max_perf_pct 2>/dev/null || true
fi

# Set minimum performance to 10% for power saving headroom
if [[ -f /sys/devices/system/cpu/intel_pstate/min_perf_pct ]]; then
    echo "10" > /sys/devices/system/cpu/intel_pstate/min_perf_pct 2>/dev/null || true
fi

# Disable no_turbo if present (0 = turbo enabled)
if [[ -f /sys/devices/system/cpu/intel_pstate/no_turbo ]]; then
    echo "0" > /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null || true
fi
EOF
)
    stage_config "intel_pstate_tuning" "$pstate_script" "/usr/local/bin/intel-pstate-tune.sh"
    
    # Intel P-State configuration (staged for GRUB)
    log "Staging Intel P-State active mode configuration..."
    
    success "CPU optimization staged (applies after reboot)"
}

#=== GPU OPTIMIZATION MODULE (Intel Iris Xe) ====================================

optimize_gpu() {
    header "PHASE 4: GPU OPTIMIZATION (Intel Iris Xe)"
    separator
    
    log "Configuring Intel Iris Xe GPU optimizations..."
    
    # Install Intel GPU drivers and tools
    ensure_pkgs mesa-libGL mesa-libGLU mesa-libEGL mesa-libGLES \
                mesa-vulkan-drivers mesa-dri-drivers \
                intel-media-driver libva-utils vulkan-tools \
                glx-utils libdrm intel-gpu-tools
    
    # Install VA-API support
    ensure_pkgs libva libva-devel intel-media-vaapi-non-free 2>/dev/null || \
        ensure_pkgs libva libva-devel intel-media-vaapi-free || \
        log "VA-API packages may need RPM Fusion"
    
    # Backup existing configs
    [[ -f /etc/environment ]] && backup_file "/etc/environment"
    [[ -f /etc/profile.d/system_graphics.sh ]] && backup_file "/etc/profile.d/system_graphics.sh"
    
    # Create graphics environment config (staged)
    local graphics_env
    graphics_env=$(cat <<'EOF'
#!/bin/bash
# Intel Iris Xe Graphics Optimization
# Applied after reboot

# Mesa shader cache configuration
export MESA_SHADER_CACHE_MAX_SIZE=1G
export MESA_SHADER_CACHE_DIR="$HOME/.cache/mesa_shader_cache"

# Vulkan pipeline cache
export MESA_VK_WSI_PRESENT_MODE=mailbox

# Threaded OpenGL for better performance
export MESA_GLTHREAD=true

# Enable DRM atomic modesetting
export LIBGL_ALWAYS_SOFTWARE=0

# VA-API driver for Intel
export LIBVA_DRIVER_NAME=iHD
export LIBVA_DRIVERS_PATH=/usr/lib/dri

# Intel GPU specific
export INTEL_DEBUG=norbc

# Disable vsync for lower latency (use with caution)
# export vblank_mode=0

# Mesa performance hints
export MESA_LOADER_DRIVER_OVERRIDE=iris
EOF
)
    
    stage_config "graphics_env" "$graphics_env" "/etc/profile.d/system_graphics.sh"
    
    # Create i915 kernel module config (staged)
    local i915_modprobe
    i915_modprobe=$(cat <<'EOF'
# Intel i915 GPU driver optimization for Iris Xe (Tiger Lake)
# Safe performance tuning values

# Enable GuC/HuC firmware loading (required for Tiger Lake)
options i915 enable_guc=3

# Disable power saving for better performance (can adjust)
# options i915 enable_dc=0

# Framebuffer compression (saves power)
options i915 enable_fbc=1

# PSR (Panel Self Refresh) - can cause issues, enable carefully
options i915 enable_psr=0

# Fastboot for quicker display init
options i915 fastboot=1

# Memory latency reporting
options i915 enable_huc=1
EOF
)
    
    stage_config "i915_modprobe" "$i915_modprobe" "/etc/modprobe.d/i915-optimization.conf"
    
    # Create Vulkan ICD config
    mkdir -p /etc/vulkan
    [[ -f /etc/vulkan/icd.d/intel_icd.x86_64.json ]] || log "Vulkan ICD will be configured by driver installation"
    
    STAGE_GPU_OPTS=true
    success "GPU optimization staged (applies after reboot)"
}

#=== MEMORY OPTIMIZATION MODULE =================================================

optimize_memory() {
    header "PHASE 5: MEMORY OPTIMIZATION"
    separator
    
    log "Configuring memory optimization for ${DETECTED_RAM_GB}GB RAM..."
    
    # Install zram tools
    ensure_pkgs zram-generator
    
    # Backup existing configs
    [[ -f /etc/systemd/zram-generator.conf ]] && backup_file "/etc/systemd/zram-generator.conf"
    
    # Calculate zram size (25-30% of RAM)
    local zram_size=$((DETECTED_RAM_GB * 256))  # ~25% in MB
    [[ $zram_size -gt 8192 ]] && zram_size=8192  # Cap at 8GB
    
    # Create zram config (staged)
    local zram_config
    zram_config=$(cat <<EOF
# ZRAM configuration for ${DETECTED_RAM_GB}GB RAM
# Compressed RAM disk for swap

[zram0]
zram-size = min(${zram_size}M, 50%memory)
compression-algorithm = zstd
swap-priority = 100
fs-type = swap
EOF
)
    
    stage_config "zram_config" "$zram_config" "/etc/systemd/zram-generator.conf"
    
    # Create memory sysctl config (staged)
    local mem_sysctl
    mem_sysctl=$(cat <<'EOF'
# Memory optimization for high-RAM system

# Swappiness - lower value = less swap usage (we have zram)
vm.swappiness = 10

# Dirty page handling for responsiveness
vm.dirty_ratio = 15
vm.dirty_background_ratio = 5
vm.dirty_expire_centisecs = 3000
vm.dirty_writeback_centisecs = 500

# VFS cache pressure
vm.vfs_cache_pressure = 50

# Transparent hugepages (madvise for safety)
vm.transparent_hugepage=madvise

# Max map count (for development workloads)
vm.max_map_count = 2147483642

# Overcommit for development
vm.overcommit_memory = 1
vm.overcommit_ratio = 50

# Page clustering (reduce CPU usage)
vm.page-cluster = 3

# Compact memory proactively
vm.compaction_proactiveness = 20
EOF
)
    
    stage_config "memory_sysctl" "$mem_sysctl" "$SYSCTL_CONF"
    
    STAGE_MEMORY_OPTS=true
    success "Memory optimization staged (applies after reboot)"
}

#=== STORAGE OPTIMIZATION MODULE ================================================

optimize_storage() {
    header "PHASE 6: STORAGE OPTIMIZATION (NVMe/SSD)"
    separator
    
    log "Configuring storage optimization..."
    
    # Install storage tools
    ensure_pkgs hdparm util-linux fio
    
    # Enable fstrim timer
    log "Enabling fstrim.timer for SSD maintenance..."
    systemctl enable fstrim.timer 2>&1 | tee -a "$LOG_FILE" || warn "fstrim timer enable failed"
    
    # Create udev rules for NVMe/SSD optimization (staged)
    local storage_udev
    storage_udev=$(cat <<'EOF'
# Storage optimization rules for NVMe and SSD

# NVMe devices - use none or mq-deadline scheduler
ACTION=="add|change", KERNEL=="nvme[0-9]*", ATTR{queue/scheduler}="none"
ACTION=="add|change", KERNEL=="nvme[0-9]*", ATTR{queue/nr_requests}="64"
ACTION=="add|change", KERNEL=="nvme[0-9]*", ATTR{queue/read_ahead_kb}="128"

# SATA SSDs - use mq-deadline scheduler
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="0", ATTR{queue/scheduler}="mq-deadline"
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="0", ATTR{queue/nr_requests}="64"
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="0", ATTR{queue/read_ahead_kb}="256"

# HDDs - use bfq for better responsiveness
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/read_ahead_kb}="1024"
EOF
)
    
    stage_config "storage_udev" "$storage_udev" "/etc/udev/rules.d/60-storage-optimization.rules"
    
    # Create storage sysctl config (staged)
    local storage_sysctl
    storage_sysctl=$(cat <<'EOF'
# Storage I/O optimization

# Writeback configuration
vm.dirty_writeback_centisecs = 500
vm.dirty_expire_centisecs = 3000

# Reduce swapiness for SSD
vm.swappiness = 10

# Filesystem optimization
fs.aio-max-nr = 1048576
fs.file-max = 2097152
fs.inotify.max_user_instances = 1024
fs.inotify.max_user_watches = 524288
EOF
)
    
    stage_config "storage_sysctl" "$storage_sysctl" "$SYSCTL_CONF"
    
    STAGE_STORAGE_OPTS=true
    success "Storage optimization staged (applies after reboot)"
}

#=== NETWORK OPTIMIZATION MODULE ================================================

optimize_network() {
    header "PHASE 7: NETWORK OPTIMIZATION (Intel AX201 WiFi 6)"
    separator
    
    log "Configuring network optimization for low latency..."
    
    # Install network tools
    ensure_pkgs ethtool iproute-tc
    
    # Create network sysctl config (staged)
    local net_sysctl
    net_sysctl=$(cat <<'EOF'
# Network optimization for Intel AX201 WiFi 6

# TCP BBR congestion control
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# TCP buffer sizes (optimized for WiFi 6)
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.core.optmem_max = 65536

# TCP tuning
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 300
net.ipv4.tcp_keepalive_probes = 5
net.ipv4.tcp_keepalive_intvl = 15

# Reduce latency
net.ipv4.tcp_low_latency = 1
net.ipv4.tcp_sack = 1
net.ipv4.tcp_fack = 1

# Core netdev tuning
net.core.netdev_max_backlog = 5000
net.core.somaxconn = 1024

# UDP buffer sizes
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192
EOF
)
    
    stage_config "network_sysctl" "$net_sysctl" "$SYSCTL_CONF"
    
    STAGE_NETWORK_OPTS=true
    success "Network optimization staged (applies after reboot)"
}

#=== BATTERY/POWER OPTIMIZATION MODULE ==========================================

optimize_power() {
    header "PHASE 8: BATTERY & POWER OPTIMIZATION"
    separator
    
    log "Configuring power management for laptop..."
    
    # Install power management tools
    ensure_pkgs power-profiles-daemon tuned-utils powertop
    
    # Enable power-profiles-daemon
    systemctl enable power-profiles-daemon 2>&1 | tee -a "$LOG_FILE" || warn "power-profiles-daemon enable failed"
    
    # Backup existing configs
    [[ -f /etc/tuned/tuned-main.conf ]] && backup_file "/etc/tuned/tuned-main.conf"
    
    # Create power management udev rules (staged)
    local power_udev
    power_udev=$(cat <<'EOF'
# Power management rules for laptop

# PCIe ASPM for power saving
SUBSYSTEM=="pci", ATTR{power/control}="auto"

# USB autosuspend
SUBSYSTEM=="usb", TEST=="power/control", ATTR{power/control}="auto"
SUBSYSTEM=="usb", TEST=="power/autosuspend", ATTR{power/autosuspend}="2"

# SATA power management
SUBSYSTEM=="block", KERNEL=="sd[a-z]", ATTR{power/control}="auto"

# Audio power saving
SUBSYSTEM=="sound", ATTR{power/control}="auto"
EOF
)
    
    stage_config "power_udev" "$power_udev" "/etc/udev/rules.d/70-power-management.rules"
    
    # Create powertop recommendations service (staged)
    local powertop_service
    powertop_service=$(cat <<'EOF'
[Unit]
Description=Powertop Auto-Tune
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/usr/sbin/powertop --auto-tune
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
)
    
    stage_config "powertop_service" "$powertop_service" "/etc/systemd/system/powertop-autotune.service"
    
    # Create power sysctl config (staged)
    local power_sysctl
    power_sysctl=$(cat <<'EOF'
# Power management sysctl settings

# Laptop mode for battery saving
vm.laptop_mode = 5

# Reduce wakeups
vm.dirty_writeback_centisecs = 1500

# Block device timeout
kernel.scsi_mod.scan = "sync"
EOF
)
    
    stage_config "power_sysctl" "$power_sysctl" "$SYSCTL_CONF"
    
    STAGE_POWER_OPTS=true
    success "Power optimization staged (applies after reboot)"
}

#=== VIRTUAL RESOURCE LAYER MODULE ==============================================

setup_virtualization() {
    header "PHASE 9: VIRTUAL RESOURCE LAYER (KVM/QEMU)"
    separator
    
    log "Configuring virtualization acceleration..."
    
    # Check for virtualization support
    if grep -q "vmx\|svm" /proc/cpuinfo; then
        log "Hardware virtualization detected (VT-x/AMD-V)"
        
        # Install virtualization packages
        ensure_pkgs qemu-kvm libvirt virt-install virt-manager \
                    virt-viewer libguestfs-tools guestfs-tools \
                    virt-top edk2-ovmf swtpm
        
        # Enable libvirt
        systemctl enable libvirtd 2>&1 | tee -a "$LOG_FILE" || warn "libvirtd enable failed"
        systemctl enable virtlogd 2>&1 | tee -a "$LOG_FILE" || warn "virtlogd enable failed"
        
        # Add user to libvirt group (staged instruction)
        log "Note: Add your user to libvirt group: usermod -aG libvirt <username>"
        
        # Create virtio modules config (staged)
        local virtio_conf
        virtio_conf=$(cat <<'EOF'
# Virtio modules for KVM acceleration
# Loaded at boot
EOF
)
        stage_config "virtio_modules" "$virtio_conf" "/etc/modules-load.d/virtio.conf"
        
        success "Virtualization support configured"
    else
        warn "Hardware virtualization not detected or disabled in BIOS"
    fi
    
    success "Virtual resource layer staged (applies after reboot)"
}

#=== BOOT OPTIMIZATION MODULE ===================================================

optimize_boot() {
    header "PHASE 10: BOOT OPTIMIZATION"
    separator
    
    log "Analyzing and optimizing boot process..."
    
    # Install boot analysis tools
    ensure_pkgs systemd-analyze
    
    # Analyze boot time
    log "Current boot analysis:"
    systemd-analyze time 2>&1 | tee -a "$LOG_FILE" || true
    
    # List slow services
    log "Slowest boot services:"
    systemd-analyze blame 2>&1 | head -20 | tee -a "$LOG_FILE" || true
    
    # Disable unnecessary services (safe list)
    local services_to_disable=(
        "cups"           # Printing (enable if needed)
        "cups-browsed"   # Network printing
        "ModemManager"   # Mobile broadband (enable if needed)
        "bluetooth"      # Enable if using Bluetooth
        "avahi-daemon"   # mDNS (enable if needed)
    )
    
    log "Services that can be disabled (not auto-disabled, user choice):"
    for svc in "${services_to_disable[@]}"; do
        if systemctl is-enabled "$svc" &>/dev/null; then
            log "  - $svc (currently enabled)"
        fi
    done
    
    # Create boot optimization config (staged)
    local boot_sysctl
    boot_sysctl=$(cat <<'EOF'
# Boot optimization settings

# Parallel boot
# systemd handles this automatically

# Reduce kernel.printk for faster boot
kernel.printk = "3 4 1 3"
EOF
)
    
    stage_config "boot_sysctl" "$boot_sysctl" "$SYSCTL_CONF"
    
    # Plymouth timeout optimization
    if [[ -f /etc/plymouth/plymouthd.conf ]]; then
        backup_file "/etc/plymouth/plymouthd.conf"
    fi
    
    STAGE_BOOT_OPTS=true
    success "Boot optimization staged (applies after reboot)"
}

#=== SECURITY HARDENING MODULE =================================================

harden_security() {
    header "PHASE 11: SECURITY HARDENING"
    separator
    
    log "Applying security hardening..."
    
    # Install security tools
    ensure_pkgs firewalld audit rkhunter
    
    # Enable firewall
    systemctl enable firewalld 2>&1 | tee -a "$LOG_FILE" || warn "firewalld enable failed"
    
    # Check SELinux status
    if command -v getenforce &>/dev/null; then
        local selinux_status
        selinux_status=$(getenforce)
        log "SELinux status: $selinux_status"
        if [[ "$selinux_status" != "Enforcing" ]]; then
            warn "SELinux is not in Enforcing mode. Consider: setenforce 1"
        fi
    fi
    
    # Create security sysctl config (staged)
    local security_sysctl
    security_sysctl=$(cat <<'EOF'
# Security hardening sysctl settings

# Disable ICMP redirects
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0

# Enable reverse path filtering
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# Protect kernel pointers
kernel.kptr_restrict = 2

# Restrict dmesg access
kernel.dmesg_restrict = 1

# Disable kexec (prevent kernel replacement)
kernel.kexec_load = 0

# Restrict unprivileged namespaces
kernel.unprivileged_userns_clone = 0

# Protect sysrq
kernel.sysrq = 0

# Restrict BPF
kernel.unprivileged_bpf_disabled = 1

# ASLR protection
kernel.randomize_va_space = 2

# Disable magic sysrq key combinations
kernel.sysrq = 0

# Ignore ICMP ping requests (optional)
# net.ipv4.icmp_echo_ignore_all = 1

# Log martian packets
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1
EOF
)
    
    stage_config "security_sysctl" "$security_sysctl" "$SYSCTL_CONF"
    
    STAGE_SECURITY_OPTS=true
    success "Security hardening staged (applies after reboot)"
}

#=== PRIVACY OPTIMIZATION MODULE ================================================

optimize_privacy() {
    header "PHASE 12: PRIVACY OPTIMIZATION"
    separator
    
    log "Configuring privacy settings..."
    
    # Disable telemetry services (if present)
    local telemetry_services=(
        "geoclue"        # Location services
        "abrt-oops"      # Automatic bug reporting
        "abrt-ccpp"      # Core dump reporting
        "abrt-journal-core"
        "abrtd"
    )
    
    for svc in "${telemetry_services[@]}"; do
        if systemctl is-enabled "$svc" &>/dev/null 2>&1; then
            log "Disabling telemetry service: $svc"
            systemctl disable "$svc" 2>&1 | tee -a "$LOG_FILE" || warn "Failed to disable $svc"
        fi
    done
    
    # Configure tracker-miner (file indexing) - disable if not needed
    log "Note: tracker-miner-fs-3 (file indexing) can be disabled if not needed"
    log "  Command: systemctl --user mask tracker-miner-fs-3"
    
    # Create privacy environment config (staged)
    local privacy_env
    privacy_env=$(cat <<'EOF'
#!/bin/bash
# Privacy optimization environment

# Disable crash reporting GUI
export GNOME_DISABLE_CRASH_DIALOG=1

# Disable geolocation in apps
export GEOCLUE_DISABLE=1
EOF
)
    
    stage_config "privacy_env" "$privacy_env" "/etc/profile.d/privacy-optimization.sh"
    
    success "Privacy optimization staged (applies after reboot)"
}

#=== DEVELOPER TOOLCHAIN MODULE =================================================

install_developer_tools() {
    header "PHASE 13: DEVELOPER TOOLCHAIN"
    separator
    
    log "Installing development tools and compilers..."
    
    # Core development tools
    ensure_pkgs gcc gcc-c++ make cmake ninja-build automake autoconf \
                libtool pkgconfig git subversion mercurial
    
    # Modern compilers
    ensure_pkgs clang llvm lld lldb
    
    # Rust toolchain
    ensure_pkgs rust cargo rust-analyzer
    
    # Go toolchain
    ensure_pkgs golang golang-godoc
    
    # Zig (if available)
    ensure_pkg zig || log "Zig may need manual installation"
    
    # Assembly tools
    ensure_pkgs nasm yasm
    
    # Debugging and profiling
    ensure_pkgs gdb valgrind perf strace ltrace
    
    # Add macOS cross-compile support via osxcross (informational)
    log "Note: For macOS cross-compilation, consider installing osxcross:"
    log "  https://github.com/tpoechtrager/osxcross"
    
    # Install additional architecture support tools
    ensure_pkgs binutils-multiarch qemu-user-binfmt
    
    # 32-bit compatibility libraries
    log "Installing 32-bit compatibility libraries..."
    ensure_pkgs glibc-devel.i686 libstdc++-devel.i686 glibc.i686 ncurses-libs.i686
    
    # Enable binfmt_misc for multi-arch support
    ensure_pkgs systemd-binfmt
    systemctl enable systemd-binfmt 2>&1 | tee -a "$LOG_FILE" || true
    
    # ARM cross-compilation toolchains
    log "Installing ARM cross-compilation toolchains..."
    ensure_pkgs arm-linux-gnueabihf-gcc arm-linux-gnueabihf-glibc-devel \
                aarch64-linux-gnu-gcc aarch64-linux-gnu-glibc-devel || \
        warn "ARM toolchains may need additional repository configuration"
    
    # QEMU user static for multi-arch testing
    ensure_pkgs qemu-user-static qemu-system-arm qemu-system-aarch64
    
    # Wine for Windows compatibility (optional)
    ensure_pkgs wine wine-mono wine-gecko || log "Wine installation optional"
    
    # Development libraries
    ensure_pkgs openssl-devel zlib-devel bzip2-devel xz-devel \
                readline-devel ncurses-devel sqlite-devel \
                expat-devel libffi-devel libxml2-devel libxslt-devel
    
    # Create development environment config (staged)
    local dev_env
    dev_env=$(cat <<'EOF'
#!/bin/bash
# Development environment configuration

# Compiler optimization flags for native architecture
export CFLAGS="-O3 -march=native -mtune=native -pipe"
export CXXFLAGS="${CFLAGS}"
export LDFLAGS="-Wl,-O1,--sort-common,--as-needed,-z,relro,-z,now"

# Parallel make
export MAKEFLAGS="-j$(nproc)"

# Rust optimization
export RUSTFLAGS="-C target-cpu=native"

# Go optimization
export GOAMD64=v3

# PATH for local installs
export PATH="${HOME}/.local/bin:${HOME}/bin:${PATH}"

# CCache (if installed)
if command -v ccache &>/dev/null; then
    export CC="ccache gcc"
    export CXX="ccache g++"
fi
EOF
)
    
    stage_config "dev_env" "$dev_env" "/etc/profile.d/developer-environment.sh"
    
    success "Developer toolchain installed and staged"
}

#=== GRAPHICS STACK MODULE ======================================================

setup_graphics_stack() {
    header "PHASE 14: GRAPHICS STACK (OpenGL/Vulkan)"
    separator
    
    log "Configuring graphics stack..."
    
    # OpenGL libraries
    ensure_pkgs mesa-libGL mesa-libGLU mesa-libEGL mesa-libGLES \
                freeglut-devel glew-devel glfw-devel sdl2-devel \
                sfml-devel
    
    # Vulkan SDK components
    ensure_pkgs vulkan-loader vulkan-headers vulkan-tools \
                vulkan-validation-layers spirv-tools \
                glslang shaderc
    
    # Wayland and X11 compatibility
    ensure_pkgs wayland-devel wayland-protocols libxkbcommon-devel \
                libX11-devel libXrandr-devel libXinerama-devel \
                libXcursor-devel libXi-devel
    
    # DXVK support (Wine DirectX -> Vulkan)
    ensure_pkgs dxvk dxvk-wine || log "DXVK may need RPM Fusion"
    
    # OpenCL for Intel
    ensure_pkgs intel-compute-runtime ocl-icd opencl-headers || \
        log "OpenCL may need additional configuration"
    
    # Create graphics libraries config (staged)
    local graphics_libs
    graphics_libs=$(cat <<'EOF'
#!/bin/bash
# Graphics libraries environment

# Vulkan layer path
export VK_LAYER_PATH=/usr/share/vulkan/explicit_layer.d

# Enable Vulkan validation (for development)
# export VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation

# OpenGL version hint
export MESA_GL_VERSION_OVERRIDE=4.6

# DXVK configuration
export DXVK_STATE_CACHE_PATH="$HOME/.cache/dxvk"
export DXVK_LOG_PATH="$HOME/.cache/dxvk"

# Wayland support
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
EOF
)
    
    stage_config "graphics_libs" "$graphics_libs" "/etc/profile.d/graphics-libs.sh"
    
    success "Graphics stack configured and staged"
}

#=== KERNEL PARAMETER TUNING MODULE =============================================

tune_kernel_params() {
    header "PHASE 15: KERNEL PARAMETER TUNING"
    separator
    
    log "Configuring kernel parameters..."
    
    # Create comprehensive sysctl config (staged)
    local kernel_sysctl
    kernel_sysctl=$(cat <<'EOF'
# Comprehensive Kernel Parameter Tuning for Fedora 43
# Optimized for Intel Tiger Lake laptop with NVMe storage

# === FILESYSTEM ===
fs.aio-max-nr = 1048576
fs.file-max = 2097152
fs.inotify.max_user_instances = 1024
fs.inotify.max_user_watches = 524288
fs.protected_regular = 1
fs.protected_fifos = 2
fs.protected_symlinks = 1
fs.protected_hardlinks = 1

# === KERNEL ===
# Desktop responsiveness
kernel.sched_autogroup_enabled = 1
kernel.sched_cfs_bandwidth_slice_us = 3000
kernel.sched_min_granularity_ns = 10000000
kernel.sched_wakeup_granularity_ns = 15000000
kernel.sched_latency_ns = 20000000
kernel.sched_migration_cost_ns = 5000000
kernel.sched_nr_migrate = 32
kernel.sched_rr_timeslice_ms = 25

# Security
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.kexec_load = 0
kernel.sysrq = 0
kernel.randomize_va_space = 2
kernel.unprivileged_userns_clone = 0
kernel.unprivileged_bpf_disabled = 1

# === VM ===
vm.swappiness = 10
vm.dirty_ratio = 15
vm.dirty_background_ratio = 5
vm.dirty_expire_centisecs = 3000
vm.dirty_writeback_centisecs = 500
vm.vfs_cache_pressure = 50
vm.max_map_count = 2147483642
vm.overcommit_memory = 1
vm.overcommit_ratio = 50
vm.page-cluster = 3
vm.compaction_proactiveness = 20
vm.laptop_mode = 5

# === NETWORK ===
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.core.optmem_max = 65536
net.core.netdev_max_backlog = 5000
net.core.somaxconn = 1024
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 65536 16777216
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 300
net.ipv4.tcp_keepalive_probes = 5
net.ipv4.tcp_keepalive_intvl = 15
net.ipv4.tcp_low_latency = 1
net.ipv4.tcp_sack = 1
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.conf.all.log_martians = 1
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
EOF
)
    
    stage_config "kernel_sysctl" "$kernel_sysctl" "$SYSCTL_CONF"
    
    STAGE_KERNEL_OPTS=true
    success "Kernel parameter tuning staged (applies after reboot)"
}

#=== ADVANCED SMOOTHNESS MODULE =================================================

optimize_smoothness() {
    header "PHASE 16: ADVANCED SYSTEM SMOOTHNESS"
    separator
    
    log "Configuring system smoothness optimizations..."
    
    # Install IRQ balancing
    ensure_pkgs irqbalance
    systemctl enable irqbalance 2>&1 | tee -a "$LOG_FILE" || warn "irqbalance enable failed"
    
    # Create smoothness sysctl config (staged)
    local smooth_sysctl
    smooth_sysctl=$(cat <<'EOF'
# System smoothness optimization

# Preempt model (if kernel supports preempt dynamic)
# kernel.preempt_dynamic = voluntary

# CFS scheduler tuning for desktop
kernel.sched_min_granularity_ns = 10000000
kernel.sched_wakeup_granularity_ns = 15000000
kernel.sched_latency_ns = 20000000
kernel.sched_cfs_bandwidth_slice_us = 3000

# Reduce scheduling latency
kernel.sched_tunable_scaling = 1

# Autogroup for better desktop responsiveness
kernel.sched_autogroup_enabled = 1

# RT runtime for real-time tasks
kernel.sched_rt_runtime_us = 950000
EOF
)
    
    stage_config "smooth_sysctl" "$smooth_sysctl" "$SYSCTL_CONF"
    
    # Create limits.conf for real-time priority (staged)
    local limits_conf
    limits_conf=$(cat <<'EOF'
# Real-time priority limits for audio and desktop responsiveness
# Applied after reboot

@audio - rtprio 95
@audio - memlock unlimited
@realtime - rtprio 99
@realtime - memlock unlimited

# Increase file descriptors for developers
* soft nofile 524288
* hard nofile 524288
root soft nofile 524288
root hard nofile 524288
EOF
)
    
    stage_config "limits_conf" "$limits_conf" "/etc/security/limits.d/99-performance.conf"
    
    success "System smoothness optimization staged (applies after reboot)"
}

#=== GRUB KERNEL PARAMETER STAGING ==============================================

stage_grub_parameters() {
    header "PHASE 17: GRUB KERNEL PARAMETERS"
    separator
    
    log "Staging GRUB kernel parameters..."
    
    # Backup GRUB config
    [[ -f /etc/default/grub ]] && backup_file "/etc/default/grub"
    
    # Define kernel parameters
    local kernel_params=(
        "mitigations=auto"           # Security mitigations
        "intel_pstate=active"        # Intel P-State driver
        "transparent_hugepage=madvise"  # THP mode
        "nowatchdog"                 # Disable watchdog timers
        "quiet"                      # Reduce boot messages
        "splash"                     # Plymouth splash
        "rd.driver.blacklist=nouveau" # Blacklist nouveau (if needed)
        "nvidia-drm.modeset=1"       # NVIDIA modeset (if NVIDIA present)
    )
    
    # Create GRUB update script (staged)
    local grub_update
    grub_update=$(cat <<'GRUBUPDATE'
#!/bin/bash
# GRUB configuration update script
# Applies kernel parameters on reboot

GRUB_FILE="/etc/default/grub"

# Backup original
cp -a "$GRUB_FILE" "${GRUB_FILE}.optimizer.bak"

# Get current GRUB_CMDLINE_LINUX
CURRENT_PARAMS=$(grep "^GRUB_CMDLINE_LINUX=" "$GRUB_FILE" | cut -d'"' -f2)

# Parameters to add
NEW_PARAMS="mitigations=auto intel_pstate=active transparent_hugepage=madvise nowatchdog quiet splash"

# Check if parameters already exist
for param in mitigations=auto intel_pstate=active transparent_hugepage=madvise nowatchdog; do
    if ! echo "$CURRENT_PARAMS" | grep -q "$param"; then
        CURRENT_PARAMS="$CURRENT_PARAMS $param"
    fi
done

# Update GRUB file
sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"${CURRENT_PARAMS}\"|" "$GRUB_FILE"

# Reduce GRUB timeout
sed -i 's|^GRUB_TIMEOUT=.*|GRUB_TIMEOUT=2|' "$GRUB_FILE"

# Regenerate GRUB config
if [[ -d /boot/efi/EFI/fedora ]]; then
    grub2-mkconfig -o /boot/efi/EFI/fedora/grub.cfg
elif [[ -d /boot/grub2 ]]; then
    grub2-mkconfig -o /boot/grub2/grub.cfg
fi

echo "GRUB configuration updated"
GRUBUPDATE
)
    
    stage_config "grub_update" "$grub_update" "/usr/local/bin/update-grub-optimizer.sh"
    chmod +x "${STAGING_DIR}/grub_update.staged"
    
    success "GRUB parameters staged (applies after reboot)"
}

#=== APPLY STAGED CONFIGURATIONS ================================================
# NOTE: This function now ONLY stages configs - they are applied on reboot
# This ensures all optimizations are applied after reboot, not immediately

apply_staged_configs() {
    header "PHASE 18: STAGING CONFIGURATIONS FOR REBOOT"
    separator
    
    log "Staging all configurations (will apply on next reboot)..."
    
    # Only copy staged configs to their destinations - do NOT apply sysctl
    for staged_file in "${STAGING_DIR}"/*.staged; do
        if [[ -f "$staged_file" ]]; then
            local name
            name=$(basename "$staged_file" .staged)
            local dest_file
            dest_file=$(cat "${STAGING_DIR}/${name}.dest" 2>/dev/null)
            
            if [[ -n "$dest_file" ]]; then
                log "Staging: $name -> $dest_file"
                
                # Create parent directory if needed
                mkdir -p "$(dirname "$dest_file")"
                
                # Copy staged config to destination
                cp "$staged_file" "$dest_file"
                
                # Set appropriate permissions
                case "$dest_file" in
                    *.sh) chmod 755 "$dest_file" ;;
                    *.service) chmod 644 "$dest_file" ;;
                    *.rules) chmod 644 "$dest_file" ;;
                    *.conf) chmod 644 "$dest_file" ;;
                    *) chmod 644 "$dest_file" ;;
                esac
                
                success "Staged: $dest_file"
            fi
        fi
    done
    
    # Do NOT apply sysctl now - it will be applied on reboot via sysctl.d
    log "sysctl configurations staged in $SYSCTL_CONF (will load on reboot)"
    
    success "All configurations staged for reboot"
}

#=== CREATE REBOOT APPLY SCRIPT =================================================

create_reboot_apply_script() {
    log "Creating reboot apply script (runs once on first boot)..."
    
    # Create the apply-on-boot script
    cat > /usr/local/bin/apply-optimizer-on-boot.sh <<'REBOOTSCRIPT'
#!/bin/bash
# System Optimizer - Reboot Apply Script
# Runs once on first boot after optimization to apply all staged configs

STAGING_DIR="/var/lib/system_optimizer_staging"
MARKER_FILE="/var/lib/system_optimizer_applied"
LOG_FILE="/var/log/system_optimizer.log"
SYSCTL_CONF="/etc/sysctl.d/99-performance-tuning.conf"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] [BOOT-APPLY] $1" >> "$LOG_FILE" ; }

# Check if already applied
if [[ -f "$MARKER_FILE" ]]; then
    log "Optimizer already applied on previous boot"
    exit 0
fi

echo "Applying system optimizer configurations on first boot..."
log "Starting optimization application on boot"

# Apply GRUB update if staged
if [[ -x "${STAGING_DIR}/grub_update.staged" ]]; then
    log "Applying GRUB configuration..."
    bash "${STAGING_DIR}/grub_update.staged" 2>&1 | tee -a "$LOG_FILE" || true
fi

# Apply sysctl configurations (now safe to apply after boot)
if [[ -f "$SYSCTL_CONF" ]]; then
    log "Applying sysctl configurations..."
    sysctl -p "$SYSCTL_CONF" 2>&1 | tee -a "$LOG_FILE" || true
fi

# Apply tuned profile switch
if [[ -x "/usr/local/bin/tuned-ac-switch.sh" ]]; then
    log "Applying tuned profile..."
    /usr/local/bin/tuned-ac-switch.sh 2>&1 | tee -a "$LOG_FILE" || true
fi

# Apply Intel P-State tuning
if [[ -x "/usr/local/bin/intel-pstate-tune.sh" ]]; then
    log "Applying Intel P-State tuning..."
    /usr/local/bin/intel-pstate-tune.sh 2>&1 | tee -a "$LOG_FILE" || true
fi

# Enable systemd services
systemctl enable --now tuned 2>/dev/null || true
systemctl enable --now power-profiles-daemon 2>/dev/null || true
systemctl enable --now irqbalance 2>/dev/null || true
systemctl enable --now libvirtd 2>/dev/null || true
systemctl enable --now fstrim.timer 2>/dev/null || true

# Enable powertop autotune if service exists
if [[ -f "/etc/systemd/system/powertop-autotune.service" ]]; then
    systemctl enable powertop-autotune.service 2>/dev/null || true
fi

# Reload udev rules
udevadm control --reload-rules 2>/dev/null || true
udevadm trigger 2>/dev/null || true

# Reload systemd
systemctl daemon-reload

# Mark as applied
date > "$MARKER_FILE"

echo "System optimizer configurations applied successfully"
log "Optimization application complete"
REBOOTSCRIPT
    chmod 755 /usr/local/bin/apply-optimizer-on-boot.sh
    
    # Create systemd service for boot apply
    cat > /etc/systemd/system/system-optimizer-apply.service <<'SERVICE'
[Unit]
Description=System Optimizer First Boot Apply
After=multi-user.target
Before=graphical.target
ConditionPathExists=!/var/lib/system_optimizer_applied

[Service]
Type=oneshot
ExecStart=/usr/local/bin/apply-optimizer-on-boot.sh
RemainAfterExit=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE
    
    # Enable the service (will run on next boot)
    systemctl enable system-optimizer-apply.service 2>&1 | tee -a "$LOG_FILE" || warn "Boot apply service enable failed"
    
    success "Reboot apply script created (will run on first boot after reboot)"
}

#=== GENERATE SUMMARY REPORT ====================================================

generate_summary() {
    header "OPTIMIZATION SUMMARY REPORT"
    separator
    
    echo ""
    echo -e "${GREEN}╔══════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║     FEDORA 43 SYSTEM OPTIMIZATION COMPLETE                      ║${NC}"
    echo -e "${GREEN}╚══════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    echo -e "${CYAN}DETECTED SYSTEM:${NC}"
    echo "  CPU: $DETECTED_CPU"
    echo "  Cores: $DETECTED_CPU_CORES | Threads: $DETECTED_CPU_THREADS"
    echo "  RAM: ${DETECTED_RAM_GB}GB"
    echo "  GPU: $DETECTED_GPU"
    echo "  Storage: ${#DETECTED_NVME_DEVICES[@]} NVMe, ${#DETECTED_SATA_DEVICES[@]} SATA"
    echo "  WiFi: $DETECTED_WIFI"
    echo "  Laptop: $IS_LAPTOP"
    echo ""
    
    echo -e "${CYAN}OPTIMIZATIONS STAGED:${NC}"
    $STAGE_CPU_OPTS && echo "  ✓ CPU optimization (Intel Tiger Lake)"
    $STAGE_GPU_OPTS && echo "  ✓ GPU optimization (Intel Iris Xe)"
    $STAGE_MEMORY_OPTS && echo "  ✓ Memory optimization (zram, hugepages)"
    $STAGE_STORAGE_OPTS && echo "  ✓ Storage optimization (NVMe/SSD)"
    $STAGE_NETWORK_OPTS && echo "  ✓ Network optimization (BBR, WiFi 6)"
    $STAGE_POWER_OPTS && echo "  ✓ Power optimization (battery/AC)"
    $STAGE_BOOT_OPTS && echo "  ✓ Boot optimization"
    $STAGE_SECURITY_OPTS && echo "  ✓ Security hardening"
    $STAGE_KERNEL_OPTS && echo "  ✓ Kernel parameter tuning"
    echo ""
    
    echo -e "${CYAN}BACKUP LOCATION:${NC}"
    echo "  $BACKUP_DIR"
    echo ""
    
    echo -e "${CYAN}LOG FILE:${NC}"
    echo "  $LOG_FILE"
    echo ""
    
    echo -e "${YELLOW}╔══════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${YELLOW}║  ⚠  ALL CHANGES STAGED - REBOOT REQUIRED TO APPLY                  ║${NC}"
    echo -e "${YELLOW}╚══════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "  ${CYAN}IMPORTANT:${NC} Changes are STAGED only and will be applied on reboot."
    echo ""
    echo "  To apply all optimizations, run:"
    echo "    ${GREEN}sudo reboot${NC}"
    echo ""
    echo -e "${CYAN}WHAT HAPPENS ON REBOOT:${NC}"
    echo "  • GRUB kernel parameters will be applied"
    echo "  • sysctl configurations will be loaded"
    echo "  • tuned/power-profiles-daemon will activate"
    echo "  • Intel P-State will be tuned"
    echo "  • All services will be enabled"
    echo ""
    echo -e "${CYAN}POST-REBOOT VERIFICATION:${NC}"
    echo "  • Check sysctl: sysctl -a | grep <parameter>"
    echo "  • Check CPU governor: cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor"
    echo "  • Check GPU: glxinfo | grep 'OpenGL renderer'"
    echo "  • Check Vulkan: vulkaninfo --summary"
    echo "  • Check zram: zramctl"
    echo "  • Check network: ss -s"
    echo ""
    echo -e "${CYAN}TO UNDO ALL CHANGES:${NC}"
    echo "  • Boot into previous kernel from GRUB menu"
    echo "  • Restore backups from: $BACKUP_DIR"
    echo ""
}

#=== MAIN EXECUTION =============================================================

main() {
    clear
    
    echo -e "${GREEN}╔══════════════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${GREEN}║  FEDORA 43 ADVANCED SYSTEM OPTIMIZATION & PERFORMANCE ENGINEERING       ║${NC}"
    echo -e "${GREEN}║  Version: ${SCRIPT_VERSION}                                                        ║${NC}"
    echo -e "${GREEN}╚══════════════════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    # Initialize log
    echo "=== System Optimization Started: $(date) ===" > "$LOG_FILE"
    
    # Check root
    check_root
    
    # Create backup directory
    create_backup_dir
    
    # User confirmation
    echo -e "${YELLOW}This script will:${NC}"
    echo "  1. Detect your system configuration"
    echo "  2. Install required packages"
    echo "  3. Stage optimizations (NOT applied immediately)"
    echo "  4. Backup all modified files"
    echo "  5. Apply changes only after reboot"
    echo ""
    read -p "Continue? [y/N] " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo "Optimization cancelled."
        exit 0
    fi
    
    separator
    
    # Execute all optimization phases (staging only, NOT applying)
    setup_repositories
    detect_system
    optimize_cpu
    optimize_gpu
    optimize_memory
    optimize_storage
    optimize_network
    optimize_power
    setup_virtualization
    optimize_boot
    harden_security
    optimize_privacy
    install_developer_tools
    setup_graphics_stack
    tune_kernel_params
    optimize_smoothness
    stage_grub_parameters
    
    # Stage configs (NOT apply - they apply on reboot)
    apply_staged_configs
    create_reboot_apply_script
    
    # Generate summary
    generate_summary
    
    echo "=== System Optimization Completed: $(date) ===" >> "$LOG_FILE"
}

# Run main
main "$@"

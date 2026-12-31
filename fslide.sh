#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# KHU VỰC CẤU HÌNH - CHỈ CẦN SỬA CÁC DÒNG CÓ CHÚ THÍCH # [SỬA] BÊN DƯỚI
# ==============================================================================

# [SỬA] Tên hiển thị của ứng dụng (in ra màn hình thông báo)
APP_LABEL="Fslide AI Pro"

# [SỬA] Tên lệnh chạy / tên tiến trình / tên file binary (thường viết thường)
APP_BIN="fslide"

# [SỬA] Phiên bản mới của file .deb (dùng APP_VERSION để không bị /etc/os-release ghi đè)
APP_VERSION="1.1.1"

# [SỬA] Tên release tag trên GitHub
TAG="pdf"

# [SỬA] Tên repo trên GitHub
REPO="pdf"

# [SỬA] Tên file .deb đầy đủ cần tải
DEB_NAME="Fslide_${APP_VERSION}_amd64.deb"

# [SỬA] Các mẫu tên gói DEB cũ để dò gỡ bỏ
PKG_PATTERNS=("fslide*" "Fsilde*")

# [SỬA] Danh sách tên binary cũ cần kiểm tra và đóng trước khi gỡ
BIN_NAMES=("fsilde" "Fslide")

# ==============================================================================
# PHẦN XỬ LÝ TỰ ĐỘNG (KHÔNG CẦN SỬA KHI ĐỔI FILE .DEB MỚI)
# ==============================================================================

# [ĐÃ SỬA] Dời phần khởi tạo DEB_URL, TMP_DIR, TMP_DEB xuống sau khi đọc /etc/os-release và kiểm tra công cụ tải

log_info() { echo -e "\033[1;34m[INFO]\033[0m $*"; }
log_warn() { echo -e "\033[1;33m[WARN]\033[0m $*"; }
log_ok()   { echo -e "\033[1;32m[OK]\033[0m $*"; }
log_err()  { echo -e "\033[1;31m[ERR]\033[0m $*" >&2; }

cleanup() {
    # [ĐÃ SỬA] Kiểm tra TMP_DIR đã được tạo chưa trước khi xóa để tránh lỗi khi thoát sớm
    [[ -n "${TMP_DIR:-}" ]] && rm -rf "$TMP_DIR"
}
trap cleanup EXIT

ask_yes_no() {
    local prompt="$1"
    local ans=""
    if [[ -r /dev/tty ]]; then
        read -r -p "$prompt [y/N]: " ans </dev/tty
    else
        read -r -p "$prompt [y/N]: " ans || true
    fi
    [[ "${ans,,}" == "y" || "${ans,,}" == "yes" ]]
}

refresh_desktop_caches() {
    if command -v update-desktop-database >/dev/null 2>&1; then
        sudo update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
    fi
    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        sudo gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
    fi
    if command -v kbuildsycoca6 >/dev/null 2>&1; then
        kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
    elif command -v kbuildsycoca5 >/dev/null 2>&1; then
        kbuildsycoca5 --noincremental >/dev/null 2>&1 || true
    fi
}

# [ĐÃ SỬA] Thêm hàm kiểm tra tiến trình khớp tên chính xác hoặc đường dẫn/tiến trình con (tránh sót app wrapper/Electron)
is_app_running() {
    local bname="$1"
    pgrep -x "$bname" >/dev/null 2>&1 || pgrep -f "/(usr/(local/)?bin|opt)/${bname}([[:space:]]|$)" >/dev/null 2>&1
}

stop_app_processes() {
    local bname="$1"
    pkill -x "$bname" 2>/dev/null || true
    pkill -f "/(usr/(local/)?bin|opt)/${bname}([[:space:]]|$)" 2>/dev/null || true
}

# [ĐÃ SỬA] Thêm hàm kiểm tra file tải trên GitHub Release tồn tại trước khi gỡ bản cũ
check_remote_deb() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSIL --head "$DEB_URL" >/dev/null 2>&1
    elif command -v wget >/dev/null 2>&1; then
        wget --spider -q "$DEB_URL"
    else
        log_err "Cần cài curl hoặc wget."
        exit 1
    fi
}

detect_installed() {
    INSTALLED_PKGS=()
    INSTALLED_BINS=()

    while IFS=$'\t' read -r pkg ver; do
        [[ -n "$pkg" ]] && INSTALLED_PKGS+=("${pkg}:${ver}")
    done < <(dpkg-query -W -f='${Status}\t${Package}\t${Version}\n' "${PKG_PATTERNS[@]}" 2>/dev/null \
        | awk -F'\t' '$1 == "install ok installed" {print $2 "\t" $3}')

    for bname in "${BIN_NAMES[@]}"; do
        for bin_path in "/usr/bin/${bname}" "/usr/local/bin/${bname}"; do
            if [[ -e "$bin_path" ]]; then
                INSTALLED_BINS+=("$bin_path")
            fi
        done
    done
}

remove_installed() {
    local is_running=0
    for bname in "${BIN_NAMES[@]}"; do
        # [ĐÃ SỬA] Dùng is_app_running thay vì chỉ pgrep -x
        if is_app_running "$bname"; then
            is_running=1
            break
        fi
    done

    if (( is_running == 1 )); then
        log_warn "Ứng dụng ${APP_LABEL} đang chạy."
        if ask_yes_no "Đóng ứng dụng đang chạy trước khi gỡ?"; then
            for bname in "${BIN_NAMES[@]}"; do
                # [ĐÃ SỬA] Dùng stop_app_processes để đóng cả tiến trình wrapper/binary nếu có
                stop_app_processes "$bname"
            done
            sleep 1
        else
            log_err "Vui lòng đóng ứng dụng trước rồi chạy lại script."
            exit 1
        fi
    fi

    if (( ${#INSTALLED_PKGS[@]} > 0 )); then
        local pkg_names=()
        for item in "${INSTALLED_PKGS[@]}"; do
            pkg_names+=("${item%%:*}")
        done
        log_info "Đang gỡ: ${pkg_names[*]}..."
        sudo apt-get remove -y "${pkg_names[@]}"
    fi

    for bname in "${BIN_NAMES[@]}"; do
        local bin_path="/usr/local/bin/${bname}"
        if [[ -e "$bin_path" ]] && ! dpkg -S "$bin_path" >/dev/null 2>&1; then
            sudo rm -f "$bin_path"
        fi
    done

    refresh_desktop_caches
    log_ok "Đã gỡ bản cũ."
}

ARCH="$(dpkg --print-architecture)"
if [[ "$ARCH" != "amd64" ]]; then
    log_err "Chỉ hỗ trợ kiến trúc amd64 (hiện tại: ${ARCH})."
    exit 1
fi

DISTRO_NAME="Linux"
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    DISTRO_NAME="${PRETTY_NAME:-$NAME}"
fi
log_info "Hệ điều hành: ${DISTRO_NAME} (${ARCH})"

# [ĐÃ SỬA] Khởi tạo DEB_URL và thư mục tạm sau khi đã đọc /etc/os-release
DEB_URL="https://github.com/longnguyen2026/${REPO}/releases/download/${TAG}/${DEB_NAME}"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/${APP_BIN}-install.XXXXXX")"
TMP_DEB="${TMP_DIR}/${DEB_NAME}"

# [ĐÃ SỬA] Kiểm tra file .deb trên GitHub trước khi hỏi gỡ bản cũ để tránh gỡ nhầm nếu link lỗi/404
#log_info "Đang kiểm tra gói trên GitHub: ${DEB_URL}"
log_info "Đang kiểm tra gói tải deb"

if ! check_remote_deb; then
 #   log_err "Không tìm thấy hoặc không truy cập được file: ${DEB_URL}"
     log_err "Không tìm thấy hoặc không truy cập được file deb" 
    exit 1
fi
log_ok "Đã xác nhận file tồn tại file deb."

detect_installed
if (( ${#INSTALLED_PKGS[@]} > 0 || ${#INSTALLED_BINS[@]} > 0 )); then
    log_warn "Phát hiện đã cài đặt:"
    for item in "${INSTALLED_PKGS[@]}"; do
        echo "  - Gói DEB: ${item%%:*} (${item#*:})"
    done
    for b in "${INSTALLED_BINS[@]}"; do
        echo "  - Binary: ${b}"
    done

    if ask_yes_no "Gỡ các phiên bản đã cài này không?"; then
        remove_installed
    else
        log_info "Giữ nguyên bản hiện tại."
    fi
else
    log_info "Chưa cài đặt ${APP_LABEL}."
fi

if ! ask_yes_no "Tải và cài đặt mới ${APP_LABEL} ${APP_VERSION} không?"; then
    log_info "Đã hủy."
    exit 0
fi

log_info "Đang tải ${DEB_NAME}..."
if command -v curl >/dev/null 2>&1; then
    curl -fL --progress-bar "$DEB_URL" -o "$TMP_DEB"
elif command -v wget >/dev/null 2>&1; then
    wget -q --show-progress "$DEB_URL" -O "$TMP_DEB"
else
    log_err "Cần cài curl hoặc wget."
    exit 1
fi

log_info "Đang cài đặt ${DEB_NAME}..."
sudo apt-get update -qq
sudo apt-get install -y "$TMP_DEB"
refresh_desktop_caches

log_ok "Hoàn tất! Gõ '${APP_BIN}' hoặc mở từ menu ứng dụng."

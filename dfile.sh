#!/usr/bin/env bash
set -euo pipefail
# [ĐÃ SỬA] Cập nhật tên file mục tiêu thành Dfile_2.8.0_amd64.deb
# Dfile_2.8.0_amd64.deb

VERSION="2.8.0"
TAG="pdf"
# [ĐÃ SỬA] Đổi tiền tố file .deb thành Dfile_
DEB_NAME="Dfile_${VERSION}_amd64.deb"

DEB_URL="https://github.com/longnguyen2026/pdf/releases/download/${TAG}/${DEB_NAME}"

# [ĐÃ SỬA] Đổi tiền tố thư mục tạm sang dfile-install
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dfile-install.XXXXXX")"
TMP_DEB="${TMP_DIR}/${DEB_NAME}"

log_info() { echo -e "\033[1;34m[INFO]\033[0m $*"; }
log_warn() { echo -e "\033[1;33m[WARN]\033[0m $*"; }
log_ok()   { echo -e "\033[1;32m[OK]\033[0m $*"; }
log_err()  { echo -e "\033[1;31m[ERR]\033[0m $*" >&2; }

cleanup() {
    # [ĐÃ SỬA] Kiểm tra TMP_DIR tồn tại trước khi xóa để tránh lỗi khi thoát sớm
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

# [ĐÃ SỬA] Thêm hàm kiểm tra file .deb trên GitHub Release có truy cập được không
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

# [ĐÃ SỬA] Thêm hàm kiểm tra tiến trình theo tên chính xác hoặc đường dẫn binary/wrapper
is_app_running() {
    local bname="$1"
    pgrep -x "$bname" >/dev/null 2>&1 || pgrep -f "/(usr/(local/)?bin|opt)/${bname}([[:space:]]|$)" >/dev/null 2>&1
}

# [ĐÃ SỬA] Thêm hàm đóng tiến trình theo cả tên chính xác và đường dẫn
stop_app_processes() {
    local bname="$1"
    pkill -x "$bname" 2>/dev/null || true
    pkill -f "/(usr/(local/)?bin|opt)/${bname}([[:space:]]|$)" 2>/dev/null || true
}

detect_installed() {
    INSTALLED_PKGS=()
    INSTALLED_BINS=()

    # [ĐÃ SỬA] Bổ sung mẫu gói dfile* và Dfile* khi dò gói DEB đã cài
    while IFS=$'\t' read -r pkg ver; do
        [[ -n "$pkg" ]] && INSTALLED_PKGS+=("${pkg}:${ver}")
    done < <(dpkg-query -W -f='${Status}\t${Package}\t${Version}\n' 'pdf*' 'PDF*' 'dfile*' 'Dfile*' 2>/dev/null \
        | awk -F'\t' '$1 == "install ok installed" {print $2 "\t" $3}')

    # [ĐÃ SỬA] Bổ sung kiểm tra thêm /usr/bin/Dfile và /usr/local/bin/Dfile
    for bin_path in /usr/bin/pdf /usr/local/bin/pdf /usr/bin/dfile /usr/local/bin/dfile /usr/bin/Dfile /usr/local/bin/Dfile; do
        if [[ -e "$bin_path" ]]; then
            INSTALLED_BINS+=("$bin_path")
        fi
    done
}

remove_installed() {
    # [ĐÃ SỬA] Kiểm tra tiến trình pdf, dfile, Dfile bằng is_app_running
    local is_running=0
    for bname in "pdf" "dfile" "Dfile"; do
        if is_app_running "$bname"; then
            is_running=1
            break
        fi
    done

    if (( is_running == 1 )); then
        # [ĐÃ SỬA] Cập nhật tên hiển thị thông báo cho Dfile/pdf
        log_warn "Ứng dụng Dfile/pdf đang chạy."
        if ask_yes_no "Đóng ứng dụng đang chạy trước khi gỡ?"; then
            # [ĐÃ SỬA] Đóng tiến trình pdf, dfile, Dfile bằng stop_app_processes
            for bname in "pdf" "dfile" "Dfile"; do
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

    # [ĐÃ SỬA] Dọn thêm /usr/local/bin/Dfile nếu không thuộc gói dpkg nào
    for bin_path in /usr/local/bin/pdf /usr/local/bin/dfile /usr/local/bin/Dfile; do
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
    # [ĐÃ SỬA] Xóa phần text thừa 'Dfile-2.8.0-linux-amd64.deb...' dính liền sau exit 1
    exit 1
fi

DISTRO_NAME="Linux"
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    DISTRO_NAME="${PRETTY_NAME:-$NAME}"
fi
log_info "Hệ điều hành: ${DISTRO_NAME} (${ARCH})"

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
    # [ĐÃ SỬA] Cập nhật thông báo chưa cài đặt cho Dfile/pdf
    log_info "Chưa cài đặt Dfile/pdf."
fi

# [ĐÃ SỬA] Cập nhật tên ứng dụng trong câu hỏi xác nhận cài đặt thành Dfile
if ! ask_yes_no "Tải và cài đặt mới Dfile ${VERSION} không?"; then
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

# [ĐÃ SỬA] Cập nhật gợi ý lệnh chạy sau khi cài xong thành dfile
log_ok "Hoàn tất! Gõ 'dfile' hoặc mở từ menu ứng dụng."

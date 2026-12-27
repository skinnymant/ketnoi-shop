#!/usr/bin/env bash
# ============================================================
# Bảo đảm Docker dùng được trong Ubuntu (WSL2). Nếu chưa, tự mở Docker Desktop trên
# Windows rồi đợi tối đa 3 phút.
#   Chạy riêng:            bash scripts/mo-docker.sh
#   Dùng trong script khác: . scripts/mo-docker.sh; dam_bao_docker || die "$LOI_DOCKER"
# ============================================================

# Tìm Docker Desktop (cài cho mọi người hoặc chỉ cho người dùng này) rồi mở nếu chưa chạy.
# Thoát 3 = không tìm thấy Docker Desktop trên Windows.
_PS_MO_DOCKER=$(cat <<'PS'
$ErrorActionPreference = 'SilentlyContinue'
if (Get-Process -Name 'Docker Desktop') { exit 0 }
$c = @()
foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Docker Desktop', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Docker Desktop') {
  $l = (Get-ItemProperty -Path $k).InstallLocation
  if ($l) { $c += (Join-Path $l 'Docker Desktop.exe') }
}
$c += (Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe')
$c += (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Docker Desktop.lnk')
$c += (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Docker Desktop.lnk')
foreach ($p in $c) {
  if ($p -and (Test-Path -LiteralPath $p)) { Start-Process -FilePath $p; exit 0 }
}
exit 3
PS
)

LOI_DOCKER="Docker chưa chạy được trong Ubuntu. Làm lần lượt:
  1. Mở Docker Desktop trên Windows (menu Start → Docker Desktop). Lần đầu: bấm Accept, bỏ qua đăng nhập.
     Docker Desktop báo lỗi (vd. 'Unexpected WSL error'): bấm Quit → chuột phải nút Start → Terminal
     (hoặc Windows PowerShell) → gõ  wsl --shutdown  → mở lại Docker Desktop. Vẫn lỗi: Start → Power → Restart.
  2. Đợi góc dưới bên trái cửa sổ Docker Desktop hiện 'Engine running' (màu xanh).
  3. Docker Desktop → Settings (bánh răng) → Resources → WSL integration → bật 'Ubuntu' → Apply & restart.
  4. Đóng cửa sổ Ubuntu, mở lại, chạy lại đúng lệnh vừa rồi.
  ⚠ Máy đang chạy website giữ đơn hàng, khách, ảnh BÊN TRONG Docker Desktop. KHÔNG bấm 'Reset to factory
    defaults' hay 'Clean / Purge data', KHÔNG gỡ/cài lại Docker Desktop, KHÔNG chạy 'wsl --unregister'."

dam_bao_docker() {
  docker info >/dev/null 2>&1 && return 0
  local pwsh_bin rc=0
  pwsh_bin=$(command -v powershell.exe 2>/dev/null || true)
  if [ -z "$pwsh_bin" ] && [ -x /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe ]; then
    pwsh_bin=/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe
  fi
  [ -n "$pwsh_bin" ] || return 1   # không phải WSL: không tự mở được
  printf '  Docker chưa chạy — đang mở Docker Desktop trên Windows (đợi tối đa 3 phút)...\n'
  # </dev/null: không để PowerShell nuốt các câu trả lời y/n đang chờ ở stdin.
  "$pwsh_bin" -NoProfile -NonInteractive -EncodedCommand \
    "$(printf '%s' "$_PS_MO_DOCKER" | iconv -f UTF-8 -t UTF-16LE | base64 -w0)" \
    </dev/null >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 3 ]; then
    printf '  Không tìm thấy Docker Desktop trên Windows — cần cài Docker Desktop trước.\n'
    return 1
  fi
  for _ in $(seq 1 36); do
    sleep 5
    docker info >/dev/null 2>&1 && { printf '  Docker Desktop đã chạy.\n'; return 0; }
  done
  return 1
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  if dam_bao_docker; then
    printf '\033[32m✔ Docker đang chạy\033[0m\n'
  else
    printf '\033[31m✘ %s\033[0m\n' "$LOI_DOCKER" >&2
    exit 1
  fi
fi

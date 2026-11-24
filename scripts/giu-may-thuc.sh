#!/usr/bin/env bash
# ============================================================
# Giữ máy chủ luôn thức khi CẮM SẠC (Windows): không ngủ, không ngủ đông, gập nắp không
# làm gì. Máy ngủ = Tunnel mất kết nối = website báo "tạm gián đoạn" (lỗi 1033).
# Chạy trong Ubuntu (WSL):  bash scripts/giu-may-thuc.sh
# Khi chạy pin vẫn giữ cài đặt cũ. Đổi lại: Settings → System → Power & battery.
# ============================================================
set -u
ok() { printf '  \033[32m✔ %s\033[0m\n' "$*"; }
bad() { printf '  \033[31m✘ %s\033[0m\n' "$*"; }

PC=$(command -v powercfg.exe 2>/dev/null || true)
[ -z "$PC" ] && [ -x /mnt/c/Windows/System32/powercfg.exe ] && PC=/mnt/c/Windows/System32/powercfg.exe
if [ -z "$PC" ]; then
  bad "Không gọi được powercfg.exe của Windows — làm tay theo docs/04_HUONG_DAN_HOSTING_LAPTOP.md mục 1."
  exit 1
fi
p() { "$PC" "$@" </dev/null >/dev/null 2>&1; }

if p /change standby-timeout-ac 0; then
  ok "Cắm sạc: không bao giờ ngủ (sleep)"
else
  bad "Không đặt được chế độ ngủ. Làm tay: Settings → System → Power & battery → Screen and sleep"
  echo "    → 'When plugged in, put my device to sleep after' = Never"
  exit 1
fi
p /change hibernate-timeout-ac 0 && ok "Cắm sạc: không ngủ đông (hibernate)"
if p /setacvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION 0 && p /setactive SCHEME_CURRENT; then
  ok "Cắm sạc: gập nắp máy không làm gì (máy vẫn chạy)"
else
  echo "  (Không đặt được hành động gập nắp — máy bàn không có nắp thì bỏ qua.)"
fi
echo "  Nên làm thêm (bằng tay, một lần): cắm dây LAN; Docker Desktop → Settings → General →"
echo "  bật 'Start Docker Desktop when you sign in'; để Windows tự đăng nhập sau khi mất điện."

#!/usr/bin/env bash
# ============================================================
# BẬT LẠI WEBSITE trên máy đang giữ dữ liệu thật. Chạy trong Ubuntu (WSL):
#   cd ~/ketnoi-shop && git pull && bash scripts/bat-website.sh
#
# Dùng khi website báo "Nhận đơn trực tuyến đang tạm gián đoạn" / api.swevietnam.com lỗi
# 1033 (Tunnel mất kết nối) — thường do máy tắt/ngủ, Docker Desktop chưa mở, hoặc website
# đã bị tắt. Script:
#   1. Tự mở Docker Desktop nếu chưa chạy.
#   2. Không làm gì nếu website đang chạy (ở máy này hay máy khác).
#   3. Chỉ chạy trên máy CÓ dữ liệu thật — máy chưa có dữ liệu thì dừng, không tạo website trống.
#   4. Bật database + ảnh + API, kiểm tra có sản phẩm, rồi mới mở Tunnel ra Internet.
# Không xoá dữ liệu, không seed, không sửa .env, không build lại API.
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
. scripts/mo-docker.sh
COMPOSE_FILE="docker-compose.laptop.yml"
API_URL="${API_URL:-https://api.swevietnam.com}"
dc() { docker compose -f "$COMPOSE_FILE" "$@"; }
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ok() { printf '  \033[32m✔ %s\033[0m\n' "$*"; }
die() { printf '\n\033[31m✘ %s\033[0m\n' "$*" >&2; exit 1; }
TMP=$(mktemp)
trap 'rm -f "$TMP" "$TMP.err"' EXIT

# API công khai (qua Cloudflare): in mã HTTP, nội dung ghi vào $TMP. 000 = không gọi được.
cong_khai() { curl -sS -m 15 -o "$TMP" -w '%{http_code}' "$API_URL/health" 2>/dev/null || true; }
dang_chay() { [ "$1" = 200 ] && grep -q '"database":"connected"' "$TMP"; }
mo_ta() {
  case "$1" in
    530) echo "lỗi 1033 — Tunnel mất kết nối" ;;
    000) echo "không gọi được — máy này có Internet không?" ;;
    *) echo "HTTP $1" ;;
  esac
}
tunnel_o_day() { [ -n "$(dc ps -q --status running cloudflared 2>/dev/null)" ]; }
api_song() {
  for _ in $(seq 1 "$1"); do
    curl -fsS -m 3 http://localhost:4000/health 2>/dev/null | grep -q '"database":"connected"' && return 0
    sleep 5
  done
  return 1
}
loi_compose() { tail -5 "$TMP.err" | sed 's/^/    /' >&2; }

# ---------- 1. Docker ----------
say "1. Docker"
dam_bao_docker || die "$LOI_DOCKER"
ok "Docker đang chạy"

# ---------- 2. Website đang chạy chưa ----------
say "2. Website có đang chạy không ($API_URL)"
code=$(cong_khai)
if dang_chay "$code"; then
  if tunnel_o_day; then
    ok "Website ĐANG chạy từ máy này — không cần làm gì."
  else
    ok "Website ĐANG chạy từ một máy khác — không bật thêm ở máy này (tránh 2 máy cùng nhận khách)."
  fi
  exit 0
fi
case "$code" in
  502|504)
    tunnel_o_day || die "Tunnel đang do một máy KHÁC giữ nhưng API ở máy đó lỗi (HTTP $code).
  Tắt website ở máy kia trước (docker compose -f $COMPOSE_FILE down), rồi chạy lại lệnh này ở đây." ;;
esac
echo "  Chưa chạy ($(mo_ta "$code")) → bật website trên máy này."

# ---------- 3. Đúng máy giữ dữ liệu ----------
say "3. Máy này có dữ liệu thật không"
[ -f .env ] || die "Không có file .env trong $(pwd) — máy này chưa từng chạy website, hoặc Ubuntu đã bị cài lại.
  Cả hai trường hợp đều chạy: bash scripts/cai-may-chu.sh
  Dữ liệu đang ở máy khác thì chạy lệnh này trên máy đó."
[ -f backups/.may-moi ] && die "Việc chuyển máy trên máy này CHƯA xong (dữ liệu có thể dở dang) — không bật website.
  Chạy lại: bash scripts/chuyen-may-2-khoi-phuc.sh backups/chuyen-may-<thời gian>"
[ -f backups/.cai-moi ] && die "Việc cài mới trên máy này CHƯA xong — không bật website. Chạy lại: bash scripts/cai-may-chu.sh"
PROJECT=$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_-')
PG_VOL=$(docker volume ls -q --filter "label=com.docker.compose.project=$PROJECT" \
  --filter "label=com.docker.compose.volume=postgres_data" 2>/dev/null)
[ -n "$PG_VOL" ] || die "Máy này KHÔNG có database của website (không thấy volume ${PROJECT}_postgres_data).
  Script dừng để không tạo ra website TRỐNG.
  - Máy mới: chạy bash scripts/cai-may-chu.sh (docs/04 mục 5).
  - Máy cũ: chạy trong đúng thư mục đã dùng để chạy website; xem danh sách: docker volume ls"
ok "Có database: $PG_VOL"

# Máy CŨ đã sao lưu để chuyển máy (bước 1)? Bản sao lưu đó sẽ thành cũ khi máy cũ nhận đơn lại.
# (Máy mới đã nhận dữ liệu có dấu .da-khoi-phuc-* → bỏ qua.)
shopt -s nullglob
ban_cu=()
da_nhan=(backups/.da-khoi-phuc-*)
if [ ${#da_nhan[@]} -eq 0 ]; then
  for d in backups/chuyen-may-*/; do
    d=${d%/}
    [ -f "$d/DA-CU.txt" ] || ban_cu+=("$d")
  done
fi
shopt -u nullglob
if [ ${#ban_cu[@]} -gt 0 ]; then
  echo
  echo "  Máy này đã sao lưu để CHUYỂN MÁY: ${ban_cu[*]}"
  echo "  Nếu máy mới ĐÃ khôi phục xong và từng nhận đơn, bật lại ở đây sẽ dùng dữ liệu CŨ"
  echo "  (thiếu các đơn phát sinh trên máy mới)."
  read -r -p "  Máy mới CHƯA từng chạy website (hoặc đã tắt hẳn) — bật lại ở máy này? [y/N] " a || a=""
  [ "$a" = y ] || [ "$a" = Y ] || die "Đã huỷ — chưa thay đổi gì."
fi

# ---------- 4. Bật database, ảnh, API (chưa mở ra Internet) ----------
say "4. Bật database, ảnh và API (chưa mở ra Internet)"
if ! dc up -d postgres minio api >/dev/null 2>"$TMP.err"; then
  loi_compose
  grep -q "minio/minio" "$TMP.err" &&
    echo "    → Image MinIO đã mất khỏi máy (Docker Hub không còn bản này). Dựng lại (không ảnh hưởng dữ liệu) rồi chạy lại lệnh này: docker build -t minio/minio minio/" >&2
  grep -qi "port is already allocated\|address already in use" "$TMP.err" &&
    echo "    → Cổng 4000 đang bị container khác chiếm. Chạy: bash scripts/sua-api.sh" >&2
  die "Không bật được database/API — website CHƯA được mở ra Internet."
fi
if ! api_song 24; then
  echo "  API chưa trả lời sau 2 phút — khởi động lại API một lần..."
  dc restart api >/dev/null 2>&1
  if ! api_song 24; then
    dc logs --tail=15 api 2>&1 | sed 's/^/    /' >&2
    die "API vẫn chưa chạy (log ở trên). Nếu localhost:4000/health trả '\"ok\":true' của project khác: bash scripts/sua-api.sh"
  fi
fi
ok "API chạy và kết nối được database"

# ---------- 5. Có dữ liệu thật ----------
say "5. Kiểm tra dữ liệu"
total=$(curl -sS -m 10 "http://localhost:4000/products?limit=1" 2>/dev/null | grep -o '"total":[0-9]*' | head -1 | cut -d: -f2)
if ! [ "${total:-0}" -gt 0 ] 2>/dev/null; then
  die "Database KHÔNG có sản phẩm nào → KHÔNG mở website ra Internet (tránh khách thấy cửa hàng trống).
  Có thể đây không phải máy giữ dữ liệu thật. Chụp màn hình gửi hỗ trợ. KHÔNG chạy seed (seed xoá đơn hàng)."
fi
dem=$(printf 'SELECT count(*) FROM orders;\nSELECT count(*) FROM customers;\n' |
  dc exec -T postgres sh -c 'psql -X -q -At -U "$POSTGRES_USER" -d "$POSTGRES_DB"' 2>/dev/null)
n_don=$(printf '%s\n' "$dem" | sed -n 1p)
n_khach=$(printf '%s\n' "$dem" | sed -n 2p)
DATA="${n_don:-?} đơn hàng | $total sản phẩm | ${n_khach:-?} khách hàng"
ok "Dữ liệu: $DATA"

# ---------- 6. Mở ra Internet ----------
say "6. Mở website ra Internet (Cloudflare Tunnel)"
code=$(cong_khai)
if dang_chay "$code" && ! tunnel_o_day; then
  ok "Trong lúc chờ, website đã được một máy khác bật — không mở Tunnel ở máy này."
  exit 0
fi
if tunnel_o_day; then
  dc restart cloudflared >/dev/null 2>"$TMP.err"   # đang chạy mà mất kết nối → nối lại
else
  dc up -d cloudflared >/dev/null 2>"$TMP.err"
fi || { loi_compose; die "Không bật được Tunnel (cloudflared)."; }
# Từ lúc này máy có thể nhận đơn → bản sao lưu chuyển máy trước đó không còn đủ dữ liệu.
for d in ${ban_cu[@]+"${ban_cu[@]}"}; do
  printf 'Máy cũ đã bật lại website lúc %s, SAU khi tạo bản sao lưu này.\nĐơn hàng mới KHÔNG có trong bản này — khi chuyển máy, chạy lại bước 1 để tạo bản mới.\n' \
    "$(date '+%Y-%m-%d %H:%M')" > "$d/DA-CU.txt"
done
song=0
for _ in $(seq 1 24); do
  code=$(cong_khai)
  dang_chay "$code" && { song=1; break; }
  sleep 5
done
if [ "$song" = 1 ]; then
  ok "$API_URL trả lời — website đã nhận khách trở lại"
else
  printf '  \033[31m✘ Tunnel chưa kết nối sau 2 phút (%s)\033[0m\n' "$(mo_ta "$code")"
  dc logs --since=3m cloudflared 2>&1 | grep -iE 'ERR|error|unauthorized|failed' | tail -3 | sed 's/^/      /'
  echo "    → Thường do máy chưa có Internet, hoặc token Tunnel sai/đã bị đổi. Nhập token mới: bash scripts/cai-may-chu.sh --token"
fi

# ---------- 7. Kiểm tra tổng thể ----------
say "7. Kiểm tra tổng thể (Docker → API → Tunnel → website)"
bash scripts/kiem-tra-laptop.sh 2>&1

# ---------- 8. Giữ máy luôn thức ----------
if command -v powercfg.exe >/dev/null 2>&1 || [ -x /mnt/c/Windows/System32/powercfg.exe ]; then
  say "8. Giữ máy luôn thức (máy ngủ là website lại gián đoạn)"
  if read -r -p "  Đặt Windows KHÔNG ngủ khi cắm sạc? (khuyên dùng cho máy chủ) [Y/n] " a; then
    case "$a" in
      n|N) echo "  Bỏ qua." ;;
      *) bash scripts/giu-may-thuc.sh ;;
    esac
  fi
fi

# ---------- Tóm tắt ----------
if [ "$song" = 1 ]; then
  say "XONG — website đang hoạt động: https://www.swevietnam.com"
else
  say "ĐÃ BẬT API TRÊN MÁY NÀY — nhưng Internet chưa vào được (xem mục 6 và 7 ở trên)"
fi
echo "  Dữ liệu: $DATA"
if [ ${#ban_cu[@]} -gt 0 ]; then
  echo "  ⚠ Bản sao lưu chuyển máy (${ban_cu[*]}) nay đã CŨ — khi chuyển máy, chạy lại bước 1 để có bản mới."
fi
echo "  Mất điện/khởi động lại: mở Docker Desktop là website tự chạy lại. Vẫn lỗi thì chạy lại lệnh này."
[ "$song" = 1 ]

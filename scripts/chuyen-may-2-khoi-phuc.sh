#!/usr/bin/env bash
# ============================================================
# CHUYỂN MÁY CHỦ — BƯỚC 2/2. Chạy trên MÁY MỚI, trong Ubuntu (WSL), tại thư mục repo.
#
#   Chuẩn bị trước (an toàn, chưa chạy gì, làm lúc nào cũng được):
#     bash scripts/chuyen-may-2-khoi-phuc.sh --chuan-bi
#   Khôi phục dữ liệu + bật website (sau khi đã chạy bước 1 trên máy cũ):
#     bash scripts/chuyen-may-2-khoi-phuc.sh backups/chuyen-may-<thời gian>
#
# Thứ tự: nạp image MinIO → build API → nạp ảnh → khôi phục database → ĐỐI CHIẾU số
# dòng với máy cũ → chỉ khi khớp mới bật API + Tunnel. Lỗi ở bất kỳ bước nào thì
# website KHÔNG được bật trên máy này. Chạy lại an toàn: phần đã xong sẽ được bỏ qua.
# ============================================================
set -euo pipefail
cd "$(dirname "$0")/.."
COMPOSE_FILE="docker-compose.laptop.yml"
dc() { docker compose -f "$COMPOSE_FILE" "$@"; }
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ok() { printf '  \033[32m✔ %s\033[0m\n' "$*"; }
die() { printf '\n\033[31m✘ %s\033[0m\n' "$*" >&2; exit 1; }

COUNT_SQL="SELECT format('SELECT %L, count(*) FROM %I', tablename, tablename) FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename \\gexec"
dem_dong() {
  printf '%s\n' "$COUNT_SQL" |
    dc exec -T postgres sh -c 'psql -X -q -At -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
}
cho_postgres() {
  for _ in $(seq 1 45); do
    # </dev/null: 'compose exec' đọc stdin — không để nó nuốt câu trả lời y/n gõ trước
    dc exec -T postgres sh -c 'pg_isready -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' </dev/null 2>/dev/null && return 0
    sleep 2
  done
  return 1
}

. scripts/mo-docker.sh
dam_bao_docker || die "$LOI_DOCKER"

# ---------- Chế độ chuẩn bị: chỉ tải image + build, KHÔNG chạy container nào ----------
if [ "${1:-}" = "--chuan-bi" ]; then
  say "Chuẩn bị máy mới (chưa chạy gì — website trên máy cũ không bị ảnh hưởng)"
  echo "  (Các cảnh báo \"variable is not set\" ở bước này là bình thường.)"
  dc pull postgres cloudflared
  docker image inspect alpine >/dev/null 2>&1 || docker pull alpine
  dc build api
  ok "Đã tải image và build API. Khi sẵn sàng chuyển máy, chạy bước 1 trên máy cũ."
  exit 0
fi

BK="${1:-}"
[ -n "$BK" ] || die "Thiếu đường dẫn thư mục sao lưu. Ví dụ: bash scripts/chuyen-may-2-khoi-phuc.sh backups/chuyen-may-20261121-220000"
BK="${BK%/}"
for f in swe-db.dump so-dong.txt minio-data.tgz minio-image.tar; do
  [ -s "$BK/$f" ] || die "Thiếu file $BK/$f — chép NGUYÊN thư mục sao lưu từ máy cũ sang."
done
BK_ABS=$(cd "$BK" && pwd)
NAME=$(basename "$BK_ABS")
mkdir -p backups && chmod 700 backups
MARK_NEW="backups/.may-moi"            # stack trên máy này do script này tạo ra
MARK_DONE="backups/.da-khoi-phuc-$NAME" # đã khôi phục + đối chiếu xong bản sao lưu này

# ---------- .env: dùng bản của máy cũ (cùng token Tunnel, tài khoản admin...) ----------
if [ ! -f .env ]; then
  [ -f "$BK/.env" ] || die "Thiếu file .env — chép .env từ máy cũ vào $(pwd)."
  cp "$BK/.env" .env && chmod 600 .env
  ok "Đã lấy .env từ bản sao lưu"
elif [ -f "$BK/.env" ] && ! cmp -s .env "$BK/.env"; then
  echo "File .env ở đây KHÁC .env của máy cũ (token Tunnel/mật khẩu có thể sai)."
  read -r -p "Dùng .env của máy cũ? (bản hiện tại được giữ lại thành .env.truoc-chuyen-may) [Y/n] " a || a=""
  if [ "$a" != n ] && [ "$a" != N ]; then
    cp .env .env.truoc-chuyen-may && chmod 600 .env.truoc-chuyen-may
    cp "$BK/.env" .env && chmod 600 .env
    ok "Đã dùng .env của máy cũ"
  fi
fi

# ---------- Chặn ghi đè dữ liệu không rõ nguồn gốc ----------
PROJECT=$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_-')
EXISTING=$(dc ps -aq 2>/dev/null || true)
EXISTING_VOLS=$(docker volume ls -q --filter "label=com.docker.compose.project=$PROJECT" 2>/dev/null || true)
if [ -f "$MARK_DONE" ]; then
  say "Bản sao lưu $NAME đã được khôi phục và đối chiếu trước đó — bỏ qua phần khôi phục"
elif [ -n "$EXISTING$EXISTING_VOLS" ]; then
  if [ -f "$MARK_NEW" ]; then
    say "Lần chạy trước chưa xong — xoá dữ liệu dở dang do script tạo trên máy này và làm lại"
    dc down -v >/dev/null 2>&1 || true
  else
    shopt -s nullglob; done_before=(backups/.da-khoi-phuc-*); shopt -u nullglob
    if [ ${#done_before[@]} -gt 0 ]; then
      die "Máy này ĐANG CHẠY DỮ LIỆU THẬT (đã chuyển từ ${done_before[0]#backups/.da-khoi-phuc-}).
  Script không khôi phục đè để tránh mất các đơn hàng phát sinh sau khi chuyển máy.
  KHÔNG chạy 'down -v'. Nếu thật sự cần thay dữ liệu, liên hệ hỗ trợ."
    fi
    die "Máy này ĐÃ CÓ website/dữ liệu không do script này tạo. Để không ghi đè dữ liệu thật, script dừng lại.
  Nếu đây là MÁY CŨ: đừng chạy bước 2 ở đây.
  CHỈ KHI đây là máy MỚI chưa từng chạy website thật (chỉ có dữ liệu chạy thử), xoá bằng lệnh
  dưới rồi chạy lại:
    docker compose -f $COMPOSE_FILE down -v"
  fi
fi

if [ ! -f "$MARK_DONE" ]; then
  [ -f "$BK/DA-CU.txt" ] && die "Bản sao lưu này đã CŨ: $(head -1 "$BK/DA-CU.txt")
  Chạy lại bước 1 trên máy cũ để tạo bản mới, rồi chép bản mới sang."
  TG=$(printf '%s' "$NAME" | sed -n 's/^chuyen-may-\([0-9]\{4\}\)\([0-9]\{2\}\)\([0-9]\{2\}\)-\([0-9]\{2\}\)\([0-9]\{2\}\).*/\4:\5 ngày \3\/\2\/\1/p')
  echo
  echo "Bản sao lưu này tạo lúc ${TG:-(không rõ)}. Từ lúc đó máy cũ KHÔNG được nhận thêm đơn —"
  echo "website trên máy cũ phải đang TẮT (bước 1 tự tắt). Nếu máy cũ đã bật lại sau đó, chạy lại bước 1."
  echo "Nếu không, 2 máy sẽ cùng nhận khách với 2 database khác nhau."
  read -r -p "Đã chạy bước 1 trên máy cũ và website máy cũ đang tắt? [y/N] " a || a=""
  [ "$a" = y ] || [ "$a" = Y ] || die "Đã huỷ — chưa thay đổi gì. Chạy bước 1 trên máy cũ trước."
  touch "$MARK_NEW"

  say "1. Nạp image MinIO từ máy cũ"
  loaded=$(docker load -i "$BK/minio-image.tar") || die "Không nạp được image MinIO từ $BK/minio-image.tar"
  ok "$loaded"

  say "2. Build API (vài phút nếu chưa chạy --chuan-bi)"
  dc build api || die "Build API lỗi — website CHƯA được bật trên máy này. Kiểm tra mạng rồi chạy lại."

  say "3. Nạp ảnh (MinIO) — trước khi MinIO chạy lần đầu"
  dc up --no-start minio >/dev/null 2>&1 || die "Không tạo được container MinIO."
  docker run --rm --volumes-from "$(dc ps -aq minio | head -1)" -v "$BK_ABS":/backup:ro alpine \
    tar xzf /backup/minio-data.tgz -C /data
  ok "Đã nạp ảnh"

  say "4. Khôi phục database"
  dc up -d postgres minio >/dev/null 2>&1 || die "Không khởi động được PostgreSQL/MinIO."
  cho_postgres || die "PostgreSQL không sẵn sàng. Xem: docker compose -f $COMPOSE_FILE logs --tail=30 postgres"
  dc exec -T postgres sh -c 'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner --clean --if-exists' < "$BK/swe-db.dump" ||
    die "Khôi phục database lỗi — website CHƯA được bật. Chụp màn hình gửi hỗ trợ."
  ok "Đã khôi phục database"

  say "5. Đối chiếu số dòng từng bảng với máy cũ"
  dem_dong > "$BK/so-dong-may-moi.txt" || die "Không đếm được dữ liệu trên máy mới."
  if ! diff -u "$BK/so-dong.txt" "$BK/so-dong-may-moi.txt"; then
    die "Dữ liệu KHÔNG khớp máy cũ (xem các dòng -/+ ở trên). Website CHƯA được bật. Chụp màn hình gửi hỗ trợ."
  fi
  ok "Khớp hoàn toàn: $(wc -l < "$BK/so-dong.txt") bảng"
  touch "$MARK_DONE"
  # Từ đây đây là DỮ LIỆU THẬT: gỡ dấu "máy mới" để không lần chạy nào sau này
  # (kể cả với bản sao lưu khác) được phép xoá nó.
  rm -f "$MARK_NEW"
fi

# ---------- Bật API + Tunnel ----------
say "6. Bật API và Cloudflare Tunnel"
dc up -d || die "Không bật được website. Xem: docker compose -f $COMPOSE_FILE logs --tail=50 api"
okhealth=0
for _ in $(seq 1 36); do
  curl -fsS -m 3 http://localhost:4000/health 2>/dev/null | grep -q '"database":"connected"' && { okhealth=1; break; }
  sleep 5
done
[ "$okhealth" = 1 ] || die "API chưa trả lời /health sau 3 phút. Xem: docker compose -f $COMPOSE_FILE logs --tail=50 api"
ok "API đang chạy và kết nối được database"

say "7. Kiểm tra tổng thể (Docker → API → Tunnel → website)"
bash scripts/kiem-tra-laptop.sh 2>&1 | tee "$BK/kiem-tra.txt" || true

# Máy này giờ là máy chủ: máy ngủ là website gián đoạn
if command -v powercfg.exe >/dev/null 2>&1 || [ -x /mnt/c/Windows/System32/powercfg.exe ]; then
  say "8. Giữ máy luôn thức"
  if read -r -p "  Đặt Windows KHÔNG ngủ khi cắm sạc? (khuyên dùng cho máy chủ) [Y/n] " a; then
    if [ "$a" = n ] || [ "$a" = N ]; then echo "  Bỏ qua."; else bash scripts/giu-may-thuc.sh || true; fi
  fi
fi

count() { awk -F'|' -v t="$1" '$1 == t { print $2 }' "$BK/so-dong.txt"; }
DATA="$(count orders) đơn hàng | $(count products) sản phẩm | $(count customers) khách hàng (khớp máy cũ)"
if grep -q "Tất cả đều ổn" "$BK/kiem-tra.txt"; then
  say "XONG — website đang chạy trên máy này"
  echo "  Dữ liệu: $DATA"
else
  say "ĐÃ KHÔI PHỤC DỮ LIỆU VÀ BẬT API — nhưng còn vấn đề ở bước kiểm tra (các mục ✘ ở trên)"
  echo "  Dữ liệu: $DATA"
  echo "  Thường gặp nhất là Tunnel chưa kết nối (kiểm tra CLOUDFLARE_TUNNEL_TOKEN trong .env)."
  echo "  Chụp màn hình phần kiểm tra gửi hỗ trợ. Sửa xong chạy lại: bash scripts/kiem-tra-laptop.sh"
fi
echo "  Kiểm tra thêm: Cloudflare Zero Trust → Networks → Tunnels: chỉ còn kết nối từ máy này."
echo "  Đăng nhập admin bị 401 thì chạy: bash scripts/dat-tai-khoan-admin.sh"
echo "  Giữ nguyên máy cũ vài ngày (không gỡ Docker, không chạy 'down -v') để còn đường lui."

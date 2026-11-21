#!/usr/bin/env bash
# ============================================================
# CHUYỂN MÁY CHỦ — BƯỚC 1/2. Chạy trên MÁY CŨ (máy đang giữ dữ liệu thật),
# trong Ubuntu (WSL), tại thư mục repo:
#   cd ~/ketnoi-shop && git pull && bash scripts/chuyen-may-1-sao-luu.sh
#
# Script sẽ:
#   1. Tạm ngừng nhận đơn: dừng api + cloudflared (khách vẫn xem sản phẩm nhờ cache web).
#   2. Sao lưu database, ảnh (MinIO), image MinIO và file .env vào
#      backups/chuyen-may-<thời gian>/  → chép NGUYÊN thư mục này sang máy mới.
#   3. Ghi số dòng của từng bảng để máy mới đối chiếu sau khi khôi phục.
#   4. Tắt website trên máy này (GIỮ NGUYÊN dữ liệu) để máy cũ không tự bật lại
#      Tunnel khi khởi động lại — tránh 2 máy cùng nhận khách.
# Muốn quay lại dùng máy cũ: docker compose -f docker-compose.laptop.yml up -d
# ============================================================
set -euo pipefail
cd "$(dirname "$0")/.."
COMPOSE_FILE="docker-compose.laptop.yml"
dc() { docker compose -f "$COMPOSE_FILE" "$@"; }
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ok() { printf '  \033[32m✔ %s\033[0m\n' "$*"; }
die() { printf '\n\033[31m✘ %s\033[0m\n' "$*" >&2; exit 1; }

# Đếm số dòng của mọi bảng (schema public), mỗi dòng "tên_bảng|số_dòng"
COUNT_SQL="SELECT format('SELECT %L, count(*) FROM %I', tablename, tablename) FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename \\gexec"
dem_dong() {
  printf '%s\n' "$COUNT_SQL" |
    dc exec -T postgres sh -c 'psql -X -q -At -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
}

# ---------- Kiểm tra đúng máy, đúng thư mục ----------
docker info >/dev/null 2>&1 || die "Docker chưa chạy — mở Docker Desktop, đợi chạy xong rồi chạy lại."
[ -f .env ] || die "Không thấy file .env trong $(pwd). Hãy chạy trong thư mục đang chạy website (thường là ~/ketnoi-shop)."
PG_ID=$(dc ps -aq postgres 2>/dev/null | head -1 || true)
MINIO_ID=$(dc ps -aq minio 2>/dev/null | head -1 || true)
[ -n "$PG_ID" ] && [ -n "$MINIO_ID" ] ||
  die "Không thấy container postgres/minio của website trong thư mục này. Hãy chạy trên đúng MÁY CŨ, trong thư mục đã dùng để chạy website."

echo "Script sẽ TẠM NGỪNG NHẬN ĐƠN (khách vẫn xem được sản phẩm), sao lưu dữ liệu,"
echo "rồi TẮT website trên máy này. Dữ liệu trên máy này được giữ nguyên."
read -r -p "Tiếp tục? [y/N] " a || a=""
[ "$a" = y ] || [ "$a" = Y ] || die "Đã huỷ — chưa thay đổi gì."

# ---------- 1. Ngừng nhận đơn ----------
say "1. Tạm ngừng nhận đơn"
dc start postgres >/dev/null
dc stop api cloudflared >/dev/null 2>&1 || true
ok "Đã dừng api và cloudflared"
for _ in $(seq 1 30); do
  dc exec -T postgres sh -c 'pg_isready -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' 2>/dev/null && break
  sleep 2
done
dc exec -T postgres sh -c 'pg_isready -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' ||
  die "PostgreSQL không sẵn sàng. Xem: docker compose -f $COMPOSE_FILE logs --tail=30 postgres"

# ---------- 2. Sao lưu ----------
say "2. Sao lưu"
OUT="backups/chuyen-may-$(date +%Y%m%d-%H%M%S)"
mkdir -p backups && chmod 700 backups
mkdir "$OUT" && chmod 700 "$OUT"

(set -o noclobber
 dc exec -T postgres sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --format=custom' > "$OUT/swe-db.dump")
[ -s "$OUT/swe-db.dump" ] || die "File sao lưu database rỗng — website vẫn đang tạm dừng, chụp màn hình gửi hỗ trợ."
# Đọc lại file vừa tạo để chắc nó dùng được (grep -c đọc hết, không cắt ngang pipe)
n=$(dc exec -T postgres pg_restore --list < "$OUT/swe-db.dump" | grep -c "TABLE DATA" || true)
[ "${n:-0}" -gt 0 ] || die "File sao lưu database không đọc lại được."
ok "Database: $OUT/swe-db.dump ($(du -h "$OUT/swe-db.dump" | cut -f1), $n bảng)"

dem_dong > "$OUT/so-dong.txt" || die "Không đếm được dữ liệu."
ok "Đã ghi số dòng từng bảng: $OUT/so-dong.txt"

docker run --rm --volumes-from "$MINIO_ID" -v "$PWD/$OUT":/backup alpine \
  tar czf /backup/minio-data.tgz -C /data .
ok "Ảnh (MinIO): $OUT/minio-data.tgz ($(du -h "$OUT/minio-data.tgz" | cut -f1))"

# Image minio/minio đã bị gỡ khỏi Docker Hub — mang bản đang chạy ở máy này sang.
IMG=$(docker inspect -f '{{.Config.Image}}' "$MINIO_ID")
docker save "$IMG" -o "$OUT/minio-image.tar"
ok "Image MinIO ($IMG): $OUT/minio-image.tar"

cp .env "$OUT/.env" && chmod 600 "$OUT/.env"
ok "File cấu hình: $OUT/.env"

# ---------- 3. Tắt website trên máy cũ ----------
say "3. Tắt website trên máy này (giữ nguyên dữ liệu)"
dc down >/dev/null 2>&1 ||
  die "Sao lưu đã xong nhưng chưa tắt được website trên máy này — chạy: docker compose -f $COMPOSE_FILE down"
ok "Đã tắt. Muốn quay lại máy cũ: docker compose -f $COMPOSE_FILE up -d"

# ---------- Tóm tắt ----------
count() { awk -F'|' -v t="$1" '$1 == t { print $2 }' "$OUT/so-dong.txt"; }
WIN_PATH=$(wslpath -w "$PWD/$OUT" 2>/dev/null || echo "$PWD/$OUT")
say "XONG BƯỚC 1"
echo "  Đơn hàng: $(count orders) | Sản phẩm: $(count products) | Khách hàng: $(count customers)"
echo
echo "Chép NGUYÊN thư mục này sang máy mới bằng USB (dán đường dẫn vào thanh địa chỉ File Explorer):"
echo "  $WIN_PATH"
echo
echo "⚠ Thư mục chứa toàn bộ dữ liệu khách hàng và mật khẩu (.env): chỉ chép qua USB,"
echo "  không gửi qua chat/email, xoá khỏi USB sau khi máy mới chạy ổn."
echo "Trên MÁY MỚI chạy: bash scripts/chuyen-may-2-khoi-phuc.sh backups/$(basename "$OUT")"

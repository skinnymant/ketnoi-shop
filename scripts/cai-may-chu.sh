#!/usr/bin/env bash
# ============================================================
# CHẠY WEBSITE TRÊN MÁY NÀY — một lệnh cho mọi trường hợp. Trong Ubuntu (WSL):
#   cd ~/ketnoi-shop && git pull && bash scripts/cai-may-chu.sh
#
# Script tự nhận biết máy đang ở trường hợp nào:
#   - Máy đã có dữ liệu website        → bật lại        (scripts/bat-website.sh)
#     (Ubuntu bị cài lại nên mất .env  → dựng lại .env khớp với dữ liệu cũ rồi bật lại)
#   - Có bản sao lưu của máy cũ        → khôi phục      (scripts/chuyen-may-2-khoi-phuc.sh)
#   - Website đang chạy ở máy khác     → không làm gì
#   - Máy mới, không có dữ liệu cũ     → CÀI MỚI, chỉ sau khi bạn gõ xác nhận
# Cài mới = bắt đầu từ 0 đơn hàng, 0 khách hàng. Máy cũ còn mở được thì chuyển dữ liệu
# sang (docs/04 mục 14), đừng cài mới.
#
# An toàn dữ liệu: không bao giờ xoá volume; chỉ nạp sản phẩm vào database do chính script
# này vừa tạo, chưa có đơn/khách nào và chưa mở ra Internet (dấu backups/.cai-moi).
# Dừng giữa chừng thì chạy lại đúng lệnh trên, script làm tiếp phần còn lại.
#
# Đổi token Cloudflare Tunnel (vừa đổi trên Cloudflare, hoặc nhập sai):
#   bash scripts/cai-may-chu.sh --token
# ============================================================
set -uo pipefail
umask 077
cd "$(dirname "$0")/.." || exit 1
. scripts/mo-docker.sh
COMPOSE_FILE="docker-compose.laptop.yml"
API_URL="${API_URL:-https://api.swevietnam.com}"
SITE_URL="${SITE_URL:-https://www.swevietnam.com}"
MARK="backups/.cai-moi" # đang cài mới, chưa mở ra Internet; nội dung "da-nap" = đã nạp sản phẩm
ENV_TAM="" # file dùng thay cho .env trong lúc dựng lại .env
dc() { docker compose ${ENV_TAM:+--env-file "$ENV_TAM"} -f "$COMPOSE_FILE" "$@"; }
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ok() { printf '  \033[32m✔ %s\033[0m\n' "$*"; }
die() { printf '\n\033[31m✘ %s\033[0m\n' "$*" >&2; exit 1; }
# Hai cửa sổ cùng chạy thì cửa sổ sau có thể nạp đè khi cửa sổ trước đã mở website.
exec 9<scripts/cai-may-chu.sh
flock -n 9
[ $? -ne 1 ] || die "Lệnh này đang chạy ở một cửa sổ khác. Đợi cửa sổ đó xong."
CHAY_LAI="Kiểm tra mạng rồi chạy lại đúng lệnh này — script làm tiếp phần còn lại."

ngau_nhien() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c "$1"; }
env_get() { sed -n "s/^$1=//p" "${ENV_TAM:-.env}" | tail -1; }
env_set() { # thay giá trị tại chỗ, giữ nguyên các dòng khác
  K="$1" V="$2" awk 'BEGIN { k = ENVIRON["K"] "="; v = ENVIRON["V"] }
    index($0, k) == 1 { if (!n++) print k v; next } { print }
    END { if (!n) print k v }' "${ENV_TAM:-.env}" > backups/.env.moi && mv backups/.env.moi "${ENV_TAM:-.env}"
}
MK_MOI="" # tên các mật khẩu vừa đặt mới
dat_mat_khau() { # đặt mật khẩu ngẫu nhiên cho chỗ còn trống hoặc còn giá trị mẫu
  local k
  for k in POSTGRES_PASSWORD MINIO_ROOT_PASSWORD JWT_SECRET ADMIN_PASSWORD; do
    case "$(env_get "$k")" in ""|DOI_*) env_set "$k" "$(ngau_nhien 32)"; MK_MOI="$MK_MOI $k " ;; esac
  done
}
sql() { dc exec -T postgres sh -c 'psql -X -q -At -v ON_ERROR_STOP=1 "$@" -U "$POSTGRES_USER" -d "$POSTGRES_DB"' _ "$@"; }

hoi_token() { # → $TOKEN
  cat <<'EOF'
  Lấy TOKEN của Cloudflare Tunnel trên trình duyệt:
    1. Mở https://dash.cloudflare.com → Networking → Tunnels → bấm vào Tunnel của website.
       (Không thấy mục đó: https://one.dash.cloudflare.com → Networks → Connectors.)
    2. Bấm "Rotate token" (có giao diện ghi "Refresh token"): máy cũ sẽ không tự nối lại được
       nữa, tránh 2 máy cùng nhận khách với 2 database khác nhau.
    3. Bấm "Add a replica" → copy cả dòng lệnh có chuỗi dài bắt đầu bằng eyJ (không chạy lệnh đó).
  Chưa có Tunnel nào: làm docs/04 mục 4.
EOF
  local a
  while :; do
    read -r -s -p "  Bấm chuột phải để dán vào đây rồi Enter (màn hình không hiện gì là bình thường): " a ||
      die "Đã dừng — chưa có token. Chạy lại khi đã lấy được token."
    echo
    TOKEN=$(printf '%s' "$a" | grep -oE 'eyJ[A-Za-z0-9+/_=-]{40,}' | head -1)
    # Token là base64 của {"a": tài khoản, "t": tunnel, "s": khoá}
    [[ "$(printf '%s' "$TOKEN" | base64 -d 2>/dev/null | tr -cd '[:print:]')" == *'"t":'* ]] && return 0
    echo "  ✘ Chưa đúng: không thấy chuỗi eyJ… hoặc copy thiếu. Copy lại rồi dán."
  done
}

co_image_minio() {
  docker image inspect minio/minio >/dev/null 2>&1 || docker build -t minio/minio minio/ ||
    die "Chưa dựng được kho ảnh MinIO. $CHAY_LAI"
}

chi_mot_may() { # chỉ đi tiếp khi không máy nào khác đang giữ website
  local code
  code=$(curl -sS -m 15 -w '\n%{http_code}' "$API_URL/health" 2>/dev/null)
  case "$code" in
    *'"database":"connected"'*200)
      ok "Website ĐANG chạy từ một máy khác — không cài thêm ở đây (tránh 2 máy cùng nhận khách)."
      exit 0 ;;
    *530 | *52[123] | *000) ;; # không máy nào đang giữ website (1033) hoặc chưa có địa chỉ
    *)
      die "Vẫn có một máy KHÁC trả lời ở $API_URL (HTTP ${code##*$'\n'}) → chưa cài mới ở đây.
  Dữ liệu thật nằm ở máy đó. Trên máy đó chạy: cd ~/ketnoi-shop && git pull && bash scripts/bat-website.sh
  (HTTP 403/503 cũng có thể do Cloudflare chặn: docs/04 mục 12.)" ;;
  esac
}

container_cu() { # container (kể cả đã dừng) của dịch vụ $1; $2: lọc thêm
  docker ps -aq --filter "label=com.docker.compose.project=$PROJECT" --filter "label=com.docker.compose.service=$1" \
    --filter "label=com.docker.compose.oneoff=False" ${2:+--filter "$2"} | head -1
}

# Gỡ/cài lại Ubuntu làm mất .env, còn đơn hàng vẫn nằm trong Docker. Lấy lại cấu hình từ container cũ;
# phần nào không còn thì đặt mới cho khớp. Chỉ ghi .env ở bước cuối nên dừng giữa chừng vẫn chạy lại được.
dung_lai_env() {
  local dv k v id
  say "C. Dữ liệu còn trong Docker nhưng thiếu file .env → dựng lại .env"
  mkdir -p backups && chmod 700 backups
  ENV_TAM=backups/.env.dang-dung
  cp .env.laptop.example "$ENV_TAM" && chmod 600 "$ENV_TAM"
  while read -r dv k; do
    id=$(container_cu "$dv")
    [ -n "$id" ] || continue
    v=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$id" | sed -n "s/^$k=//p" | head -1)
    [ -n "$v" ] || continue
    case "$v" in *[!A-Za-z0-9_@%+=:,./-]*) v="'${v//\'/\\\'}'" ;; esac # có ký tự đặc biệt: bọc nháy đơn
    [ "$k" != TUNNEL_TOKEN ] || k=CLOUDFLARE_TUNNEL_TOKEN
    env_set "$k" "$v"
  done <<'EOF'
postgres POSTGRES_USER
postgres POSTGRES_PASSWORD
postgres POSTGRES_DB
minio MINIO_ROOT_USER
minio MINIO_ROOT_PASSWORD
api MINIO_BUCKET
api MINIO_PUBLIC_URL
api JWT_SECRET
api JWT_EXPIRES
api ADMIN_EMAIL
api ADMIN_PASSWORD
api CORS_ORIGINS
cloudflared TUNNEL_TOKEN
EOF
  dat_mat_khau
  if [[ "$(env_get CLOUDFLARE_TUNNEL_TOKEN)" != eyJ* ]]; then
    hoi_token
    env_set CLOUDFLARE_TUNNEL_TOKEN "$TOKEN"
  fi
  co_image_minio
  docker image inspect "$PROJECT-api" >/dev/null 2>&1 || dc build api || die "Chưa dựng được API. $CHAY_LAI"
  # Database vẫn giữ mật khẩu cũ, có thể đã mất → đặt lại cho khớp .env, từ bên trong container nên
  # không cần mật khẩu cũ. Luôn làm, vì lần chạy trước có thể đã dừng ngay trước bước này.
  dc up -d postgres || die "Không bật được database. $CHAY_LAI"
  for _ in $(seq 1 30); do sql <<<'SELECT 1' >/dev/null 2>&1 && break; sleep 2; done
  sql <<'SQL' || die "Không mở được database cũ — dữ liệu vẫn còn nguyên. Chụp màn hình gửi hỗ trợ."
\getenv mk POSTGRES_PASSWORD
ALTER USER CURRENT_USER PASSWORD :'mk';
SQL
  mv "$ENV_TAM" .env
  ENV_TAM=""
  ok "Đã có lại file .env"
  [[ "$MK_MOI" != *" ADMIN_PASSWORD "* ]] ||
    echo "  Mật khẩu quản trị đã đặt mới. Xem: grep ADMIN_PASSWORD .env   (không chụp hay gửi cho ai)"
}

mo_ra_internet() {
  bash scripts/bat-website.sh || return
  # Web còn giữ trang sản phẩm với mã của database cũ: khách mở trang đầu tiên sẽ không đặt được
  # hàng. Mở trước mỗi trang một lần để web lấy mã mới.
  say "Cập nhật trang sản phẩm trên web"
  sql <<<'SELECT slug FROM products WHERE is_active AND deleted_at IS NULL' |
    sed "s#^#$SITE_URL/san-pham/#" | xargs -r -P 4 -n 1 curl -sL -m 30 -o /dev/null
  ok "Xong"
}

say "A. Docker"
dam_bao_docker 9<&- || die "$LOI_DOCKER" # 9<&-: Docker Desktop vừa được mở không giữ khoá ở trên
ok "Docker đang chạy"

# ---------- Đổi token Tunnel ----------
if [ "${1:-}" = "--token" ]; then
  [ -f .env ] || die "Máy này chưa cài website. Chạy: bash scripts/cai-may-chu.sh"
  say "B. Đổi token Cloudflare Tunnel"
  mkdir -p backups
  hoi_token
  env_set CLOUDFLARE_TUNNEL_TOKEN "$TOKEN"
  dc rm -sf cloudflared >/dev/null 2>&1 # container Tunnel không chứa dữ liệu; bật lại với token mới
  ok "Đã lưu token mới"
  mo_ra_internet
  exit
fi

# ---------- Máy này đang ở trường hợp nào ----------
say "B. Máy này đang ở trường hợp nào"
PROJECT=$(basename "$PWD" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_-')
PG_VOL=$(docker volume ls -q --filter "label=com.docker.compose.project=$PROJECT" \
  --filter "label=com.docker.compose.volume=postgres_data")
BK="" # bản sao lưu mới nhất từ máy cũ (tên theo thời gian nên bản cuối là mới nhất)
for d in backups/chuyen-may-*/; do [ -f "$d/swe-db.dump" ] && BK=${d%/}; done

if [ -f "$MARK" ]; then
  [ -z "$BK" ] || die "Máy này đang cài mới dở dang, nhưng lại có bản sao lưu dữ liệu thật: $BK
  - Dùng dữ liệu thật (nên chọn): xoá phần cài dở rồi chạy lại lệnh này:
      docker compose -f $COMPOSE_FILE down -v && rm $MARK
  - Vẫn muốn cài mới từ đầu: chuyển thư mục sao lưu đó ra khỏi backups/ rồi chạy lại lệnh này."
  echo "  Lần cài mới trước chưa xong → làm tiếp."
elif [ -n "$PG_VOL" ] && ! { [ -f backups/.may-moi ] && [ -n "$BK" ]; }; then
  ok "Đã có dữ liệu website ($PG_VOL) → bật lại website."
  if [ ! -f .env ]; then
    [ -n "$(container_cu cloudflared status=running)" ] || chi_mot_may
    dung_lai_env
    # Mã nguồn vừa tải lại mới hơn API nằm sẵn trong Docker: website chạy lại trước, rồi cập nhật API.
    bash scripts/bat-website.sh || exit
    exec bash scripts/sua-api.sh
  fi
  exec bash scripts/bat-website.sh
elif [ -n "$BK" ]; then
  ok "Có bản sao lưu từ máy cũ → khôi phục $BK"
  exec bash scripts/chuyen-may-2-khoi-phuc.sh "$BK"
else
  echo "  Máy này CHƯA có dữ liệu website."
fi

# ---------- Từ đây: cài mới ----------
chi_mot_may

LAN_DAU=0
if [ ! -f "$MARK" ]; then
  LAN_DAU=1
  say "C. Xác nhận cài mới"
  KHAC=$(docker volume ls -q --filter "label=com.docker.compose.volume=postgres_data" | tr '\n' ' ')
  if [ -n "$KHAC" ]; then
    echo "  ⚠ Máy này có database của thư mục/dự án khác: $KHAC"
    echo "    Nếu đó là website SWE: DỪNG LẠI, chạy script trong đúng thư mục cũ."
  fi
  cat <<'EOF'
  Cài mới nghĩa là:
    - Bắt đầu từ 0 đơn hàng, 0 khách hàng; sản phẩm và giá lấy theo danh mục gốc trong mã nguồn.
    - Đơn hàng, khách hàng, sản phẩm đã sửa ở máy cũ KHÔNG có ở đây và không gộp lại được sau này.
  Máy cũ còn mở được thì đừng cài mới. Trên máy cũ chạy:
      cd ~/ketnoi-shop && git pull && bash scripts/chuyen-may-1-sao-luu.sh
  rồi chép thư mục sao lưu vào ~/ketnoi-shop/backups/ của máy này và chạy lại lệnh này.
EOF
  read -r -p "  Gõ CAI MOI để cài mới (gõ gì khác để dừng): " a || a=""
  [ "${a^^}" = "CAI MOI" ] || die "Đã dừng — chưa thay đổi gì."
fi

say "D. Vài câu hỏi trước khi cài (sau đó máy tự làm hết)"
# Cùng nguồn với trang thanh toán: hai nơi khác nhau thì khách chọn chuyển khoản sẽ bị báo lỗi.
nh() { sed -n "s/^ *$1: '\([^']*\)'.*/\1/p" ketnoi-shop/web/lib/merchant-bank.ts | head -1; }
NH_MA=$(nh bankCode); NH_SO=$(nh accountNumber); NH_TEN=$(nh accountName)
[ -n "$NH_MA" ] && [ -n "$NH_SO" ] && [ -n "$NH_TEN" ] || die "Không đọc được tài khoản trong ketnoi-shop/web/lib/merchant-bank.ts"
echo "  Khách chuyển khoản sẽ thấy mã QR về tài khoản:"
echo "  Mã ngân hàng: $NH_MA$([ "$NH_MA" = 970422 ] && echo ' (MB Bank)')"
echo "  Số tài khoản: $NH_SO"
echo "  Tên:          $NH_TEN"
read -r -p "  Đúng là tài khoản nhận tiền của cửa hàng? [Y/n] " a || a=n
case "$a" in
  n|N) NH_BAT=false; echo "  → Chưa bật chuyển khoản, khách chỉ đặt được COD. Nhờ hỗ trợ sửa tài khoản (docs/07)." ;;
  *) NH_BAT=true ;;
esac
if command -v powercfg.exe >/dev/null 2>&1 || [ -x /mnt/c/Windows/System32/powercfg.exe ]; then
  read -r -p "  Đặt Windows KHÔNG ngủ khi cắm sạc? (máy ngủ là website ngừng) [Y/n] " a || a=n
  case "$a" in n|N) ;; *) bash scripts/giu-may-thuc.sh ;; esac
fi
# Lần đầu luôn hỏi token: token có sẵn trong .env có thể là token máy cũ còn dùng.
TOKEN=""
if [ "$LAN_DAU" = 1 ] || [[ "$(env_get CLOUDFLARE_TUNNEL_TOKEN 2>/dev/null)" != eyJ* ]]; then hoi_token; fi

say "E. File cấu hình .env"
mkdir -p backups && chmod 700 backups
[ -f .env ] || [ -z "$PG_VOL" ] || die "Thiếu file .env trong khi database đã được tạo. Xoá phần cài dở rồi chạy lại:
  docker compose -f $COMPOSE_FILE down -v"
# Chưa có database nào ở đây: dấu của lần chuyển máy bỏ dở (nếu có) không còn ý nghĩa.
[ -n "$PG_VOL" ] || { rm -f backups/.may-moi; : > "$MARK"; }
[ -f .env ] || cp .env.laptop.example .env
chmod 600 .env
dat_mat_khau
[ -z "$TOKEN" ] || env_set CLOUDFLARE_TUNNEL_TOKEN "$TOKEN"
ok "Đã đặt mật khẩu ngẫu nhiên và token Cloudflare Tunnel"

say "F. Tải và dựng phần mềm (lần đầu phải tải nhiều nên lâu, tuỳ mạng — cứ để chạy)"
co_image_minio
dc pull postgres cloudflared || die "Chưa tải được image. $CHAY_LAI"
dc build api || die "Chưa dựng được API. $CHAY_LAI"
ok "Đã có đủ image"

say "G. Bật database, kho ảnh và API (chưa mở ra Internet)"
dc up -d postgres minio api || {
  chiem=$(docker ps --filter publish=4000 --format '{{.Names}} {{.Label "com.docker.compose.project"}}' |
    awk -v p="$PROJECT" '$2 != p { print $1; exit }')
  [ -z "$chiem" ] || die "Cổng 4000 đang bị chương trình khác trong Docker chiếm: $chiem
  Dừng nó (không xoá dữ liệu của nó) rồi chạy lại lệnh này:  docker stop $chiem"
  die "Không bật được database/API (lỗi ở trên). Chụp màn hình gửi hỗ trợ."
}
song=0
for _ in $(seq 1 60); do
  [[ "$(curl -sS -m 3 http://localhost:4000/health 2>/dev/null)" == *'"database":"connected"'* ]] && { song=1; break; }
  sleep 3
done
[ "$song" = 1 ] || { dc logs --tail=15 api 2>&1 | sed 's/^/    /' >&2; die "API chưa chạy sau 3 phút (log ở trên). Chụp màn hình gửi hỗ trợ."; }
ok "API chạy và kết nối được database"

say "H. Nạp sản phẩm, bật chuyển khoản, mở quyền xem ảnh"
if [ "$(cat "$MARK")" = da-nap ]; then
  ok "Sản phẩm đã nạp ở lần chạy trước"
else
  # Việc nạp xoá đơn hàng → chỉ nạp khi chắc chắn chưa có đơn và khách nào.
  dem=$(sql <<<'SELECT (SELECT count(*) FROM orders), (SELECT count(*) FROM customers)')
  [ "$dem" = "0|0" ] || die "Database không trống (đơn|khách = ${dem:-không đọc được}) → KHÔNG nạp sản phẩm. Chụp màn hình gửi hỗ trợ."
  dc exec -T api npx prisma db seed </dev/null || die "Chưa nạp được sản phẩm. Chạy lại đúng lệnh này."
  echo da-nap > "$MARK"
  ok "Đã nạp sản phẩm"
fi

sql -v ma="$NH_MA" -v so="$NH_SO" -v ten="$NH_TEN" -v bat="$NH_BAT" <<'SQL' || die "Chưa lưu được tài khoản nhận tiền."
INSERT INTO settings (key, value)
VALUES ('bank_code', :'ma'), ('bank_account', :'so'), ('bank_name', :'ten'), ('bank_transfer_enabled', :'bat')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
SQL
[ "$NH_BAT" = false ] || ok "Đã bật chuyển khoản về $NH_SO"

dc exec -T api node --no-warnings - <<'JS' || die "Chưa mở được quyền xem ảnh. Chạy lại đúng lệnh này."
const { S3Client, HeadBucketCommand, CreateBucketCommand, PutBucketPolicyCommand } = require('@aws-sdk/client-s3');
const e = process.env, Bucket = e.MINIO_BUCKET;
const s3 = new S3Client({ endpoint: e.MINIO_ENDPOINT, region: e.MINIO_REGION, forcePathStyle: true,
  credentials: { accessKeyId: e.MINIO_ACCESS_KEY, secretAccessKey: e.MINIO_SECRET_KEY } });
// Ai cũng xem được từng ảnh (để hiện trên web), không liệt kê và không ghi được.
const Policy = JSON.stringify({ Version: '2012-10-17', Statement: [{ Effect: 'Allow',
  Principal: { AWS: ['*'] }, Action: ['s3:GetObject'], Resource: [`arn:aws:s3:::${Bucket}/*`] }] });
(async () => {
  for (let lan = 1; ; lan++) { // MinIO có thể khởi động chậm hơn API
    try {
      await s3.send(new HeadBucketCommand({ Bucket })).catch(() => s3.send(new CreateBucketCommand({ Bucket })));
      await s3.send(new PutBucketPolicyCommand({ Bucket, Policy }));
      return;
    } catch (err) {
      if (lan === 15) { console.error(err.message); process.exit(1); }
      await new Promise((r) => setTimeout(r, 2000));
    }
  }
})();
JS
ok "Kho ảnh sẵn sàng"

# Phần cài đặt đã xong: từ đây là database thật của website, không script nào được nạp lại.
rm -f "$MARK"
say "I. Mở website ra Internet"
mo_ra_internet </dev/null
kq=$?

say "TÀI KHOẢN QUẢN TRỊ"
echo "  Đăng nhập:    https://www.swevietnam.com/admin/dang-nhap"
echo "  Email:        $(env_get ADMIN_EMAIL)"
echo "  Xem mật khẩu: grep ADMIN_PASSWORD .env     Đổi: bash scripts/dat-tai-khoan-admin.sh"
echo "  Không chụp hay gửi mật khẩu và file .env cho ai, kể cả trợ lý AI."
exit "$kq"

# HOSTING TRÊN LAPTOP QUA CLOUDFLARE TUNNEL — SWE PHÚ THỌ

Chạy backend (API + PostgreSQL + MinIO) ngay trên laptop cá nhân, đưa ra Internet
bằng **Cloudflare Tunnel** — không cần IP tĩnh, không cần mở port, không lo CGNAT,
có SSL miễn phí. Frontend vẫn deploy trên Vercel.

> Mọi lệnh dưới đây chạy **trong Ubuntu (WSL2)** trừ khi ghi rõ khác.

---

## 1. Chuẩn bị máy chạy 24/7
- Cắm dây LAN thay Wi-Fi cho ổn định.
- Không cho máy ngủ khi cắm sạc, gập nắp không làm gì: chạy `bash scripts/giu-may-thuc.sh`
  (hoặc làm tay: Control Panel → Power Options).
- Bật tự động đăng nhập Windows (để mất điện xong máy tự vào, Docker tự chạy lại).

## 2. Lấy code về
```bash
sudo apt update && sudo apt install -y git
cd ~ && git clone https://github.com/skinnymant/ketnoi-shop.git
```

## 3. Đưa tên miền về Cloudflare (miễn phí)
1. Tạo tài khoản **cloudflare.com** → *Add a site* → nhập tên miền.
2. Cloudflare cho 2 nameserver → vào **inet.vn** đổi nameserver sang 2 cái đó. Đợi vài giờ.

## 4. Tạo Cloudflare Tunnel (lấy TOKEN)
1. Vào **Cloudflare Zero Trust** (one.dash.cloudflare.com) → **Networks → Tunnels → Create a tunnel**.
2. Chọn loại **Cloudflared** → đặt tên (vd `swe-shop`) → **Save**.
3. Ở bước "Install connector", **copy dòng lệnh có TOKEN** (chuỗi rất dài bắt đầu bằng `eyJ`) — không chạy
   lệnh đó, để dành dán vào script ở mục 5.
4. Sang tab **Public Hostnames**, thêm 2 hostname (Type = HTTP):

   | Subdomain | Domain | Service (URL) |
   |-----------|--------|---------------|
   | `api`     | swevietnam.com | `http://api:4000` |
   | `media`   | swevietnam.com | `http://minio:9000` |

   > Dùng đúng tên service `api` và `minio` — đó là tên container trong mạng docker.

## 5. Cài đặt và chạy — một lệnh cho mọi trường hợp
```bash
cd ~/ketnoi-shop && git pull && bash scripts/cai-may-chu.sh
```
Script tự nhận biết máy đang ở trường hợp nào:

| Máy này | Script làm gì |
|---------|---------------|
| Đã có dữ liệu website | Bật lại website (giống mục 12) |
| Còn dữ liệu trong Docker Desktop nhưng Ubuntu bị gỡ/cài lại (mất `.env`) | Dựng lại `.env` khớp với dữ liệu cũ, bật lại website rồi cập nhật API |
| Có bản sao lưu của máy cũ trong `backups/` | Khôi phục đơn hàng, khách, ảnh rồi bật website (mục 14) |
| Website đang chạy ở máy khác | Không làm gì |
| Không có dữ liệu cũ nào | **Cài mới**, chỉ sau khi bạn gõ `CAI MOI` |

> ⚠️ **Cài mới = bắt đầu từ 0 đơn hàng, 0 khách hàng**, sản phẩm và giá theo danh mục gốc trong mã
> nguồn. Máy cũ còn mở được thì chuyển dữ liệu sang (mục 14), đừng cài mới: hai bên không gộp lại được.

Khi cài mới, script hỏi hết ngay từ đầu (tài khoản nhận tiền, cho máy không ngủ, TOKEN ở mục 4) rồi tự
làm phần còn lại: tạo `.env` với mật khẩu ngẫu nhiên, dựng kho ảnh MinIO và API, nạp 54 sản phẩm, bật
chuyển khoản, cho xem ảnh công khai, cuối cùng mới mở Tunnel ra Internet. Cần khoảng 2 GB RAM trống.
Dừng giữa chừng hoặc mất mạng thì chạy lại đúng lệnh trên, script làm tiếp phần còn lại.

Đổi token Cloudflare Tunnel (vừa đổi trên Cloudflare, hoặc nhập sai): `bash scripts/cai-may-chu.sh --token`

> ⛔ Không tự chạy `docker compose … up` hay `prisma db seed`: seed **xoá toàn bộ đơn hàng**.

## 6–8. (đã gộp vào mục 5)
Tạo `.env`, chạy stack, nạp dữ liệu, mở quyền xem ảnh: script ở mục 5 làm hết.

## 9. Kiểm tra backend
Mở trình duyệt: `https://api.swevietnam.com/products?limit=1` → thấy JSON là OK.

## 10. Deploy frontend lên Vercel
- Import repo, Root Directory = `ketnoi-shop/web`.
- Env: `NEXT_PUBLIC_API_URL=https://api.swevietnam.com`,
        `NEXT_PUBLIC_SITE_URL=https://swevietnam.com`.
- Trong Cloudflare: bản ghi trỏ Vercel để **DNS only** (mây xám);
  `api`/`media` do tunnel tự tạo (mây cam).

## 11. (Tùy chọn) Ảnh thương hiệu cho 54 sản phẩm
Sau seed, sản phẩm dùng ảnh placeholder. Muốn có bộ ảnh thương hiệu SWE,
chạy lại script sinh ảnh trỏ vào API laptop (cần Python + Pillow). Nhờ trợ lý hỗ trợ.

## 12. Khi website báo "tạm gián đoạn" / "Không kết nối được tới API"
**Cách nhanh nhất** — trên máy đang giữ dữ liệu, mở Ubuntu và chạy đúng 1 dòng:
```bash
cd ~/ketnoi-shop && git pull && bash scripts/bat-website.sh
```
Script tự mở Docker Desktop nếu chưa chạy; không làm gì nếu website đang chạy (ở máy này hay
máy khác); dừng lại nếu máy không có database thật (không tạo website trống); bật database + API,
kiểm tra có sản phẩm rồi mới mở Tunnel ra Internet; cuối cùng kiểm tra tổng thể và hỏi có đặt máy
không ngủ không. Không xoá dữ liệu, không seed, không sửa `.env`. Chỉ cần mở Docker Desktop:
`bash scripts/mo-docker.sh`.

**Docker Desktop báo lỗi** (vd. *Unexpected WSL error … exit code: 4294967295*) — làm trên Windows:
1. Bấm **Quit** → chuột phải nút Start → **Terminal** (hoặc *Windows PowerShell*) → gõ `wsl --shutdown`
   → mở lại Docker Desktop, đợi *Engine running* → mở Ubuntu, chạy lại dòng lệnh ở trên.
2. Vẫn lỗi: **Start → Power → Restart** (không chọn *Shut down*), rồi mở lại Docker Desktop.
3. Vẫn lỗi nữa: cuộn tới **cuối** khung chữ xám của thông báo (mã lỗi thật nằm ở đó) và chụp lại;
   dán khối lệnh **chỉ đọc** sau vào Terminal, chụp kết quả gửi người hỗ trợ:
   ```powershell
   wsl --version; wsl --status; wsl -l -v
   Get-Service LxssManager, WslService -ErrorAction SilentlyContinue | Format-Table Name, Status
   "C: free = {0:N1} GB" -f ((Get-PSDrive C).Free / 1GB)
   "Hypervisor = " + (Get-CimInstance Win32_ComputerSystem).HypervisorPresent
   Get-ChildItem "$env:LOCALAPPDATA\Docker\wsl" -Recurse -Filter *.vhdx -ErrorAction SilentlyContinue |
     Format-Table FullName, @{n = 'GB'; e = { [math]::Round($_.Length / 1GB, 1) }}
   ```

> ⚠️ **Đơn hàng, khách hàng, ảnh nằm bên trong Docker Desktop của máy đang chạy website** (các file
> `.vhdx` ở lệnh cuối). **Không** bấm *Reset to factory defaults* hay *Clean / Purge data*, **không**
> gỡ/cài lại Docker Desktop, **không** chạy `wsl --unregister …`: các thao tác đó xoá vĩnh viễn dữ liệu.

Cần chẩn đoán kỹ hơn:
1. Mở **https://www.swevietnam.com/kiem-tra-api** — server Vercel tự gọi thử API và
   ghi **kết luận** (`ketLuan`) chỉ ra mắt xích bị đứt: laptop/tunnel, container api,
   Cloudflare chặn bot, hay thiếu `NEXT_PUBLIC_API_URL` trên Vercel.
2. Trên laptop (Ubuntu WSL), tại thư mục repo:
   ```bash
   bash scripts/kiem-tra-laptop.sh --fix
   ```
   Script kiểm tra lần lượt Docker → container → API → tunnel → Vercel, tự khởi động
   lại container bị dừng (`--fix`) và in gợi ý sửa ở mỗi mục ✘.
3. Sửa theo gợi ý ở mục ✘ **đầu tiên**, rồi chạy lại script tới khi tất cả ✔.
4. Nếu `/health` trả `{"ok":true,"service":"ketnoi-api",...}` và `/products` báo
   `Cannot GET` → cổng 4000 đang chạy **nhầm API của project khác**. Chạy:
   ```bash
   bash scripts/sua-api.sh
   ```
   Script liệt kê container, hỏi trước khi dừng container lạ (không xoá dữ liệu),
   build + chạy lại đúng API và tunnel, rồi kiểm tra lại toàn bộ.

Phòng ngừa: bật Docker Desktop → Settings → General → *Start Docker Desktop when you
sign in*; tạo monitor miễn phí (UptimeRobot) cho `https://api.swevietnam.com/health`.

> Image `minio/minio` không còn trên Docker Hub. Máy bị mất image này thì dựng lại từ mã nguồn chính
> thức (không đụng tới ảnh đã lưu): `docker build -t minio/minio minio/`

## 13. Đăng nhập trang quản trị (/admin) báo 401
Trang quản trị: https://www.swevietnam.com/admin/dang-nhap — tài khoản là `ADMIN_EMAIL` /
`ADMIN_PASSWORD` trong file `.env` trên laptop (tài khoản demo trong tài liệu dev **không**
dùng được). Bị 401 thì chạy:
```bash
bash scripts/dat-tai-khoan-admin.sh
```
Script kiểm tra `.env` (thiếu, còn giá trị mẫu, quá ngắn), kiểm tra container `api` có đang
dùng đúng giá trị không (sửa `.env` mà chưa tạo lại container vẫn bị 401), rồi cho đặt mật
khẩu mới (gõ ẩn hoặc tự sinh), sao lưu `.env`, tạo lại container và thử đăng nhập thật.

> Không gửi mật khẩu admin hay địa chỉ máy cho ai qua chat — kể cả trợ lý AI. Người cần
> sửa dữ liệu thì bạn đăng nhập rồi tự thao tác, hoặc đặt mật khẩu tạm và đổi lại sau.

## 14. Chuyển máy chủ sang máy mới
Dữ liệu thật (đơn hàng, khách, ảnh) nằm trong Docker volume của máy cũ — phải chuyển sang,
không dựng mới rồi seed. Không để 2 máy cùng chạy với cùng token Tunnel. Máy cũ không còn mở được và
không có bản sao lưu nào: làm phần A rồi cài mới theo mục 5.

**A. Chuẩn bị máy mới (Windows) — đúng thứ tự:**
1. Ctrl+Shift+Esc → *Hiệu suất/Performance* → *CPU*: dòng *Ảo hóa/Virtualization* phải là
   *Đã bật/Enabled* (nếu tắt: bật trong BIOS).
2. PowerShell **Run as administrator**: `wsl --install` → khởi động lại → mở Ubuntu, tạo user và
   mật khẩu. Kiểm tra `wsl -l -v` thấy Ubuntu VERSION 2. (Cài Docker trước bước này sẽ báo thiếu
   "Virtual Machine Platform".)
3. Cài Docker Desktop: **Per-user + WSL 2**; không chọn Docker VMM (Beta), không tick Windows Containers.
4. Docker Desktop → Settings: *General → Start Docker Desktop when you sign in*;
   *Resources → WSL integration → Ubuntu*.
5. Làm mục 1 ở trên (không sleep, tự đăng nhập, cắm LAN).
6. Trong Ubuntu (tải image + build sẵn, chưa chạy gì):
   ```bash
   cd ~ && git clone https://github.com/skinnymant/ketnoi-shop.git && cd ketnoi-shop
   bash scripts/chuyen-may-2-khoi-phuc.sh --chuan-bi
   ```
   Script tự mở Docker Desktop nếu chưa chạy; nếu vẫn báo "Docker chưa chạy được trong Ubuntu"
   thì làm theo 4 bước nó in ra (thường do chưa bật *WSL integration → Ubuntu*).
   ⛔ Không chạy `docker compose … up` trên máy mới trước bước C.

**B. Trên máy cũ (lúc vắng khách):**
```bash
cd ~/ketnoi-shop && git pull && bash scripts/chuyen-may-1-sao-luu.sh
```
Script tạm ngừng nhận đơn, sao lưu database, ảnh MinIO, image MinIO (đã bị gỡ khỏi Docker Hub)
và `.env` vào `backups/chuyen-may-<thời gian>/`, ghi số dòng từng bảng, rồi tắt website trên máy
cũ (giữ nguyên dữ liệu). Chép **nguyên thư mục** đó sang `~/ketnoi-shop/backups/` của máy mới
bằng USB — cuối script in sẵn đường dẫn để dán vào File Explorer. Nếu sau đó máy cũ được bật
lại (`bat-website.sh`), bản sao lưu bị đánh dấu **CŨ** (`DA-CU.txt`) vì thiếu đơn mới — khi chuyển
máy phải chạy lại bước 1 để có bản mới; bước C từ chối bản đã cũ.

**C. Trên máy mới** (lệnh ở mục 5 tự tìm bản sao lưu mới nhất và làm đúng bước này):
```bash
cd ~/ketnoi-shop && bash scripts/chuyen-may-2-khoi-phuc.sh backups/chuyen-may-<thời gian>
```
Script nạp image MinIO, build API, nạp ảnh, khôi phục database, **đối chiếu số dòng từng bảng với
máy cũ** — chỉ khi khớp mới bật API + Tunnel — rồi chạy `scripts/kiem-tra-laptop.sh`. Lỗi giữa
chừng thì website không được bật trên máy mới; sửa xong chạy lại đúng lệnh đó. Script từ chối
chạy trên máy đã có dữ liệu không do nó tạo (ví dụ lỡ chạy trên máy cũ) và trên máy đã chuyển xong.

**Quay lại máy cũ nếu máy mới gặp sự cố:** máy mới `docker compose -f docker-compose.laptop.yml down`,
rồi máy cũ `bash scripts/bat-website.sh` (đơn phát sinh trên máy mới sẽ không có trên máy cũ —
script hỏi xác nhận việc này). Giữ nguyên máy cũ vài ngày: không gỡ Docker, không `down -v`.
Máy mới sau khi mất điện/khởi động lại: mở Docker Desktop là website tự chạy; vẫn lỗi thì
`bash scripts/bat-website.sh`.

> Thư mục `backups/` chứa dữ liệu khách hàng và `.env` (mật khẩu, token Tunnel): không gửi qua
> chat/email, không commit (đã có trong `.gitignore`), xoá khỏi USB sau khi máy mới chạy ổn.

---

## Checklist trước khi mở bán
- [ ] `ADMIN_PASSWORD`, `JWT_SECRET`, mật khẩu Postgres & MinIO không phải giá trị demo (script mục 5 tự đặt ngẫu nhiên).
- [ ] Thông tin VietQR đúng tài khoản cửa hàng (script mục 5 hiện ra để bạn xác nhận).
- [ ] Sao lưu DB định kỳ: `docker compose -f docker-compose.laptop.yml exec postgres pg_dump -U $POSTGRES_USER $POSTGRES_DB > backup.sql`
- [ ] Khi có đơn đều đặn → cân nhắc chuyển sang VPS thật cho ổn định.

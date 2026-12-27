// Kiểm tra các quyết định có thể làm mất dữ liệu của scripts/cai-may-chu.sh bằng docker/curl giả:
// chỉ cài mới khi được xác nhận, không bao giờ nạp sản phẩm (xoá đơn) vào database đã có đơn.
const { test: chayTest } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const REPO = path.join(__dirname, '..');
const test = (ten, fn) => chayTest(ten, { skip: process.platform === 'win32' && 'chạy trong Linux/WSL' }, fn);
const TOKEN = Buffer.from(JSON.stringify({ a: 'a'.repeat(32), t: 'tunnel', s: 'secret' })).toString('base64');
const SONG = '{"status":"ok","database":"connected"}';

const DOCKER = `#!/bin/bash
echo "docker $*" >> "$NHAT_KY"
case "$*" in
  *"volume ls"*project=*) printf '%s' "$VOLUME" ;;
  "ps -aq"*status=running*) printf '%s' "$DANG_CHAY" ;;
  "ps -aq"*) [ -z "$ENV_CU" ] || echo container-cu ;;
  "inspect "*container-cu) printf '%s\n' "$ENV_CU" ;;
  *"exec -T postgres"*) [ -t 0 ] || cat >> "$NHAT_KY"; echo "$DEM" ;;
  *"exec -T api node"*) cat > /dev/null ;;
esac
exit 0
`;
const CURL = `#!/bin/bash
case "$*" in *localhost:4000*) echo '${SONG}' ;; *api.thu*) printf '%s\\n%s' "$CONG_KHAI" "$MA" ;; esac
`;

function chay({ nhap = '', volume = '', dem = '0|0', ma = '530', congKhai = 'error code: 1033', files = {}, args = [], envCu = '', dangChay = '' }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cai-may-chu-'));
  try {
    const ghi = (ten, noiDung, mode = 0o644) => {
      fs.mkdirSync(path.dirname(path.join(dir, ten)), { recursive: true });
      fs.writeFileSync(path.join(dir, ten), noiDung, { mode });
    };
    for (const f of ['scripts/cai-may-chu.sh', 'scripts/mo-docker.sh', '.env.laptop.example', 'ketnoi-shop/web/lib/merchant-bank.ts']) {
      ghi(f, fs.readFileSync(path.join(REPO, f)));
    }
    for (const s of ['bat-website', 'chuyen-may-2-khoi-phuc', 'giu-may-thuc', 'sua-api']) ghi(`scripts/${s}.sh`, `echo "${s} $*" >> "$NHAT_KY"\n`);
    ghi('bin/docker', DOCKER, 0o755);
    ghi('bin/curl', CURL, 0o755);
    for (const [ten, noiDung] of Object.entries(files)) ghi(ten, noiDung);
    const nhatKy = path.join(dir, 'nhat-ky');
    fs.writeFileSync(nhatKy, '');
    const r = spawnSync('bash', ['scripts/cai-may-chu.sh', ...args], {
      cwd: dir, input: nhap, encoding: 'utf8',
      env: { PATH: `${dir}/bin:/usr/bin:/bin`, NHAT_KY: nhatKy, VOLUME: volume, DEM: dem, MA: ma, CONG_KHAI: congKhai,
        ENV_CU: envCu, DANG_CHAY: dangChay,
        API_URL: 'http://api.thu', SITE_URL: 'http://web.thu' },
    });
    const doc = (ten) => (fs.existsSync(path.join(dir, ten)) ? fs.readFileSync(path.join(dir, ten), 'utf8') : null);
    const log = fs.readFileSync(nhatKy, 'utf8');
    return { ma: r.status, ra: r.stdout + r.stderr, log, seed: log.includes('prisma db seed'), env: doc('.env'), dau: doc('backups/.cai-moi') };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}
// Đủ mọi câu trả lời để cài tới cùng, nên nếu bị dừng thì đúng là do chốt đang kiểm tra.
const traLoi = (xacNhan) => `${xacNhan}\n\n${TOKEN}\n`;
const khongDoiGi = (r) => {
  assert.equal(r.env, null);
  assert.equal(r.dau, null);
  assert.doesNotMatch(r.log, /seed|compose .* (up|down|build|rm)/);
};

test('máy đã có database: bật lại, không cài mới', () => {
  const r = chay({ volume: 'x_postgres_data', nhap: traLoi('CAI MOI'), files: { '.env': 'POSTGRES_PASSWORD=cu\n' } });
  assert.match(r.log, /bat-website/);
  assert.equal(r.seed, false);
  assert.equal(r.env, 'POSTGRES_PASSWORD=cu\n');
  assert.doesNotMatch(r.log, /ALTER USER|sua-api/);
});

// Ubuntu bị cài lại: mất .env, dữ liệu vẫn còn trong Docker.
const ENV_CU = ['POSTGRES_PASSWORD=pg-cu', 'MINIO_ROOT_PASSWORD=anh-cu', 'JWT_SECRET=jwt-cu', 'ADMIN_EMAIL=chu@cua-hang.vn',
  `ADMIN_PASSWORD=a$b 'c' #d`, 'CORS_ORIGINS=https://a.vn,https://b.vn', `TUNNEL_TOKEN=${TOKEN}`].join('\n');
const khongMatDuLieu = (r) => {
  assert.equal(r.seed, false);
  assert.doesNotMatch(r.log, /compose .* (down|rm)|volume (rm|prune)/);
};

test('mất .env, container cũ còn: lấy lại đúng cấu hình cũ, không hỏi gì, rồi cập nhật API', () => {
  for (const o of [{}, { dangChay: 'container-cu', ma: '200', congKhai: SONG }]) { // Docker Desktop vừa mở có thể đã tự bật lại website
    const r = chay({ volume: 'x_postgres_data', envCu: ENV_CU, ...o });
    assert.equal(r.ma, 0, r.ra);
    for (const dong of ['POSTGRES_PASSWORD=pg-cu', 'MINIO_ROOT_PASSWORD=anh-cu', 'JWT_SECRET=jwt-cu', 'ADMIN_EMAIL=chu@cua-hang.vn',
      `ADMIN_PASSWORD='a$b \\'c\\' #d'`, 'CORS_ORIGINS=https://a.vn,https://b.vn', `CLOUDFLARE_TUNNEL_TOKEN=${TOKEN}`, 'POSTGRES_DB=swe_shop']) {
      assert.ok(r.env.split('\n').includes(dong), `thiếu dòng ${dong} trong:\n${r.env}`);
    }
    for (const biMat of ['pg-cu', 'anh-cu', 'jwt-cu', "a$b 'c' #d", TOKEN]) assert.ok(!r.ra.includes(biMat), 'bí mật bị in ra màn hình');
    assert.match(r.log, /ALTER USER[\s\S]*bat-website[\s\S]*sua-api/);
    khongMatDuLieu(r);
  }
});

test('mất .env, container cũ cũng mất: hỏi token, đặt mật khẩu mới cho khớp với database cũ', () => {
  const r = chay({ volume: 'x_postgres_data', nhap: `sai\n${TOKEN}\n` });
  assert.equal(r.ma, 0, r.ra);
  assert.match(r.env, /^POSTGRES_PASSWORD=[A-Za-z0-9]{32}$/m);
  assert.doesNotMatch(r.env, /=(DOI_|DAN_)/);
  assert.match(r.ra, /Mật khẩu quản trị đã đặt mới/);
  assert.match(r.log, /ALTER USER[\s\S]*bat-website[\s\S]*sua-api/);
  khongMatDuLieu(r);
});

test('mất .env, website đang do máy khác giữ hoặc không nhập token: không thay đổi gì', () => {
  for (const o of [{ ma: '200', congKhai: SONG }, { ma: '502', congKhai: 'loi' }, { nhap: '' }]) {
    const r = chay({ volume: 'x_postgres_data', nhap: o.nhap ?? `${TOKEN}\n`, ...o });
    khongDoiGi(r);
    assert.doesNotMatch(r.log, /ALTER USER|bat-website|sua-api/);
  }
});

test('có bản sao lưu: khôi phục bản mới nhất', () => {
  const r = chay({ files: { 'backups/chuyen-may-20261101-080000/swe-db.dump': 'x', 'backups/chuyen-may-20261120-080000/swe-db.dump': 'x' } });
  assert.match(r.log, /chuyen-may-2-khoi-phuc backups\/chuyen-may-20261120-080000/);
  assert.equal(r.seed, false);
});

test('không gõ xác nhận: không thay đổi gì', () => {
  for (const xacNhan of ['', 'y', 'khong', 'cai']) {
    const r = chay({ nhap: traLoi(xacNhan) });
    assert.equal(r.ma, 1);
    khongDoiGi(r);
  }
});

test('còn máy khác trả lời ở địa chỉ API: không cài mới', () => {
  const song = chay({ nhap: traLoi('CAI MOI'), ma: '200', congKhai: SONG });
  assert.equal(song.ma, 0);
  khongDoiGi(song);
  for (const ma of ['200', '404', '500', '502', '504']) {
    const r = chay({ nhap: traLoi('CAI MOI'), ma, congKhai: 'loi' });
    assert.equal(r.ma, 1);
    khongDoiGi(r);
  }
});

test('cài mới: đặt mật khẩu ngẫu nhiên, lưu token, nạp sản phẩm rồi mới mở website', () => {
  const r = chay({ nhap: `cai moi\n\nsai\ncloudflared.exe service install ${TOKEN}\n` });
  assert.equal(r.ma, 0, r.ra);
  assert.match(r.env, new RegExp(`^CLOUDFLARE_TUNNEL_TOKEN=${TOKEN.replace(/[+/=]/g, '\\$&')}$`, 'm'));
  assert.doesNotMatch(r.env, /=(DOI_|DAN_)/);
  for (const k of ['POSTGRES_PASSWORD', 'MINIO_ROOT_PASSWORD', 'JWT_SECRET', 'ADMIN_PASSWORD']) {
    const v = r.env.match(new RegExp(`^${k}=(.*)$`, 'm'))[1];
    assert.match(v, /^[A-Za-z0-9]{32}$/);
    assert.ok(!r.ra.includes(v), `${k} bị in ra màn hình`);
  }
  assert.ok(!r.ra.includes(TOKEN), 'token bị in ra màn hình');
  assert.ok(r.log.indexOf('prisma db seed') < r.log.indexOf('bat-website') && r.seed);
  assert.equal(r.dau, null); // đã thành database thật
});

test('cài dở dang nhưng database đã có đơn/khách hoặc không đếm được: không nạp sản phẩm', () => {
  for (const dem of ['1|0', '0|1', '']) {
    const r = chay({ nhap: `\n${TOKEN}\n`, volume: 'x_postgres_data', dem, files: { 'backups/.cai-moi': '', '.env': 'POSTGRES_PASSWORD=cu\n' } });
    assert.equal(r.ma, 1);
    assert.equal(r.seed, false);
    assert.doesNotMatch(r.log, /bat-website/);
    assert.match(r.env, /^POSTGRES_PASSWORD=cu$/m);
  }
});

test('--token: chỉ thay token', () => {
  const r = chay({ args: ['--token'], nhap: `${TOKEN}\n`, files: { '.env': 'JWT_SECRET=giu\nCLOUDFLARE_TUNNEL_TOKEN=cu\nADMIN_EMAIL=a@b.c\n' } });
  assert.equal(r.env, `JWT_SECRET=giu\nCLOUDFLARE_TUNNEL_TOKEN=${TOKEN}\nADMIN_EMAIL=a@b.c\n`);
  assert.match(r.log, /bat-website/);
  assert.equal(r.seed, false);
});

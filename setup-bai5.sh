#!/usr/bin/env bash
# Chay trong thu muc goc cua repo (da co ma Bai 4): bash setup-bai5.sh
# Chi ghi file; khong chua bi mat nao.
set -e
mkdir -p test .github/workflows api

cat > test/app.test.js <<'EOF'
const test = require('node:test');
const assert = require('node:assert');
const request = require('supertest');
const app = require('../src/app');

test('GET / trả về thông tin máy chủ', async () => {
  const res = await request(app).get('/');
  assert.strictEqual(res.status, 200);
  assert.ok(res.body.message);
});

test('GET /notes không có token bị từ chối', async () => {
  const res = await request(app).get('/notes');
  assert.strictEqual(res.status, 401);
});

test('Đăng nhập với dữ liệu sai kiểu bị từ chối', async () => {
  const res = await request(app).post('/auth/login').send({ email: { $gt: '' }, password: 'x' });
  assert.strictEqual(res.status, 401);
});

test('Phản hồi có header bảo mật của helmet', async () => {
  const res = await request(app).get('/');
  assert.ok(res.headers['x-content-type-options']);
});
EOF

cat > .github/workflows/ci.yml <<'EOF'
name: CI
on:
  push:
    branches: [main]
  pull_request:

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: npm
      - run: npm ci
      - run: npm test
      - run: npm audit --omit=dev --audit-level=critical
EOF

cat > api/index.js <<'EOF'
const app = require('../src/app');
const { connectDB } = require('../src/db');

let ready;

module.exports = async (req, res) => {
  ready ??= connectDB(process.env.MONGODB_URI).catch((err) => {
    ready = undefined; // cho phép thử lại ở yêu cầu sau
    throw err;
  });
  await ready;
  return app(req, res);
};
EOF

cat > vercel.json <<'EOF'
{
  "regions": ["sin1"],
  "rewrites": [{ "source": "/(.*)", "destination": "/api" }]
}
EOF

cat > measure-latency.sh <<'EOF'
#!/usr/bin/env bash
# Dung: bash measure-latency.sh https://<ten-mien>.vercel.app
# De project nghi ~15 phut roi chay. In 5 gia tri, lan dau va trung binh 4 lan sau.
URL=${1:?Thieu URL, vi du: bash measure-latency.sh https://notes-api-2324802010315.vercel.app}
for i in 1 2 3 4 5; do curl -s -o /dev/null -w "%{time_total}\n" "$URL/"; done | tee /tmp/lat.txt
node -e '
  const v = require("fs").readFileSync("/tmp/lat.txt","utf8").trim().split("\n").map(Number);
  const avg = v.slice(1).reduce((a,b)=>a+b,0)/4;
  console.log("lan dau:", v[0].toFixed(3), "s | trung binh 4 lan sau:", avg.toFixed(3), "s");'
EOF
echo "Da ghi xong cac file Bai 5. Buoc tiep theo: npm install -D supertest"

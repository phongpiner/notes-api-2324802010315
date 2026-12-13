#!/usr/bin/env bash
# Bài 6: health check, thử lại có lùi thời gian, số đo Prometheus, compose, k6.
# Chạy ở thư mục gốc repo (nơi có package.json và src/app.js).
set -e
[ -f src/app.js ] && [ -f package.json ] || { echo "Chạy script này ở thư mục gốc repo."; exit 1; }
grep -q "api/index.js" <(ls api/index.js 2>/dev/null) || { echo "Thiếu api/index.js (Bài 5)."; exit 1; }

npm install prom-client
mkdir -p monitoring

cat > src/db.js <<'EOF'
const mongoose = require('mongoose');

async function connectDB(uri, retries = 5) {
  if (mongoose.connection.readyState === 1) return;
  for (let attempt = 1; attempt <= retries; attempt++) {
    try {
      await mongoose.connect(uri, { serverSelectionTimeoutMS: 5000 });
      console.log('Đã kết nối MongoDB Atlas');
      return;
    } catch (err) {
      if (attempt === retries) throw err;
      const wait = 500 * 2 ** attempt; // 1 s, 2 s, 4 s, 8 s
      console.warn(`Kết nối lần ${attempt} thất bại (${err.message}); thử lại sau ${wait} ms`);
      await new Promise((resolve) => setTimeout(resolve, wait));
    }
  }
}

module.exports = { connectDB };
EOF

cat > api/index.js <<'EOF'
const app = require('../src/app');
const { connectDB } = require('../src/db');

let ready;

module.exports = async (req, res) => {
  ready ??= connectDB(process.env.MONGODB_URI, 1).catch((err) => {
    ready = undefined;
    console.error('Không kết nối được cơ sở dữ liệu:', err.message);
  });
  await ready;
  return app(req, res);
};
EOF

cat > src/metrics.js <<'EOF'
const client = require('prom-client');

const register = new client.Registry();
client.collectDefaultMetrics({ register });

const httpDuration = new client.Histogram({
  name: 'http_request_duration_seconds',
  help: 'Thời gian xử lý yêu cầu HTTP',
  labelNames: ['method', 'route', 'status'],
  buckets: [0.05, 0.1, 0.25, 0.5, 1, 2, 5],
  registers: [register]
});

function metricsMiddleware(req, res, next) {
  const end = httpDuration.startTimer();
  res.on('finish', () => {
    const route = req.route ? req.baseUrl + req.route.path : 'unmatched';
    end({ method: req.method, route, status: res.statusCode });
  });
  next();
}

module.exports = { register, metricsMiddleware };
EOF

# Vá src/app.js (chạy lại nhiều lần vẫn an toàn)
node - <<'EOF'
const fs = require('fs');
let s = fs.readFileSync('src/app.js', 'utf8');
if (!s.includes("require('./metrics')")) {
  s = s.replace("const authRouter = require('./routes/auth');\n",
    "const authRouter = require('./routes/auth');\nconst { register, metricsMiddleware } = require('./metrics');\n");
  s = s.replace(/app\.use\(helmet\(\)\);[^\n]*\n/, (m) => m + 'app.use(metricsMiddleware);       // đo thời gian mỗi yêu cầu\n');
  const block = `app.get('/health', (req, res) => {
  const dbUp = mongoose.connection.readyState === 1;
  res.status(dbUp ? 200 : 503).json({
    status: dbUp ? 'ok' : 'degraded',
    db: dbUp ? 'up' : 'down',
    uptimeSec: Math.round(process.uptime()),
    version: process.env.VERCEL_GIT_COMMIT_SHA?.slice(0, 7) || 'local'
  });
});

if (process.env.ENABLE_METRICS === 'true') {
  app.get('/metrics', async (req, res) => {
    res.set('Content-Type', register.contentType);
    res.end(await register.metrics());
  });
}

`;
  s = s.replace("app.use('/notes', notesRouter);", block + "app.use('/notes', notesRouter);");
  fs.writeFileSync('src/app.js', s);
  console.log('Đã vá src/app.js');
} else {
  console.log('src/app.js đã có metrics, bỏ qua');
}
EOF

cat > test/health.test.js <<'EOF'
const test = require('node:test');
const assert = require('node:assert');
const request = require('supertest');
const app = require('../src/app');

test('GET /health trả 503 khi chưa kết nối cơ sở dữ liệu', async () => {
  const res = await request(app).get('/health');
  assert.strictEqual(res.status, 503);
  assert.strictEqual(res.body.db, 'down');
});

test('GET /metrics bị tắt khi chưa đặt ENABLE_METRICS', async () => {
  const res = await request(app).get('/metrics');
  assert.strictEqual(res.status, 404);
});
EOF

cat > monitoring/prometheus.yml <<'EOF'
global:
  scrape_interval: 5s
scrape_configs:
  - job_name: notes-api
    static_configs:
      - targets: ['api:3000']
EOF

cat > docker-compose.yml <<'EOF'
services:
  api:
    build: .
    ports: ["3000:3000"]
    environment:
      MONGODB_URI: ${MONGODB_URI}
      SUPABASE_URL: ${SUPABASE_URL}
      SUPABASE_SERVICE_KEY: ${SUPABASE_SERVICE_KEY}
      JWT_SECRET: ${JWT_SECRET}
      ENABLE_METRICS: "true"
  prometheus:
    image: prom/prometheus:latest
    volumes:
      - ./monitoring/prometheus.yml:/etc/prometheus/prometheus.yml:ro
    ports: ["9090:9090"]
  grafana:
    image: grafana/grafana:latest
    ports: ["3001:3000"]
    environment:
      GF_SECURITY_ADMIN_PASSWORD: admin123   # chỉ dùng trong phòng lab
EOF

cat > monitoring/load.js <<'EOF'
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '20s', target: 10 },
    { duration: '40s', target: 10 },
    { duration: '10s', target: 0 }
  ],
  thresholds: {
    http_req_duration: ['p(95)<800'],
    http_req_failed: ['rate<0.01']
  }
};

const BASE = __ENV.BASE_URL || 'http://localhost:3000';

export default function () {
  const res = http.get(`${BASE}/notes`, {
    headers: { Authorization: `Bearer ${__ENV.TOKEN}` }
  });
  check(res, { 'status 200': (r) => r.status === 200 });
  sleep(1);
}
EOF

echo
echo "Xong. Chạy tiếp: npm test (phải pass 6 test)"

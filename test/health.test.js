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

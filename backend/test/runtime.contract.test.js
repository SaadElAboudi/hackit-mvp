import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';

import { createApp } from '../src/index.js';
import { verifySession } from '../src/services/session.js';

test('readiness fails without dependencies and JSON errors retain correlation ids', async (t) => {
    const server = http.createServer(createApp());
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    t.after(() => server.close());
    const base = `http://127.0.0.1:${server.address().port}`;
    assert.equal((await fetch(`${base}/health`)).status, 200);
    assert.equal((await fetch(`${base}/ready`)).status, 503);
    const invalid = await fetch(`${base}/api/session`, { method: 'POST', headers: { 'content-type': 'application/json', 'x-request-id': 'test-json-invalid' }, body: '{oops' });
    assert.equal(invalid.status, 400);
    assert.equal((await invalid.json()).requestId, 'test-json-invalid');
    const response = await fetch(`${base}/api/session`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' });
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    const session = await response.json();
    assert.equal(verifySession(session.token), session.userId);
});

import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';

import mongoose from 'mongoose';
import { WebSocket } from 'ws';

import { createApp } from '../src/index.js';
import Room from '../src/models/Room.js';
import Account from '../src/models/Account.js';
import { issueSession, verifySession, requestIdentity, issueInvite, verifyInvite, validateSessionConfiguration } from '../src/services/session.js';
import { attachWebSocketServer } from '../src/services/threadRooms.js';

const ROOM = '507f191e810c19729de860ea';
test('sessions reject impersonation, tampering and invitation tokens', () => {
  process.env.SIGNED_SESSIONS = 'true';
  try {
    const session = issueSession();
    assert.equal(verifySession(session.token), session.userId);
    assert.equal(issueSession(session.token).userId, session.userId);
    assert.throws(() => requestIdentity({ headers: { 'x-user-id': 'owner' } }));
    assert.equal(requestIdentity({ headers: { authorization: `Bearer ${session.token}`, 'x-user-id': 'owner' } }), session.userId);
    assert.throws(() => verifySession(session.token.slice(0, -8) + 'tampered'));
    const invite = issueInvite(ROOM);
    assert.equal(verifyInvite(invite, ROOM), true);
    assert.equal(verifyInvite(invite, 'other-room'), false);
    assert.throws(() => verifySession(invite));
  } finally { delete process.env.SIGNED_SESSIONS; }
});
test('production rejects a weak signing secret', () => {
  const previous = process.env.NODE_ENV;
  const oldSecret = process.env.SESSION_SECRET;
  process.env.NODE_ENV = 'production';
  process.env.SESSION_SECRET = 'short';
  try { assert.throws(validateSessionConfiguration, /SESSION_SECRET/); }
  finally {
    process.env.NODE_ENV = previous;
    if (oldSecret === undefined) delete process.env.SESSION_SECRET;
    else process.env.SESSION_SECRET = oldSecret;
  }
});
test('private salons require invitations and redact connector secrets', async (t) => {
  const originalExists = Account.exists;
  Account.exists = async () => null;
  t.after(() => { Account.exists = originalExists; });
  process.env.SIGNED_SESSIONS = 'true';
  t.after(() => delete process.env.SIGNED_SESSIONS);
  const descriptor = Object.getOwnPropertyDescriptor(mongoose.connection, 'readyState');
  Object.defineProperty(mongoose.connection, 'readyState', { configurable: true, get: () => 1 });
  t.after(() => { if (descriptor) Object.defineProperty(mongoose.connection, 'readyState', descriptor); else delete mongoose.connection.readyState; });
  const session = issueSession();
  const room = { _id: ROOM, visibility: 'invite_only', members: [{ userId: 'owner', role: 'owner' }],
    integrations: { slack: { enabled: true, botToken: 'slack-secret' }, notion: { apiToken: 'notion-secret' } }, save: async () => {} };
  const originalFind = Room.findById;
  Room.findById = async () => room;
  t.after(() => { Room.findById = originalFind; });
  const server = http.createServer(createApp());
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}`;
  const options = { method: 'POST', headers: { authorization: `Bearer ${session.token}`, 'content-type': 'application/json' }, body: '{}' };
  assert.equal((await fetch(`${base}/api/rooms/${ROOM}/join`, options)).status, 403);
  const accepted = await fetch(`${base}/api/rooms/${ROOM}/join?token=${issueInvite(ROOM)}`, options);
  assert.equal(accepted.status, 200);
  const payload = await accepted.text();
  assert.ok(!payload.includes('slack-secret'));
  assert.ok(!payload.includes('notion-secret'));
  assert.ok(room.members.some(member => member.userId === session.userId));
});
test('WebSocket denies outsiders and malformed frames, accepts signed members', async (t) => {
  process.env.SIGNED_SESSIONS = 'true';
  t.after(() => delete process.env.SIGNED_SESSIONS);
  const member = issueSession(), outsider = issueSession();
  const originalFind = Room.findById;
  Room.findById = () => ({ select() { return this; }, lean: async () => ({ members: [{ userId: member.userId }] }) });
  t.after(() => { Room.findById = originalFind; });
  const server = http.createServer();
  const hub = attachWebSocketServer(server);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { for (const ws of hub.clients) ws.terminate(); hub.close(); server.close(); });
  async function connect(token, expected) {
    const ws = new WebSocket(`ws://127.0.0.1:${server.address().port}/ws/rooms/${ROOM}`);
    const result = new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('WS timeout')), 2000);
      ws.on('message', raw => { const frame = JSON.parse(raw); if (frame.type === expected) { clearTimeout(timeout); resolve({ ws, frame }); } });
      ws.on('error', reject);
    });
    ws.on('open', () => { ws.send('null'); ws.send(JSON.stringify({ type: 'join', token, userId: member.userId })); });
    return { ws, result };
  }
  const bad = await connect(outsider.token, 'joined');
  // Rejection is verified by close code; dispose the unused success promise.
  bad.result.catch(() => {});
  assert.equal(await new Promise(resolve => bad.ws.once('close', resolve)), 4003);
  const good = await connect(member.token, 'joined');
  assert.equal((await good.result).frame.roomId, ROOM);
  good.ws.close();
});

import test, { before, after } from 'node:test';
import assert from 'node:assert/strict';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';

import mongoose from 'mongoose';
import { MongoMemoryReplSet } from 'mongodb-memory-server';

import Account from '../src/models/Account.js';
import Meeting from '../src/models/Meeting.js';
import RoomArtifact from '../src/models/RoomArtifact.js';
import ArtifactVersion from '../src/models/ArtifactVersion.js';
import RoomMessage from '../src/models/RoomMessage.js';
import Room from '../src/models/Room.js';
import WorkspaceDecision from '../src/models/WorkspaceDecision.js';
import WorkspaceTask from '../src/models/WorkspaceTask.js';
import { registerAccount, loginAccount, recoverAccount, authenticateToken } from '../src/services/accounts.js';
import { issueSession, readSession } from '../src/services/session.js';
import { createApp } from '../src/index.js';
import { generateMeetingDraft, publishMeeting } from '../src/services/meetings.js';

let repl;
before(async () => {
    repl = await MongoMemoryReplSet.create({ binary: { downloadDir: path.join(os.tmpdir(), 'hackit-mongodb-binaries') }, replSet: { count: 1 } });
    await mongoose.connect(repl.getUri());
    await Promise.all([Account.init(), Meeting.init(), Room.init(), RoomArtifact.init(), ArtifactVersion.init(), RoomMessage.init(), WorkspaceDecision.init(), WorkspaceTask.init()]);
}, { timeout: 180000 });
after(async () => { await mongoose.disconnect(); if (repl) await repl.stop(); });

test('account upgrade preserves the guest identity, supports another device and single-use recovery', async () => {
    const guest = issueSession();
    const account = await registerAccount({ email: 'Alice@Example.com', password: 'a long unique password', displayName: 'Alice' }, guest.token);
    assert.equal(account.userId, guest.userId);
    await assert.rejects(() => authenticateToken(guest.token), { status: 401 });
    assert.equal(account.account.email, 'alice@example.com');
    assert.equal(account.recoveryCode.length, 48);
    const stored = await Account.findOne({ email: 'alice@example.com' }).select('+passwordHash +recoveryHash').lean();
    assert.notEqual(stored.passwordHash, 'a long unique password');
    assert.notEqual(stored.recoveryHash, account.recoveryCode);
    const second = await loginAccount({ email: 'alice@example.com', password: 'a long unique password' });
    assert.equal(second.userId, guest.userId);
    assert.equal((await authenticateToken(second.token)).sub, guest.userId);
    await assert.rejects(() => loginAccount({ email: 'alice@example.com', password: 'another wrong password' }), { status: 401 });
    const recovered = await recoverAccount({ email: 'alice@example.com', password: 'a completely new password', recoveryCode: account.recoveryCode });
    await assert.rejects(() => authenticateToken(second.token), { status: 401 });
    await assert.rejects(() => recoverAccount({ email: 'alice@example.com', password: 'yet another new password', recoveryCode: account.recoveryCode }), { status: 401 });
    assert.equal((await authenticateToken(recovered.token)).sub, guest.userId);
    assert.equal(readSession(recovered.token).version, 1);
    assert.equal((await loginAccount({ email: 'alice@example.com', password: 'a completely new password' })).userId, guest.userId);
    await assert.rejects(() => registerAccount({ email: 'alice@example.com', password: 'a duplicate password', displayName: 'Other' }), { status: 409 });
});

test('meeting publication is reviewed, transactional and idempotent under simultaneous retries', async () => {
    const userId = 'user-meeting-owner';
    const room = await Room.create({ name: 'Produit', type: 'group', ownerId: userId, members: [{ userId, displayName: 'Alice', role: 'owner' }] });
    const generated = JSON.stringify({ summary: 'Le lancement doit être confirmé après la validation du brief.', decisions: [{ title: 'Valider le brief avant lancement', summary: 'Validation collective nécessaire.', confidence: 'high' }], tasks: [{ title: 'Préparer le brief', description: 'Rassembler les besoins clients.', ownerId: 'invented-person', dueDate: null, decisionIndex: 0 }] });
    const meeting = await generateMeetingDraft(room, userId, 'Alice', { title: 'Point produit', notes: 'Préparer le brief avant le lancement.' }, { generate: async () => generated });
    assert.equal(meeting.tasks[0].ownerId, '');
    assert.equal(await WorkspaceTask.countDocuments({ roomId: room._id }), 0);
    await assert.rejects(() => publishMeeting(room, meeting._id, userId, 'Alice', 0), { status: 422 });
    assert.equal(await WorkspaceDecision.countDocuments({ roomId: room._id }), 0);
    meeting.tasks[0].ownerId = userId;
    meeting.tasks[0].ownerName = 'Alice';
    meeting.tasks[0].dueDate = new Date('2027-01-15');
    meeting.revision = 1;
    await meeting.save();
    await assert.rejects(() => publishMeeting(room, meeting._id, userId, 'Alice', 0), { status: 409 });
    const results = await Promise.all([publishMeeting(room, meeting._id, userId, 'Alice', 1), publishMeeting(room, meeting._id, userId, 'Alice', 1)]);
    assert.ok(results.every(item => item.status === 'published'));
    assert.equal(await WorkspaceTask.countDocuments({ roomId: room._id }), 1);
    assert.equal(await WorkspaceDecision.countDocuments({ roomId: room._id }), 1);
    assert.equal(await RoomArtifact.countDocuments({ roomId: room._id }), 1);
    assert.equal(await RoomMessage.countDocuments({ roomId: room._id, type: 'artifact' }), 1);
    assert.equal(String((await WorkspaceDecision.findOne({ roomId: room._id })).sourceId), String(results[0].publishedArtifactId));
    const task = await WorkspaceTask.findOne({ roomId: room._id });
    assert.equal(String(task.decisionId), String(results[0].publishedDecisionIds[0]));
    const outsiderRoom = await Room.create({ name: 'Autre', type: 'group', members: [{ userId, role: 'owner' }] });
    await assert.rejects(() => publishMeeting(outsiderRoom, meeting._id, userId, 'Alice', 1), { status: 404 });
});

test('invalid AI output and unauthorized authors create no executable work', async () => {
    const room = await Room.findOne({ name: 'Produit' });
    await assert.rejects(() => generateMeetingDraft(room, 'user-meeting-owner', 'Alice', { title: 'Point', notes: 'Notes' }, { generate: async () => 'not JSON' }), { status: 502 });
    const draft = await Meeting.create({ roomId: room._id, title: 'Brouillon privé à publier', notes: 'Notes', summary: 'Résumé', createdBy: 'creator', decisions: [], tasks: [] });
    await assert.rejects(() => publishMeeting(room, draft._id, 'outsider', 'Unknown', 0), { status: 403 });
    assert.equal((await Meeting.findById(draft._id)).status, 'draft');
});

test('account HTTP routes enforce revocation and preserve room membership after recovery', async (t) => {
    process.env.SIGNED_SESSIONS = 'true';
    t.after(() => delete process.env.SIGNED_SESSIONS);
    const server = http.createServer(createApp());
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    t.after(() => server.close());
    const base = `http://127.0.0.1:${server.address().port}`;
    const guest = issueSession();
    await Room.create({ name: 'HTTP account room', type: 'group', members: [{ userId: guest.userId, role: 'owner' }] });
    const post = (url, body, token) => fetch(base + url, { method: 'POST', headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) }, body: JSON.stringify(body) });
    const registration = await post('/api/accounts/register', { email: 'http@example.com', password: 'a very good password', displayName: 'HTTP User' }, guest.token);
    assert.equal(registration.status, 201);
    const account = await registration.json();
    const rooms = token => fetch(base + '/api/rooms', { headers: { authorization: `Bearer ${token}` } });
    assert.equal((await rooms(guest.token)).status, 401);
    const recoveredResponse = await post('/api/accounts/recover', { email: 'http@example.com', password: 'a new very good password', recoveryCode: account.recoveryCode });
    assert.equal(recoveredResponse.status, 200);
    const recovered = await recoveredResponse.json();
    assert.equal((await rooms(account.token)).status, 401);
    const access = await rooms(recovered.token);
    assert.equal(access.status, 200);
    assert.ok((await access.json()).rooms.some(room => room.name === 'HTTP account room'));
    const renewed = await post('/api/session', {}, account.token);
    assert.equal(renewed.status, 401);
    const profile = await fetch(base + '/api/accounts/profile', { method: 'PATCH', headers: { authorization: `Bearer ${recovered.token}`, 'content-type': 'application/json' }, body: JSON.stringify({ displayName: 'Updated Name' }) });
    assert.equal(profile.status, 200);
    assert.equal((await Account.findOne({ userId: guest.userId })).displayName, 'Updated Name');
    assert.equal((await Room.findOne({ name: 'HTTP account room' })).members[0].displayName, 'Updated Name');
    assert.equal((await post('/api/accounts/logout-all', {}, recovered.token)).status, 200);
    assert.equal((await rooms(recovered.token)).status, 401);

});

test('a storage error after creating decisions rolls the entire meeting publication back', async (t) => {
    const userId = 'rollback-owner';
    const room = await Room.create({ name: 'Rollback', type: 'group', members: [{ userId, displayName: 'Owner', role: 'owner' }] });
    const meeting = await Meeting.create({ roomId: room._id, title: 'Rollback test', notes: 'Notes', summary: 'Résumé', createdBy: userId, decisions: [{ title: 'Décision' }], tasks: [{ title: 'Action', ownerId: userId, dueDate: new Date('2027-01-15'), decisionIndex: 0 }] });
    const original = WorkspaceTask.create;
    WorkspaceTask.create = async () => { throw new Error('injected storage failure'); };
    t.after(() => { WorkspaceTask.create = original; });
    await assert.rejects(() => publishMeeting(room, meeting._id, userId, 'Owner', 0), /injected storage failure/);
    assert.equal(await WorkspaceDecision.countDocuments({ roomId: room._id }), 0);
    assert.equal(await WorkspaceTask.countDocuments({ roomId: room._id }), 0);
    assert.equal((await Meeting.findById(meeting._id)).status, 'draft');
    assert.equal(await RoomArtifact.countDocuments({ roomId: room._id }), 0);
    assert.equal(await ArtifactVersion.countDocuments({ roomId: room._id }), 0);
    assert.equal(await RoomMessage.countDocuments({ roomId: room._id }), 0);
});

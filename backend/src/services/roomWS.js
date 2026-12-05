/**
 * roomWS.js — WebSocket hub for the Salons (Rooms) feature.
 *
 * Handles connections at: ws://<host>/ws/rooms/:roomId
 *
 * This module does NOT create a WebSocketServer itself.
 * It exports handleRoomConnection(), which threadRooms.js routes to
 * when req.url starts with /ws/rooms/.
 *
 * Protocol (JSON frames):
 *
 *   Client → Server:
 *     { type: 'join',  roomId, userId, displayName }
 *     { type: 'ping' }
 *
 *   Server → Client:
 *     { type: 'joined',    roomId, memberCount }
 *     { type: 'message',   roomId, message }   — new RoomMessage object
 *     { type: 'typing',    roomId, userId }     — someone is typing (including AI)
 *     { type: 'challenge', roomId, messageId, challenge }
 *     { type: 'artifact_created', roomId, artifact, version }
 *     { type: 'artifact_version_created', roomId, artifactId, version }
 *     { type: 'mission_status', roomId, mission }
 *     { type: 'decision_created', roomId, message }
 *     { type: 'research_attached', roomId, message }
 *     { type: 'synthesis_suggested', roomId, message }
 *     { type: 'brief_suggested',     roomId, message }
 *     { type: 'share_result',        roomId, message }
 *     { type: 'notion_exported',      roomId, message }
 *     { type: 'presence',  roomId, userIds }    — current online users
 *     { type: 'pong' }
 *     { type: 'error',     reason }
 */

import Room from '../models/Room.js';
import { observeWsFanout } from '../utils/observability.js';

import { legacyIdentityAllowed } from './session.js';
import { authenticateToken } from './accounts.js';

/** @type {Map<string, Set<WebSocket>>} roomId → active sockets */
const rooms = new Map();

/** @type {WeakMap<WebSocket, { roomId: string, userId: string }>} */
const meta = new WeakMap();

// ── Entry point (called by threadRooms.js) ────────────────────────────────────

/**
 * Route an incoming WS upgrade to the room handler.
 * @param {import('ws').WebSocket} ws
 * @param {import('http').IncomingMessage} req
 */
export function handleRoomConnection(ws, req) {
  const match = req.url?.match(/^\/ws\/rooms\/([a-f0-9]{24})$/i);
  if (!match) {
    ws.close(4001, 'Invalid room path');
    return;
  }
  const roomId = match[1];

  // Track without userId until 'join' frame arrives
  meta.set(ws, { roomId, userId: null });

  ws.on('message', (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw.toString());
    } catch {
      _send(ws, { type: 'error', reason: 'Invalid JSON' });
      return;
    }

    if (!msg || typeof msg !== 'object' || Array.isArray(msg)) {
      _send(ws, { type: 'error', reason: 'Object frame required' });
      return;
    }
    switch (msg.type) {
      case 'join':
        void _handleJoin(ws, roomId, msg).catch(() => {
          _send(ws, { type: 'error', reason: 'Unable to join room' });
          ws.close(4003, 'Access denied');
        });
        break;
      case 'ping': {
        const info = meta.get(ws);
        if (info?.token) {
          void authenticateToken(info.token).then(async () => {
            const room = await Room.findById(roomId).select('members').lean();
            if (!room?.members?.some(member => member.userId === info.userId)) throw new Error('Membership revoked');
            _send(ws, { type: 'pong' });
          }).catch(() => { _leave(ws); ws.close(4003, 'Session or membership revoked'); });
        } else { _send(ws, { type: 'pong' }); }
        break;
      }
      default:
        _send(ws, { type: 'error', reason: `Unknown type: ${msg.type}` });
    }
  });

  ws.on('close', () => _leave(ws));
  ws.on('error', () => _leave(ws));
}

// ── Internal helpers ──────────────────────────────────────────────────────────

async function _handleJoin(ws, roomId, msg) {
  // Repeated join frames cannot switch the identity of an existing socket.
  const state = meta.get(ws);
  if (!state || state.joining || state.userId) return;
  state.joining = true;
  let userId, claims;
  try {
    claims = legacyIdentityAllowed() ? null : await authenticateToken(msg.token);
    userId = claims ? claims.sub : msg.userId;
    if (!legacyIdentityAllowed()) {
      const room = await Room.findById(roomId).select('members').lean();
      if (!room?.members?.some(member => member.userId === userId)) throw new Error('Not a member');
    }
  } catch {
    _send(ws, { type: 'error', reason: 'Valid membership and session required' });
    ws.close(4003, 'Access denied');
    return;
  }
  // A database lookup can finish after the client disconnects.
  if (ws.readyState !== 1 || !meta.has(ws)) return;
  if (!userId) {
    _send(ws, { type: 'error', reason: 'userId required' });
    return;
  }

  const expiryTimer = claims ? setTimeout(() => { _leave(ws); ws.close(4003, 'Session expired'); }, Math.max(1, Math.min(2147483647, claims.exp * 1000 - Date.now()))) : null;
  expiryTimer?.unref();
  meta.set(ws, { roomId, userId, token: claims ? msg.token : null, expiryTimer });

  if (!rooms.has(roomId)) rooms.set(roomId, new Set());
  rooms.get(roomId).add(ws);

  _send(ws, { type: 'joined', roomId, memberCount: rooms.get(roomId).size });
  _broadcastPresence(roomId);
}

function _leave(ws) {
  const info = meta.get(ws);
  if (!info) return;
  const { roomId } = info;
  if (info.expiryTimer) clearTimeout(info.expiryTimer);
  rooms.get(roomId)?.delete(ws);
  if (rooms.get(roomId)?.size === 0) rooms.delete(roomId);
  _broadcastPresence(roomId);
  meta.delete(ws);
}

function _broadcastPresence(roomId) {
  const sockets = rooms.get(roomId);
  if (!sockets) return;
  const userIds = [...new Set([...sockets]
    .map((s) => meta.get(s)?.userId)
    .filter(Boolean))];
  _broadcast(roomId, { type: 'presence', roomId, userIds });
  _broadcast(roomId, { type: 'presence.updated', roomId, userIds });
}

function _isValidBroadcastPayload(payload) {
  return Boolean(
    payload &&
    typeof payload === 'object' &&
    typeof payload.type === 'string' &&
    payload.type.trim().length > 0 &&
    typeof payload.roomId === 'string' &&
    payload.roomId.trim().length > 0
  );
}

function _broadcast(roomId, payload) {
  if (typeof roomId !== 'string' || roomId.trim().length === 0) return;
  if (!_isValidBroadcastPayload(payload)) {
    console.warn('[roomWS] Dropping malformed broadcast payload');
    return;
  }

  let encoded = '';
  try {
    encoded = JSON.stringify(payload);
  } catch (_err) {
    console.warn('[roomWS] Dropping non-serializable broadcast payload');
    return;
  }

  rooms.get(roomId)?.forEach((ws) => {
    if (ws.readyState === 1 /* OPEN */) {
      ws.send(encoded, (err) => {
        observeWsFanout({ hub: 'rooms', outcome: err ? 'failed' : 'success' });
      });
    }
  });
}

function _send(ws, payload) {
  if (ws.readyState === 1 /* OPEN */) {
    ws.send(JSON.stringify(payload));
  }
}

// ── Exported helpers (called by roomGemini.js and rooms.js) ──────────────────

export function broadcastRoomMessage(roomId, message, requestId = null) {
  _broadcast(roomId, { type: 'message', roomId, message, requestId });
}

export function broadcastRoomTyping(roomId, userId) {
  _broadcast(roomId, { type: 'typing', roomId, userId });
}

/** Stream a partial AI response. delta = cumulative content generated so far. */
export function broadcastRoomMessageChunk(roomId, tempId, delta) {
  _broadcast(roomId, { type: 'message_chunk', roomId, tempId, delta });
}

export function broadcastRoomChallenge(roomId, messageId, challenge, requestId = null) {
  _broadcast(roomId, { type: 'challenge', roomId, messageId, challenge, requestId });
}

export function broadcastRoomArtifactCreated(roomId, artifact, version) {
  _broadcast(roomId, { type: 'artifact_created', roomId, artifact, version });
}

export function broadcastRoomArtifactVersionCreated(roomId, artifactId, version) {
  _broadcast(roomId, {
    type: 'artifact_version_created',
    roomId,
    artifactId,
    version,
  });
}

export function broadcastRoomMissionStatus(roomId, mission, requestId = null) {
  _broadcast(roomId, { type: 'mission_status', roomId, mission, requestId });
}

export function broadcastRoomDecisionCreated(roomId, message, requestId = null) {
  _broadcast(roomId, { type: 'decision_created', roomId, message, requestId });
}

export function broadcastRoomResearchAttached(roomId, message) {
  _broadcast(roomId, { type: 'research_attached', roomId, message });
}

export function broadcastRoomSynthesisSuggested(roomId, message) {
  _broadcast(roomId, { type: 'synthesis_suggested', roomId, message });
}

export function broadcastRoomBriefSuggested(roomId, message) {
  _broadcast(roomId, { type: 'brief_suggested', roomId, message });
}

export function broadcastRoomShareResult(roomId, message, requestId = null) {
  _broadcast(roomId, { type: 'share_result', roomId, message, requestId });
}

export function broadcastRoomNotionExported(roomId, message) {
  _broadcast(roomId, { type: 'notion_exported', roomId, message });
}

export function broadcastPageBlockUpdated(roomId, payload, requestId = null) {
  _broadcast(roomId, { type: 'page.block.updated', roomId, ...payload, requestId });
}

export function broadcastCommentCreated(roomId, payload, requestId = null) {
  _broadcast(roomId, { type: 'comment.created', roomId, ...payload, requestId });
}

export function broadcastCommentResolved(roomId, payload, requestId = null) {
  _broadcast(roomId, { type: 'comment.resolved', roomId, ...payload, requestId });
}

/** Returns the list of currently online userIds for a room (used by REST endpoint). */
export function getOnlineUserIds(roomId) {
  const sockets = rooms.get(roomId);
  if (!sockets) return [];
  return [...sockets]
    .map((s) => meta.get(s)?.userId)
    .filter(Boolean);
}

export function broadcastRoomTaskUpdated(roomId, task) {
  _broadcast(roomId, { type: 'task_updated', roomId, task });
}

/** Revoke live access immediately after a member is removed. */
export function disconnectRoomUser(roomId, userId) {
  for (const ws of [...(rooms.get(roomId) || [])]) {
    if (meta.get(ws)?.userId !== userId) continue;
    _leave(ws);
    ws.close(4003, 'Membership revoked');
  }
}

export function disconnectUserSockets(userId) {
  for (const roomId of [...rooms.keys()]) disconnectRoomUser(roomId, userId);
}

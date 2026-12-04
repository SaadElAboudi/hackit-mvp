import { randomBytes, randomUUID } from 'node:crypto';

import jwt from 'jsonwebtoken';

// A server-issued device identity, not an account or an enterprise SSO system.
const developmentSecret = randomBytes(48).toString('hex');
export function legacyIdentityAllowed() {
  return process.env.NODE_ENV === 'test' && process.env.SIGNED_SESSIONS !== 'true';
}
function secret() {
  const value = process.env.SESSION_SECRET;
  if (process.env.NODE_ENV === 'production' && (!value || value.length < 32)) {
    throw new Error('SESSION_SECRET must contain at least 32 characters in production');
  }
  return value || developmentSecret;
}
export function validateSessionConfiguration() { secret(); }
export function issueSession(token) {
  let userId = `u_${randomUUID()}`;
  if (token) userId = verifySession(token);
  return { userId, token: jwt.sign({ purpose: 'session' }, secret(), {
    algorithm: 'HS256', subject: userId, audience: 'hackit', issuer: 'hackit', expiresIn: '30d',
  }) };
}
export function verifySession(token) {
  const data = jwt.verify(token, secret(), { algorithms: ['HS256'], audience: 'hackit', issuer: 'hackit' });
  if (data.purpose !== 'session' || typeof data.sub !== 'string') throw new Error('Invalid session');
  return data.sub;
}
export function requestIdentity(req) {
  const auth = String(req.headers.authorization || '');
  if (auth.startsWith('Bearer ')) return verifySession(auth.slice(7));
  if (legacyIdentityAllowed()) return String(req.headers['x-user-id'] || '').trim();
  throw new Error('Session required');
}
export function issueInvite(roomId) {
  return jwt.sign({ purpose: 'invite', roomId: String(roomId) }, secret(), {
    algorithm: 'HS256', audience: 'hackit-invite', issuer: 'hackit', expiresIn: '7d',
  });
}
export function verifyInvite(token, roomId) {
  try {
    const data = jwt.verify(token, secret(), { algorithms: ['HS256'], audience: 'hackit-invite', issuer: 'hackit' });
    return data.purpose === 'invite' && data.roomId === String(roomId);
  } catch { return false; }
}

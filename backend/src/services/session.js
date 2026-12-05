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
export function issueIdentitySession(userId = `u_${randomUUID()}`, claims = {}) {
  return { userId, token: jwt.sign({ purpose: 'session', ...claims }, secret(), {
    algorithm: 'HS256', subject: userId, audience: 'hackit', issuer: 'hackit', expiresIn: '30d',
  }) };
}
export function issueSession(token) {
  if (!token) return issueIdentitySession();
  const claims = readSession(token);
  return issueIdentitySession(claims.sub, claims.accountId ? { accountId: claims.accountId, version: claims.version } : {});
}
export function readSession(token) {
  const data = jwt.verify(token, secret(), { algorithms: ['HS256'], audience: 'hackit', issuer: 'hackit' });
  if (data.purpose !== 'session' || typeof data.sub !== 'string') throw new Error('Invalid session');
  return data;
}
export function verifySession(token) { return readSession(token).sub; }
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

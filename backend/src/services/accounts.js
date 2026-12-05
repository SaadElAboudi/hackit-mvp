import { createHash, randomBytes } from 'node:crypto';

import bcrypt from 'bcryptjs';
import mongoose from 'mongoose';

import Account from '../models/Account.js';

import { issueIdentitySession, readSession, requestIdentity } from './session.js';

export function credentials(body) {
    const email = String(body?.email || '').trim().toLowerCase();
    const password = typeof body?.password === 'string' ? body.password : '';
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) throw Object.assign(new Error('Adresse e-mail invalide.'), { status: 400 });
    if (password.length < 12 || Buffer.byteLength(password, 'utf8') > 72) throw Object.assign(new Error('Le mot de passe doit contenir au moins 12 caractères et au plus 72 octets.'), { status: 400 });
    return { email, password };
}
function recoveryDigest(value) { return createHash('sha256').update(String(value || '').replace(/[\s-]/g, '').toLowerCase()).digest('hex'); }
function publicAccount(account) { return { userId: account.userId, email: account.email, displayName: account.displayName }; }
export function accountSession(account) {
    return { ...issueIdentitySession(account.userId, { accountId: String(account._id), version: account.sessionVersion }), account: publicAccount(account) };
}
export async function registerAccount(body, existingToken) {
    const { email, password } = credentials(body);
    const displayName = String(body?.displayName || '').trim();
    if (displayName.length < 2 || displayName.length > 80) throw Object.assign(new Error('Indiquez un nom de 2 à 80 caractères.'), { status: 400 });
    let userId;
    if (existingToken) {
        const session = await authenticateToken(existingToken);
        if (session.accountId) throw Object.assign(new Error('Un compte est déjà connecté.'), { status: 409 });
        userId = session.sub;
    }
    const recoveryCode = randomBytes(24).toString('hex');
    const passwordHash = await bcrypt.hash(password, 12);
    try {
        const account = await Account.create({ email, displayName, ...(userId ? { userId } : { userId: issueIdentitySession().userId }), passwordHash, recoveryHash: recoveryDigest(recoveryCode) });
        return { ...accountSession(account), recoveryCode };
    } catch (error) {
        if (error.code === 11000) throw Object.assign(new Error('Ce compte ou cette identité est déjà associé. Utilisez la connexion.'), { status: 409 });
        throw error;
    }
}
// Dummy work prevents the cheapest account-existence timing difference.
const dummyHash = bcrypt.hashSync(randomBytes(24).toString('hex'), 12);
export async function loginAccount(body) {
    const { email, password } = credentials(body);
    const account = await Account.findOne({ email }).select('+passwordHash');
    const valid = await bcrypt.compare(password, account?.passwordHash || dummyHash);
    if (!account || !valid) throw Object.assign(new Error('Adresse e-mail ou mot de passe incorrect.'), { status: 401 });
    return accountSession(account);
}
export async function recoverAccount(body) {
    const { email, password } = credentials(body);
    if (!/^[a-f0-9\s-]{48,80}$/i.test(String(body?.recoveryCode || ''))) throw Object.assign(new Error('Code de récupération invalide.'), { status: 401 });
    const nextCode = randomBytes(24).toString('hex');
    const account = await Account.findOneAndUpdate({ email, recoveryHash: recoveryDigest(body.recoveryCode) }, {
        $set: { passwordHash: await bcrypt.hash(password, 12), recoveryHash: recoveryDigest(nextCode) },
        $inc: { sessionVersion: 1 },
    }, { new: true, runValidators: true });
    if (!account) throw Object.assign(new Error('Adresse ou code de récupération incorrect.'), { status: 401 });
    return { ...accountSession(account), recoveryCode: nextCode };
}
export async function authenticateToken(token) {
    const claims = readSession(token);
    if (!claims.accountId && mongoose.connection.readyState === 1 && await Account.exists({ userId: claims.sub })) {
        throw Object.assign(new Error('Cette session invitée a été remplacée par un compte. Reconnectez-vous.'), { status: 401 });
    }
    if (claims.accountId) {
        const account = await Account.findOne({ _id: claims.accountId, userId: claims.sub, sessionVersion: claims.version });
        if (!account) throw Object.assign(new Error('Session révoquée. Reconnectez-vous.'), { status: 401 });
        claims.account = publicAccount(account);
    }
    return claims;
}
export async function authenticateAccountRequest(req, res, next) {
    try {
        const bearer = String(req.headers.authorization || '').replace(/^Bearer /, '');
        if (bearer) req.authAccount = (await authenticateToken(bearer)).account;
        req.userId = requestIdentity(req);
        if (!req.userId) throw new Error('Missing identity');
        next();
    } catch { res.status(401).json({ error: 'Session expirée ou révoquée. Reconnectez-vous.' }); }
}

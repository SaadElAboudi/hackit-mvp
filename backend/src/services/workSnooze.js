import WorkSnooze from '../models/WorkSnooze.js';

export async function activeSnoozes(roomId, userId, kind, now = new Date()) {
    const rows = await WorkSnooze.find({ roomId, userId, kind, expiresAt: { $gt: now } }).lean().exec();
    return new Set(rows.map(row => row.itemId));
}
export async function saveSnooze(roomId, userId, kind, itemId, expiresAt) {
    await WorkSnooze.findOneAndUpdate({ roomId, userId, kind, itemId },
        { $set: { expiresAt } }, { upsert: true, new: true, runValidators: true, setDefaultsOnInsert: true }).exec();
}

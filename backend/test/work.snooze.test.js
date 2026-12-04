import test from 'node:test';
import assert from 'node:assert/strict';

import WorkSnooze from '../src/models/WorkSnooze.js';
import { activeSnoozes } from '../src/services/workSnooze.js';
import { snoozeReminder } from '../src/services/reminderService.js';

test('reminder snooze is persisted and reads are isolated by room, user, kind and expiry', async (t) => {
    const oldFind = WorkSnooze.find, oldUpdate = WorkSnooze.findOneAndUpdate;
    t.after(() => { WorkSnooze.find = oldFind; WorkSnooze.findOneAndUpdate = oldUpdate; });
    let write;
    WorkSnooze.findOneAndUpdate = (filter, update, options) => {
        write = { filter, update, options };
        return { exec: async () => ({}) };
    };
    const response = await snoozeReminder('room', 'alice', 'reminder-1', 60);
    assert.deepEqual(write.filter, { roomId: 'room', userId: 'alice', kind: 'reminder', itemId: 'reminder-1' });
    assert.equal(write.options.upsert, true);
    assert.equal(write.update.$set.expiresAt.toISOString(), response.snoozedUntil);
    const now = new Date();
    WorkSnooze.find = filter => {
        assert.deepEqual(filter, { roomId: 'room', userId: 'alice', kind: 'reminder', expiresAt: { $gt: now } });
        return { lean() { return this; }, exec: async () => [{ itemId: 'reminder-1' }] };
    };
    assert.deepEqual([...await activeSnoozes('room', 'alice', 'reminder', now)], ['reminder-1']);
});

import test from 'node:test';
import assert from 'node:assert/strict';

import WorkspaceTask from '../src/models/WorkspaceTask.js';
import { markTaskDone, deferTask, reassignTask, updateTaskPriority, addTaskNote } from '../src/services/taskActionService.js';

test('task mutations stay in their room and persist priority and notes', async (t) => {
  const original = WorkspaceTask.findOneAndUpdate;
  const calls = [];
  WorkspaceTask.findOneAndUpdate = (filter, update, options) => {
    calls.push({ filter, update, options });
    return { exec: async () => filter.roomId === 'wrong' ? null : { _id: 'task', roomId: 'room', ...update } };
  };
  t.after(() => { WorkspaceTask.findOneAndUpdate = original; });
  await markTaskDone('room', 'task', 'user');
  await deferTask('room', 'task', '2027-01-01', 'user');
  await reassignTask('room', 'task', 'other', 'Other', 'user');
  await updateTaskPriority('room', 'task', 'urgent', 'user');
  await addTaskNote('room', 'task', 'Please unblock', 'user', 'Alice');
  for (const { filter, options } of calls) {
    assert.deepEqual(filter, { _id: 'task', roomId: 'room' });
    assert.equal(options.runValidators, true);
  }
  assert.equal(calls[3].update.priority, 'urgent');
  assert.equal(calls[4].update.$push.notes.text, 'Please unblock');
  assert.equal(await markTaskDone('wrong', 'task', 'user'), null);
});

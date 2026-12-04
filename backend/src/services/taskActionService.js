/**
 * taskActionService.js — Task action handlers for E1-04.
 *
 * Handles state transitions: mark done, defer, reassign, update priority, add note.
 * Each action:
 * - Updates task state in database
 * - Broadcasts via WebSocket
 * - Returns response with new state for optimistic update
 * - Logs event for instrumentation (E1-06)
 */

import WorkspaceTask from '../models/WorkspaceTask.js';

import { broadcastRoomTaskUpdated } from './roomWS.js';

/**
 * Mark a task as done.
 * @param {string} roomId - Room object ID
 * @param {string} taskId - Task object ID
 * @param {string} userId - User performing action
 * @returns {Promise<WorkspaceTask>}
 */
export async function markTaskDone(roomId, taskId, userId) {
    const task = await WorkspaceTask.findOneAndUpdate(
        { _id: taskId, roomId },
        {
            status: 'done',
            lastUpdatedBy: userId,
        },
        { new: true, runValidators: true }
    ).exec();

    if (task) {
        // Broadcast state change via WebSocket
        broadcastRoomTaskUpdated(roomId, task);
    }

    return task;
}

/**
 * Defer a task (snooze until later date).
 * @param {string} roomId - Room object ID
 * @param {string} taskId - Task object ID
 * @param {Date} deferUntil - New deferred date
 * @param {string} userId - User performing action
 * @returns {Promise<WorkspaceTask>}
 */
export async function deferTask(roomId, taskId, deferUntil, userId) {
    const deferDate = new Date(deferUntil);
    const task = await WorkspaceTask.findOneAndUpdate(
        { _id: taskId, roomId },
        {
            dueDate: deferDate,
            lastUpdatedBy: userId,
        },
        { new: true, runValidators: true }
    ).exec();

    if (task) {
        broadcastRoomTaskUpdated(roomId, task);
    }

    return task;
}

/**
 * Reassign a task to a new owner.
 * @param {string} roomId - Room object ID
 * @param {string} taskId - Task object ID
 * @param {string} newOwnerId - New owner ID
 * @param {string} newOwnerName - New owner display name
 * @param {string} userId - User performing action
 * @returns {Promise<WorkspaceTask>}
 */
export async function reassignTask(roomId, taskId, newOwnerId, newOwnerName, userId) {
    const task = await WorkspaceTask.findOneAndUpdate(
        { _id: taskId, roomId },
        {
            ownerId: newOwnerId,
            ownerName: newOwnerName,
            lastUpdatedBy: userId,
        },
        { new: true, runValidators: true }
    ).exec();

    if (task) {
        broadcastRoomTaskUpdated(roomId, task);
    }

    return task;
}

/**
 * Update task priority (encoded as part of description for MVP).
 * @param {string} roomId - Room object ID
 * @param {string} taskId - Task object ID
 * @param {string} priority - Priority level: low, medium, high, urgent
 * @param {string} userId - User performing action
 * @returns {Promise<WorkspaceTask>}
 */
export async function updateTaskPriority(roomId, taskId, priority, userId) {
    // For MVP, priority is stored as a meta tag in description.
    // Future: add explicit priority field to WorkspaceTask schema.
    const validPriorities = ['low', 'medium', 'high', 'urgent'];
    if (!validPriorities.includes(priority)) {
        throw new Error(`Invalid priority: ${priority}`);
    }

    const task = await WorkspaceTask.findOneAndUpdate(
        { _id: taskId, roomId },
        {
            priority,
            lastUpdatedBy: userId,
        },
        { new: true, runValidators: true }
    ).exec();

    if (task) {
        broadcastRoomTaskUpdated(roomId, task);
    }

    return task;
}

/**
 * Add a note/comment to a task.
 * @param {string} roomId - Room object ID
 * @param {string} taskId - Task object ID
 * @param {string} note - Note text
 * @param {string} userId - User adding note
 * @param {string} userName - User display name
 * @returns {Promise<object>} - { taskId, noteId, note, author }
 */
export async function addTaskNote(roomId, taskId, note, userId, userName) {
    const task = await WorkspaceTask.findOneAndUpdate(
        { _id: taskId, roomId },
        { $push: { notes: { text: note, authorId: userId, authorName: userName, createdAt: new Date() } },
          $set: { lastUpdatedBy: userId } },
        { new: true, runValidators: true }
    ).exec();
    if (!task) return null;
    broadcastRoomTaskUpdated(roomId, task);
    return task;
}

/**
 * Batch action execution with safeguards.
 * Returns summary of successes/failures for a list of actions.
 */
export async function executeBatchActions(roomId, actions, userId) {
    const results = [];

    for (const action of actions) {
        try {
            let result;
            switch (action.type) {
                case 'mark_done':
                    result = await markTaskDone(roomId, action.taskId, userId);
                    results.push({ taskId: action.taskId, success: true, result });
                    break;

                case 'defer':
                    result = await deferTask(roomId, action.taskId, action.deferUntil, userId);
                    results.push({ taskId: action.taskId, success: true, result });
                    break;

                case 'reassign':
                    result = await reassignTask(
                        roomId,
                        action.taskId,
                        action.newOwnerId,
                        action.newOwnerName,
                        userId
                    );
                    results.push({ taskId: action.taskId, success: true, result });
                    break;

                case 'update_priority':
                    result = await updateTaskPriority(roomId, action.taskId, action.priority, userId);
                    results.push({ taskId: action.taskId, success: true, result });
                    break;

                case 'add_note':
                    result = await addTaskNote(
                        roomId,
                        action.taskId,
                        action.note,
                        userId,
                        action.userName
                    );
                    results.push({ taskId: action.taskId, success: true, result });
                    break;

                default:
                    results.push({
                        taskId: action.taskId,
                        success: false,
                        error: `Unknown action type: ${action.type}`,
                    });
            }
        } catch (err) {
            results.push({
                taskId: action.taskId,
                success: false,
                error: err.message,
            });
        }
    }

    return {
        ok: true,
        total: actions.length,
        succeeded: results.filter((r) => r.success).length,
        failed: results.filter((r) => !r.success).length,
        results,
    };
}

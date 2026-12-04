// Run only after verifying ownership out of band. Defaults to dry run.
import dotenv from 'dotenv';
import mongoose from 'mongoose';

import Room from '../src/models/Room.js';

dotenv.config({ quiet: true });
const args = process.argv.slice(2);
const value = key => { const i = args.indexOf(key); return i >= 0 ? args[i + 1] : ''; };
const roomId = value('--room'), oldId = value('--from'), newId = value('--to');
if (!mongoose.Types.ObjectId.isValid(roomId) || !oldId || !/^u_[a-f0-9-]{36}$/.test(newId)) {
    console.error('Usage: node scripts/transferRoomIdentity.js --room OBJECT_ID --from VERIFIED_OLD_ID --to SERVER_ISSUED_ID [--apply]');
    process.exitCode = 1;
} else {
    try {
        if (!process.env.MONGODB_URI) throw new Error('MONGODB_URI required');
        await mongoose.connect(process.env.MONGODB_URI, { serverSelectionTimeoutMS: 10000 });
        const filter = { _id: roomId, 'members.userId': oldId };
        const room = await Room.findOne(filter).select('members ownerId').lean();
        if (!room) throw new Error('Room/member not found');
        if (room.members.some(member => member.userId === newId)) throw new Error('Target identity is already a member; resolve the role merge manually');
        if (!args.includes('--apply')) {
            console.log('Dry run passed. Verify the destination identity belongs to the confirmed person, then repeat with --apply.');
        } else {
            const update = { 'members.$[previous].userId': newId };
            if (room.ownerId === oldId) update.ownerId = newId;
            // Include the observed owner and absence of target to protect concurrent edits.
            const result = await Room.updateOne({ ...filter, ownerId: room.ownerId, members: { $not: { $elemMatch: { userId: newId } } } }, { $set: update }, { runValidators: true, arrayFilters: [{ 'previous.userId': oldId }] });
            if (result.modifiedCount !== 1) throw new Error('Concurrent change detected; inspect the room before retrying');
            console.log('Room membership transferred. Historical authorship and task ownership were preserved. Reassign active tasks explicitly where appropriate.');
        }
    } catch (error) {
        console.error(error.message);
        process.exitCode = 1;
    } finally { await mongoose.disconnect(); }
}

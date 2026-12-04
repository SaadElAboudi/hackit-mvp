import mongoose from 'mongoose';

const schema = new mongoose.Schema({
    roomId: { type: mongoose.Schema.Types.ObjectId, ref: 'Room', required: true },
    userId: { type: String, required: true, maxlength: 120 },
    itemId: { type: String, required: true, maxlength: 200 },
    kind: { type: String, enum: ['inbox', 'reminder'], required: true },
    expiresAt: { type: Date, required: true },
}, { timestamps: true });
schema.index({ roomId: 1, userId: 1, kind: 1, itemId: 1 }, { unique: true });
schema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });
export default mongoose.model('WorkSnooze', schema);

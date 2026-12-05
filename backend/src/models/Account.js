import mongoose from 'mongoose';

const schema = new mongoose.Schema({
    email: { type: String, required: true, unique: true, lowercase: true, trim: true, maxlength: 254 },
    userId: { type: String, required: true, unique: true },
    displayName: { type: String, required: true, maxlength: 80 },
    passwordHash: { type: String, required: true, select: false },
    recoveryHash: { type: String, required: true, select: false },
    sessionVersion: { type: Number, default: 0 },
}, { timestamps: true });
export default mongoose.model('Account', schema);

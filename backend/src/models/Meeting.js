import mongoose from 'mongoose';

const schema = new mongoose.Schema({
    roomId: { type: mongoose.Schema.Types.ObjectId, ref: 'Room', required: true, index: true },
    title: { type: String, required: true, maxlength: 180 },
    notes: { type: String, required: true, maxlength: 60000 },
    summary: { type: String, default: '', maxlength: 6000 },
    decisions: [{ title: { type: String, maxlength: 180 }, summary: { type: String, maxlength: 2000 }, confidence: { type: String, enum: ['low', 'medium', 'high'], default: 'medium' } }],
    tasks: [{ title: { type: String, maxlength: 180 }, description: { type: String, maxlength: 2000 }, ownerId: String, ownerName: String, dueDate: { type: Date, default: null }, decisionIndex: { type: Number, default: -1 } }],
    status: { type: String, enum: ['draft', 'published'], default: 'draft' },
    revision: { type: Number, default: 0 },
    createdBy: { type: String, required: true },
    createdByName: String,
    publishedAt: Date,
    publishedArtifactId: { type: mongoose.Schema.Types.ObjectId, ref: 'RoomArtifact' },
    publishedMessageId: { type: mongoose.Schema.Types.ObjectId, ref: 'RoomMessage' },
    publishedBy: String,
    publishedDecisionIds: [{ type: mongoose.Schema.Types.ObjectId, ref: 'WorkspaceDecision' }],
    publishedTaskIds: [{ type: mongoose.Schema.Types.ObjectId, ref: 'WorkspaceTask' }],
}, { timestamps: true });
schema.index({ roomId: 1, createdAt: -1 });
export default mongoose.model('Meeting', schema);

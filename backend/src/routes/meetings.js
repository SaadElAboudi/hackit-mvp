import express from 'express';
import mongoose from 'mongoose';

import Meeting from '../models/Meeting.js';
import Room from '../models/Room.js';
import { generateMeetingDraft, normalizeMeetingDraft, publishMeeting } from '../services/meetings.js';

const router = express.Router({ mergeParams: true });
router.use(async (req, res, next) => {
    try {
        if (!mongoose.Types.ObjectId.isValid(req.params.id)) return res.status(404).json({ error: 'Salon introuvable.' });
        const room = await Room.findById(req.params.id);
        if (!room || !room.members.some(member => member.userId === req.userId)) return res.status(403).json({ error: 'Accès au salon refusé.' });
        req.meetingRoom = room;
        next();
    } catch (error) { next(error); }
});
router.get('/', async (req, res, next) => {
    try { res.json({ meetings: await Meeting.find({ roomId: req.params.id }).select('-notes -tasks -decisions').sort({ createdAt: -1 }).limit(50).lean() }); }
    catch (error) { next(error); }
});
router.post('/', async (req, res, next) => {
    try {
        const limiter = await req.app.locals.checkRateLimit(`meetings:${req.userId}`, 5);
        if (!limiter.allowed) return res.status(429).json({ error: 'Trop de générations. Réessayez dans une minute.' });
        res.status(201).json({ meeting: await generateMeetingDraft(req.meetingRoom, req.userId, req.displayName, req.body) });
    } catch (error) { next(error); }
});
router.use('/:meetingId', (req, res, next) => {
    if (!mongoose.Types.ObjectId.isValid(req.params.meetingId)) return res.status(404).json({ error: 'Réunion introuvable.' });
    next();
});
router.get('/:meetingId', async (req, res, next) => {
    try {
        const meeting = await Meeting.findOne({ _id: req.params.meetingId, roomId: req.params.id });
        if (!meeting) return res.status(404).json({ error: 'Réunion introuvable.' });
        res.json({ meeting });
    } catch (error) { next(error); }
});
router.patch('/:meetingId', async (req, res, next) => {
    try {
        const body = req.body;
        if (!Number.isInteger(body?.revision)) return res.status(400).json({ error: 'Révision requise.' });
        const draft = normalizeMeetingDraft(body, req.meetingRoom.members);
        const owner = req.meetingRoom.members.some(member => member.userId === req.userId && member.role === 'owner');
        const meeting = await Meeting.findOneAndUpdate({ _id: req.params.meetingId, roomId: req.params.id, status: 'draft', revision: body.revision, ...(owner ? {} : { createdBy: req.userId }) }, { $set: draft, $inc: { revision: 1 } }, { new: true, runValidators: true });
        if (!meeting) return res.status(409).json({ error: 'Brouillon modifié, publié ou non accessible. Rechargez-le.' });
        res.json({ meeting });
    } catch (error) { next(error); }
});
router.post('/:meetingId/publish', async (req, res, next) => {
    try {
        if (!Number.isInteger(req.body?.revision)) return res.status(400).json({ error: 'Révision requise.' });
        res.json({ meeting: await publishMeeting(req.meetingRoom, req.params.meetingId, req.userId, req.displayName, req.body.revision) });
    } catch (error) { next(error); }
});
export default router;

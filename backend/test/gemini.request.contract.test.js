import test from 'node:test';
import assert from 'node:assert/strict';
import { Readable } from 'node:stream';

import axios from 'axios';

import { generateWithGemini, streamWithGemini } from '../src/services/gemini.js';

test('current text requests use supported defaults, omit deprecated sampling, and never expose thought parts', async (t) => {
    const previousKey = process.env.GEMINI_API_KEY;
    process.env.GEMINI_API_KEY = 'test-key';
    const original = axios.post;
    t.after(() => { axios.post = original; if (previousKey === undefined) delete process.env.GEMINI_API_KEY; else process.env.GEMINI_API_KEY = previousKey; });
    axios.post = async (url, body) => {
        assert.match(url, /v1beta\/models\/gemini-3\.5-flash-lite:generateContent/);
        assert.equal(body.generationConfig.temperature, undefined);
        assert.equal(body.safetySettings, undefined);
        assert.equal(body.systemInstruction.parts[0].text, 'Return a concise answer.');
        return { data: { candidates: [{ content: { parts: [{ thought: true, text: 'private reasoning' }, { text: 'Réponse destinée aux utilisateurs.' }] } }] } };
    };
    const result = await generateWithGemini('Prepare a useful reply', 100, { model: 'gemini-3.5-flash-lite', systemInstruction: 'Return a concise answer.', allowQualityRepair: false });
    assert.equal(result, 'Réponse destinée aux utilisateurs.');
});
test('stream preserves UTF-8 across transport chunks and collects all public text parts', async (t) => {
    const previousKey = process.env.GEMINI_API_KEY;
    process.env.GEMINI_API_KEY = 'test-key';
    const original = axios.post;
    t.after(() => { axios.post = original; if (previousKey === undefined) delete process.env.GEMINI_API_KEY; else process.env.GEMINI_API_KEY = previousKey; });
    const frame = Buffer.from('data:' + JSON.stringify({ candidates: [{ content: { parts: [{ thought: true, text: 'hidden' }, { text: 'Décision ' }, { text: 'validée.' }] } }] }) + '\n\n');
    const cut = frame.indexOf(Buffer.from('é')) + 1;
    axios.post = async (url, body) => {
        assert.match(url, /v1beta\/models\/gemini-3\.5-flash-lite:streamGenerateContent/);
        assert.equal(body.generationConfig.temperature, undefined);
        return { data: Readable.from([frame.subarray(0, cut), frame.subarray(cut)]) };
    };
    const chunks = [];
    assert.equal(await streamWithGemini('Prompt', text => chunks.push(text)), 'Décision validée.');
    assert.deepEqual(chunks, ['Décision validée.']);
});

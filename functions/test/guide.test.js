import assert from 'node:assert/strict';
import { test } from 'node:test';
import { averages, validRecords } from '../guide.js';

test('正しい記録だけを残す', () => {
  const good = { mode: 'reading', level: 6, sentences: 320 };
  assert.deepEqual(validRecords([
    good, { ...good, sentences: 5 }, { ...good, mode: 'subject' }, { ...good, level: 21 }, { ...good, level: 5, sentences: 0 },
    { ...good, level: 5, sentences: 1.5 }, { ...good, level: 5, sentences: 1e9 }, { ...good, level: '5' }, null,
  ]), [good]);
  assert.deepEqual(validRecords(undefined), []);
  assert.deepEqual(validRecords(Array(19).fill(good)), []);
});

test('余計な項目は受け取らない', () => {
  assert.deepEqual(validRecords([{ mode: 'writing', level: 4, sentences: 90, name: 'x' }]),
    [{ mode: 'writing', level: 4, sentences: 90 }]);
});

test('30人から平均を返す', () => {
  assert.deepEqual(averages(undefined), { reading: {}, writing: {} });
  assert.deepEqual(averages({
    reading_4: { people: 29, sentences: 2900 }, reading_6: { people: 30, sentences: 9610 }, writing_4: { people: 31, sentences: 3100 },
  }), { reading: { 6: 320 }, writing: { 4: 100 } });
});

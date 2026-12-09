const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { stripTypeScriptTypes } = require('node:module');

function loadModule(rel, exportsList) {
  const src = readFileSync(resolve(__dirname, '../entry/src/main/ets', rel), 'utf8')
    .replace(/^import[\s\S]*?;\r?\n/gm, '')
    .replace(/^export /gm, '')
    .replace(/^@ObservedV2\r?\n/gm, '')
    .replace(/@Trace /g, '');
  return new Function(stripTypeScriptTypes(src, { mode: 'transform' }) + `\nreturn { ${exportsList} };`)();
}

const logic = loadModule(
  'features/home/HomeDashboardLogic.ets',
  'selectContinueBook, isHomeNewUser, selectDailyReviewNote, dayNumberSeed, formatHomeMinutesLabel'
);
const goal = loadModule(
  'core/reading/ReadingGoalStore.ets',
  'normalizeGoalMinutes, DAILY_READING_GOAL_KEY, DEFAULT_DAILY_GOAL_MINUTES, DAILY_GOAL_OPTIONS'
);

test('selectContinueBook picks the most recently read book and ignores unread books', () => {
  const books = [
    { id: '1', title: 'Unread', author: '', progress: 0, lastReadAt: 0 },
    { id: '2', title: 'Older', author: '', progress: 0.2, lastReadAt: 100 },
    { id: '3', title: 'Latest', author: '', progress: 0.5, lastReadAt: 200 }
  ];
  assert.equal(logic.selectContinueBook(books).id, '3');
  assert.equal(logic.selectContinueBook([books[0]]), undefined);
});

test('isHomeNewUser detects when user has no reading activity or history', () => {
  assert.equal(logic.isHomeNewUser(0, 0, false), true);
  assert.equal(logic.isHomeNewUser(10, 0, false), false);
  assert.equal(logic.isHomeNewUser(0, 1, false), false);
  assert.equal(logic.isHomeNewUser(0, 0, true), false);
});

test('selectDailyReviewNote skips empty entries and cycles cleanly', () => {
  const notes = [
    { id: 'e', bookId: 'b', bookTitle: 'B', chapter: '', excerpt: '  ', note: '' },
    { id: 'n1', bookId: 'b', bookTitle: 'B', chapter: 'C1', excerpt: 'Quote 1', note: '' },
    { id: 'n2', bookId: 'b', bookTitle: 'B', chapter: 'C2', excerpt: '', note: 'Note 2' }
  ];
  const first = logic.selectDailyReviewNote(notes, 20261209, 0);
  const second = logic.selectDailyReviewNote(notes, 20261209, 1);
  assert.ok(first && second);
  assert.notEqual(first.id, second.id);
  assert.equal(logic.selectDailyReviewNote([notes[0]], 20261209, 0), undefined);
});

test('ReadingGoalStore preserves Flutter key and normalizes bounds', () => {
  assert.equal(goal.DAILY_READING_GOAL_KEY, 'daily_reading_goal_minutes_v1');
  assert.equal(goal.DEFAULT_DAILY_GOAL_MINUTES, 30);
  assert.deepEqual(goal.DAILY_GOAL_OPTIONS, [15, 30, 45, 60, 90, 120]);
  assert.equal(goal.normalizeGoalMinutes(0), 0);
  assert.equal(goal.normalizeGoalMinutes(-5), 0);
  assert.equal(goal.normalizeGoalMinutes(2), 5);
  assert.equal(goal.normalizeGoalMinutes(999), 480);
  assert.equal(goal.normalizeGoalMinutes(45.4), 45);
});

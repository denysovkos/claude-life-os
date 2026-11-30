'use strict';
/**
 * The bridge's guard for Drive moves (apps-script/Code.gs, moveDecision_), without Apps
 * Script: the function is cut out of Code.gs and run in an empty context, so it cannot
 * reach DriveApp or the network. The database decides where a file goes; this guard is
 * the second check, and the one thing that stands between a tampered or stale row and
 * the person's Drive.
 *
 *   node --test tests/bridge_move_decision.test.js
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const CODE = fs.readFileSync(path.join(__dirname, '..', 'apps-script', 'Code.gs'), 'utf8');
const src = /\nfunction moveDecision_\([\s\S]*?\n}\n/.exec(CODE);
assert.ok(src, 'Code.gs has no top-level function moveDecision_');
const ctx = vm.createContext({});                      // no DriveApp, no UrlFetchApp: a pure function
vm.runInContext(src[0] + '\nthis.moveDecision_ = moveDecision_;', ctx);
// the result is built in another realm: copy it into this one so deepEqual compares values
const decide = (row, facts) => JSON.parse(JSON.stringify(ctx.moveDecision_(row, facts)));

const HOUR = 3600 * 1000;
const NOW = Date.UTC(2026, 10, 30, 12);
const ROW = {
  id: 'm1', drive_file_id: 'f1', action: 'move', reason: 'filed', from_folder_id: 'inbox', max_depth: 0,
  target_folder_id: 'area', allowed_from: ['inbox', 'scan'], allowed_targets: ['area', 'catch'],
};
const FACTS = { exists: true, trashed: false, parentChain: [['inbox']], size: 1234, createdMs: NOW - 48 * HOUR, nowMs: NOW };
const row = (o) => Object.assign({}, ROW, o);
const facts = (o) => Object.assign({}, FACTS, o);
const trashRow = (o) => row(Object.assign({ action: 'trash', reason: 'zero_byte', target_folder_id: null }, o));

test('an indexed inbox file is moved to its area folder', () => {
  assert.deepEqual(decide(row(), facts()), { act: 'move', why: 'move to area' });
});

test('a file that is gone or trashed is skipped as gone', () => {
  assert.equal(decide(row(), facts({ exists: false })).act, 'skip');
  assert.equal(decide(row(), facts({ exists: false })).why, 'gone');
  assert.deepEqual(decide(row(), facts({ trashed: true })), { act: 'skip', why: 'gone' });
});

test('a file no longer in the inbox (moved by hand) is skipped, never moved back', () => {
  assert.deepEqual(decide(row(), facts({ parentChain: [['somewhere'], ['root']] })),
    { act: 'skip', why: 'not in inbox any more (moved by hand?)' });
});

test('a row whose source is not an inbox any more is skipped', () => {
  assert.deepEqual(decide(row({ allowed_from: ['other-inbox'] }), facts()),
    { act: 'skip', why: 'not in inbox any more (moved by hand?)' });
});

test('a file in a subfolder of the plain inbox is not walked up to it', () => {
  assert.equal(decide(row(), facts({ parentChain: [['sub'], ['inbox']] })).act, 'skip');
});

test('a scan two folders below its scan inbox is moved; five below is not', () => {
  const scan = row({ from_folder_id: 'scan', max_depth: 4 });
  assert.equal(decide(scan, facts({ parentChain: [['2026-11'], ['box'], ['scan']] })).act, 'move');
  assert.equal(decide(scan, facts({ parentChain: [['a'], ['b'], ['c'], ['d'], ['e'], ['scan']] })).act, 'skip');
});

test('a target outside the allowed folders fails, even when the row says so', () => {
  assert.deepEqual(decide(row({ target_folder_id: 'attacker' }), facts()),
    { act: 'fail', why: 'target attacker is not an allowed folder' });
});

test('a file already in its target is done without moving', () => {
  assert.deepEqual(decide(row(), facts({ parentChain: [['area']] })), { act: 'done', why: 'already in target' });
});

test('an empty upload older than a day is trashed', () => {
  assert.deepEqual(decide(trashRow(), facts({ size: 0 })), { act: 'trash', why: 'empty upload' });
});

test('a zero_byte trash of a file with content fails', () => {
  assert.deepEqual(decide(trashRow(), facts({ size: 10 })), { act: 'fail', why: 'not empty (10 bytes)' });
});

test('a zero_byte trash of a file younger than 24 hours fails', () => {
  assert.deepEqual(decide(trashRow(), facts({ size: 0, createdMs: NOW - 2 * HOUR })),
    { act: 'fail', why: 'younger than 24 hours' });
});

test('a zero_byte trash outside the inbox is skipped', () => {
  assert.equal(decide(trashRow(), facts({ size: 0, parentChain: [['area']] })).act, 'skip');
});

test('a sweepable staging copy is trashed whatever its size', () => {
  assert.deepEqual(decide(trashRow({ reason: 'staging_sweep' }), facts({ size: 5000, createdMs: NOW - HOUR })),
    { act: 'trash', why: 'staging sweep' });
});

test('an unknown action or a trash with an unknown reason fails', () => {
  assert.equal(decide(row({ action: 'rename' }), facts()).act, 'fail');
  assert.equal(decide(trashRow({ reason: 'filed' }), facts({ size: 0 })).act, 'fail');
});

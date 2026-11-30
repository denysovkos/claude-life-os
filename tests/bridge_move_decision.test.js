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

// The glue around the guard: runDriveMove_ and fileFacts_ against a small Drive fake.
function glue(files) {
  const calls = [];
  const fn = (name) => new RegExp('\\nfunction ' + name + '\\([\\s\\S]*?\\n}\\n').exec(CODE)[0];
  const node = (id) => {
    const f = files[id];
    if (!f) throw new Error('No item with the given ID could be found.');
    const it = (ids) => { let i = 0; return { hasNext: () => i < ids.length, next: () => node(ids[i++]) }; };
    return {
      getId: () => id, getParents: () => it(f.parents || []), isTrashed: () => !!f.trashed,
      getSize: () => f.size || 0, getDateCreated: () => new Date(f.created || 0),
      getMimeType: () => f.mimeType || 'application/pdf',
      moveTo: (folder) => { calls.push(['moveTo', id, folder.getId()]); f.parents = [folder.getId()]; },
      setTrashed: (t) => { calls.push(['setTrashed', id, t]); f.trashed = t; },
    };
  };
  const g = vm.createContext({
    Date, Math, Error, String, calls,
    DriveApp: { getFileById: node, getFolderById: node },
    sb_: (method, p, body) => { calls.push([p.replace('/rest/v1/rpc/', ''), body]); return null; },
  });
  vm.runInContext(['moveDecision_', 'fileFacts_', 'iterIds_', 'runDriveMove_'].map(fn).join('\n')
    + '\nthis.run = runDriveMove_;', g);
  return { run: (row) => { const stats = { moved: 0, trashed: 0 }; g.run(row, stats); return JSON.parse(JSON.stringify(stats)); },
           calls };
}

test('glue: a scan two folders below its scan inbox is moved, then reported done with the target', () => {
  const g = glue({ f1: { parents: ['day'], size: 9 }, day: { parents: ['box'] }, box: { parents: ['scan'] }, scan: {}, area: {} });
  const stats = g.run(row({ from_folder_id: 'scan', max_depth: 4 }));
  assert.deepEqual(stats, { moved: 1, trashed: 0 });
  assert.deepEqual(JSON.parse(JSON.stringify(g.calls)),
    [['moveTo', 'f1', 'area'], ['drive_move_done', { p_id: 'm1', p_new_parent: 'area' }]]);
});

test('glue: an old empty upload is trashed; a missing file is reported skipped, not failed', () => {
  const g = glue({ e1: { parents: ['inbox'], size: 0, created: NOW - 48 * HOUR }, inbox: {} });
  assert.deepEqual(g.run(trashRow({ drive_file_id: 'e1' })), { moved: 0, trashed: 1 });
  g.run(row({ id: 'm2', drive_file_id: 'nope' }));
  assert.deepEqual(JSON.parse(JSON.stringify(g.calls.slice(1))),
    [['drive_move_done', { p_id: 'm1', p_new_parent: null }], ['drive_move_skipped', { p_id: 'm2', p_why: 'gone' }]]);
});

test('glue: a refused row throws, so runDriveMoves_ records it as failed', () => {
  const g = glue({ f1: { parents: ['inbox'] }, inbox: {} });
  assert.throws(() => g.run(row({ target_folder_id: 'attacker' })), /not an allowed folder/);
  assert.equal(g.calls.length, 0);
});

test('a Google Doc, Sheet or shortcut (size 0 in Drive) is never trashed as an empty upload', () => {
  assert.deepEqual(decide(trashRow(), facts({ size: 0, mimeType: 'application/vnd.google-apps.document' })),
    { act: 'fail', why: 'a Google file (application/vnd.google-apps.document), not an empty upload' });
});

test('glue: a file the person filed by hand is skipped with the folder it is in now', () => {
  const g = glue({ f1: { parents: ['their-folder'] }, 'their-folder': {}, area: {} });
  g.run(row());
  assert.deepEqual(JSON.parse(JSON.stringify(g.calls)),
    [['drive_move_skipped', { p_id: 'm1', p_why: 'not in inbox any more (moved by hand?)', p_parent_id: 'their-folder' }]]);
});

test('heartbeat: moved and trashed are reported only to a database that has the columns', () => {
  const fnSrc = /\nfunction heartbeat_\([\s\S]*?\n}\n/.exec(CODE);
  assert.ok(fnSrc, 'Code.gs has no top-level function heartbeat_');
  const h = vm.createContext({ Date });
  vm.runInContext(fnSrc[0] + '\nthis.heartbeat_ = heartbeat_;', h);
  const base = { queued: 1, copied: 0, healed: 0, verified: 2, moved: 0, trashed: 0, errors: [] };
  const old = JSON.parse(JSON.stringify(h.heartbeat_(Object.assign({ movesAvailable: false }, base))));
  assert.equal('moved' in old || 'trashed' in old, false);
  assert.equal(typeof old.finished_at, 'string');
  const cur = JSON.parse(JSON.stringify(h.heartbeat_(Object.assign({}, base, { movesAvailable: true, moved: 3, trashed: 1 }))));
  assert.equal(cur.moved, 3);
  assert.equal(cur.trashed, 1);
});

test('glue: runDriveMoves_ on a database older than 0.13.0 returns quietly and marks moves unavailable', () => {
  const fn = (name) => new RegExp('\\nfunction ' + name + '\\([\\s\\S]*?\\n}\\n').exec(CODE)[0];
  const g = vm.createContext({ String, Error, MOVE_BATCH: 25,
    sb_: () => { throw new Error('POST /rest/v1/rpc/drive_moves_to_run -> 404 {"code":"PGRST202"}'); } });
  vm.runInContext(fn('runDriveMoves_') + '\nthis.run = runDriveMoves_;', g);
  const stats = { moved: 0, trashed: 0, errors: [] };
  g.run(stats);
  assert.equal(stats.movesAvailable, false);
  assert.equal(stats.errors.length, 0);
});

test('an unknown action or a trash with an unknown reason fails', () => {
  assert.equal(decide(row({ action: 'rename' }), facts()).act, 'fail');
  assert.equal(decide(trashRow({ reason: 'filed' }), facts({ size: 0 })).act, 'fail');
});

import test from 'node:test';
import assert from 'node:assert/strict';
import { DeviceList, playbackAction } from '../src/utils/devices.ts';

const phone = { id: 'phone', instance: 'song-1', next: false, playing: true };
test('remote controls exclude this browser, stale tracks and unavailable skips', async () => {
  const sent = [];
  const list = new DeviceList('web', async (action, data) => {
    if (action === 'list') return { devices: [phone, { id: 'web' }] };
    sent.push(data);
    return { accepted: false };
  }, () => {});
  await list.refresh();
  assert.deepEqual(list.devices, [phone]);
  await list.send(phone, 'next');
  await list.send({ ...phone, instance: 'old' }, 'play');
  await list.send(phone, 'pause');
  await list.send(phone, 'pause');
  assert.deepEqual(sent, [{ target: 'phone', instance: 'song-1', command: 'pause' }]);
  assert.match(list.message, /busy/);
  await list.refresh();
  assert.ok(!list.devices[0].pending);
});

test('late discovery cannot overwrite a pending command and offline devices clear', async () => {
  let respond;
  let attempts = 0;
  const list = new DeviceList('web', async action => {
    if (action === 'send') return { accepted: true };
    if (++attempts === 1) return { devices: [phone] };
    if (attempts === 2) return new Promise(resolve => { respond = resolve; });
    throw new Error('offline');
  }, () => {});
  await list.refresh();
  const late = list.refresh();
  await list.send(phone, 'previous');
  respond({ devices: [] });
  await late;
  assert.equal(list.devices[0].pending, true);
  await list.refresh();
  assert.deepEqual(list.devices, []);
  assert.match(list.message, /Retrying/);
});

test('publish commands respect current state and queue limits', () => {
  assert.equal(playbackAction('pause', false, false), undefined);
  assert.equal(playbackAction('play', true, false), undefined);
  assert.equal(playbackAction('play', false, false), 'toggle');
  assert.equal(playbackAction('pause', true, false), 'toggle');
  assert.equal(playbackAction('next', true, false), undefined);
  assert.equal(playbackAction('next', true, true), 'next');
  assert.equal(playbackAction('previous', false, false), 'previous');
});

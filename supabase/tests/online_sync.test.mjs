import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { PGlite } from '@electric-sql/pglite';

const baseline = new URL('../migrations/202612130001_library_schema.sql', import.meta.url);
const online = new URL('../migrations/202612130002_online_sync.sql', import.meta.url);

test('Cloud sync uses authorized, ordered and repeatable account changes', async (suite) => {
  const db = new PGlite();
  suite.after(() => db.close());

  // Mirror the roles and signed claim helpers used by the Supabase Data API.
  await db.exec(`
    create role anon;
    create role authenticated;
    create role service_role bypassrls;
    alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
    alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
    create schema auth;
    grant usage on schema auth to anon, authenticated, service_role;
    create table auth.users (id uuid primary key);
    create table auth.sessions (id uuid primary key, user_id uuid references auth.users on delete cascade);
    create function auth.jwt() returns jsonb language sql stable as
      $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
    create function auth.uid() returns uuid language sql stable as
      $$ select (auth.jwt() ->> 'sub')::uuid $$;
  `);
  await db.exec(await readFile(baseline, 'utf8'));
  await db.exec(await readFile(online, 'utf8'));
  await db.exec(await readFile(new URL('../migrations/202612150001_listening_history.sql', import.meta.url), 'utf8'));
  await db.exec(await readFile(new URL('../migrations/202612200002_jiosaavn_history.sql', import.meta.url), 'utf8'));

  for (const migration of ['202612200003_remote_playback', '20261222204318_portable_library_sync']) {
    await db.exec(await readFile(new URL('../migrations/' + migration + '.sql', import.meta.url), 'utf8'));
  }

  const owner = randomUUID();
  const otherOwner = randomUUID();
  const windows = { owner, session: randomUUID(), device: randomUUID(), platform: 'windows' };
  const phone = { owner, session: randomUUID(), device: randomUUID(), platform: 'android' };
  const stranger = {
    owner: otherOwner, session: randomUUID(), device: randomUUID(), platform: 'windows',
  };
  const replacement = { ...phone, session: randomUUID(), device: randomUUID() };
  await db.query('insert into auth.users values ($1), ($2)', [owner, otherOwner]);
  for (const device of [windows, phone, stranger, replacement]) {
    await db.query('insert into auth.sessions values ($1, $2)', [device.session, device.owner]);
  }

  async function as(device, callback, role = 'authenticated', anonymous = false) {
    await db.exec('set role ' + role);
    try {
      const claims = device ? {
        sub: device.owner,
        session_id: device.session,
        is_anonymous: anonymous,
      } : {};
      await db.query("select set_config('request.jwt.claims', $1, false)", [JSON.stringify(claims)]);
      return await callback();
    } finally {
      await db.exec('reset role');
    }
  }

  async function select(sql, args) {
    return (await db.query(sql, args)).rows[0].result;
  }

  function register(device, id = device.device, anonymous = false) {
    return as(device, () => select(
      'select public.revolvix_sync_register_device($1, $2, $3) as result',
      [id, device.platform, device.platform],
    ), 'authenticated', anonymous);
  }

  function pull(device, after = 0, limit = 100) {
    return as(device, () => select(
      'select public.revolvix_sync_pull($1, $2, $3) as result',
      [device.device, after, limit],
    ));
  }

  function apply(device, kind, base, data, mutation = randomUUID()) {
    return as(device, () => select(
      'select public.revolvix_sync_apply($1, $2, $3, $4, $5::jsonb) as result',
      [device.device, mutation, kind, base, JSON.stringify(data)],
    ));
  }

  function revoke(device, target) {
    return as(device, () => select(
      'select public.revolvix_sync_revoke_device($1, $2) as result',
      [device.device, target],
    ));
  }

  await suite.test('RPC execution and device binding are scoped to real signed-in sessions', async () => {
    for (const role of ['anon', 'service_role']) {
      await assert.rejects(
        as(null, () => db.query('select public.revolvix_sync_pull($1, 0)', [windows.device]), role),
        { code: '42501' },
      );
    }
    await assert.rejects(pull(windows), { code: '42501', message: 'revolvix_device_unavailable' });
    await assert.rejects(register(windows, windows.device, true), { code: '28000' });
    await assert.rejects(register({ ...windows, session: randomUUID() }), { code: '28000' });
    assert.deepEqual(await register(windows), { device_id: windows.device });
    assert.deepEqual(await register(windows), { device_id: windows.device });
    assert.deepEqual(await register(phone), { device_id: phone.device });
    await assert.rejects(register(phone, windows.device), { code: '42501' });
    await assert.rejects(register(stranger, windows.device), { code: '42501' });
    await register(stranger);
    await assert.rejects(pull({ ...stranger, device: windows.device }), { code: '42501' });
    assert.deepEqual(await pull(windows), { cursor: 0, has_more: false, changes: [] });
  });

  const first = {
    track_key: 'a'.repeat(64), title: 'First song', artist: 'REVOLVIX', album: '',
    duration_ms: 78000, liked: true,
  };
  const second = { ...first, track_key: 'b'.repeat(64), title: 'Second song' };
  let firstRevision;
  let secondRevision;
  let resumeRevision;

  await suite.test('favorites are shared, private, idempotent and protected from stale writes', async () => {
    const mutation = randomUUID();
    const applied = await apply(windows, 'favorite', 0, first, mutation);
    assert.equal(applied.status, 'applied');
    firstRevision = applied.revision;
    assert.deepEqual(await apply(windows, 'favorite', 0, first, mutation), applied);
    await assert.rejects(apply(windows, 'favorite', 0, { ...first, liked: false }, mutation),
      { code: '22023', message: 'revolvix_mutation_id_reused' });
    await assert.rejects(apply(phone, 'favorite', 0, first, mutation), { code: '22023' });
    const conflict = randomUUID();
    assert.deepEqual(await apply(phone, 'favorite', 0, { ...first, liked: false }, conflict), {
      status: 'conflict',
    });
    const mobilePage = await pull(phone);
    assert.equal(mobilePage.changes[0].data.liked, true);
    assert.equal(mobilePage.changes[0].revision, firstRevision);
    assert.equal((await pull(stranger)).changes.length, 0);
    assert.deepEqual(await as(stranger, async () => (await db.query(
      'select source_key from public.revolvix_library_items',
    )).rows), []);

    const unlike = await apply(phone, 'favorite', firstRevision, { ...first, liked: false });
    assert.equal(unlike.status, 'applied');
    assert.deepEqual(await apply(phone, 'favorite', 0, { ...first, liked: false }, conflict), {
      status: 'conflict',
    });
    firstRevision = unlike.revision;
    secondRevision = (await apply(windows, 'favorite', 0, second)).revision;
    const ownerPage = await pull(windows, 0, 1);
    assert.deepEqual(ownerPage.changes.map((item) => item.revision), [firstRevision]);
    assert.equal(ownerPage.changes[0].data.liked, false);
    assert.equal(ownerPage.has_more, true);
    const next = await pull(windows, ownerPage.cursor, 1);
    assert.deepEqual(next.changes.map((item) => item.revision), [secondRevision]);
    assert.equal(next.has_more, false);
  });

  await suite.test('resume snapshots keep the creating device and replace only the latest marker', async () => {
    const { liked, ...track } = first;
    const position = { ...track, position_ms: 5000 };
    const initial = await apply(windows, 'resume', 0, position);
    const fromPhone = await pull(phone, secondRevision);
    assert.equal(fromPhone.changes[0].data.device_id, windows.device);
    assert.equal(fromPhone.changes[0].data.position_ms, 5000);
    assert.ok(!Number.isNaN(Date.parse(fromPhone.changes[0].data.updated_at)));
    const next = await apply(phone, 'resume', initial.revision, { ...position, position_ms: 7500 });
    resumeRevision = next.revision;
    assert.deepEqual(await apply(windows, 'resume', initial.revision, position), { status: 'conflict' });
    const deltas = await pull(windows, secondRevision);
    assert.deepEqual(deltas.changes.map((item) => item.revision), [resumeRevision]);
    assert.equal(deltas.changes[0].data.device_id, phone.device);
    assert.equal(deltas.changes[0].data.position_ms, 7500);
  });

  await suite.test('malformed input and direct writes are denied without changing the cursor', async () => {
    await assert.rejects(apply(windows, 'favorite', firstRevision, { ...first, media_uri: 'file:///song' }),
      { code: '22023' });
    await assert.rejects(apply(windows, 'favorite', firstRevision, { ...first, duration_ms: 2147483648 }),
      { code: '22023' });
    await assert.rejects(apply(windows, 'favorite', firstRevision, { ...first, liked: 'true' }),
      { code: '22023' });
    await assert.rejects(pull(windows, 0, 101), { code: '22023' });
    await assert.rejects(as(windows, () => db.exec('delete from public.revolvix_favorites')),
      { code: '42501' });
    await assert.rejects(as(windows, () => db.exec('select * from revolvix_private.sync_changes')),
      { code: '42501' });
    await assert.rejects(as(windows, () => db.exec('select * from revolvix_private.mutation_receipts')),
      { code: '42501' });
    assert.deepEqual(await pull(windows, resumeRevision), { cursor: resumeRevision, has_more: false, changes: [] });
  });

  await suite.test('a new login retrieves history in order with the latest position per track', async () => {
    const { liked, ...track } = first;
    const remote = { ...track, track_key: 'youtube:fixture123', position_ms: 12345 };
    const added = await apply(phone, 'resume', resumeRevision, remote);
    const again = await apply(windows, 'resume', added.revision, { ...track, position_ms: 23456 });
    resumeRevision = again.revision;
    const rows = (await pull(phone)).changes.filter(change => change.kind === 'resume');
    assert.deepEqual(rows.map(row => [row.data.track_key, row.data.position_ms]),
      [[remote.track_key, 12345], [track.track_key, 23456]]);
    assert.equal((await pull(stranger)).changes.some(row => row.kind === 'resume'), false);
  });

  await suite.test('JioSaavn history is available to the other signed-in device', async () => {
    const { liked, ...track } = first;
    const remote = { ...track, track_key: 'jiosaavn:fixture123', position_ms: 34567 };
    const added = await apply(phone, 'resume', resumeRevision, remote);
    resumeRevision = added.revision;
    const rows = (await pull(windows)).changes.filter(change => change.kind === 'resume');
    assert.equal(rows.some(row => row.data.track_key === remote.track_key && row.data.position_ms === 34567), true);
    assert.equal((await pull(stranger)).changes.some(row => row.data.track_key === remote.track_key), false);
  });

  await suite.test('web and native share account documents and control the correct player', async () => {
    const browser = {owner, platform: 'web', device: randomUUID(), session: randomUUID()};
    await db.query('insert into auth.sessions values ($1, $2)', [browser.session, owner]);
    await register(browser);
    const put = (device, kind, data, rev=0, id=randomUUID()) => as(device, () => select(
      'select public.revolvix_sync_apply_v2($1,$2,$3,$4,$5) as result',
      [device.device,id,kind,rev,data]));
    const read = (device, after=0, limit=100) => as(device, () => select(
      'select public.revolvix_sync_pull_v2($1,$2,$3) as result',[device.device,after,limit]));
    const query = {key: 'search:' + randomUUID(), value: {term: 'Rock', at: 111}};
    const id = randomUUID();
    const added = await put(browser,'document',query,0,id);
    assert.equal(added.status,'applied');
    assert.deepEqual(await put(browser,'document',query,0,id),added);
    assert.equal((await put(phone,'document',query)).status,'conflict');
    const track = {track_key:'jiosaavn:fixture', title:'Track', artist:'Singer', album:'Album', duration_ms:3500};
    await put(windows,'favorite',{...track,liked:true});
    for (const [key,value] of [['listen:'+randomUUID(),{...track,at:123}],['playlist:mix',{name:'Mix',tracks:[track]}],
      ['queue',{tracks:[track],index:0}],['pref:blur-lyrics','off'],['lyrics:jiosaavn:fixture','Timed line']]) {
      await put(phone,'document',{key,value});
    }
    assert.equal((await read(browser,added.revision,2)).has_more,true);
    assert.equal((await read(windows,added.revision)).changes.length,6);
    assert.equal((await read(stranger,added.revision)).changes.length,0);
    assert.equal((await read(phone)).changes.some(c=>c.data.value?.term==='Rock'),true);
    await put(windows,'document',{key:query.key,value:null},added.revision);
    assert.equal((await read(browser)).changes.find(c=>c.data.key===query.key).data.value,null);
    await assert.rejects(put(browser,'document',{key:'queue',value:{tracks:[{...track,audioUrl:'file:///song'}]}}),{code:'22023'});
    await assert.rejects(as(browser,()=>db.exec('select * from revolvix_private.portable_changes')),{code:'42501'});
    const player=(d,action,data)=>as(d,()=>select('select public.revolvix_player($1,$2,$3) as result',[d.device,action,data]));
    const now={instance:randomUUID(),title:'Track',artist:'Singer',playing:true,next:true};
    await player(browser,'publish',now);
    assert.equal((await player(phone,'list',{})).devices[0].platform,'web');
    const command={target:browser.device,instance:now.instance,command:'pause'};
    assert.equal((await player(stranger,'send',command)).accepted,false);
    assert.equal((await player(windows,'send',command)).accepted,true);
    assert.equal((await player(browser,'publish',now)).command,'pause');
    assert.equal((await player(browser,'publish',now)).command,null);
    await revoke(windows,browser.device);
    await assert.rejects(read(browser),{code:'42501'});
  });

  await suite.test('revocation clears active leases and disables the bound session', async () => {
    await db.query(`
      insert into public.revolvix_playback_states
        (id, status, active_device_id, lease_generation, lease_expires_at, revision)
      values ($1, 'paused', $2, 1, now() + interval '5 minutes', $3)
    `, [owner, phone.device, resumeRevision]);
    await assert.rejects(revoke(windows, windows.device), { code: '22023' });
    await assert.rejects(revoke(windows, stranger.device), { code: '42501' });
    assert.deepEqual(await revoke(windows, phone.device), { device_id: phone.device });
    assert.deepEqual(await revoke(windows, phone.device), { device_id: phone.device });
    assert.deepEqual((await db.query(`
      select active_device_id, lease_expires_at, lease_generation from public.revolvix_playback_states
      where id = $1
    `, [owner])).rows[0], { active_device_id: null, lease_expires_at: null, lease_generation: 2 });
    await assert.rejects(pull(phone), { code: '42501' });
    await assert.rejects(apply(phone, 'favorite', firstRevision, first), { code: '42501' });
    await assert.rejects(register(phone, windows.device), { code: '42501' });
    await assert.rejects(register(phone, randomUUID()), { code: '42501' });
    await assert.rejects(register(replacement, phone.device), { code: '42501' });
    await register(replacement);
    assert.equal((await pull(replacement)).changes.length, 5);
    await db.query('delete from auth.sessions where id = $1', [replacement.session]);
    await assert.rejects(pull(replacement), { code: '28000' });
  });

  await suite.test('account deletion clears the private projection and device bindings', async () => {
    await as(windows, () => db.exec('select public.revolvix_delete_my_account()'));
    for (const table of ['sync_changes', 'sync_device_sessions', 'mutation_receipts', 'listening_history']) {
      const deleted = await db.query(`select 1 from revolvix_private.${table} where owner_id = $1`, [owner]);
      assert.equal(deleted.rows.length, 0);
    }
  });
});

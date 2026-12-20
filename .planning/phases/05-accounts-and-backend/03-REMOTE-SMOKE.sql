-- Hosted database smoke test. Fixture users/sessions and all sync writes roll back.
-- This tests the deployed RPCs under authenticated roles, not email delivery or phone UI.
begin;
do $test$
declare
  owner uuid := gen_random_uuid();
  outsider uuid := gen_random_uuid();
  phone_session uuid := gen_random_uuid();
  windows_session uuid := gen_random_uuid();
  outsider_session uuid := gen_random_uuid();
  phone uuid := gen_random_uuid();
  windows uuid := gen_random_uuid();
  stranger uuid := gen_random_uuid();
  instance_ uuid:=gen_random_uuid();
  data_ jsonb;
  result jsonb;
  rows jsonb;
begin
  insert into auth.users(id) values (owner), (outsider);
  insert into auth.sessions(id,user_id) values
    (phone_session,owner),(windows_session,owner),(outsider_session,outsider);
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',phone_session,'role','authenticated')::text,true);
  perform public.revolvix_sync_register_device(phone,'REVOLVIX fixture Android','android');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',windows_session,'role','authenticated')::text,true);
  perform public.revolvix_sync_register_device(windows,'REVOLVIX fixture Windows','windows');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',phone_session,'role','authenticated')::text,true);
  data_:=jsonb_build_object('instance',instance_,'title','Demo','artist','Test','playing',true,'next',true);
  perform public.revolvix_player(phone,'publish',data_);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',windows_session,'role','authenticated')::text,true);
  rows:=public.revolvix_player(windows,'list','{}')->'devices';
  if rows->0->>'id' is distinct from phone::text then raise exception 'Missing phone'; end if;
  result:=public.revolvix_player(windows,'send',jsonb_build_object('instance',instance_,'target',phone,'command','pause'));
  if result->>'accepted' is distinct from 'true' then raise exception 'Pause failed'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',phone_session,'role','authenticated')::text,true);
  if public.revolvix_player(phone,'publish',data_)->>'command' is distinct from 'pause' then raise exception 'No command'; end if;
  if public.revolvix_player(phone,'publish',data_)->>'command' is not null then raise exception 'Repeated command'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'session_id',outsider_session,'role','authenticated')::text,true);
  perform public.revolvix_sync_register_device(stranger,'Test','android');
  if public.revolvix_player(stranger,'list','{}')->'devices' <> '[]'::jsonb then raise exception 'Device leak'; end if;
  result:=public.revolvix_player(stranger,'send',jsonb_build_object('instance',instance_,'target',phone,'command','play'));
  if result->>'accepted' is distinct from 'false' then raise exception 'Account isolation failed'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',windows_session,'role','authenticated')::text,true);
  result:=public.revolvix_player(windows,'send',jsonb_build_object('instance',gen_random_uuid(),'target',phone,'command','next'));
  if result->>'accepted' is distinct from 'false' then raise exception 'Stale track accepted'; end if;
  perform public.revolvix_player(windows,'send',jsonb_build_object('instance',instance_,'target',phone,'command','play'));
  execute 'reset role';
  update revolvix_private.player_status set sent_at=now()-interval '1 minute' where device_id=phone;
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',phone_session,'role','authenticated')::text,true);
  if public.revolvix_player(phone,'publish',data_)->>'command' is not null then raise exception 'Expired command delivered'; end if;
  perform public.revolvix_sync_revoke_device(phone,windows);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',windows_session,'role','authenticated')::text,true);
  begin
    perform public.revolvix_player(windows,'list','{}');
    raise exception 'Revoked device allowed';
  exception when insufficient_privilege then null;
  end;
  execute 'reset role';
end;
$test$;
select 'Remote control smoke passed' as result;
rollback;

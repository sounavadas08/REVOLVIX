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
  revision bigint;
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
  result := public.revolvix_sync_apply(phone,gen_random_uuid(),'resume',0,
    jsonb_build_object('track_key','jiosaavn:revolvixFixture','title','Fixture song','artist','REVOLVIX QA','album','','duration_ms',180000,'position_ms',23456));
  if result->>'status' <> 'applied' then raise exception 'JioSaavn checkpoint rejected'; end if;
  revision := (result->>'revision')::bigint;
  result := public.revolvix_sync_apply(phone,gen_random_uuid(),'resume',revision,
    jsonb_build_object('track_key','youtube:revolvixFixture','title','Second fixture','artist','REVOLVIX QA','album','','duration_ms',200000,'position_ms',45678));
  if result->>'status' <> 'applied' then raise exception 'Second checkpoint rejected'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'session_id',windows_session,'role','authenticated')::text,true);
  rows := public.revolvix_sync_pull(windows,0,100)->'changes';
  if not exists(select 1 from jsonb_array_elements(rows) as row where row->'data'->>'track_key'='jiosaavn:revolvixFixture' and (row->'data'->>'position_ms')::int=23456) then
    raise exception 'Windows did not retrieve archived Android JioSaavn history';
  end if;
  if not exists(select 1 from jsonb_array_elements(rows) as row where row->'data'->>'track_key'='youtube:revolvixFixture' and (row->'data'->>'position_ms')::int=45678) then
    raise exception 'Windows did not retrieve current Android checkpoint';
  end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'session_id',outsider_session,'role','authenticated')::text,true);
  perform public.revolvix_sync_register_device(stranger,'REVOLVIX fixture outsider','windows');
  rows := public.revolvix_sync_pull(stranger,0,100)->'changes';
  if jsonb_array_length(rows) <> 0 then raise exception 'History crossed account boundaries'; end if;
  begin
    perform public.revolvix_sync_pull(windows,0,100);
    raise exception 'Foreign device access was incorrectly allowed';
  exception when insufficient_privilege then null;
  end;
  execute 'reset role';
end;
$test$;
rollback;

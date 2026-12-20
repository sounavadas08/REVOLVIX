-- Store a single current track per registered device. Only a verified session
-- can publish its own state or control another live device on the same account.
create table revolvix_private.player_status (
  owner_id uuid not null,
  device_id uuid not null,
  instance uuid not null,
  title text not null,
  artist text not null,
  playing boolean not null,
  has_next boolean not null,
  seen_at timestamptz not null default now(),
  sender uuid,
  command text check (command in ('play','pause','previous','next')),
  sent_at timestamptz,
  primary key (owner_id,device_id),
  foreign key (owner_id,device_id) references public.revolvix_devices(owner_id,id) on delete cascade
);
alter table revolvix_private.player_status enable row level security;
revoke all on revolvix_private.player_status from public,anon,authenticated;

create function public.revolvix_player(p_device_id uuid, p_action text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  uid_ uuid := auth.uid();
  sid uuid := revolvix_private.sync_session(uid_);
  action_ text;
  devices_ jsonb;
begin
  perform revolvix_private.sync_lock(uid_);
  perform revolvix_private.sync_require_device(uid_,sid,p_device_id);
  if p_action = 'publish' then
    select s.command into action_
    from revolvix_private.player_status s
    join public.revolvix_devices d on d.owner_id=s.owner_id and d.id=s.sender and d.available
    where s.owner_id=uid_ and s.device_id=p_device_id
      and s.instance=(p_data->>'instance')::uuid
      and s.sent_at > now()-interval '10 seconds';
    insert into revolvix_private.player_status(owner_id,device_id,instance,title,artist,playing,has_next)
    values(uid_,p_device_id,(p_data->>'instance')::uuid,left(p_data->>'title',512),
      left(p_data->>'artist',512),(p_data->>'playing')::boolean,(p_data->>'next')::boolean)
    on conflict(owner_id,device_id) do update set
      instance=excluded.instance,title=excluded.title,artist=excluded.artist,
      playing=excluded.playing,has_next=excluded.has_next,seen_at=now(),
      sender=null, command=null, sent_at=null;
    return jsonb_build_object('command',action_);
  elsif p_action='send' then
    update revolvix_private.player_status s set sender=p_device_id,
      command=p_data->>'command',sent_at=now()
    where s.owner_id=uid_ and s.device_id=(p_data->>'target')::uuid and s.device_id<>p_device_id
      and s.instance=(p_data->>'instance')::uuid and s.seen_at>now()-interval '15 seconds'
      and (s.command is null or s.sent_at <= now()-interval '10 seconds')
      and p_data->>'command' in ('play','pause','next','previous')
      and exists(select 1 from public.revolvix_devices d
                 where d.id=s.device_id and d.owner_id=uid_ and d.available);
    return jsonb_build_object('accepted',found);
  elsif p_action='list' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'id',d.id,'label',d.label,'platform',d.platform,'instance',s.instance,
      'title',s.title,'artist',s.artist,'playing',s.playing,'next',s.has_next,
      'pending',coalesce(s.sent_at>now()-interval '10 seconds',false))
      order by s.playing desc,s.seen_at desc),'[]'::jsonb) into devices_
    from revolvix_private.player_status s join public.revolvix_devices d
      on d.owner_id=s.owner_id and d.id=s.device_id and d.available
    where s.owner_id=uid_ and s.device_id<>p_device_id and s.seen_at>now()-interval '15 seconds';
    return jsonb_build_object('devices',devices_);
  else
    raise exception 'Invalid playback action' using errcode='22023';
  end if;
end;
$$;
revoke all on function public.revolvix_player(uuid,text,jsonb) from public,anon,service_role;
grant execute on function public.revolvix_player(uuid,text,jsonb) to authenticated;

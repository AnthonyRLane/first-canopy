-- Run once against a dedicated Supabase project. No private seed content belongs here.
begin;
create table public.partner_profiles (
 id uuid primary key references auth.users(id) on delete restrict,
 slot text not null unique check(slot in ('anthony','joseph')),
 display_name text not null check(length(display_name) between 1 and 80)
);
create function public.partner_is_owner() returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.partner_profiles where id=auth.uid())$$;
create table public.partner_topics (
 id uuid primary key default gen_random_uuid(), title text not null check(length(trim(title)) between 1 and 160),
 category text not null default 'Planning', description text not null check(length(description)<=8000),
 status text not null default 'open' check(status in ('open','progress','waiting','completed')),
 turn text not null default 'both' check(turn in ('both','anthony','joseph')),
 next_action text not null default '' check(length(next_action)<=300), options jsonb not null default '[]', price_note text not null default '',
 created_by uuid not null references public.partner_profiles(id), completed_by uuid references public.partner_profiles(id),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), version integer not null default 1,
 check((status='completed')=(completed_by is not null))
);
create table public.partner_events (
 id bigint generated always as identity primary key,topic_id uuid not null references public.partner_topics(id),
 actor_id uuid not null references public.partner_profiles(id),kind text not null check(kind in ('create','update','comment','import')),
 body jsonb not null default '{}',created_at timestamptz not null default now(),request_id uuid,
 unique(actor_id,request_id)
);
create index partner_event_topic_time on public.partner_events(topic_id,created_at,id);
alter table public.partner_profiles enable row level security;
alter table public.partner_topics enable row level security;
alter table public.partner_events enable row level security;
revoke all on public.partner_profiles,public.partner_topics,public.partner_events from anon,authenticated;
grant select on public.partner_profiles,public.partner_topics,public.partner_events to authenticated;
create policy owner_read_profiles on public.partner_profiles for select to authenticated using (public.partner_is_owner());
create policy owner_read_topics on public.partner_topics for select to authenticated using (public.partner_is_owner());
create policy owner_read_events on public.partner_events for select to authenticated using (public.partner_is_owner());

create function public.partner_create_topic(p_title text,p_description text,p_turn text,p_next text,p_status text default 'open') returns jsonb
language plpgsql security definer set search_path='' as $$
declare t public.partner_topics;
begin
 if not public.partner_is_owner() then raise insufficient_privilege; end if;
 if p_status not in ('open','progress','waiting','completed') or p_turn not in ('both','anthony','joseph') then raise exception 'Invalid status or next owner'; end if;
 insert into public.partner_topics(title,description,turn,next_action,status,created_by,completed_by)
 values(trim(p_title),p_description,p_turn,p_next,p_status,auth.uid(),case when p_status='completed' then auth.uid() end) returning * into t;
 insert into public.partner_events(topic_id,actor_id,kind,body) values(t.id,auth.uid(),'create',jsonb_build_object('status',t.status,'turn',t.turn));
 return jsonb_build_object('id',t.id);
end $$;

create function public.partner_update_topic(p_topic uuid,p_status text,p_turn text,p_next text,p_version integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare t public.partner_topics; done_by uuid;
begin
 if not public.partner_is_owner() then raise insufficient_privilege; end if;
 select * into t from public.partner_topics where id=p_topic for update;
 if not found then raise exception 'Topic not found'; end if;
 if t.version<>p_version then raise exception 'Topic changed on another device'; end if;
 if p_status not in ('open','progress','waiting','completed') or p_turn not in ('both','anthony','joseph') then raise exception 'Invalid status or next owner'; end if;
 done_by=case when p_status='completed' then case when t.status='completed' then t.completed_by else auth.uid() end end;
 update public.partner_topics set status=p_status,turn=p_turn,next_action=p_next,completed_by=done_by,version=version+1,updated_at=now() where id=p_topic;
 insert into public.partner_events(topic_id,actor_id,kind,body) values(p_topic,auth.uid(),'update',jsonb_build_object('status',p_status,'turn',p_turn,'next_action',p_next,'previous_status',t.status,'previous_turn',t.turn));
 return jsonb_build_object('id',p_topic);
end $$;

create function public.partner_add_comment(p_topic uuid,p_text text,p_files jsonb,p_turn text,p_request uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare item jsonb; obj storage.objects; t public.partner_topics; existing bigint;
begin
 if not public.partner_is_owner() then raise insufficient_privilege; end if;
 if p_request is null then raise exception 'A request id is required'; end if;
 -- Serialize retries for the same author/request before the uniqueness check.
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request::text,0));
 select id into existing from public.partner_events where actor_id=auth.uid() and request_id=p_request;
 if existing is not null then return jsonb_build_object('id',existing); end if;
 select * into t from public.partner_topics where id=p_topic for update;
 if not found then raise exception 'Topic not found'; end if;
 if p_text is null or length(p_text)>5000 or p_files is null or jsonb_typeof(p_files)<>'array' or jsonb_array_length(p_files)>3 then raise exception 'Invalid comment'; end if;
 if trim(p_text)='' and jsonb_array_length(p_files)=0 then raise exception 'Write a message or attach a file'; end if;
 if p_turn is null or p_turn not in ('keep','both','anthony','joseph') then raise exception 'Invalid next owner'; end if;
 for item in select * from jsonb_array_elements(p_files) loop
  if jsonb_typeof(item)<>'object' or length(coalesce(item->>'name','')) not between 1 and 180 or item->>'path' not like auth.uid()::text||'/'||p_topic::text||'/%' then raise exception 'Invalid attachment'; end if;
  select * into obj from storage.objects where bucket_id='partner-files' and name=item->>'path';
  if not found or (item->>'size')::bigint not between 1 and 5242880 or (obj.metadata->>'size')::bigint is distinct from (item->>'size')::bigint or (obj.metadata->>'mimetype') is distinct from (item->>'type') then raise exception 'Attachment was not uploaded correctly'; end if;
 end loop;
 insert into public.partner_events(topic_id,actor_id,kind,body,request_id) values(p_topic,auth.uid(),'comment',jsonb_build_object('text',p_text,'files',p_files),p_request) returning id into existing;
 update public.partner_topics set updated_at=now(),version=version+1,turn=case when p_turn='keep' then turn else p_turn end where id=p_topic;
 if p_turn<>'keep' and p_turn<>t.turn then insert into public.partner_events(topic_id,actor_id,kind,body) values(p_topic,auth.uid(),'update',jsonb_build_object('turn',p_turn,'previous_turn',t.turn)); end if;
 return jsonb_build_object('id',existing);
end $$;
revoke all on function public.partner_is_owner() from public;
grant execute on function public.partner_is_owner() to authenticated;
revoke all on function public.partner_create_topic(text,text,text,text,text),public.partner_update_topic(uuid,text,text,text,integer),public.partner_add_comment(uuid,text,jsonb,text,uuid) from public;
grant execute on function public.partner_create_topic(text,text,text,text,text),public.partner_update_topic(uuid,text,text,text,integer),public.partner_add_comment(uuid,text,jsonb,text,uuid) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('partner-files','partner-files',false,5242880,array['image/jpeg','image/png','image/webp','image/heic','application/pdf','text/plain','text/csv','application/vnd.openxmlformats-officedocument.wordprocessingml.document']);
create policy partner_private_file_read on storage.objects for select to authenticated using(bucket_id='partner-files' and public.partner_is_owner());
create policy partner_private_file_insert on storage.objects for insert to authenticated with check(
 bucket_id='partner-files' and public.partner_is_owner() and (storage.foldername(name))[1]=auth.uid()::text and
 exists(select 1 from public.partner_topics where id::text=(storage.foldername(name))[2])
);
-- No authenticated update/delete policy for records or files: audit history is append-only.
commit;

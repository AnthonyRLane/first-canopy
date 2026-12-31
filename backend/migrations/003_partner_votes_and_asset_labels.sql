begin;
alter table public.partner_topics add column decision_options jsonb not null default '[]',add column stage_label text not null default '' check(length(stage_label)<=100);
create table public.partner_votes(
 topic_id uuid not null references public.partner_topics(id),
 actor_id uuid not null references public.partner_profiles(id),
 choice_key text not null,choice_label text not null,
 updated_at timestamptz not null default now(),
 primary key(topic_id,actor_id)
);
alter table public.partner_votes enable row level security;
revoke all on public.partner_votes from public,anon,authenticated;
grant select on public.partner_votes to authenticated;
create policy partner_read_votes on public.partner_votes for select to authenticated using(public.partner_is_owner());
create function public.partner_cast_vote(p_topic uuid,p_choice text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare t public.partner_topics; label text; next_owner text; voted integer;
begin
 if not public.partner_is_owner() then raise insufficient_privilege; end if;
 select * into t from public.partner_topics where id=p_topic for update;
 if not found then raise exception 'Topic not found'; end if;
 if t.status='completed' then raise exception 'Reopen this item before voting'; end if;
 if p_choice is not null then
  select item->>'label' into label from jsonb_array_elements(t.decision_options) item where item->>'key'=p_choice;
  if label is null then raise exception 'Choose a listed option'; end if;
  insert into public.partner_votes(topic_id,actor_id,choice_key,choice_label) values(p_topic,auth.uid(),p_choice,label)
  on conflict(topic_id,actor_id) do update set choice_key=excluded.choice_key,choice_label=excluded.choice_label,updated_at=now();
 else delete from public.partner_votes where topic_id=p_topic and actor_id=auth.uid(); end if;
 select count(*) into voted from public.partner_votes where topic_id=p_topic;
 if voted=1 then select p.slot into next_owner from public.partner_profiles p where not exists(select 1 from public.partner_votes v where v.topic_id=p_topic and v.actor_id=p.id) limit 1;
 else next_owner='both'; end if;
 update public.partner_topics set turn=coalesce(next_owner,'both'),updated_at=now(),version=version+1 where id=p_topic;
 insert into public.partner_events(topic_id,actor_id,kind,body) values(p_topic,auth.uid(),'update',jsonb_build_object('action','vote','choice_key',p_choice,'choice_label',label,'turn',coalesce(next_owner,'both')));
 return jsonb_build_object('saved',true);
end $$;
revoke all on function public.partner_cast_vote(uuid,text) from public,anon,authenticated;
grant execute on function public.partner_cast_vote(uuid,text) to authenticated;
create function public.partner_create_decision_topic(p_title text,p_description text,p_turn text,p_next text,p_choices jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; item jsonb; seen integer;
begin
 if not public.partner_is_owner() then raise insufficient_privilege; end if;
 if p_choices is null or jsonb_typeof(p_choices)<>'array' or jsonb_array_length(p_choices) not between 2 and 12 then raise exception 'Add between 2 and 12 choices'; end if;
 for item in select * from jsonb_array_elements(p_choices) loop
  if length(trim(coalesce(item->>'label',''))) not between 1 and 120 or length(coalesce(item->>'key','')) not between 1 and 80 then raise exception 'Invalid choice'; end if;
 end loop;
 select count(distinct item->>'key') into seen from jsonb_array_elements(p_choices) item;
 if seen<>jsonb_array_length(p_choices) then raise exception 'Choices must have unique keys'; end if;
 result=public.partner_create_topic(p_title,p_description,p_turn,p_next,'open');
 update public.partner_topics set decision_options=p_choices where id=(result->>'id')::uuid;
 return result;
end $$;
revoke all on function public.partner_create_decision_topic(text,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.partner_create_decision_topic(text,text,text,text,jsonb) to authenticated;
commit;

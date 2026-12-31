begin;
create or replace function public.partner_create_decision_topic(p_title text,p_description text,p_turn text,p_next text,p_choices jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; item jsonb; seen integer;
begin
 if not public.partner_is_owner() then raise insufficient_privilege; end if;
 if p_choices is null or jsonb_typeof(p_choices)<>'array' or jsonb_array_length(p_choices) not between 2 and 12 then raise exception 'Add between 2 and 12 choices'; end if;
 for item in select * from jsonb_array_elements(p_choices) loop
  if length(trim(coalesce(item->>'label',''))) not between 1 and 120 or length(coalesce(item->>'key','')) not between 1 and 80 then raise exception 'Invalid choice'; end if;
 end loop;
 select count(distinct choice.value->>'key') into seen from jsonb_array_elements(p_choices) as choice(value);
 if seen<>jsonb_array_length(p_choices) then raise exception 'Choices must have unique keys'; end if;
 result=public.partner_create_topic(p_title,p_description,p_turn,p_next,'open');
 update public.partner_topics set decision_options=p_choices where id=(result->>'id')::uuid;
 return result;
end $$;
commit;

-- Life Wheel: initial schema.
-- Every row belongs to one user. Row level security limits each user to their own rows,
-- and triggers stop a row from pointing at another user's rows.

-- ---------------------------------------------------------------- areas
-- A tree of life areas. parent_id = null is a top-level area.
-- Removing an area archives it (and its subtree) so past check-ins keep their history.
create table public.areas (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid not null default auth.uid() references auth.users(id) on delete cascade,
  parent_id          uuid references public.areas(id) on delete cascade,
  name               text not null check (char_length(btrim(name)) between 1 and 60),
  sort_order         integer not null default 0,
  default_importance smallint not null default 3 check (default_importance between 0 and 5),
  archived_at        timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  check (parent_id is distinct from id)
);
create index areas_user_idx   on public.areas (user_id);
create index areas_parent_idx on public.areas (parent_id);

-- ---------------------------------------------------------------- check-ins
create table public.check_ins (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  check_date  date not null,
  reflection  text not null default '' check (char_length(reflection) <= 5000),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index check_ins_user_date_idx on public.check_ins (user_id, check_date, created_at);

-- One row per area rated in a check-in.
-- score: 0-10, only for areas with no sub-areas at the time (null otherwise).
-- importance: 0-5, rated for every area. 0 = does not count right now.
create table public.check_in_items (
  check_in_id uuid not null references public.check_ins(id) on delete cascade,
  area_id     uuid not null references public.areas(id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  score       smallint check (score between 0 and 10),
  importance  smallint not null check (importance between 0 and 5),
  note        text check (char_length(note) <= 1000),
  primary key (check_in_id, area_id)
);
create index check_in_items_area_idx on public.check_in_items (area_id);

-- ---------------------------------------------------------------- integrity triggers
create function public.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

create trigger areas_touch     before update on public.areas     for each row execute function public.touch_updated_at();
create trigger check_ins_touch before update on public.check_ins for each row execute function public.touch_updated_at();

-- A parent must belong to the same user and must not create a cycle.
create function public.areas_check_parent() returns trigger
language plpgsql set search_path = '' as $$
declare
  v_owner uuid;
  v_cur   uuid := new.parent_id;
  v_depth int  := 0;
begin
  if new.parent_id is null then return new; end if;
  select user_id into v_owner from public.areas where id = new.parent_id;
  if v_owner is null or v_owner <> new.user_id then
    raise exception 'parent area not found';
  end if;
  while v_cur is not null loop
    if v_cur = new.id then raise exception 'an area cannot be inside itself'; end if;
    v_depth := v_depth + 1;
    if v_depth > 40 then raise exception 'areas are nested too deeply'; end if;
    select parent_id into v_cur from public.areas where id = v_cur;
  end loop;
  return new;
end $$;

create trigger areas_parent_check before insert or update of parent_id, user_id on public.areas
  for each row execute function public.areas_check_parent();

-- An item's check-in and area must belong to the item's user.
create function public.items_check_owner() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from public.check_ins c where c.id = new.check_in_id and c.user_id = new.user_id)
     or not exists (select 1 from public.areas a where a.id = new.area_id and a.user_id = new.user_id) then
    raise exception 'check-in or area not found';
  end if;
  return new;
end $$;

create trigger items_owner_check before insert or update on public.check_in_items
  for each row execute function public.items_check_owner();

-- ---------------------------------------------------------------- row level security
alter table public.areas          enable row level security;
alter table public.check_ins      enable row level security;
alter table public.check_in_items enable row level security;

create policy "own areas" on public.areas for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "own check-ins" on public.check_ins for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "own check-in items" on public.check_in_items for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- ---------------------------------------------------------------- functions the apps call
-- Create or replace a whole check-in in one transaction.
-- p_items: [{"area_id": uuid, "score": 0-10 | null, "importance": 0-5, "note": text | null}, ...]
create function public.save_check_in(p_id uuid, p_date date, p_reflection text, p_items jsonb)
returns uuid
language plpgsql security invoker set search_path = '' as $$
declare v_id uuid;
begin
  if p_id is null then
    insert into public.check_ins (check_date, reflection)
    values (p_date, coalesce(p_reflection, ''))
    returning id into v_id;
  else
    update public.check_ins
       set check_date = p_date, reflection = coalesce(p_reflection, '')
     where id = p_id
    returning id into v_id;
    if v_id is null then raise exception 'check-in not found'; end if;
    delete from public.check_in_items where check_in_id = v_id;
  end if;

  insert into public.check_in_items (check_in_id, area_id, score, importance, note)
  select v_id,
         (e->>'area_id')::uuid,
         (e->>'score')::smallint,
         (e->>'importance')::smallint,
         nullif(btrim(e->>'note'), '')
    from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) as e;

  return v_id;
end $$;

-- Archive (p_archived = true) or restore an area together with everything under it.
create function public.set_area_archived(p_id uuid, p_archived boolean)
returns void
language sql security invoker set search_path = '' as $$
  with recursive tree as (
    select id from public.areas where id = p_id
    union all
    select a.id from public.areas a join tree t on a.parent_id = t.id
  )
  update public.areas
     set archived_at = case when p_archived then now() else null end
   where id in (select id from tree);
$$;

-- Permanently delete the signed-in user and all their data (required by the App Store).
create function public.delete_my_account()
returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  delete from auth.users where id = auth.uid();
end $$;

revoke all on function public.save_check_in(uuid, date, text, jsonb) from public, anon;
revoke all on function public.set_area_archived(uuid, boolean)     from public, anon;
revoke all on function public.delete_my_account()                  from public, anon;
grant execute on function public.save_check_in(uuid, date, text, jsonb) to authenticated;
grant execute on function public.set_area_archived(uuid, boolean)     to authenticated;
grant execute on function public.delete_my_account()                  to authenticated;

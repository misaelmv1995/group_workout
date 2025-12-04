-- Enable UUID extension
create extension if not exists "uuid-ossp";

-- Enums
do $$ begin
    create type payment_period_type as enum ('weekly', 'monthly', 'quarterly', 'custom');
exception
    when duplicate_object then null;
end $$;

do $$ begin
    create type user_role as enum ('owner', 'admin', 'member');
exception
    when duplicate_object then null;
end $$;

-- Profiles (synced with auth.users)
create table if not exists public.profiles (
  id uuid references auth.users not null primary key,
  email text,
  full_name text,
  avatar_url text,
  created_at timestamptz default now()
);

-- Groups
create table if not exists public.groups (
  id uuid default uuid_generate_v4() primary key,
  name text not null,
  description text,
  image_url text,
  created_by uuid references public.profiles(id) not null,
  workouts_per_week int default 3,
  fine_amount decimal(10, 2) default 5.00,
  payment_period payment_period_type default 'weekly',
  week_start_day text default 'Monday',
  invite_code text unique default substring(md5(random()::text) from 0 for 8),
  created_at timestamptz default now()
);

-- Group Members
create table if not exists public.group_members (
  id uuid default uuid_generate_v4() primary key,
  group_id uuid references public.groups(id) on delete cascade not null,
  user_id uuid references public.profiles(id) on delete cascade not null,
  role user_role default 'member',
  joined_at timestamptz default now(),
  unique(group_id, user_id)
);

-- Challenges (Weekly periods)
create table if not exists public.challenges (
  id uuid default uuid_generate_v4() primary key,
  group_id uuid references public.groups(id) on delete cascade not null,
  start_date date not null,
  end_date date not null,
  required_workouts int not null,
  fine_amount decimal(10, 2) not null,
  created_at timestamptz default now()
);

-- Workouts
create table if not exists public.workouts (
  id uuid default uuid_generate_v4() primary key,
  user_id uuid references public.profiles(id) on delete cascade not null,
  group_id uuid references public.groups(id) on delete cascade not null,
  challenge_id uuid references public.challenges(id) on delete cascade,
  image_url text not null,
  description text,
  verified boolean default false,
  created_at timestamptz default now()
);

-- Opt-Ins (Double or Nothing)
create table if not exists public.opt_ins (
  id uuid default uuid_generate_v4() primary key,
  user_id uuid references public.profiles(id) on delete cascade not null,
  challenge_id uuid references public.challenges(id) on delete cascade not null,
  required_workouts int, -- Added for dynamic goals
  created_at timestamptz default now(),
  unique(user_id, challenge_id)
);

-- Fines
create table if not exists public.fines (
  id uuid default uuid_generate_v4() primary key,
  user_id uuid references public.profiles(id) on delete cascade not null,
  group_id uuid references public.groups(id) on delete cascade not null,
  challenge_id uuid references public.challenges(id) on delete cascade not null,
  amount decimal(10, 2) not null,
  reason text,
  paid boolean default false,
  status text default 'pending', -- Added status
  missed_workouts int default 0, -- Added missed_workouts
  created_at timestamptz default now()
);

-- RLS Policies
alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.challenges enable row level security;
alter table public.workouts enable row level security;
alter table public.opt_ins enable row level security;
alter table public.fines enable row level security;

-- Helper function for membership checks
create or replace function public.is_group_member(_group_id uuid)
returns boolean as $$
begin
  return exists (
    select 1
    from public.group_members
    where group_id = _group_id
    and user_id = auth.uid()
  );
end;
$$ language plpgsql security definer;

-- Profiles
create policy "Public profiles are viewable by everyone" on public.profiles for select using (true);
create policy "Users can update own profile" on public.profiles for update using (auth.uid() = id);

-- Groups
create policy "Groups viewable by members or creator" on public.groups for select using (
  public.is_group_member(id) OR created_by = auth.uid()
);
create policy "Groups insertable by authenticated users" on public.groups for insert with check (auth.role() = 'authenticated');
create policy "Groups updatable by admins" on public.groups for update using (
  exists (select 1 from public.group_members where group_id = public.groups.id and user_id = auth.uid() and role in ('owner', 'admin'))
);

-- Group Members
create policy "Members viewable by group members" on public.group_members for select using (
  public.is_group_member(group_id)
);
create policy "Self join" on public.group_members for insert with check (auth.uid() = user_id);

-- Challenges
create policy "Challenges viewable by group members" on public.challenges for select using (
  public.is_group_member(group_id)
);
create policy "Challenges insertable by group members" on public.challenges for insert with check (
  public.is_group_member(group_id)
);

-- Workouts
create policy "Workouts viewable by group members" on public.workouts for select using (
  public.is_group_member(group_id)
);
create policy "Users can insert own workouts" on public.workouts for insert with check (auth.uid() = user_id);
-- Allow owners to update/delete their own workouts
create policy "Users can update own workouts" on public.workouts for update using (auth.uid() = user_id);
create policy "Users can delete own workouts" on public.workouts for delete using (auth.uid() = user_id);

-- Fines
create policy "Fines viewable by group members" on public.fines for select using (
  public.is_group_member(group_id)
);
create policy "Fines updatable by group members" on public.fines for update using (
  public.is_group_member(group_id)
);

-- Opt-Ins
create policy "Opt-ins viewable by owner" on public.opt_ins for select using (auth.uid() = user_id);
create policy "Opt-ins insertable by owner" on public.opt_ins for insert with check (auth.uid() = user_id);
create policy "Opt-ins updatable by owner" on public.opt_ins for update using (auth.uid() = user_id);

-- Storage Buckets & Policies (Idempotent)
insert into storage.buckets (id, name, public) values ('workouts', 'workouts', true) on conflict do nothing;
insert into storage.buckets (id, name, public) values ('group_images', 'group_images', true) on conflict do nothing;
insert into storage.buckets (id, name, public) values ('profile_images', 'profile_images', true) on conflict do nothing;

create policy "Workout images are publicly accessible" on storage.objects for select using ( bucket_id = 'workouts' );
create policy "Users can upload workout images" on storage.objects for insert with check ( bucket_id = 'workouts' and auth.uid() = owner );

create policy "Group images are publicly accessible" on storage.objects for select using ( bucket_id = 'group_images' );
create policy "Users can upload group images" on storage.objects for insert with check ( bucket_id = 'group_images' and auth.role() = 'authenticated' );

create policy "Profile images are publicly accessible" on storage.objects for select using ( bucket_id = 'profile_images' );
create policy "Users can upload profile images" on storage.objects for insert with check ( bucket_id = 'profile_images' and auth.uid() = owner );

-- User Creation Trigger
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, avatar_url)
  values (new.id, new.email, new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'avatar_url');
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- Functions

-- 1. Process Group Challenges (Weekly Cycle + Dynamic Goals + Fine Calc)
create or replace function public.process_group_challenges(_group_id uuid)
returns json as $$
declare
  _group_record record;
  _current_challenge record;
  _new_challenge_id uuid;
  _start_date date;
  _end_date date;
  _fine_amount decimal;
  _member record;
  _workout_count int;
  _missed_workouts int;
  _fines_created int := 0;
  _fine_record record;
  _opt_in_record record;
  _required_workouts int;
begin
  -- Get Group Details
  select * into _group_record from public.groups where id = _group_id;
  if not found then raise exception 'Group not found'; end if;

  -- Get Current Active Challenge (most recent one)
  select * into _current_challenge 
  from public.challenges 
  where group_id = _group_id 
  order by end_date desc 
  limit 1;

  -- Determine Start Date
  if _current_challenge is null then
    _start_date := current_date;
  else
    -- Check if current challenge is still active
    if _current_challenge.end_date >= current_date then
      return row_to_json(_current_challenge);
    end if;
    
    -- It expired. Start new one from the day after old end date
    _start_date := _current_challenge.end_date + 1;
  end if;

  -- FORCE Weekly Cycle (7 days) regardless of payment period
  _end_date := _start_date + 7;

  -- IF we had an expired challenge, calculate fines BEFORE creating new one
  if _current_challenge is not null then
    for _member in select * from public.group_members where group_id = _group_id loop
      -- Count verified workouts for this user in this challenge
      select count(*) into _workout_count
      from public.workouts
      where group_id = _group_id
      and challenge_id = _current_challenge.id
      and user_id = _member.user_id;

      -- Check Double or Nothing Status from PREVIOUS fines (pending_double_or_nothing)
      for _fine_record in select * from public.fines 
                          where user_id = _member.user_id 
                          and group_id = _group_id 
                          and status = 'pending_double_or_nothing' loop
        
        -- Check if there was an opt-in record for this challenge to get the custom goal
        select * into _opt_in_record from public.opt_ins 
        where user_id = _member.user_id 
        and challenge_id = _current_challenge.id;

        _required_workouts := _current_challenge.required_workouts;
        if _opt_in_record is not null and _opt_in_record.required_workouts is not null then
           _required_workouts := _opt_in_record.required_workouts;
        end if;

        if _workout_count >= _required_workouts then
          -- WON: Forgive the fine
          update public.fines set status = 'forgiven', amount = 0 where id = _fine_record.id;
        else
          -- LOST: Revert to UNPAID (Original Amount) and mark as DoN lost
          update public.fines 
          set status = 'unpaid', 
              reason = reason || ' (Double or Nothing Lost)' 
          where id = _fine_record.id;
        end if;
      end loop;

      -- Check if they met the goal for THIS week
      -- Check for Opt-In for THIS challenge
      select * into _opt_in_record from public.opt_ins 
      where user_id = _member.user_id 
      and challenge_id = _current_challenge.id;

      _required_workouts := _current_challenge.required_workouts;
      if _opt_in_record is not null and _opt_in_record.required_workouts is not null then
          _required_workouts := _opt_in_record.required_workouts;
      end if;

      if _workout_count < _required_workouts then
        _missed_workouts := _required_workouts - _workout_count;
        -- Fine Amount = Base Fine * Missed Workouts
        _fine_amount := _group_record.fine_amount * _missed_workouts; 
        
        insert into public.fines (user_id, group_id, challenge_id, amount, reason, status, missed_workouts)
        values (_member.user_id, _group_id, _current_challenge.id, _fine_amount, 'Missed ' || _missed_workouts || ' workouts', 'pending', _missed_workouts);
        
        _fines_created := _fines_created + 1;
      end if;
    end loop;
  end if;

  -- Create New Challenge
  insert into public.challenges (group_id, start_date, end_date, required_workouts, fine_amount)
  values (_group_id, _start_date, _end_date, _group_record.workouts_per_week, _group_record.fine_amount)
  returning id into _new_challenge_id;

  -- Return the new challenge
  select * into _current_challenge from public.challenges where id = _new_challenge_id;
  return row_to_json(_current_challenge);
end;
$$ language plpgsql security definer;

-- 2. Opt-In to Double or Nothing
create or replace function public.opt_in_double_or_nothing(
  _fine_id uuid,
  _user_id uuid,
  _group_id uuid,
  _challenge_id uuid,
  _required_workouts int
)
returns void as $$
begin
  -- Update Fine Status
  update public.fines 
  set status = 'pending_double_or_nothing' 
  where id = _fine_id and user_id = _user_id;

  -- Create Opt-In Record
  insert into public.opt_ins (user_id, challenge_id, required_workouts)
  values (_user_id, _challenge_id, _required_workouts)
  on conflict (user_id, challenge_id) do update
  set required_workouts = _required_workouts;
end;
$$ language plpgsql security definer;

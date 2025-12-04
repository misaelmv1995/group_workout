-- Enable UUID extension
create extension if not exists "uuid-ossp";

-- Enums
create type payment_period_type as enum ('weekly', 'monthly', 'quarterly', 'custom');
create type user_role as enum ('owner', 'admin', 'member');

-- Profiles (synced with auth.users)
create table public.profiles (
  id uuid references auth.users not null primary key,
  email text,
  full_name text,
  avatar_url text,
  created_at timestamptz default now()
);

-- Groups
create table public.groups (
  id uuid default uuid_generate_v4() primary key,
  name text not null,
  description text,
  image_url text, -- Added image_url
  created_by uuid references public.profiles(id) not null,
  workouts_per_week int default 3,
  fine_amount decimal(10, 2) default 5.00,
  payment_period payment_period_type default 'weekly',
  invite_code text unique default substring(md5(random()::text) from 0 for 8),
  created_at timestamptz default now()
);

-- Group Members
create table public.group_members (
  id uuid default uuid_generate_v4() primary key,
  group_id uuid references public.groups(id) on delete cascade not null,
  user_id uuid references public.profiles(id) on delete cascade not null,
  role user_role default 'member',
  joined_at timestamptz default now(),
  unique(group_id, user_id)
);

-- Challenges (Weekly periods)
create table public.challenges (
  id uuid default uuid_generate_v4() primary key,
  group_id uuid references public.groups(id) on delete cascade not null,
  start_date date not null,
  end_date date not null,
  required_workouts int not null,
  fine_amount decimal(10, 2) not null,
  created_at timestamptz default now()
);

-- Workouts
create table public.workouts (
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
create table public.opt_ins (
  id uuid default uuid_generate_v4() primary key,
  user_id uuid references public.profiles(id) on delete cascade not null,
  challenge_id uuid references public.challenges(id) on delete cascade not null,
  created_at timestamptz default now(),
  unique(user_id, challenge_id)
);

-- Fines
create table public.fines (
  id uuid default uuid_generate_v4() primary key,
  user_id uuid references public.profiles(id) on delete cascade not null,
  group_id uuid references public.groups(id) on delete cascade not null,
  challenge_id uuid references public.challenges(id) on delete cascade not null,
  amount decimal(10, 2) not null,
  reason text,
  paid boolean default false,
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

-- Helper function for membership checks (prevents recursion)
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

-- Profiles: Public read, self update
create policy "Public profiles are viewable by everyone" on public.profiles for select using (true);
create policy "Users can update own profile" on public.profiles for update using (auth.uid() = id);

-- Groups: Viewable by members or creator, Insert by auth users, Update by admins/owners
create policy "Groups viewable by members or creator" on public.groups for select using (
  public.is_group_member(id) OR created_by = auth.uid()
);
create policy "Groups insertable by authenticated users" on public.groups for insert with check (auth.role() = 'authenticated');
create policy "Groups updatable by admins" on public.groups for update using (
  exists (select 1 from public.group_members where group_id = public.groups.id and user_id = auth.uid() and role in ('owner', 'admin'))
);

-- Group Members: Viewable by group members
create policy "Members viewable by group members" on public.group_members for select using (
  public.is_group_member(group_id)
);
create policy "Self join" on public.group_members for insert with check (auth.uid() = user_id);

-- Challenges: Viewable by group members, Insert by group members
create policy "Challenges viewable by group members" on public.challenges for select using (
  public.is_group_member(group_id)
);
create policy "Challenges insertable by group members" on public.challenges for insert with check (
  public.is_group_member(group_id)
);

-- Workouts: Viewable by group members, Insert by self
create policy "Workouts viewable by group members" on public.workouts for select using (
  public.is_group_member(group_id)
);
create policy "Users can insert own workouts" on public.workouts for insert with check (auth.uid() = user_id);

-- Storage Buckets Setup
-- You must run this in the SQL Editor to create buckets if they don't exist
insert into storage.buckets (id, name, public) values ('workouts', 'workouts', true) on conflict do nothing;
insert into storage.buckets (id, name, public) values ('group_images', 'group_images', true) on conflict do nothing;
insert into storage.buckets (id, name, public) values ('profile_images', 'profile_images', true) on conflict do nothing;

-- Storage Policies
-- Workouts
create policy "Workout images are publicly accessible" on storage.objects for select using ( bucket_id = 'workouts' );
create policy "Users can upload workout images" on storage.objects for insert with check ( bucket_id = 'workouts' and auth.uid() = owner );

-- Group Images
create policy "Group images are publicly accessible" on storage.objects for select using ( bucket_id = 'group_images' );
create policy "Users can upload group images" on storage.objects for insert with check ( bucket_id = 'group_images' and auth.role() = 'authenticated' );

-- Profile Images
create policy "Profile images are publicly accessible" on storage.objects for select using ( bucket_id = 'profile_images' );
create policy "Users can upload profile images" on storage.objects for insert with check ( bucket_id = 'profile_images' and auth.uid() = owner );

-- Trigger to create profile on signup
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, avatar_url)
  values (new.id, new.email, new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'avatar_url');
  return new;
end;
$$ language plpgsql security definer;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- 1. Add week_start_day to groups
alter table public.groups add column if not exists week_start_day text default 'Monday';

-- 2. Function to calculate fines and reset challenges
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
  _fines_created int := 0;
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

  -- Calculate End Date based on Payment Period
  if _group_record.payment_period = 'weekly' then
    _end_date := _start_date + 7;
  elsif _group_record.payment_period = 'monthly' then
    _end_date := _start_date + interval '1 month';
  elsif _group_record.payment_period = 'quarterly' then
    _end_date := _start_date + interval '3 months';
  else
    _end_date := _start_date + 7;
  end if;

  -- IF we had an expired challenge, calculate fines BEFORE creating new one
  if _current_challenge is not null then
    for _member in select * from public.group_members where group_id = _group_id loop
      -- Count verified workouts for this user in this challenge
      select count(*) into _workout_count
      from public.workouts
      where group_id = _group_id
      and challenge_id = _current_challenge.id
      and user_id = _member.user_id;

      -- Check if they met the goal
      if _workout_count < _current_challenge.required_workouts then
        _fine_amount := _group_record.fine_amount; 
        
        insert into public.fines (user_id, group_id, challenge_id, amount, reason)
        values (_member.user_id, _group_id, _current_challenge.id, _fine_amount, 'Missed workout goal');
        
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

-- Recurring Challenges & Leaderboard 2.0 Schema Changes

-- 1. Add week_start_day to groups
alter table public.groups add column if not exists week_start_day text default 'Monday';

-- 2. Function to calculate fines and reset challenges
-- This function is idempotent: calling it multiple times won't break anything.
-- It checks if the current challenge is expired. If so, it processes fines and creates a new one.
-- If no challenge exists, it creates one.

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
    -- No previous challenge, start today? Or align with week start?
    -- For simplicity, start today.
    _start_date := current_date;
  else
    -- Check if current challenge is still active
    if _current_challenge.end_date >= current_date then
      -- Still active, return it
      return row_to_json(_current_challenge);
    end if;
    
    -- It expired. Start new one from the day after old end date
    _start_date := _current_challenge.end_date + 1;
  end if;

  -- Calculate End Date based on Payment Period
  -- 'weekly' -> +7 days
  -- 'monthly' -> +1 month
  -- 'quarterly' -> +3 months
  -- 'custom' -> +7 days (default)
  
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
      -- Note: In a real app, we might check 'verified' status. Here we count all uploads.

      -- Check if they met the goal
      if _workout_count < _current_challenge.required_workouts then
        -- Calculate Fine
        -- Simple logic: Flat fine if they missed ANY workouts? Or per missed workout?
        -- Requirement: "fine amount" usually implies a flat penalty or per workout.
        -- Let's assume the group 'fine_amount' is the penalty for failing the week.
        -- BUT, if the period is MONTHLY, do we fine per week?
        -- The requirement says "on every payment period... debt owed be saved".
        -- So we calculate fines for the WHOLE period.
        
        _fine_amount := _group_record.fine_amount; 
        -- Logic: If they missed the goal, they owe the fine.
        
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

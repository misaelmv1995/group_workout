-- Latest Updates (Workout Management & DoN Reason)

-- 1. Allow owners to update/delete their own workouts
-- Note: 'Workouts viewable by group members' and 'Users can insert own workouts' should already exist.
create policy "Users can update own workouts" on public.workouts for update using (auth.uid() = user_id);
create policy "Users can delete own workouts" on public.workouts for delete using (auth.uid() = user_id);

-- 2. Update process_group_challenges to mark DoN lost reason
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
          -- We append to the reason so it shows in the UI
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

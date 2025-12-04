-- Fix for Infinite Recursion in RLS Policies

-- 1. Create a helper function to check group membership securely
-- This function runs as the database owner (security definer), bypassing RLS on group_members to avoid recursion.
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

-- 2. Update 'group_members' policy
drop policy if exists "Members viewable by group members" on public.group_members;
create policy "Members viewable by group members" on public.group_members
for select using (
  public.is_group_member(group_id)
);

-- 3. Update 'groups' policy
drop policy if exists "Groups viewable by members" on public.groups;
create policy "Groups viewable by members" on public.groups
for select using (
  public.is_group_member(id)
);

-- 4. Update 'challenges' policy
drop policy if exists "Challenges viewable by group members" on public.challenges;
create policy "Challenges viewable by group members" on public.challenges
for select using (
  public.is_group_member(group_id)
);

-- 5. Update 'workouts' policy
drop policy if exists "Workouts viewable by group members" on public.workouts;
create policy "Workouts viewable by group members" on public.workouts
for select using (
  public.is_group_member(group_id)
);

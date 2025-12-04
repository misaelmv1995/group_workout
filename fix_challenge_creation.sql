-- Fix for Challenge Creation RLS Error
-- Problem: Missing INSERT policy for challenges table.
-- Solution: Allow group members (or just admins/owners) to create challenges.
-- For simplicity in this friend-group app, we'll allow any group member to start a challenge.

create policy "Challenges insertable by group members" on public.challenges
for insert with check (
  public.is_group_member(group_id)
);

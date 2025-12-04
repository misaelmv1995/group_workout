-- Fix for Group Creation RLS Error
-- Problem: When creating a group, the user is not yet a member, so the SELECT policy fails when returning the new row.
-- Solution: Allow users to view groups they created.

drop policy if exists "Groups viewable by members" on public.groups;

create policy "Groups viewable by members or creator" on public.groups
for select using (
  public.is_group_member(id) OR created_by = auth.uid()
);

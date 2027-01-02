drop policy if exists organization_activities_read on public.organization_activities;
create policy organization_activities_read
on public.organization_activities
for select
to authenticated
using (
  public.oday_is_platform_admin()
  or public.oday_is_org_member(organization_id)
);

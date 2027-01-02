
create or replace function public.oday_list_my_active_organizations()
returns table(
  organization_id uuid,
  organization_name text,
  organization_status text,
  currency_code text,
  activity_type_id uuid,
  activity_code text,
  activity_name_ar text,
  fiscal_year_start_month integer,
  member_role text,
  subscription_status text,
  payment_status text,
  starts_at timestamptz,
  expires_at timestamptz
)
language sql
security definer
set search_path = ''
as $function$
  select o.id,o.name,o.status,o.currency_code,o.activity_type_id,
    a.code,a.name_ar,o.fiscal_year_start_month,m.role,s.status,s.payment_status,s.starts_at,s.expires_at
  from public.organization_members m
  join public.organizations o on o.id=m.organization_id
  join public.activity_types a on a.id=o.activity_type_id
  join lateral (
    select sub.status,sub.payment_status,sub.starts_at,sub.expires_at
    from public.subscriptions sub
    where sub.organization_id=o.id
    order by sub.created_at desc
    limit 1
  ) s on true
  where m.user_id=auth.uid()
    and m.status='active'
    and o.status='active'
    and s.status in ('active','trial')
    and s.payment_status in ('paid','waived')
    and s.starts_at<=now()
    and s.expires_at>=now()
    and public.oday_has_valid_subscription(o.id);
$function$;

revoke all on function public.oday_list_my_active_organizations() from public,anon;
grant execute on function public.oday_list_my_active_organizations() to authenticated;

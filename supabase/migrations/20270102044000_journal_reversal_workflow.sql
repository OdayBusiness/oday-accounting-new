
alter table public.journal_entries
  add column if not exists reversal_of_entry_id uuid;

alter table public.journal_entries
  add constraint journal_entries_reversal_source_fk
  foreign key (organization_id,reversal_of_entry_id)
  references public.journal_entries(organization_id,id) on delete restrict;

create unique index if not exists journal_entries_one_reversal_per_source
on public.journal_entries(organization_id,reversal_of_entry_id)
where reversal_of_entry_id is not null;

create or replace function public.oday_reverse_journal_entry(
  p_original_entry_id uuid,
  p_reversal_date date,
  p_description text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_original public.journal_entries%rowtype;
  v_period_id uuid;
  v_reversal_id uuid;
  v_line record;
  v_line_no integer:=1;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_reversal_date is null then raise exception 'Reversal date is required'; end if;

  select * into v_original from public.journal_entries
  where id=p_original_entry_id for update;
  if not found then raise exception 'Original journal entry not found'; end if;
  if not public.oday_has_org_role(v_original.organization_id,array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;
  if v_original.status<>'posted' then raise exception 'Only posted journal entries can be reversed'; end if;
  if exists (select 1 from public.journal_entries
    where organization_id=v_original.organization_id and reversal_of_entry_id=v_original.id) then
    raise exception 'This journal entry has already been reversed';
  end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_original.organization_id and status='open'
    and p_reversal_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for reversal date'; end if;

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by,reversal_of_entry_id
  ) values (
    v_original.organization_id,v_original.branch_id,v_period_id,p_reversal_date,
    'REV-'||v_original.entry_number::text,'journal_reversal',v_original.id,
    coalesce(nullif(btrim(p_description),''),'Reversal of journal entry '||v_original.entry_number),
    v_original.currency_code,v_original.exchange_rate,'draft',auth.uid(),v_original.id
  ) returning id into v_reversal_id;

  for v_line in
    select account_id,description,debit,credit,party_id
    from public.journal_lines
    where organization_id=v_original.organization_id and journal_entry_id=v_original.id
    order by line_number
  loop
    insert into public.journal_lines(
      organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id
    ) values (
      v_original.organization_id,v_reversal_id,v_line_no,v_line.account_id,
      coalesce(v_line.description,'')||' — عكس القيد',
      v_line.credit,v_line.debit,v_line.party_id
    );
    v_line_no:=v_line_no+1;
  end loop;

  if v_line_no<3 then raise exception 'Original journal entry has no valid lines to reverse'; end if;
  perform public.oday_post_journal_entry(v_reversal_id);
  return v_reversal_id;
end;
$function$;

revoke all on function public.oday_reverse_journal_entry(uuid,date,text) from public,anon;
grant execute on function public.oday_reverse_journal_entry(uuid,date,text) to authenticated;

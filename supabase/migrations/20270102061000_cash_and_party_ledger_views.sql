
create or replace view public.oday_cash_account_balances
with (security_invoker = true)
as
select ca.organization_id,ca.id as cash_account_id,ca.code,ca.name,ca.account_kind,
  ca.account_id,coalesce(sum(jl.debit-jl.credit),0)::numeric(20,6) as balance
from public.cash_accounts ca
left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.account_id
left join public.journal_entries je on je.organization_id=jl.organization_id
  and je.id=jl.journal_entry_id and je.status='posted'
where ca.is_active
group by ca.organization_id,ca.id,ca.code,ca.name,ca.account_kind,ca.account_id;

create or replace view public.oday_party_ledger_balances
with (security_invoker = true)
as
select p.organization_id,p.id as party_id,p.name,p.party_type,
  coalesce(sum(case when jl.account_id=p.receivable_account_id then jl.debit-jl.credit else 0 end),0)::numeric(20,6) as receivable_balance,
  coalesce(sum(case when jl.account_id=p.payable_account_id then jl.credit-jl.debit else 0 end),0)::numeric(20,6) as payable_balance
from public.parties p
left join public.journal_lines jl on jl.organization_id=p.organization_id and jl.party_id=p.id
left join public.journal_entries je on je.organization_id=jl.organization_id
  and je.id=jl.journal_entry_id and je.status='posted'
group by p.organization_id,p.id,p.name,p.party_type,p.receivable_account_id,p.payable_account_id;

grant select on public.oday_cash_account_balances,public.oday_party_ledger_balances to authenticated;

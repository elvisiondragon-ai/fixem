begin;
create table public.highsales_gpt_requests (
 id uuid primary key default gen_random_uuid(),
 created_at timestamptz not null default now(),
 email text not null check(length(email) between 5 and 254),
 website text not null check(length(website) between 5 and 180),
 monthly_sales text not null check(monthly_sales in ('under_30k','30k_99k','100k_499k','500k_plus')),
 issue text not null check(issue in ('replies','checkout','tracking','coverage','diagnosis')),
 plan text not null check(plan in ('trial','setup','care')),
 price_usd integer not null check(
   (plan='trial' and price_usd=0) or (plan='setup' and price_usd in (1250,2500))
   or (plan='care' and price_usd=850)),
 status text not null default 'requested' check(status in ('requested','reviewing','demo_delivered','invoiced','paid','refunded','closed')),
 demo_delivered_at timestamptz,
 paid_at timestamptz,
 payment_reference text unique,
 check ((plan='trial' and paid_at is null and payment_reference is null and status not in ('invoiced','paid','refunded'))
     or (plan<>'trial' and demo_delivered_at is null and status<>'demo_delivered')),
 check(status<>'demo_delivered' or demo_delivered_at is not null),
 check((paid_at is null and payment_reference is null and status not in ('paid','refunded'))
    or (paid_at is not null and coalesce(length(trim(payment_reference)),0)>0 and status in ('paid','refunded','closed')))
);
create index highsales_gpt_inbox on public.highsales_gpt_requests(status,created_at desc);
create index highsales_gpt_contact on public.highsales_gpt_requests(email,created_at desc);
alter table public.highsales_gpt_requests enable row level security;
revoke all on public.highsales_gpt_requests from public, anon, authenticated;
grant select, update on public.highsales_gpt_requests to service_role;

-- Only the intake RPC can create a public request. Never return customer data.
create function public.highsales_gpt_submit(p_email text,p_website text,p_monthly_sales text,p_issue text,p_plan text)
returns integer language plpgsql security definer set search_path = '' as $$
declare
 contact text := lower(trim(p_email));
 site text := lower(trim(p_website));
 amount integer;
begin
 if contact is null or length(contact)>254 or contact !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
   or site is null or length(site)>180 or site !~ '^https?://[a-z0-9-]+([.][a-z0-9-]+)+$' then
   raise exception 'Invalid contact details' using errcode='22023';
 end if;
 amount := case p_plan when 'trial' then 0 when 'care' then 850 when 'setup' then
   case when now() < timestamptz '2027-02-01 00:00:00+07' then 1250 else 2500 end end;
 perform pg_advisory_xact_lock(hashtextextended('highsales_gpt:'||contact,0));
 if exists(select 1 from public.highsales_gpt_requests
    where email=contact and website=site and plan=p_plan and issue=p_issue and monthly_sales=p_monthly_sales
    and price_usd=amount and created_at>now()-interval '10 minutes') then
    return amount;
 end if;
 if (select count(*) from public.highsales_gpt_requests where email=contact and created_at>now()-interval '1 hour')>=6 then
    raise exception 'Please try again later';
 end if;
 insert into public.highsales_gpt_requests(email,website,monthly_sales,issue,plan,price_usd)
 values(contact,site,p_monthly_sales,p_issue,p_plan,amount);
 return amount;
end;
$$;
revoke all on function public.highsales_gpt_submit(text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.highsales_gpt_submit(text,text,text,text,text) to anon,authenticated;
-- Test the new, still-uncommitted objects. Failures roll back the migration.
do $verify$
declare
  test_email text := gen_random_uuid()::text || '@example.invalid';
  client_role text;
  expected integer := case when now() < timestamptz '2027-02-01 00:00:00+07' then 1250 else 2500 end;
begin
  foreach client_role in array array['anon','authenticated'] loop
    if has_table_privilege(client_role,'public.highsales_gpt_requests','SELECT,INSERT,UPDATE,DELETE')
       or not has_function_privilege(client_role,'public.highsales_gpt_submit(text,text,text,text,text)','EXECUTE') then
      raise exception 'Unexpected intake permissions for %', client_role;
    end if;
  end loop;
  if public.highsales_gpt_submit(test_email,'https://example.invalid','30k_99k','tracking','trial') is distinct from 0 then
    raise exception 'Trial price check failed';
  end if;
  perform public.highsales_gpt_submit(test_email,'https://example.invalid','30k_99k','tracking','trial');
  if public.highsales_gpt_submit(test_email,'https://example.invalid','30k_99k','tracking','setup') is distinct from expected then
    raise exception 'Setup price check failed';
  end if;
  if public.highsales_gpt_submit(test_email,'https://example.invalid','30k_99k','tracking','care') is distinct from 850 then
    raise exception 'Care price check failed';
  end if;
  if (select count(*) from public.highsales_gpt_requests where email=test_email) <> 3
     or exists(select 1 from public.highsales_gpt_requests where email=test_email
               and (status<>'requested' or paid_at is not null or demo_delivered_at is not null)) then
    raise exception 'Duplicate or incorrect intake state';
  end if;
  delete from public.highsales_gpt_requests where email=test_email;
end;
$verify$;
notify pgrst,'reload schema';
commit;

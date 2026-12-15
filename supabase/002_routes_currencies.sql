-- HOT ORDER : 002 — مسارات وعملات تديرها الإدارة (شغّله بعد schema.sql)
begin;

create table public.routes (
  id bigint generated always as identity primary key,
  name text not null unique check (btrim(name) <> ''),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create table public.currencies (
  code text primary key check (code ~ '^[A-Z]{3}$'),
  name text not null check (btrim(name) <> ''),
  symbol text not null,
  is_active boolean not null default true,
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  check (not is_default or is_active)
);
create unique index one_default_currency on public.currencies (is_default) where is_default;

insert into public.routes (name) values ('الحسكة - القامشلي'), ('القامشلي - الحسكة');
insert into public.currencies (code, name, symbol, is_default) values
  ('SYP', 'ليرة سورية', 'ل.س', true);
insert into public.currencies (code, name, symbol) values ('USD', 'دولار أمريكي', '$');

alter table public.routes enable row level security;
alter table public.currencies enable row level security;
create policy routes_select on public.routes for select to authenticated
  using (public.my_role() is not null);
create policy routes_insert on public.routes for insert to authenticated
  with check (public.my_role() = 'admin');
create policy routes_update on public.routes for update to authenticated
  using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
create policy currencies_select on public.currencies for select to authenticated
  using (public.my_role() is not null);
create policy currencies_insert on public.currencies for insert to authenticated
  with check (public.my_role() = 'admin');
create policy currencies_update on public.currencies for update to authenticated
  using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
grant select, insert, update on public.routes, public.currencies to authenticated;
grant all on public.routes, public.currencies to service_role;

create function public.set_default_currency(p_code text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'admin' then raise exception 'للإدارة فقط'; end if;
  if not exists (select 1 from currencies where code = p_code and is_active) then
    raise exception 'العملة غير موجودة أو موقوفة';
  end if;
  update currencies set is_default = false where is_default;
  update currencies set is_default = true where code = p_code;
end $$;
revoke execute on function public.set_default_currency(text) from public, anon;
grant execute on function public.set_default_currency(text) to authenticated;

-- عملة كل طلب
alter table public.orders add column currency text not null default 'SYP'
  references public.currencies(code);
alter table public.orders alter column currency drop default;
alter table public.settlements add column currency text not null default 'SYP';
alter table public.settlements alter column currency drop default;

create function public.check_order_refs() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' or new.route_tag is distinct from old.route_tag then
    if not exists (select 1 from routes where name = new.route_tag and is_active) then
      raise exception 'المسار غير متاح';
    end if;
  end if;
  if tg_op = 'INSERT' and not exists
     (select 1 from currencies where code = new.currency and is_active) then
    raise exception 'العملة غير متاحة';
  end if;
  return new;
end $$;
create trigger trg_check_order_refs before insert or update on public.orders
  for each row execute function public.check_order_refs();

-- الجرد لكل عملة على حدة
drop view public.merchant_ledger, public.driver_ledger, public.admin_ledger;
create view public.merchant_ledger with (security_invoker = true) as
select merchant_id, currency,
  sum(goods_price) as total_sales,
  coalesce(sum(goods_price) filter (where is_settled_merchant), 0) as settled,
  coalesce(sum(goods_price) filter (where not is_settled_merchant), 0) as due
from public.orders where status = 'delivered' group by merchant_id, currency;
create view public.driver_ledger with (security_invoker = true) as
select driver_id, currency,
  sum(total_cod) as total_collected,
  sum(driver_share) as total_earnings,
  coalesce(sum(total_cod - driver_share) filter (where not is_settled_driver), 0) as net_due
from public.orders where status = 'delivered' group by driver_id, currency;
create view public.admin_ledger with (security_invoker = true) as
select currency, coalesce(sum(admin_share), 0) as net_profit, count(*) as delivered_count
from public.orders where status = 'delivered' group by currency;
grant select on public.merchant_ledger, public.driver_ledger, public.admin_ledger
  to authenticated;

-- التصفية لكل عملة على حدة
drop function public.settle_account(uuid);
create function public.settle_account(p_user_id uuid, p_currency text) returns numeric
language plpgsql security definer set search_path = public as $$
declare v_party user_role; v_amount numeric; v_count int;
begin
  if my_role() is distinct from 'admin' then raise exception 'للإدارة فقط'; end if;
  select role into v_party from profiles where id = p_user_id;
  if v_party = 'merchant' then
    with u as (update orders set is_settled_merchant = true
      where merchant_id = p_user_id and currency = p_currency
        and status = 'delivered' and not is_settled_merchant
      returning goods_price as v)
    select coalesce(sum(v), 0), count(*) into v_amount, v_count from u;
  elsif v_party = 'driver' then
    with u as (update orders set is_settled_driver = true
      where driver_id = p_user_id and currency = p_currency
        and status = 'delivered' and not is_settled_driver
      returning total_cod - driver_share as v)
    select coalesce(sum(v), 0), count(*) into v_amount, v_count from u;
  else
    raise exception 'الحساب ليس تاجراً أو مندوباً';
  end if;
  if v_count = 0 then raise exception 'لا توجد ذمم للتصفية'; end if;
  insert into settlements (user_id, party, amount, orders_count, created_by, currency)
  values (p_user_id, v_party, v_amount, v_count, auth.uid(), p_currency);
  return v_amount;
end $$;
revoke execute on function public.settle_account(uuid, text) from public, anon;
grant execute on function public.settle_account(uuid, text) to authenticated;

commit;

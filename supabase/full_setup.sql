-- HOT ORDER : full_setup.sql — إعداد كامل لمشروع Supabase جديد (شغّله مرة واحدة)
-- يجمع: 1) schema.sql  2) الصلاحيات  3) المسارات والعملات

-- ===== 1) schema =====
-- HOT ORDER : schema.sql  (شغّله مرة واحدة على مشروع Supabase جديد)
begin;

create type public.user_role as enum ('admin','merchant','driver');
create type public.order_status as enum
  ('pending','assigned','picked_up','in_transit','delivered','returned','cancelled');

-- ========== الجداول ==========
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  phone_call text not null default '',
  phone_whatsapp text not null default '',
  role public.user_role not null default 'merchant',
  city text not null default '',
  address text not null default '',
  assigned_routes text[] not null default '{}',
  driver_commission_rate numeric(5,2) not null default 0
    check (driver_commission_rate between 0 and 100),
  is_active boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  tracking_code text not null unique,
  merchant_id uuid not null references public.profiles(id),
  driver_id uuid references public.profiles(id),
  merchant_name text not null,
  store_address text not null,
  merchant_phone_call text not null,
  merchant_phone_whatsapp text not null,
  customer_name text not null check (btrim(customer_name) <> ''),
  customer_address text not null,
  customer_city text not null,
  customer_phone_call text not null,
  customer_phone_whatsapp text not null,
  route_tag text not null,
  goods_price numeric(14,2) not null check (goods_price >= 0),
  original_goods_price numeric(14,2) not null,
  delivery_fee numeric(14,2) not null check (delivery_fee >= 0),
  driver_commission_rate numeric(5,2) not null default 0
    check (driver_commission_rate between 0 and 100),
  driver_share numeric(14,2) not null default 0,
  admin_share numeric(14,2) not null default 0,
  total_cod numeric(14,2) not null default 0,
  status public.order_status not null default 'pending',
  notes text not null default '',
  is_settled_merchant boolean not null default false,
  is_settled_driver boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status in ('pending','cancelled') or driver_id is not null),
  check (status = 'delivered' or not (is_settled_merchant or is_settled_driver))
);
create index on public.orders (merchant_id, created_at desc);
create index on public.orders (driver_id, status);

create table public.order_logs (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders(id) on delete cascade,
  old_status public.order_status,
  new_status public.order_status not null,
  driver_id uuid,
  changed_by uuid,
  changed_at timestamptz not null default now()
);
create index on public.order_logs (order_id, changed_at);

create table public.settlements (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id),
  party public.user_role not null,
  amount numeric(14,2) not null,
  orders_count int not null,
  created_by uuid not null,
  created_at timestamptz not null default now()
);

-- ========== دوال مساعدة ==========
-- دور المستخدم الحالي، و null إذا كان موقوفاً
create function public.my_role() returns public.user_role
language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid() and is_active
$$;

-- كل حساب جديد يبدأ تاجراً غير مفعّل (لا نثق ببيانات التسجيل في تحديد الدور)
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, full_name, phone_call, phone_whatsapp)
  values (new.id,
    coalesce(new.raw_user_meta_data->>'full_name',''),
    coalesce(new.raw_user_meta_data->>'phone',''),
    coalesce(new.raw_user_meta_data->>'phone',''));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create function public.guard_profile() returns trigger
language plpgsql set search_path = public as $$
declare editable text[] := array['full_name','phone_call','phone_whatsapp','city','address'];
begin
  if auth.uid() is not null and public.my_role() is distinct from 'admin'
     and (to_jsonb(new) - editable) is distinct from (to_jsonb(old) - editable) then
    raise exception 'غير مسموح بتعديل الدور أو العمولة أو المسارات أو حالة الحساب';
  end if;
  return new;
end $$;
create trigger trg_guard_profile before update on public.profiles
  for each row execute function public.guard_profile();

-- ========== منطق الطلبات: الحماية + كود التتبع + الحسابات ==========
create function public.process_order() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_role public.user_role := my_role();
  v_system boolean := auth.uid() is null;  -- SQL Editor أو service_role
  p profiles%rowtype;
  allowed text[];
begin
  if tg_op = 'INSERT' then
    if not v_system and (v_role is null or v_role = 'driver') then
      raise exception 'غير مسموح بإنشاء طلب';
    end if;
    if v_role = 'merchant' then new.merchant_id := auth.uid(); end if;
    select * into p from profiles where id = new.merchant_id and role = 'merchant';
    if not found then raise exception 'التاجر غير موجود'; end if;

    new.merchant_name := p.full_name;
    new.merchant_phone_call := p.phone_call;
    new.merchant_phone_whatsapp := p.phone_whatsapp;
    new.store_address := coalesce(nullif(new.store_address,''), p.address);
    new.status := 'pending';
    new.driver_id := null;
    new.driver_commission_rate := 0;
    new.is_settled_merchant := false;
    new.is_settled_driver := false;
    new.original_goods_price := new.goods_price;
    new.created_at := now();
    loop
      new.tracking_code := 'HO-' || to_char(now(),'YYYY') || '-' ||
        lpad(floor(random()*1000000)::int::text, 6, '0');
      exit when not exists (select 1 from orders where tracking_code = new.tracking_code);
    end loop;
  else
    if new.tracking_code <> old.tracking_code or new.id <> old.id
       or new.created_at <> old.created_at then
      raise exception 'لا يمكن تعديل هوية الطلب';
    end if;

    if not v_system and v_role is distinct from 'admin' then
      if v_role = 'driver' and old.driver_id = auth.uid() then
        allowed := array['status','notes','updated_at'];
        if new.status <> old.status and not (
             (old.status = 'assigned'   and new.status in ('picked_up','cancelled'))
          or (old.status = 'picked_up'  and new.status in ('in_transit','returned','cancelled'))
          or (old.status = 'in_transit' and new.status in ('delivered','returned','cancelled'))
        ) then raise exception 'انتقال حالة غير مسموح'; end if;
      elsif v_role = 'merchant' and old.merchant_id = auth.uid()
            and old.status in ('pending','assigned') then
        allowed := array['status','notes','updated_at'];
        if old.status = 'pending' then
          allowed := allowed || array['customer_name','customer_address','customer_city',
            'customer_phone_call','customer_phone_whatsapp','route_tag'];
        end if;
        if new.status not in (old.status, 'cancelled') then
          raise exception 'يمكن للتاجر إلغاء الطلب فقط قبل استلامه';
        end if;
      else
        raise exception 'غير مسموح بتعديل هذا الطلب';
      end if;
      if (to_jsonb(new) - allowed) is distinct from (to_jsonb(old) - allowed) then
        raise exception 'غير مسموح بتعديل البيانات المالية أو المحمية';
      end if;
    end if;

    -- الطلب المصفّى مقفل حتى على الإدارة
    if (old.is_settled_merchant or old.is_settled_driver) and (
         (new.status, new.driver_id, new.merchant_id, new.goods_price,
          new.delivery_fee, new.driver_commission_rate)
         is distinct from
         (old.status, old.driver_id, old.merchant_id, old.goods_price,
          old.delivery_fee, old.driver_commission_rate)
         or (old.is_settled_merchant and not new.is_settled_merchant)
         or (old.is_settled_driver and not new.is_settled_driver)
    ) then raise exception 'الطلب مصفّى مالياً ولا يمكن تعديله'; end if;

    if old.status in ('returned','cancelled') then
      new.original_goods_price := old.original_goods_price;
      if new.status not in ('returned','cancelled') then
        new.goods_price := old.original_goods_price;
      end if;
    else
      new.original_goods_price := new.goods_price;
    end if;

    -- تعيين أو تغيير المندوب
    if new.driver_id is distinct from old.driver_id then
      if new.driver_id is null then
        new.driver_commission_rate := 0;
        if new.status = 'assigned' then new.status := 'pending'; end if;
      else
        select * into p from profiles
          where id = new.driver_id and role = 'driver' and is_active;
        if not found then raise exception 'المندوب غير موجود أو موقوف'; end if;
        new.driver_commission_rate := p.driver_commission_rate;
        if new.status = 'pending' then new.status := 'assigned'; end if;
      end if;
    end if;
  end if;

  if new.status in ('returned','cancelled') then
    new.goods_price := 0;
    new.total_cod := 0;
    new.driver_share := 0;
    new.admin_share := 0;
  else
    new.total_cod := new.goods_price + new.delivery_fee;
    new.driver_share := round(new.delivery_fee * new.driver_commission_rate / 100, 2);
    new.admin_share := new.delivery_fee - new.driver_share;
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger trg_process_order before insert or update on public.orders
  for each row execute function public.process_order();

create function public.log_order() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into order_logs (order_id, new_status, changed_by)
    values (new.id, new.status, auth.uid());
  elsif new.status <> old.status or new.driver_id is distinct from old.driver_id then
    insert into order_logs (order_id, old_status, new_status, driver_id, changed_by)
    values (new.id, old.status, new.status, new.driver_id, auth.uid());
  end if;
  return null;
end $$;
create trigger trg_log_order after insert or update on public.orders
  for each row execute function public.log_order();

-- ========== RLS ==========
alter table public.profiles    enable row level security;
alter table public.orders      enable row level security;
alter table public.order_logs  enable row level security;
alter table public.settlements enable row level security;

create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.my_role() = 'admin');
create policy profiles_update on public.profiles for update to authenticated
  using (public.my_role() = 'admin' or (id = auth.uid() and public.my_role() is not null))
  with check (public.my_role() = 'admin' or id = auth.uid());

create policy orders_select on public.orders for select to authenticated using (
  public.my_role() = 'admin'
  or (public.my_role() = 'merchant' and merchant_id = auth.uid())
  or (public.my_role() = 'driver' and driver_id = auth.uid()));
create policy orders_insert on public.orders for insert to authenticated with check (
  public.my_role() = 'admin'
  or (public.my_role() = 'merchant' and merchant_id = auth.uid()));
create policy orders_update_admin on public.orders for update to authenticated
  using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
create policy orders_update_merchant on public.orders for update to authenticated
  using (public.my_role() = 'merchant' and merchant_id = auth.uid()
         and status in ('pending','assigned'))
  with check (merchant_id = auth.uid());
create policy orders_update_driver on public.orders for update to authenticated
  using (public.my_role() = 'driver' and driver_id = auth.uid()
         and status in ('assigned','picked_up','in_transit'))
  with check (driver_id = auth.uid());

create policy logs_select on public.order_logs for select to authenticated
  using (exists (select 1 from public.orders o where o.id = order_id));
create policy settlements_select on public.settlements for select to authenticated
  using (public.my_role() = 'admin' or (user_id = auth.uid() and public.my_role() is not null));

-- ========== الجرد المالي (يحترم RLS) ==========
create view public.merchant_ledger with (security_invoker = true) as
select merchant_id,
  sum(goods_price) as total_sales,
  coalesce(sum(goods_price) filter (where is_settled_merchant),0) as settled,
  coalesce(sum(goods_price) filter (where not is_settled_merchant),0) as due
from public.orders where status = 'delivered' group by merchant_id;

create view public.driver_ledger with (security_invoker = true) as
select driver_id,
  sum(total_cod) as total_collected,
  sum(driver_share) as total_earnings,
  coalesce(sum(total_cod - driver_share) filter (where not is_settled_driver),0) as net_due
from public.orders where status = 'delivered' group by driver_id;

create view public.admin_ledger with (security_invoker = true) as
select coalesce(sum(admin_share),0) as net_profit, count(*) as delivered_count
from public.orders where status = 'delivered';

-- ========== دوال RPC ==========
create function public.suggest_drivers(p_order_id uuid)
returns table (id uuid, full_name text, phone_call text, assigned_routes text[],
               covers_route boolean, active_orders bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if my_role() is distinct from 'admin' then raise exception 'للإدارة فقط'; end if;
  return query
    select p.id, p.full_name, p.phone_call, p.assigned_routes,
      coalesce(o.route_tag = any(p.assigned_routes), false),
      (select count(*) from orders a where a.driver_id = p.id
         and a.status in ('assigned','picked_up','in_transit'))
    from profiles p join orders o on o.id = p_order_id
    where p.role = 'driver' and p.is_active
    order by 5 desc, 6 asc, 2;
end $$;

create function public.settle_account(p_user_id uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare v_party user_role; v_amount numeric; v_count int;
begin
  if my_role() is distinct from 'admin' then raise exception 'للإدارة فقط'; end if;
  select role into v_party from profiles where id = p_user_id;
  if v_party = 'merchant' then
    with u as (update orders set is_settled_merchant = true
      where merchant_id = p_user_id and status = 'delivered' and not is_settled_merchant
      returning goods_price as v)
    select coalesce(sum(v),0), count(*) into v_amount, v_count from u;
  elsif v_party = 'driver' then
    with u as (update orders set is_settled_driver = true
      where driver_id = p_user_id and status = 'delivered' and not is_settled_driver
      returning total_cod - driver_share as v)
    select coalesce(sum(v),0), count(*) into v_amount, v_count from u;
  else
    raise exception 'الحساب ليس تاجراً أو مندوباً';
  end if;
  if v_count = 0 then raise exception 'لا توجد ذمم للتصفية'; end if;
  insert into settlements (user_id, party, amount, orders_count, created_by)
  values (p_user_id, v_party, v_amount, v_count, auth.uid());
  return v_amount;
end $$;

-- التتبع العام: بلا أي بيانات مالية أو بيانات العميل
create function public.track_order(p_code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'tracking_code', o.tracking_code,
    'status', o.status,
    'route_tag', o.route_tag,
    'driver_name', case when o.status in ('assigned','picked_up','in_transit')
                        then d.full_name end,
    'driver_phone', case when o.status in ('assigned','picked_up','in_transit')
                         then d.phone_call end,
    'timeline', (select jsonb_agg(jsonb_build_object(
                   'status', l.new_status, 'at', l.changed_at) order by l.changed_at, l.id)
                 from order_logs l where l.order_id = o.id))
  from orders o left join profiles d on d.id = o.driver_id
  where o.tracking_code = upper(btrim(p_code))
$$;

revoke execute on function public.suggest_drivers(uuid), public.settle_account(uuid)
  from public, anon;
grant execute on function public.suggest_drivers(uuid), public.settle_account(uuid)
  to authenticated;
grant execute on function public.track_order(text) to anon, authenticated;

alter publication supabase_realtime add table public.orders;
commit;

-- بعد إنشاء حسابك من Authentication > Users نفّذ (مع بريدك):
-- update public.profiles set role = 'admin', is_active = true
-- where id = (select id from auth.users where email = 'you@example.com');

-- ===== 2) صلاحيات الوصول (مطلوبة في مشاريع Supabase الجديدة) =====
begin;
grant usage on schema public to anon, authenticated, service_role;
grant select, update on public.profiles to authenticated;
grant select, insert, update on public.orders to authenticated;
grant select on public.order_logs, public.settlements,
  public.merchant_ledger, public.driver_ledger, public.admin_ledger to authenticated;
grant all on public.profiles, public.orders, public.order_logs,
  public.settlements to service_role;
grant execute on function public.my_role() to authenticated;
grant execute on function public.suggest_drivers(uuid), public.settle_account(uuid)
  to authenticated;
grant execute on function public.track_order(text) to anon, authenticated;
commit;

-- ===== 3) المسارات والعملات =====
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

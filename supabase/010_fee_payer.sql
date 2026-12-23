-- HOT ORDER : 010 — أجور التوصيل على التاجر + المرتجعات غير المجانية (اختياري بإذن الإدارة)
-- السلوك الحالي لا يتغير: القيم الافتراضية = الأجور على العميل، والمرتجع مجاني.
begin;

alter table public.orders
  add column fee_payer text not null default 'customer'
    check (fee_payer in ('customer', 'merchant')),
  add column return_fee_charged boolean not null default false;

alter table public.merchant_prefs
  add column allow_fee_on_merchant boolean not null default false;

insert into public.app_settings (key, value) values ('charge_return_fee', 'false'::jsonb);

create or replace function public.set_app_setting(p_key text, p_value jsonb, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  if p_key not in ('require_delivery_code', 'require_return_code',
                   'returns_officer_phone', 'charge_return_fee') then
    raise exception 'إعداد غير معروف';
  end if;
  if p_key = 'returns_officer_phone' and jsonb_typeof(p_value) <> 'string' then
    raise exception 'رقم غير صالح';
  end if;
  if p_key <> 'returns_officer_phone' and jsonb_typeof(p_value) <> 'boolean' then
    raise exception 'قيمة غير صالحة';
  end if;
  if not admin_allows('settings') then raise exception 'ليس لديك صلاحية تعديل الإعدادات'; end if;
  v_err := _check_pin(auth.uid(), p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  insert into app_settings (key, value, updated_by) values (p_key, p_value, auth.uid())
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  return jsonb_build_object('ok', true);
end $$;

-- إذن الإدارة لتاجر محدد بأن تكون الأجور على حسابه
create function public.set_merchant_fee_credit(p_merchant uuid, p_allow boolean, p_pin text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  if not admin_allows('users') then raise exception 'ليس لديك صلاحية إدارة المستخدمين'; end if;
  if not exists (select 1 from profiles where id = p_merchant and role = 'merchant') then
    raise exception 'التاجر غير موجود';
  end if;
  v_err := _check_pin(auth.uid(), p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  insert into merchant_prefs (merchant_id, allow_fee_on_merchant) values (p_merchant, p_allow)
  on conflict (merchant_id) do update
    set allow_fee_on_merchant = excluded.allow_fee_on_merchant, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.set_merchant_fee_credit(uuid, boolean, text) from public, anon;
grant execute on function public.set_merchant_fee_credit(uuid, boolean, text) to authenticated;

-- لا يُقبل طلب "الأجور على التاجر" إلا لتاجر مأذون له
create function public.enforce_fee_payer() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or new.fee_payer = 'customer' then return new; end if;
  if not exists (select 1 from merchant_prefs
                 where merchant_id = new.merchant_id and allow_fee_on_merchant) then
    raise exception 'لا يُسمح لهذا التاجر بجعل أجور التوصيل على حسابه';
  end if;
  return new;
end $$;
create trigger trg_zw_fee_payer before insert on public.orders
  for each row execute function public.enforce_fee_payer();

-- الطلب المرتجع المحسوب أجره يُصفّى أيضاً
do $$
declare c text;
begin
  for c in select conname from pg_constraint
           where conrelid = 'public.orders'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) like '%is_settled_merchant%'
  loop
    execute format('alter table public.orders drop constraint %I', c);
  end loop;
end $$;
alter table public.orders add constraint settled_requires_final check (
  status = 'delivered' or (status = 'returned' and return_fee_charged)
  or not (is_settled_merchant or is_settled_driver));

create or replace function public.process_order() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_role public.user_role := my_role();
  v_system boolean := auth.uid() is null
    or current_setting('hotorder.rpc', true) = '1';  -- SQL Editor أو دوال RPC الموثّقة
  p profiles%rowtype;
  allowed text[];
  v_fee numeric;
  v_charge boolean;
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
    new.return_fee_charged := false;
    new.sent_by_merchant := false;
    new.sent_at := null;
    new.received_by_admin := false;
    new.received_at := null;
    new.received_by := null;
    new.assignment_status := 'none';
    new.returned_to_merchant := false;
    new.returned_to_merchant_at := null;
    new.returned_to_merchant_by := null;
    select rf.fee into v_fee from route_fees rf join routes r on r.id = rf.route_id
      where r.name = new.route_tag and rf.currency = new.currency;
    if v_fee is not null then new.delivery_fee := v_fee; end if;  -- أجور المسار تحددها الإدارة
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
        new.assignment_status := 'none';
      else
        select * into p from profiles
          where id = new.driver_id and role = 'driver' and is_active;
        if not found then raise exception 'المندوب غير موجود أو موقوف'; end if;
        new.driver_commission_rate := p.driver_commission_rate;
        if new.status = 'pending' then new.status := 'assigned'; end if;
        new.assignment_status := 'awaiting';
      end if;
    end if;
  end if;

  -- المرتجع غير المجاني: تُثبَّت قيمته لحظة التحول إلى "مرتجع" ولا تتغير لاحقاً
  if new.status = 'returned' and (tg_op = 'INSERT' or old.status is distinct from 'returned') then
    select coalesce(value = 'true'::jsonb, false) into v_charge
      from app_settings where key = 'charge_return_fee';
    new.return_fee_charged := coalesce(v_charge, false) and new.driver_id is not null;
  elsif new.status <> 'returned' then
    new.return_fee_charged := false;
  end if;
  if new.status = 'cancelled' or (new.status = 'returned' and not new.return_fee_charged) then
    new.goods_price := 0;
    new.total_cod := 0;
    new.driver_share := 0;
    new.admin_share := 0;
  elsif new.status = 'returned' then
    new.goods_price := 0;
    new.total_cod := 0;
    new.driver_share := round(new.delivery_fee * new.driver_commission_rate / 100, 2);
    new.admin_share := new.delivery_fee - new.driver_share;
  else
    new.total_cod := new.goods_price
      + case when new.fee_payer = 'merchant' then 0 else new.delivery_fee end;
    new.driver_share := round(new.delivery_fee * new.driver_commission_rate / 100, 2);
    new.admin_share := new.delivery_fee - new.driver_share;
  end if;
  if tg_op = 'INSERT' or new.status is distinct from old.status then
    new.status_changed_at := now();
    new.status_changed_by := auth.uid();
  end if;
  new.updated_at := now();
  return new;
end $$;

-- ما يُحسب على التاجر من أجور في طلب واحد
create function public.merchant_fee_charge(o public.orders) returns numeric
language sql immutable as $$
  select case when (o.status = 'delivered' and o.fee_payer = 'merchant')
                or (o.status = 'returned' and o.return_fee_charged)
              then o.delivery_fee else 0 end
$$;

drop view public.merchant_ledger, public.driver_ledger, public.admin_ledger;
create view public.merchant_ledger with (security_invoker = true) as
select merchant_id, currency,
  coalesce(sum(goods_price) filter (where status = 'delivered'), 0) as total_sales,
  coalesce(sum(goods_price - public.merchant_fee_charge(o)) filter (where is_settled_merchant), 0) as settled,
  coalesce(sum(goods_price - public.merchant_fee_charge(o)) filter (where not is_settled_merchant), 0) as due,
  coalesce(sum(public.merchant_fee_charge(o)), 0) as fees_charged
from public.orders o
where status = 'delivered' or (status = 'returned' and return_fee_charged)
group by merchant_id, currency;

create view public.driver_ledger with (security_invoker = true) as
select driver_id, currency,
  coalesce(sum(total_cod), 0) as total_collected,
  coalesce(sum(driver_share), 0) as total_earnings,
  coalesce(sum(total_cod - driver_share) filter (where not is_settled_driver), 0) as net_due
from public.orders
where driver_id is not null
  and (status = 'delivered' or (status = 'returned' and return_fee_charged))
group by driver_id, currency;

create view public.admin_ledger with (security_invoker = true) as
select currency, coalesce(sum(admin_share), 0) as net_profit, count(*) as delivered_count
from public.orders
where status = 'delivered' or (status = 'returned' and return_fee_charged)
group by currency;
grant select on public.merchant_ledger, public.driver_ledger, public.admin_ledger to authenticated;

-- التصفية تشمل الإشارات السالبة (الأجور على التاجر / أجر مرتجع)
create or replace function public.settle_account_pin(p_user_id uuid, p_currency text, p_pin text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_party user_role; v_amount numeric; v_count int; v_err text;
begin
  if not admin_allows('settle') then raise exception 'ليس لديك صلاحية التصفية'; end if;
  v_err := _check_pin(auth.uid(), p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  select role into v_party from profiles where id = p_user_id;
  if v_party = 'merchant' then
    with u as (update orders o set is_settled_merchant = true
      where o.merchant_id = p_user_id and o.currency = p_currency
        and not o.is_settled_merchant
        and (o.status = 'delivered' or (o.status = 'returned' and o.return_fee_charged))
      returning (o.goods_price - public.merchant_fee_charge(o)) as v)
    select coalesce(sum(v), 0), count(*) into v_amount, v_count from u;
  elsif v_party = 'driver' then
    with u as (update orders o set is_settled_driver = true
      where o.driver_id = p_user_id and o.currency = p_currency
        and not o.is_settled_driver
        and (o.status = 'delivered' or (o.status = 'returned' and o.return_fee_charged))
      returning o.total_cod - o.driver_share as v)
    select coalesce(sum(v), 0), count(*) into v_amount, v_count from u;
  else
    raise exception 'الحساب ليس تاجراً أو مندوباً';
  end if;
  if v_count = 0 then raise exception 'لا توجد ذمم للتصفية'; end if;
  insert into settlements (user_id, party, amount, orders_count, created_by, currency)
  values (p_user_id, v_party, v_amount, v_count, auth.uid(), p_currency);
  return jsonb_build_object('ok', true, 'amount', v_amount);
end $$;

commit;

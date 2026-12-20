-- HOT ORDER : 007 — رمز تأكيد استلام العميل (يُفعَّل ويُلغى من الإعدادات)
-- الرمز يراه المدراء فقط ويرسلونه للعميل؛ والمندوب يدخله عند "تم التسليم" ولا يراه أبداً.
begin;

create table public.app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
insert into public.app_settings (key, value) values ('require_delivery_code', 'false'::jsonb);
alter table public.app_settings enable row level security;
create policy app_settings_select on public.app_settings for select to authenticated
  using (public.my_role() is not null);
grant select on public.app_settings to authenticated;
grant all on public.app_settings to service_role;

create function public.set_app_setting(p_key text, p_value jsonb, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  if p_key not in ('require_delivery_code') then raise exception 'إعداد غير معروف'; end if;
  if not admin_allows('settings') then raise exception 'ليس لديك صلاحية تعديل الإعدادات'; end if;
  v_err := _check_pin(auth.uid(), p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  insert into app_settings (key, value, updated_by) values (p_key, p_value, auth.uid())
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = auth.uid();
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.set_app_setting(text, jsonb, text) from public, anon;
grant execute on function public.set_app_setting(text, jsonb, text) to authenticated;

create table public.order_delivery_codes (
  order_id uuid primary key references public.orders(id) on delete cascade,
  code text not null,
  failed_attempts int not null default 0,
  locked_until timestamptz
);
alter table public.order_delivery_codes enable row level security;
revoke all on public.order_delivery_codes from public, anon, authenticated;
create policy delivery_codes_admin on public.order_delivery_codes for select to authenticated
  using (public.my_role() = 'admin');
grant select on public.order_delivery_codes to authenticated;
grant all on public.order_delivery_codes to service_role;

create function public.gen_delivery_code() returns text
language sql volatile set search_path = public, extensions as $$
  select lpad((('x' || encode(gen_random_bytes(4), 'hex'))::bit(32)::bigint % 1000000)::text, 6, '0')
$$;

create function public.create_delivery_code() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into order_delivery_codes (order_id, code) values (new.id, gen_delivery_code());
  return null;
end $$;
create trigger trg_zz_delivery_code after insert on public.orders
  for each row execute function public.create_delivery_code();

insert into public.order_delivery_codes (order_id, code)
select id, public.gen_delivery_code() from public.orders
on conflict do nothing;

-- نسخة جديدة من set_order_status تقبل رمز العميل
drop function public.set_order_status(uuid, order_status, text);
create function public.set_order_status(
  p_order uuid, p_status order_status, p_pin text default null, p_code text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders%rowtype; v_role user_role := my_role(); v_err text;
        v_ok boolean := false; v_need_pin boolean := false;
        c order_delivery_codes%rowtype; v_require boolean := false;
begin
  if v_role is null then raise exception 'غير مصرح'; end if;
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if v_role = 'driver' then
    if o.driver_id is distinct from auth.uid() or o.assignment_status <> 'accepted' then
      raise exception 'يجب قبول الطلب أولاً';
    end if;
    v_ok := (o.status = 'assigned' and p_status = 'picked_up')
         or (o.status = 'picked_up' and p_status in ('in_transit','returned'))
         or (o.status = 'in_transit' and p_status in ('delivered','returned'));
    v_need_pin := p_status in ('delivered','returned');
  elsif v_role = 'merchant' then
    v_ok := o.merchant_id = auth.uid() and o.status in ('pending','assigned')
            and p_status = 'cancelled';
  elsif v_role = 'admin' then
    if not admin_allows('status') or not admin_allows('status:' || p_status::text) then
      raise exception 'ليس لديك صلاحية هذا الإجراء';
    end if;
    v_ok := p_status <> o.status;
    v_need_pin := true;
  end if;
  if not v_ok then raise exception 'تغيير الحالة غير مسموح'; end if;
  if v_need_pin then
    v_err := _check_pin(auth.uid(), p_pin);
    if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  end if;
  -- رمز تأكيد استلام العميل (للمندوب فقط، عند تفعيله)
  if v_role = 'driver' and p_status = 'delivered' then
    select coalesce(value = 'true'::jsonb, false) into v_require
      from app_settings where key = 'require_delivery_code';
    if coalesce(v_require, false) then
      select * into c from order_delivery_codes where order_id = p_order for update;
      if found and c.locked_until is not null and c.locked_until > now() then
        return jsonb_build_object('ok', false,
          'error', 'أُقفل إدخال الرمز لهذا الطلب بعد محاولات خاطئة. تواصل مع الإدارة');
      end if;
      if not found or p_code is null or c.code <> btrim(p_code) then
        if found then
          update order_delivery_codes
             set failed_attempts = case when failed_attempts + 1 >= 5 then 0 else failed_attempts + 1 end,
                 locked_until = case when failed_attempts + 1 >= 5
                                     then now() + interval '1 hour' else locked_until end
           where order_id = p_order;
        end if;
        return jsonb_build_object('ok', false, 'error', 'رمز تأكيد الاستلام غير صحيح');
      end if;
      update order_delivery_codes set failed_attempts = 0, locked_until = null
       where order_id = p_order;
    end if;
  end if;
  perform set_config('hotorder.rpc', '1', true);
  update orders set status = p_status where id = p_order;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.set_order_status(uuid, order_status, text, text) from public, anon;
grant execute on function public.set_order_status(uuid, order_status, text, text) to authenticated;

commit;

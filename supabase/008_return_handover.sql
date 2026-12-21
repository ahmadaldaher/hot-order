-- HOT ORDER : 008 — تسليم المرتجع للشركة برمز يعطيه مسؤول المرتجعات للمندوب
begin;

insert into public.app_settings (key, value) values
  ('require_return_code', 'false'::jsonb),
  ('returns_officer_phone', '""'::jsonb);

create or replace function public.set_app_setting(p_key text, p_value jsonb, p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  if p_key not in ('require_delivery_code', 'require_return_code', 'returns_officer_phone') then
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

alter table public.orders
  add column returned_to_company boolean not null default false,
  add column returned_to_company_at timestamptz,
  add column returned_to_company_by uuid;

create function public.reset_return_fields() returns trigger language plpgsql as $$
begin
  new.returned_to_company := false; new.returned_to_company_at := null;
  new.returned_to_company_by := null;
  return new;
end $$;
create trigger trg_zy_reset_return before insert on public.orders
  for each row execute function public.reset_return_fields();

-- رمز تسليم المرتجع (يراه المدراء فقط، في جدول الرموز المحمي)
alter table public.order_delivery_codes
  add column return_code text not null default public.gen_delivery_code(),
  add column return_failed_attempts int not null default 0,
  add column return_locked_until timestamptz;

create function public.confirm_return_to_company(p_order uuid, p_pin text, p_code text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o orders%rowtype; v_role user_role := my_role(); v_err text;
        v_require boolean := false; c order_delivery_codes%rowtype;
begin
  if v_role is null or v_role not in ('driver', 'admin') then raise exception 'غير مصرح'; end if;
  select * into o from orders where id = p_order for update;
  if not found or o.status <> 'returned' then raise exception 'الطلب ليس بحالة مرتجع'; end if;
  if o.returned_to_company then raise exception 'سُجّل تسليم هذا المرتجع للشركة مسبقاً'; end if;
  if v_role = 'driver' and o.driver_id is distinct from auth.uid() then
    raise exception 'هذا الطلب ليس من طلباتك';
  end if;
  if v_role = 'admin' and not admin_allows('returns') then
    raise exception 'ليس لديك صلاحية تسجيل المرتجعات';
  end if;
  v_err := _check_pin(auth.uid(), p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  if v_role = 'driver' then
    select coalesce(value = 'true'::jsonb, false) into v_require
      from app_settings where key = 'require_return_code';
    if coalesce(v_require, false) then
      select * into c from order_delivery_codes where order_id = p_order for update;
      if found and c.return_locked_until is not null and c.return_locked_until > now() then
        return jsonb_build_object('ok', false,
          'error', 'أُقفل إدخال الرمز لهذا الطلب بعد محاولات خاطئة. تواصل مع الإدارة');
      end if;
      if not found or p_code is null or c.return_code <> btrim(p_code) then
        if found then
          update order_delivery_codes
             set return_failed_attempts = case when return_failed_attempts + 1 >= 5 then 0 else return_failed_attempts + 1 end,
                 return_locked_until = case when return_failed_attempts + 1 >= 5
                                            then now() + interval '1 hour' else return_locked_until end
           where order_id = p_order;
        end if;
        return jsonb_build_object('ok', false, 'error', 'رمز تسليم المرتجع غير صحيح');
      end if;
      update order_delivery_codes set return_failed_attempts = 0, return_locked_until = null
       where order_id = p_order;
    end if;
  end if;
  perform set_config('hotorder.rpc', '1', true);
  update orders
     set returned_to_company = true, returned_to_company_at = now(),
         returned_to_company_by = auth.uid()
   where id = p_order;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.confirm_return_to_company(uuid, text, text) from public, anon;
grant execute on function public.confirm_return_to_company(uuid, text, text) to authenticated;

-- الإعادة للمتجر تتطلب التسليم للشركة أولاً عند تفعيل رمز المرتجعات
create or replace function public.mark_returned_to_merchant(p_order uuid, p_value boolean, p_pin text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  if not admin_allows('returns') then raise exception 'ليس لديك صلاحية تسجيل المرتجعات'; end if;
  if p_value
     and coalesce((select value = 'true'::jsonb from app_settings where key = 'require_return_code'), false)
     and not exists (select 1 from orders where id = p_order and returned_to_company) then
    raise exception 'يجب أولاً تسجيل تسليم المرتجع للشركة';
  end if;
  v_err := _check_pin(auth.uid(), p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  perform set_config('hotorder.rpc', '1', true);
  update orders
     set returned_to_merchant = p_value,
         returned_to_merchant_at = case when p_value then now() end,
         returned_to_merchant_by = case when p_value then auth.uid() end
   where id = p_order and status = 'returned';
  if not found then raise exception 'الطلب ليس بحالة مرتجع'; end if;
  return jsonb_build_object('ok', true);
end $$;

commit;

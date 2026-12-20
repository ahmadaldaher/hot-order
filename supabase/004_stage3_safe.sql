-- HOT ORDER : 004 — المرحلة 3 (آمن، لا يغيّر سلوكاً حالياً)
-- تعديل بيانات المستخدمين (النسبة، المسارات، التفعيل، الصلاحيات) برمز PIN وعبر الخادم.
begin;

create function public.update_user_profile(p_user uuid, p_data jsonb, p_pin text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_err text;
begin
  if not admin_allows('users') then
    raise exception 'ليس لديك صلاحية إدارة المستخدمين';
  end if;
  v_err := _check_pin(auth.uid(), p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;
  update profiles set
    full_name = coalesce(p_data ->> 'full_name', full_name),
    phone_call = coalesce(p_data ->> 'phone_call', phone_call),
    phone_whatsapp = coalesce(p_data ->> 'phone_whatsapp', phone_whatsapp),
    city = coalesce(p_data ->> 'city', city),
    address = coalesce(p_data ->> 'address', address),
    role = coalesce((p_data ->> 'role')::user_role, role),
    assigned_routes = case when jsonb_typeof(p_data -> 'assigned_routes') = 'array'
      then array(select jsonb_array_elements_text(p_data -> 'assigned_routes'))
      else assigned_routes end,
    driver_commission_rate = coalesce((p_data ->> 'driver_commission_rate')::numeric, driver_commission_rate),
    is_active = coalesce((p_data ->> 'is_active')::boolean, is_active),
    permissions = case when jsonb_typeof(p_data -> 'permissions') = 'object'
      then p_data -> 'permissions' else permissions end
  where id = p_user;
  if not found then raise exception 'المستخدم غير موجود'; end if;
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.update_user_profile(uuid, jsonb, text) from public, anon;
grant execute on function public.update_user_profile(uuid, jsonb, text) to authenticated;
commit;

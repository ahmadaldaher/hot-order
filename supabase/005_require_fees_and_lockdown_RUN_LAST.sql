-- HOT ORDER : 005 — شغّله أخيراً، بعد نجاح اختبار كل شيء بالتطبيق الجديد
-- (1) أجور المسار إلزامية  (2) قفل التعديل المباشر للجداول  (3) حذف الدالة القديمة بلا PIN
begin;

create function public.require_route_fee() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from route_fees rf join routes r on r.id = rf.route_id
                 where r.name = new.route_tag and rf.currency = new.currency) then
    raise exception 'لم تحدد الإدارة أجور التوصيل لهذا المسار بهذه العملة';
  end if;
  return new;
end $$;
create trigger trg_zz_require_route_fee before insert on public.orders
  for each row execute function public.require_route_fee();

-- لا تعديل مباشر على الطلبات: كل شيء عبر الدوال المحمية
revoke update on public.orders from authenticated;

-- المستخدمون: التعديل المباشر لحقول الاتصال الشخصية فقط
revoke update on public.profiles from authenticated;
grant update (full_name, phone_call, phone_whatsapp, city, address)
  on public.profiles to authenticated;

-- الدالة القديمة للتصفية بلا PIN
drop function public.settle_account(uuid, text);

commit;

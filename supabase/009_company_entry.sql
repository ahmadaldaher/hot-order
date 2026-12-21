-- HOT ORDER : 009 — إدخال الشركة للطلبات نيابةً عن التاجر (بموافقته فقط)
begin;

create table public.merchant_prefs (
  merchant_id uuid primary key references public.profiles(id) on delete cascade,
  allow_company_entry boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.merchant_prefs enable row level security;
create policy merchant_prefs_select on public.merchant_prefs for select to authenticated
  using (merchant_id = auth.uid() or public.my_role() = 'admin');
grant select on public.merchant_prefs to authenticated;
grant all on public.merchant_prefs to service_role;

create function public.set_company_entry(p_allow boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if my_role() is distinct from 'merchant' then raise exception 'للتجار فقط'; end if;
  insert into merchant_prefs (merchant_id, allow_company_entry) values (auth.uid(), p_allow)
  on conflict (merchant_id) do update
    set allow_company_entry = excluded.allow_company_entry, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.set_company_entry(boolean) from public, anon;
grant execute on function public.set_company_entry(boolean) to authenticated;

alter table public.orders
  add column created_by uuid,
  add column entered_by_company boolean not null default false;

-- يعمل بعد process_order: المدير لا يضيف إلا لتاجر سمح بذلك، وتُسجَّل
-- "أرسله التاجر" و"استلمته الإدارة" تلقائياً لأن الطرد وصل فعلاً إلى الشركة.
create function public.enforce_company_entry() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_role user_role := my_role();
begin
  if auth.uid() is null then return new; end if;
  new.created_by := auth.uid();
  if v_role = 'admin' then
    if not admin_allows('create_orders') then
      raise exception 'ليس لديك صلاحية إضافة طلبات نيابةً عن التجار';
    end if;
    if not exists (select 1 from merchant_prefs
                   where merchant_id = new.merchant_id and allow_company_entry) then
      raise exception 'هذا التاجر لم يسمح للشركة بإضافة طلباته نيابةً عنه';
    end if;
    new.entered_by_company := true;
    new.sent_by_merchant := true;
    new.sent_at := now();
    new.received_by_admin := true;
    new.received_at := now();
    new.received_by := auth.uid();
  else
    new.entered_by_company := false;
  end if;
  return new;
end $$;
create trigger trg_zx_company_entry before insert on public.orders
  for each row execute function public.enforce_company_entry();

commit;

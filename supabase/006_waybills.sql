-- HOT ORDER : 006 — البوليصات (آمن، إضافات فقط)
begin;

alter table public.routes add column color text not null default '#D90429'
  check (color ~ '^#[0-9A-Fa-f]{6}$');
-- ألوان متباينة للمسارات الحالية (يعدّلها المدير من الإعدادات)
update public.routes
   set color = (array['#D90429','#F77F00','#2A9D8F','#1D7FD6','#7B2CBF','#2E7D32','#F72585','#6D4C41'])
               [1 + (id % 8)::int];

alter table public.orders
  add column printed_at timestamptz,
  add column printed_by uuid,
  add column print_count int not null default 0;

create function public.reset_print_fields() returns trigger language plpgsql as $$
begin
  new.printed_at := null; new.printed_by := null; new.print_count := 0;
  return new;
end $$;
create trigger trg_zy_reset_print before insert on public.orders
  for each row execute function public.reset_print_fields();

create function public.mark_printed(p_orders uuid[]) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  if not admin_allows('print') then raise exception 'ليس لديك صلاحية طباعة البوليصات'; end if;
  perform set_config('hotorder.rpc', '1', true);
  update orders
     set printed_at = now(), printed_by = auth.uid(), print_count = print_count + 1
   where id = any(p_orders) and status in ('assigned','picked_up','in_transit');
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'count', v_n);
end $$;
revoke execute on function public.mark_printed(uuid[]) from public, anon;
grant execute on function public.mark_printed(uuid[]) to authenticated;

commit;

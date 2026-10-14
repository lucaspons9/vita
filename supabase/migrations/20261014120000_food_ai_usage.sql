-- Per-device usage of the hosted food AI. Only the edge function (service role) touches it.
create table public.devices (
  device_id   uuid primary key,
  free_used   int not null default 0,
  pro_day     date,
  pro_used    int not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.devices enable row level security;
revoke all on public.devices from anon, authenticated;

-- Atomically takes one AI log. Returns remaining free logs (free) or remaining today (pro); -1 when out.
create or replace function public.consume_log(p_device uuid, p_pro boolean, p_free_limit int, p_pro_daily int)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  remaining int;
begin
  insert into devices (device_id) values (p_device) on conflict (device_id) do nothing;

  if p_pro then
    update devices
       set pro_used = case when pro_day = current_date then pro_used + 1 else 1 end,
           pro_day = current_date,
           updated_at = now()
     where device_id = p_device
       and (pro_day is distinct from current_date or pro_used < p_pro_daily)
    returning p_pro_daily - pro_used into remaining;
  else
    update devices
       set free_used = free_used + 1, updated_at = now()
     where device_id = p_device and free_used < p_free_limit
    returning p_free_limit - free_used into remaining;
  end if;

  return coalesce(remaining, -1);
end;
$$;

-- Gives a log back when the AI call itself failed.
create or replace function public.refund_log(p_device uuid, p_pro boolean)
returns void
language sql
security definer
set search_path = public
as $$
  update devices
     set free_used = case when p_pro then free_used else greatest(free_used - 1, 0) end,
         pro_used  = case when p_pro then greatest(pro_used - 1, 0) else pro_used end,
         updated_at = now()
   where device_id = p_device;
$$;

create or replace function public.free_remaining(p_device uuid, p_free_limit int)
returns int
language sql
security definer
set search_path = public
as $$
  select greatest(p_free_limit - coalesce((select free_used from devices where device_id = p_device), 0), 0);
$$;

revoke execute on function public.consume_log, public.refund_log, public.free_remaining from public, anon, authenticated;

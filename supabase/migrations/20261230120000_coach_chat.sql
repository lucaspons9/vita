-- The coach ("purpose": "chat"): its own daily counter per device, so questions don't use up meal logs.
alter table public.devices
  add column chat_day date,
  add column chat_used int not null default 0;

-- Atomically takes one question. Returns the questions left today; -1 when out.
create or replace function public.consume_chat(p_device uuid, p_daily int)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  remaining int;
begin
  insert into devices (device_id) values (p_device) on conflict (device_id) do nothing;

  update devices
     set chat_used = case when chat_day = current_date then chat_used + 1 else 1 end,
         chat_day = current_date,
         updated_at = now()
   where device_id = p_device
     and (chat_day is distinct from current_date or chat_used < p_daily)
  returning p_daily - chat_used into remaining;

  return coalesce(remaining, -1);
end;
$$;

-- Gives a question back when the AI call itself failed.
create or replace function public.refund_chat(p_device uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update devices set chat_used = greatest(chat_used - 1, 0), updated_at = now() where device_id = p_device;
$$;

revoke execute on function public.consume_chat, public.refund_chat from public, anon, authenticated;
grant execute on function public.consume_chat, public.refund_chat to service_role;

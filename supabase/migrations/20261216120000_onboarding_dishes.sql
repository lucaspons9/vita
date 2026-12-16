-- Free dish dictation in onboarding ("What do you usually eat?"): up to N onboardings per device, a few recordings
-- each, plus a global daily cap so random device ids can't run up the OpenAI bill. Only the edge function touches it.
create table public.onboarding_dish_runs (
  device_id   uuid not null,
  session_id  uuid not null,
  recordings  int not null default 0,
  created_at  timestamptz not null default now(),
  primary key (device_id, session_id)
);

alter table public.onboarding_dish_runs enable row level security;
revoke all on public.onboarding_dish_runs from anon, authenticated;

-- Takes one recording for this onboarding run. Returns recordings left in the run, or
-- -1: this device used all its onboardings; -2: this run used all its recordings; -3: global daily cap reached.
create or replace function public.consume_onboarding_dishes(
  p_device uuid, p_session uuid, p_max_runs int, p_max_recordings int, p_global_daily int)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  used int;
begin
  -- One at a time per device, so two parallel calls can't both start a sixth run.
  perform pg_advisory_xact_lock(hashtext(p_device::text));

  if (select count(*) from onboarding_dish_runs where created_at >= current_date) >= p_global_daily
     and not exists (select 1 from onboarding_dish_runs where device_id = p_device and session_id = p_session) then
    return -3;
  end if;

  select recordings into used from onboarding_dish_runs where device_id = p_device and session_id = p_session;
  if found then
    if used >= p_max_recordings then return -2; end if;
    update onboarding_dish_runs set recordings = recordings + 1
     where device_id = p_device and session_id = p_session;
    return p_max_recordings - used - 1;
  end if;

  if (select count(*) from onboarding_dish_runs where device_id = p_device) >= p_max_runs then
    return -1;
  end if;
  insert into onboarding_dish_runs (device_id, session_id, recordings) values (p_device, p_session, 1);
  return p_max_recordings - 1;
end;
$$;

-- Gives a recording back when the AI call itself failed.
create or replace function public.refund_onboarding_dishes(p_device uuid, p_session uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update onboarding_dish_runs set recordings = greatest(recordings - 1, 0)
   where device_id = p_device and session_id = p_session;
$$;

revoke execute on function public.consume_onboarding_dishes, public.refund_onboarding_dishes from public, anon, authenticated;
grant execute on function public.consume_onboarding_dishes, public.refund_onboarding_dishes to service_role;

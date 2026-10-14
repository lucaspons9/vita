-- Newer projects don't grant EXECUTE to service_role by default; the edge function calls these as service_role.
grant execute on function public.consume_log, public.refund_log, public.free_remaining to service_role;

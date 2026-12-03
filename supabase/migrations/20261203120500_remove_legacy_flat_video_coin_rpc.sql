-- Remove the old no-argument flat one-coin reservation endpoint so clients cannot bypass model pricing.
drop function if exists public.reserve_video_credit();
revoke all on function public.quote_video_credit(text,integer,text) from public, anon;
revoke all on function public.reserve_video_credit(text,integer,text) from public, anon;
grant execute on function public.quote_video_credit(text,integer,text) to authenticated;
grant execute on function public.reserve_video_credit(text,integer,text) to authenticated;

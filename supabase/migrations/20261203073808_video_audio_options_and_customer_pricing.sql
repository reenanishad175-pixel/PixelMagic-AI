
-- Customer-facing video pricing and model-specific optional audio.
-- Provider credit conversion remains $0.0025/credit, INR FX and 20% margin stay server-side.
alter table public.video_model_pricing
  add column if not exists audio_supported boolean not null default false,
  add column if not exists audio_usd_per_second numeric(14,6) not null default 0 check (audio_usd_per_second >= 0);
alter table public.video_credit_reservations add column if not exists audio_enabled boolean not null default false;
update public.video_model_pricing set audio_supported=true,audio_usd_per_second=0
where model_id in ('ltx-2.5','minimax-h3','kling-3.0','kling-4.0','seedance-2.0-mini','wan-3.0','seedance-1.5','veo3.1-lite');
update public.video_model_pricing set usd_per_second=0.150000,audio_usd_per_second=0.060000 where model_id='kling-3.0' and resolution='720p';
update public.video_model_pricing set usd_per_second=0.180000,audio_usd_per_second=0.090000 where model_id='kling-3.0' and resolution='1080p';
update public.video_model_pricing set usd_per_second=0.660000,audio_usd_per_second=0.060000 where model_id='kling-3.0' and resolution='4k';
update public.video_model_pricing set usd_per_second=0.075000,audio_usd_per_second=0.075000 where model_id='seedance-1.5' and resolution='480p';
update public.video_model_pricing set usd_per_second=0.150000,audio_usd_per_second=0.150000 where model_id='seedance-1.5' and resolution='720p';
update public.video_model_pricing set usd_per_second=0.225000,audio_usd_per_second=0.225000 where model_id='seedance-1.5' and resolution='1080p';
update public.video_model_pricing set usd_per_second=0.120000,audio_usd_per_second=0.060000 where model_id='veo3.1-lite' and resolution='720p';
update public.video_model_pricing set usd_per_second=0.180000,audio_usd_per_second=0.060000 where model_id='veo3.1-lite' and resolution='1080p';
drop function if exists public.quote_video_credit(text,integer,text);
drop function if exists public.reserve_video_credit(text,integer,text);
create function public.quote_video_credit(p_model_id text,p_duration_seconds integer,p_resolution text,p_audio boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_rate numeric; v_audio_rate numeric; v_audio_supported boolean; v_fx numeric; v_margin numeric; v_usd numeric; v_cost numeric; v_charge numeric; v_coins integer;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if p_duration_seconds is null or p_duration_seconds<1 or p_duration_seconds>60 then raise exception 'Invalid video duration'; end if;
 select usd_per_second,audio_usd_per_second,audio_supported into v_rate,v_audio_rate,v_audio_supported from public.video_model_pricing where model_id=p_model_id and resolution=p_resolution and enabled=true;
 if not found then raise exception 'Pricing is not configured for this model and resolution'; end if;
 if coalesce(p_audio,false) and not v_audio_supported then raise exception 'Audio generation is not supported by this model'; end if;
 select usd_inr_rate,margin_percent into v_fx,v_margin from public.video_pricing_settings where singleton=true;
 if not found then raise exception 'Video pricing settings are unavailable'; end if;
 v_usd:=(v_rate+case when coalesce(p_audio,false) then v_audio_rate else 0 end)*p_duration_seconds;
 v_cost:=v_usd*v_fx; v_charge:=v_cost*(1+(v_margin/100)); v_coins:=greatest(1,ceil(v_charge)::integer);
 return jsonb_build_object('model_id',p_model_id,'duration_seconds',p_duration_seconds,'resolution',p_resolution,'audio',coalesce(p_audio,false),'charge_inr',round(v_charge,2),'coins_required',v_coins);
end; $$;
create function public.reserve_video_credit(p_model_id text,p_duration_seconds integer,p_resolution text,p_audio boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_user_id uuid:=auth.uid(); v_balance integer; v_old record; v_reservation uuid; v_quote jsonb; v_coins integer; v_cost numeric;
begin
 if v_user_id is null then raise exception 'Authentication required'; end if;
 v_quote:=public.quote_video_credit(p_model_id,p_duration_seconds,p_resolution,coalesce(p_audio,false));
 v_coins:=(v_quote->>'coins_required')::integer; v_cost:=(v_quote->>'charge_inr')::numeric;
 for v_old in select id,coins_reserved from public.video_credit_reservations where user_id=v_user_id and status='pending' and created_at<now()-interval '1 hour' for update loop
  update public.video_credit_reservations set status='refunded',completed_at=now() where id=v_old.id;
  update public.user_video_credits set balance=balance+v_old.coins_reserved,updated_at=now() where user_id=v_user_id;
 end loop;
 update public.user_video_credits set balance=balance-v_coins,updated_at=now() where user_id=v_user_id and balance>=v_coins returning balance into v_balance;
 if not found then raise exception 'Not enough Video Coins. This video needs % Video Coins. Earn Ad Coins and convert 100 into 5 Video Coins.',v_coins; end if;
 insert into public.video_credit_reservations(user_id,status,coins_reserved,model_id,duration_seconds,resolution,estimated_cost_inr,audio_enabled)
 values(v_user_id,'pending',v_coins,p_model_id,p_duration_seconds,p_resolution,v_cost,coalesce(p_audio,false)) returning id into v_reservation;
 return jsonb_build_object('reservation_id',v_reservation,'video_coins_balance',v_balance,'coins_reserved',v_coins,'charge_inr',v_cost);
end; $$;
revoke all on function public.quote_video_credit(text,integer,text,boolean) from public,anon;
revoke all on function public.reserve_video_credit(text,integer,text,boolean) from public,anon;
grant execute on function public.quote_video_credit(text,integer,text,boolean) to authenticated;
grant execute on function public.reserve_video_credit(text,integer,text,boolean) to authenticated;

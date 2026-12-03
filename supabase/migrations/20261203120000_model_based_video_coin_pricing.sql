-- Model-specific Video Coin pricing. 1 Video Coin = INR 1; 20% margin.
-- FX rate seeded at INR 93/USD (update video_pricing_settings as market rates change).
-- Magic Hour USD rates use documented credit/sec x conservative prepaid API credit rate $0.0025.
create table if not exists public.video_model_pricing (
  model_id text not null,
  resolution text not null,
  usd_per_second numeric(14,6) not null check (usd_per_second > 0),
  enabled boolean not null default true,
  updated_at timestamptz not null default now(),
  primary key (model_id, resolution)
);
create table if not exists public.video_pricing_settings (
  singleton boolean primary key default true check (singleton),
  usd_inr_rate numeric(12,6) not null check (usd_inr_rate > 0),
  margin_percent numeric(6,3) not null check (margin_percent >= 0),
  updated_at timestamptz not null default now()
);
insert into public.video_pricing_settings(singleton,usd_inr_rate,margin_percent)
values(true,93.00,20)
on conflict(singleton) do update set margin_percent=excluded.margin_percent, updated_at=now();

alter table public.video_credit_reservations
  add column if not exists coins_reserved integer not null default 1 check (coins_reserved >= 1),
  add column if not exists model_id text,
  add column if not exists duration_seconds integer,
  add column if not exists resolution text,
  add column if not exists estimated_cost_inr numeric(14,4);

alter table public.video_model_pricing enable row level security;
alter table public.video_pricing_settings enable row level security;
revoke all on public.video_model_pricing from anon, authenticated;
revoke all on public.video_pricing_settings from anon, authenticated;

insert into public.video_model_pricing(model_id,resolution,usd_per_second) values
('ltx-2.5','480p',0.060000),('ltx-2.5','720p',0.120000),('ltx-2.5','1080p',0.180000),
('minimax-h3','480p',0.060000),('minimax-h3','720p',0.120000),('minimax-h3','1080p',0.180000),
('kling-3.0','720p',0.210000),('kling-3.0','1080p',0.270000),('kling-3.0','4k',0.720000),
('kling-4.0','720p',0.200000),('kling-4.0','1080p',0.300000),
('seedance-2.0-mini','480p',0.120000),('seedance-2.0-mini','720p',0.300000),
('wan-3.0','480p',0.120000),('wan-3.0','720p',0.240000),('wan-3.0','1080p',0.450000),
('seedance-1.5','480p',0.150000),('seedance-1.5','720p',0.300000),('seedance-1.5','1080p',0.450000),
('veo3.1-lite','720p',0.180000),('veo3.1-lite','1080p',0.240000),
('minimax-h3-max-turbo','480P',0.025000),('minimax-h3-max-turbo','768P',0.040000),('minimax-h3-max-turbo','1080P',0.080000),
('grok-imagine-video','480p',0.050000),('grok-imagine-video','720p',0.070000),
('heygen-video','480p',0.020000),('heygen-video','768p',0.020000),('heygen-video','1080p',0.060000),('heygen-video','2k',0.060000)
on conflict(model_id,resolution) do update set usd_per_second=excluded.usd_per_second,enabled=true,updated_at=now();

create or replace function public.quote_video_credit(p_model_id text,p_duration_seconds integer,p_resolution text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_rate numeric; v_fx numeric; v_margin numeric; v_usd numeric; v_cost numeric; v_charge numeric; v_coins integer;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if p_duration_seconds is null or p_duration_seconds < 1 or p_duration_seconds > 60 then raise exception 'Invalid video duration'; end if;
 select usd_per_second into v_rate from public.video_model_pricing where model_id=p_model_id and resolution=p_resolution and enabled=true;
 if not found then raise exception 'Pricing is not configured for this model and resolution'; end if;
 select usd_inr_rate,margin_percent into v_fx,v_margin from public.video_pricing_settings where singleton=true;
 if not found then raise exception 'Video pricing settings are unavailable'; end if;
 v_usd:=v_rate*p_duration_seconds; v_cost:=v_usd*v_fx; v_charge:=v_cost*(1+(v_margin/100)); v_coins:=greatest(1,ceil(v_charge)::integer);
 return jsonb_build_object('model_id',p_model_id,'duration_seconds',p_duration_seconds,'resolution',p_resolution,'provider_cost_usd',round(v_usd,4),'provider_cost_inr',round(v_cost,2),'margin_percent',v_margin,'charge_inr',round(v_charge,2),'coins_required',v_coins,'usd_inr_rate',v_fx);
end; $$;

create or replace function public.reserve_video_credit(p_model_id text,p_duration_seconds integer,p_resolution text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_user_id uuid:=auth.uid(); v_balance integer; v_old record; v_reservation uuid; v_quote jsonb; v_coins integer; v_cost numeric;
begin
 if v_user_id is null then raise exception 'Authentication required'; end if;
 v_quote:=public.quote_video_credit(p_model_id,p_duration_seconds,p_resolution);
 v_coins:=(v_quote->>'coins_required')::integer; v_cost:=(v_quote->>'charge_inr')::numeric;
 for v_old in select id,coins_reserved from public.video_credit_reservations where user_id=v_user_id and status='pending' and created_at < now()-interval '1 hour' for update
 loop
   update public.video_credit_reservations set status='refunded',completed_at=now() where id=v_old.id;
   update public.user_video_credits set balance=balance+v_old.coins_reserved,updated_at=now() where user_id=v_user_id;
 end loop;
 update public.user_video_credits set balance=balance-v_coins,updated_at=now() where user_id=v_user_id and balance>=v_coins returning balance into v_balance;
 if not found then raise exception 'Not enough Video Coins. This video needs % Video Coins. Earn Ad Coins and convert 100 into 5 Video Coins.',v_coins; end if;
 insert into public.video_credit_reservations(user_id,status,coins_reserved,model_id,duration_seconds,resolution,estimated_cost_inr)
 values(v_user_id,'pending',v_coins,p_model_id,p_duration_seconds,p_resolution,v_cost) returning id into v_reservation;
 return jsonb_build_object('reservation_id',v_reservation,'video_coins_balance',v_balance,'coins_reserved',v_coins,'charge_inr',v_cost,'pricing',v_quote);
end; $$;

create or replace function public.refund_video_credit(p_reservation_id uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_user_id uuid; v_coins integer;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 update public.video_credit_reservations set status='refunded',completed_at=now()
 where id=p_reservation_id and user_id=auth.uid() and status='pending'
 returning user_id,coins_reserved into v_user_id,v_coins;
 if not found then return false; end if;
 update public.user_video_credits set balance=balance+v_coins,updated_at=now() where user_id=v_user_id;
 return true;
end; $$;
revoke all on function public.quote_video_credit(text,integer,text) from public,anon;
revoke all on function public.reserve_video_credit(text,integer,text) from public,anon;
revoke all on function public.refund_video_credit(uuid) from public,anon;
grant execute on function public.quote_video_credit(text,integer,text) to authenticated;
grant execute on function public.reserve_video_credit(text,integer,text) to authenticated;
grant execute on function public.refund_video_credit(uuid) to authenticated;

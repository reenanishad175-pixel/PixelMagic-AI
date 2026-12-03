alter table public.video_pricing_settings
  add column if not exists provider_credit_usd numeric(14,8) not null default 0.00250000;

alter table public.video_credit_reservations
  add column if not exists operation_type text not null default 'generation';

create or replace function public.quote_video_edit_credit(
  p_user_id uuid,
  p_model_id text,
  p_duration_seconds integer,
  p_resolution text,
  p_provider_credits integer
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_fx numeric;
  v_margin numeric;
  v_credit_usd numeric;
  v_cost numeric;
  v_charge numeric;
  v_coins integer;
begin
  if p_user_id is null then raise exception 'Authentication required'; end if;
  if p_model_id not in ('ltx-2.5','wan-3.0','kling-4.0') then
    raise exception 'This model does not support AI video editing';
  end if;
  if p_duration_seconds is null or p_duration_seconds<1 or p_duration_seconds>60 then
    raise exception 'Invalid video duration';
  end if;
  if p_provider_credits is null or p_provider_credits<1 or p_provider_credits>10000000 then
    raise exception 'Invalid provider estimate';
  end if;
  select usd_inr_rate,margin_percent,provider_credit_usd
    into v_fx,v_margin,v_credit_usd
    from public.video_pricing_settings where singleton=true;
  if not found then raise exception 'Video pricing settings are unavailable'; end if;
  v_cost:=p_provider_credits*v_credit_usd*v_fx;
  v_charge:=v_cost*(1+(v_margin/100));
  v_coins:=greatest(1,ceil(v_charge)::integer);
  return jsonb_build_object(
    'model_id',p_model_id,
    'operation_type','edit_video',
    'duration_seconds',p_duration_seconds,
    'resolution',p_resolution,
    'provider_credits',p_provider_credits,
    'provider_cost_inr',round(v_cost,2),
    'charge_inr',round(v_charge,2),
    'coins_required',v_coins
  );
end;
$$;

create or replace function public.reserve_video_edit_credit(
  p_user_id uuid,
  p_model_id text,
  p_duration_seconds integer,
  p_resolution text,
  p_provider_credits integer
) returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_balance integer;
  v_old record;
  v_reservation uuid;
  v_quote jsonb;
  v_coins integer;
  v_cost numeric;
begin
  if p_user_id is null then raise exception 'Authentication required'; end if;
  v_quote:=public.quote_video_edit_credit(
    p_user_id,p_model_id,p_duration_seconds,p_resolution,p_provider_credits
  );
  v_coins:=(v_quote->>'coins_required')::integer;
  v_cost:=(v_quote->>'charge_inr')::numeric;

  for v_old in
    select id,coins_reserved
    from public.video_credit_reservations
    where user_id=p_user_id and status='pending'
      and created_at<now()-interval '1 hour'
    for update
  loop
    update public.video_credit_reservations
      set status='refunded',completed_at=now()
      where id=v_old.id;
    update public.user_video_credits
      set balance=balance+v_old.coins_reserved,updated_at=now()
      where user_id=p_user_id;
  end loop;

  update public.user_video_credits
    set balance=balance-v_coins,updated_at=now()
    where user_id=p_user_id and balance>=v_coins
    returning balance into v_balance;
  if not found then
    raise exception 'Not enough Video Coins. This edit needs % Video Coins.',v_coins;
  end if;

  insert into public.video_credit_reservations(
    user_id,status,coins_reserved,model_id,duration_seconds,resolution,
    estimated_cost_inr,audio_enabled,operation_type
  ) values(
    p_user_id,'pending',v_coins,p_model_id,p_duration_seconds,p_resolution,
    v_cost,false,'edit_video'
  ) returning id into v_reservation;

  return jsonb_build_object(
    'reservation_id',v_reservation,
    'video_coins_balance',v_balance,
    'coins_reserved',v_coins,
    'charge_inr',v_cost,
    'provider_credits',p_provider_credits,
    'operation_type','edit_video'
  );
end;
$$;

revoke all on function public.quote_video_edit_credit(uuid,text,integer,text,integer) from public,anon,authenticated;
revoke all on function public.reserve_video_edit_credit(uuid,text,integer,text,integer) from public,anon,authenticated;
grant execute on function public.quote_video_edit_credit(uuid,text,integer,text,integer) to service_role;
grant execute on function public.reserve_video_edit_credit(uuid,text,integer,text,integer) to service_role;

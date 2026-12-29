-- =====================================================================
--  와글 공용 DB · 4. 게임 규칙 함수 (프리덤 · 상점 · 보드판 · 관리자 도구) + 실행 권한
-- =====================================================================

-- =====================================================================
--  RPC : 프리덤(시간대 함께 참여)
--   settings.checkin = {"slot_minutes":60, "backfill_hours":48,
--                       "solo":{"kind":"trait_b","code":"phoenix","monthly_limit":3}}
--   같은 slot·같은 팀 2명 이상 → 쿠폰 (activity_types code=checkin 의 coupon_delta, 기본 1) 1번
--   혼자 인정(solo) → 그 사람 몫으로 1번
--   checkin_block 효과가 있으면 막힘, checkin_double 효과가 있으면 2배
-- =====================================================================
create function event.check_in(p_event bigint, p_slots timestamptz[], p_solo boolean default false)
returns jsonb
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me      bigint := club.my_member_id();
    p       event.event_participants;
    s       jsonb;
    ch      event.characters%rowtype;
    slot_m  int;
    back_h  int;
    coupon  int;
    solo_left int;
    sl      timestamptz;
    cnt     int;
    key     text;
    amt     int;
    out     jsonb := '[]'::jsonb;
    ins     int;
    got     int;
    tz      text := event.event_tz(p_event);
begin
    p := event.assert_player(p_event);
    select settings -> 'checkin' into s from event.events where event_id = p_event;
    s := coalesce(s, '{}'::jsonb);
    slot_m := coalesce((s ->> 'slot_minutes')::int, 60);
    back_h := coalesce((s ->> 'backfill_hours')::int, 48);
    coupon := coalesce((select coupon_delta from event.activity_types where event_id = p_event and code = 'checkin'), 1);
    if p_slots is null or cardinality(p_slots) = 0 then raise exception '시간을 골라주세요'; end if;
    if cardinality(p_slots) > 24 then raise exception '한 번에 24개까지 고를 수 있어요'; end if;

    if p_solo then
        select * into ch from event.characters where event_id = p_event and member_id = me;
        if s -> 'solo' is null or not found
           or (s -> 'solo' ->> 'kind' = 'trait_b' and ch.trait_b is distinct from s -> 'solo' ->> 'code')
           or (s -> 'solo' ->> 'kind' = 'trait_a' and ch.trait_a is distinct from s -> 'solo' ->> 'code') then
            raise exception '혼자 인정은 해당 속성 보유자만 쓸 수 있어요';
        end if;
    end if;

    for sl in select distinct unnest(p_slots) order by 1 loop
        -- 형식 검사
        if extract(epoch from (sl at time zone tz) - date_trunc('day', sl at time zone tz))::int % (slot_m * 60) <> 0 then
            out := out || jsonb_build_object('slot', sl, 'ok', false, 'reason', slot_m || '분 단위 시간만 고를 수 있어요'); continue;
        end if;
        if sl > now() then
            out := out || jsonb_build_object('slot', sl, 'ok', false, 'reason', '아직 오지 않은 시간이에요'); continue;
        end if;
        if sl < now() - make_interval(hours => back_h) then
            out := out || jsonb_build_object('slot', sl, 'ok', false, 'reason', back_h || '시간보다 지난 시간은 입력할 수 없어요'); continue;
        end if;
        if event.effect_active(p_event, 'checkin_block', p.team_id, me, sl) or event.effect_active(p_event, 'checkin_block', p.team_id, me) then
            out := out || jsonb_build_object('slot', sl, 'ok', false, 'reason', '방해 효과로 인증이 봉인된 시간이에요'); continue;
        end if;
        if p_solo then
            select count(*) into cnt from event.checkins
             where event_id = p_event and member_id = me and is_solo
               and event.event_month_start(p_event, slot) = event.event_month_start(p_event, sl);
            solo_left := coalesce((s -> 'solo' ->> 'monthly_limit')::int, 3) - cnt;
            if solo_left <= 0 then
                out := out || jsonb_build_object('slot', sl, 'ok', false, 'reason', '혼자 인정은 이번 달 모두 썼어요'); continue;
            end if;
        end if;

        -- 같은 팀·같은 시간대 동시 입력 직렬화
        perform pg_advisory_xact_lock(hashtextextended('checkin:' || p_event || ':' || p.team_id || ':' || sl, 0));

        insert into event.checkins (event_id, member_id, team_id, slot, is_solo)
        values (p_event, me, p.team_id, sl, p_solo)
        on conflict (event_id, member_id, slot) do nothing;
        get diagnostics ins = row_count;
        if ins = 0 then
            out := out || jsonb_build_object('slot', sl, 'ok', false, 'reason', '이미 참여한 시간이에요'); continue;
        end if;

        select count(*) into cnt from event.checkins where event_id = p_event and team_id = p.team_id and slot = sl and not is_solo;
        key := null;
        if p_solo then key := to_char(sl at time zone tz, 'YYYY-MM-DD"T"HH24:MI') || ':solo:' || me;
        elsif cnt >= 2 then key := to_char(sl at time zone tz, 'YYYY-MM-DD"T"HH24:MI') || ':team:' || p.team_id;
        end if;
        got := 0;
        if key is not null then
            amt := coupon * case when event.effect_active(p_event, 'checkin_double', p.team_id, null, sl)
                                   or event.effect_active(p_event, 'checkin_double', p.team_id, null) then 2 else 1 end;
            insert into event.activity_logs (event_id, team_id, member_id, activity_code, coupon_delta, ref_key, memo, created_by)
            values (p_event, p.team_id, case when p_solo then me end, 'checkin', amt, key,
                    case when p_solo then '혼자 인정 프리덤' else '같은 시간 ' || cnt || '명' end, me)
            on conflict do nothing;
            get diagnostics got = row_count;
            if got > 0 then got := amt; end if;
        end if;
        out := out || jsonb_build_object('slot', sl, 'ok', true, 'team_count', cnt, 'rewarded', got);
    end loop;

    perform event.refresh_level(p_event, me);
    return out;
end $$;

-- 프리덤 기록 취소 (본인 30분 안 / 관리자). 짝이 깨지면 받은 쿠폰도 취소
create function event.cancel_checkin(p_checkin_id bigint, p_reason text default null)
returns void
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    c   event.checkins%rowtype;
    cnt int;
    tz  text;
begin
    select * into c from event.checkins where id = p_checkin_id;
    if not found then raise exception '기록이 없어요'; end if;
    if not (event.is_event_manager(c.event_id) or (c.member_id = club.my_member_id() and c.created_at > now() - interval '30 minutes')) then
        raise exception '본인 기록은 30분 안에만 취소할 수 있어요';
    end if;
    tz := event.event_tz(c.event_id);
    perform pg_advisory_xact_lock(hashtextextended('checkin:' || c.event_id || ':' || c.team_id || ':' || c.slot, 0));
    delete from event.checkins where id = p_checkin_id;
    if c.is_solo then
        update event.activity_logs set canceled_at = now(), canceled_by = club.my_member_id(), cancel_reason = coalesce(p_reason, '프리덤 취소')
         where event_id = c.event_id and activity_code = 'checkin' and canceled_at is null
           and ref_key = to_char(c.slot at time zone tz, 'YYYY-MM-DD"T"HH24:MI') || ':solo:' || c.member_id;
    else
        select count(*) into cnt from event.checkins where event_id = c.event_id and team_id = c.team_id and slot = c.slot and not is_solo;
        if cnt < 2 then
            update event.activity_logs set canceled_at = now(), canceled_by = club.my_member_id(), cancel_reason = coalesce(p_reason, '프리덤 취소로 2명 미만')
             where event_id = c.event_id and activity_code = 'checkin' and canceled_at is null
               and ref_key = to_char(c.slot at time zone tz, 'YYYY-MM-DD"T"HH24:MI') || ':team:' || c.team_id;
        end if;
    end if;
end $$;

-- =====================================================================
--  RPC : 상점
--   settings.shop = {"open_days":[0,2], "force_open":false,
--                    "low_seq_max":2, "low_seq_monthly_limit":1}
--   open_days : 0=일 ~ 6=토 (이벤트 시간대 기준). 비우면 매일
--   low_seq_* : 팀 내 순번(학년) low_seq_max 이하는 한 달 low_seq_monthly_limit 번만 구매
-- =====================================================================
create function event.buy_item(p_event bigint, p_item bigint)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me     bigint := club.my_member_id();
    p      event.event_participants;
    s      jsonb;
    it     event.items%rowtype;
    dow    int;
    sold   int;
    used   int;
    bal    int;
    inv    bigint;
begin
    p := event.assert_player(p_event);
    select coalesce(settings -> 'shop', '{}'::jsonb) into s from event.events where event_id = p_event;

    dow := extract(dow from now() at time zone event.event_tz(p_event))::int;
    if jsonb_typeof(s -> 'open_days') = 'array' and jsonb_array_length(s -> 'open_days') > 0
       and not (s -> 'open_days') @> to_jsonb(dow) and not coalesce((s ->> 'force_open')::boolean, false) then
        raise exception '오늘은 가게가 쉬는 날이에요';
    end if;

    perform pg_advisory_xact_lock(hashtextextended('team:' || p_event || ':' || p.team_id, 0));
    select * into it from event.items where event_id = p_event and item_id = p_item for update;
    if not found then raise exception '아이템이 없어요'; end if;
    if not it.on_sale or it.price is null then raise exception '판매 중이 아니에요'; end if;
    if (it.sale_from is not null and now() < it.sale_from) or (it.sale_to is not null and now() > it.sale_to) then
        raise exception '판매 기간이 아니에요';
    end if;
    if it.stock_limit is not null then
        select count(*) into sold from event.team_inventory where event_id = p_event and item_id = p_item and source = 'purchase';
        if sold >= it.stock_limit then raise exception '품절이에요'; end if;
    end if;
    if (s ->> 'low_seq_max') is not null and p.team_seq is not null and p.team_seq <= (s ->> 'low_seq_max')::int then
        select count(*) into used from event.activity_logs
         where event_id = p_event and member_id = me and activity_code = 'purchase' and canceled_at is null
           and created_at >= event.event_month_start(p_event);
        if used >= coalesce((s ->> 'low_seq_monthly_limit')::int, 1) then
            raise exception '%학년 이하는 한 달에 %번만 살 수 있어요 (부모님 서명)', s ->> 'low_seq_max', coalesce((s ->> 'low_seq_monthly_limit')::int, 1);
        end if;
    end if;

    bal := event.team_balance(p_event, p.team_id);
    if bal < it.price then raise exception '쿠폰이 부족해요 (보유 %, 필요 %)', bal, it.price; end if;

    insert into event.team_inventory (event_id, team_id, item_id, source, acquired_by)
    values (p_event, p.team_id, p_item, 'purchase', me) returning id into inv;
    insert into event.activity_logs (event_id, team_id, member_id, activity_code, inventory_id, coupon_delta, memo, created_by)
    values (p_event, p.team_id, me, 'purchase', inv, -it.price, it.name, me);
    return inv;
end $$;

-- 아이템 사용
--   items.effect 예
--     {"effect":"checkin_block","target":"other_teams","minutes":60}   어둠의 가루
--     {"effect":"checkin_block","target":"member","minutes":180}       스투페파이
--     {"effect":"checkin_double","target":"own_team","until":"day_end"} 루모스 맥시마
--     {"effect":"clear","code":"petrified","target":"own_member"}      맨드레이크 회복약
--     {"target":"member"} / {"target":"team"} / {"target":"own_member"} 효과 없이 대상만 기록
create function event.use_item(p_inventory_id bigint, p_target_team bigint default null, p_target_member bigint default null,
                                p_note text default null)
returns jsonb
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me   bigint := club.my_member_id();
    inv  event.team_inventory%rowtype;
    it   event.items%rowtype;
    p    event.event_participants;
    ef   jsonb;
    tgt  text;
    tteam bigint;
    ends timestamptz;
    n    int := 0;
begin
    select * into inv from event.team_inventory where id = p_inventory_id for update;
    if not found then raise exception '아이템이 없어요'; end if;
    p := event.assert_player(inv.event_id);
    if inv.team_id <> p.team_id then raise exception '우리 팀 아이템만 쓸 수 있어요'; end if;
    if inv.used_at is not null then raise exception '이미 사용한 아이템이에요'; end if;
    select * into it from event.items where event_id = inv.event_id and item_id = inv.item_id;
    if it.kind <> 'consumable' then raise exception '증표는 사용하는 아이템이 아니에요'; end if;
    ef := coalesce(it.effect, '{}'::jsonb);
    tgt := ef ->> 'target';

    if p_target_member is not null then
        select team_id into tteam from event.event_participants where event_id = inv.event_id and member_id = p_target_member;
        if tteam is null then raise exception '대상이 이벤트 참가자가 아니에요'; end if;
        p_target_team := tteam;
    end if;
    if p_target_team is not null and not exists (select 1 from event.teams where event_id = inv.event_id and team_id = p_target_team) then
        raise exception '대상 팀이 없어요';
    end if;
    if tgt = 'member' and (p_target_member is null or tteam = p.team_id) then raise exception '다른 팀 멤버를 대상으로 골라주세요'; end if;
    if tgt = 'team' and (p_target_team is null or p_target_team = p.team_id) then raise exception '다른 팀을 대상으로 골라주세요'; end if;
    if tgt = 'own_member' and (p_target_member is null or tteam <> p.team_id) then raise exception '우리 팀 멤버를 대상으로 골라주세요'; end if;

    update event.team_inventory
       set used_at = now(), used_by = me, target_team_id = p_target_team, target_member_id = p_target_member,
           use_note = nullif(btrim(p_note), '')
     where id = p_inventory_id;

    if ef ->> 'effect' in ('checkin_block', 'checkin_double') then
        ends := case when ef ->> 'until' = 'day_end' then event.event_day_start(inv.event_id) + interval '1 day'
                     else now() + make_interval(mins => coalesce((ef ->> 'minutes')::int, 60)) end;
        if tgt = 'other_teams' then
            insert into event.participant_effects (event_id, effect_code, target_team_id, inventory_id, ends_at, note, created_by)
            select inv.event_id, ef ->> 'effect', t.team_id, inv.id, ends, it.name, me
              from event.teams t where t.event_id = inv.event_id and t.team_id <> p.team_id;
        elsif tgt = 'own_team' then
            insert into event.participant_effects (event_id, effect_code, target_team_id, inventory_id, ends_at, note, created_by)
            values (inv.event_id, ef ->> 'effect', p.team_id, inv.id, ends, it.name, me);
        elsif tgt in ('member', 'own_member') then
            insert into event.participant_effects (event_id, effect_code, target_member_id, inventory_id, ends_at, note, created_by)
            values (inv.event_id, ef ->> 'effect', p_target_member, inv.id, ends, it.name, me);
        elsif tgt = 'team' then
            insert into event.participant_effects (event_id, effect_code, target_team_id, inventory_id, ends_at, note, created_by)
            values (inv.event_id, ef ->> 'effect', p_target_team, inv.id, ends, it.name, me);
        end if;
        get diagnostics n = row_count;
    elsif ef ->> 'effect' = 'clear' then
        update event.participant_effects
           set cleared_at = now(), cleared_by = me, note = coalesce(note, '') || ' · ' || it.name || '(으)로 해제'
         where event_id = inv.event_id and effect_code = ef ->> 'code' and cleared_at is null
           and target_member_id = p_target_member and (ends_at is null or ends_at > now());
        get diagnostics n = row_count;
    end if;

    return jsonb_build_object('inventory_id', inv.id, 'item', it.name, 'effects', n);
end $$;

-- 방해 아이템 결과 판정 (관리자). 성공 시 settings.attack_success_bonus 지급
--   {"team_code":"slytherin","stat":"mana","value":1}  → 슬리데린 공격 성공 시 슬리데린 전원 기본마력 +1
create function event.resolve_item_use(p_inventory_id bigint, p_result text)
returns int
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    inv event.team_inventory%rowtype;
    it  event.items%rowtype;
    b   jsonb;
    n   int := 0;
begin
    select * into inv from event.team_inventory where id = p_inventory_id for update;
    if not found then raise exception '아이템이 없어요'; end if;
    perform event.assert_manager(inv.event_id);
    if inv.used_at is null then raise exception '아직 사용하지 않은 아이템이에요'; end if;
    if p_result is not null and p_result not in ('success', 'failed', 'blocked') then raise exception '결과 값이 잘못됐어요'; end if;
    select * into it from event.items where event_id = inv.event_id and item_id = inv.item_id;

    update event.team_inventory set result = p_result, resolved_by = club.my_member_id(), resolved_at = now() where id = inv.id;

    -- 예전에 준 보너스는 일단 취소하고, success 면 다시 지급
    update event.activity_logs set canceled_at = now(), canceled_by = club.my_member_id(), cancel_reason = '판정 변경'
     where event_id = inv.event_id and activity_code = 'bonus' and canceled_at is null and inventory_id = inv.id;

    select settings -> 'attack_success_bonus' into b from event.events where event_id = inv.event_id;
    if p_result = 'success' and it.effect_type = 'attack' and b is not null and event.is_stat(inv.event_id, b ->> 'stat')
       and exists (select 1 from event.teams where event_id = inv.event_id and team_id = inv.team_id and code = b ->> 'team_code') then
        insert into event.activity_logs (event_id, team_id, member_id, activity_code, inventory_id, stat_code, stat_delta, stat_source, memo, created_by)
        select inv.event_id, inv.team_id, ep.member_id, 'bonus', inv.id, b ->> 'stat', coalesce((b ->> 'value')::int, 1), 'bonus',
               it.name || ' 공격 성공 보너스', club.my_member_id()
          from event.event_participants ep where ep.event_id = inv.event_id and ep.team_id = inv.team_id;
        get diagnostics n = row_count;
    end if;
    return n;
end $$;

-- =====================================================================
--  RPC : 보드판 (체스판 영토전)
--   우리 팀 칸과 맞닿은(8방향) 칸만 점령 가능. 본진은 점령 불가
--   칸에 고정 미션이 있으면 그 미션, 없으면 board 미션 중 하나 (같은 팀은 같은 미션 1번)
-- =====================================================================
create function event.capture_cell(p_event bigint, p_coord text, p_mission bigint default null, p_note text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me    bigint := club.my_member_id();
    p     event.event_participants;
    c     event.board_cells%rowtype;
    m     event.missions%rowtype;
    col   int;
    rw    int;
    near  boolean;
    cap   bigint;
begin
    p := event.assert_player(p_event);
    perform pg_advisory_xact_lock(hashtextextended('board:' || p_event, 0));
    select * into c from event.board_cells where event_id = p_event and coord = upper(p_coord) for update;
    if not found then raise exception '없는 칸이에요'; end if;
    if c.is_base then raise exception '본진은 점령할 수 없어요'; end if;
    if c.owner_team_id = p.team_id then raise exception '이미 우리 팀 칸이에요'; end if;

    col := ascii(substr(c.coord, 1, 1));
    rw  := substr(c.coord, 2)::int;
    select exists (
        select 1 from event.board_cells n
         where n.event_id = p_event and n.owner_team_id = p.team_id and n.coord <> c.coord
           and abs(ascii(substr(n.coord, 1, 1)) - col) <= 1 and abs(substr(n.coord, 2)::int - rw) <= 1) into near;
    if not near then raise exception '우리 팀 칸과 맞닿은 칸만 점령할 수 있어요'; end if;

    if c.mission_id is not null then
        if p_mission is not null and p_mission <> c.mission_id then raise exception '이 칸은 정해진 미션으로만 점령할 수 있어요'; end if;
        p_mission := c.mission_id;
    end if;
    if p_mission is null then raise exception '완료한 미션을 골라주세요'; end if;
    select * into m from event.missions where event_id = p_event and mission_id = p_mission;
    if not found or m.type <> 'board' or not m.is_active then raise exception '보드판 미션이 아니에요'; end if;
    if exists (select 1 from event.board_captures where event_id = p_event and team_id = p.team_id
                and mission_id = p_mission and canceled_at is null) then
        raise exception '우리 팀이 이미 쓴 미션이에요. 다른 미션을 골라주세요';
    end if;

    insert into event.board_captures (event_id, coord, team_id, prev_team_id, member_id, mission_id, note)
    values (p_event, c.coord, p.team_id, c.owner_team_id, me, p_mission, nullif(btrim(p_note), ''))
    returning id into cap;
    update event.board_cells set owner_team_id = p.team_id, captured_at = now(), captured_by = me, updated_at = now()
     where event_id = p_event and coord = c.coord;

    if m.reward_kind <> 'none' then
        perform event.grant_reward(p_event, p.team_id, me, m, null, m.title || ' (' || c.coord || ')', 'mission');
    end if;
    return cap;
end $$;

-- 점령 취소 (관리자). 그 칸의 마지막 점령만 되돌릴 수 있음
create function event.cancel_capture(p_capture_id bigint)
returns void
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    cp event.board_captures%rowtype;
    prev event.board_captures%rowtype;
begin
    select * into cp from event.board_captures where id = p_capture_id for update;
    if not found or cp.canceled_at is not null then raise exception '점령 기록이 없어요'; end if;
    perform event.assert_manager(cp.event_id);
    if exists (select 1 from event.board_captures where event_id = cp.event_id and coord = cp.coord
                and canceled_at is null and created_at > cp.created_at) then
        raise exception '이 칸의 마지막 점령만 취소할 수 있어요';
    end if;
    update event.board_captures set canceled_at = now() where id = cp.id;
    select * into prev from event.board_captures where event_id = cp.event_id and coord = cp.coord and canceled_at is null
     order by created_at desc limit 1;
    update event.board_cells set owner_team_id = cp.prev_team_id, captured_at = prev.created_at, captured_by = prev.member_id, updated_at = now()
     where event_id = cp.event_id and coord = cp.coord;
    update event.activity_logs set canceled_at = now(), canceled_by = club.my_member_id(), cancel_reason = '점령 취소'
     where event_id = cp.event_id and mission_id = cp.mission_id and team_id = cp.team_id and activity_code = 'mission'
       and canceled_at is null and memo like '%(' || cp.coord || ')';
end $$;

-- =====================================================================
--  RPC : 관리자 도구
-- =====================================================================
create function event.adjust_coupons(p_event bigint, p_team bigint, p_delta int, p_memo text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare id bigint;
begin
    perform event.assert_manager(p_event);
    if coalesce(p_delta, 0) = 0 then raise exception '0이 아닌 값을 넣어주세요'; end if;
    insert into event.activity_logs (event_id, team_id, activity_code, coupon_delta, memo, created_by)
    values (p_event, p_team, 'adjust', p_delta, nullif(btrim(p_memo), ''), club.my_member_id()) returning activity_logs.id into id;
    return id;
end $$;

create function event.grant_item(p_event bigint, p_team bigint, p_item bigint, p_note text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare inv bigint;
begin
    perform event.assert_manager(p_event);
    insert into event.team_inventory (event_id, team_id, item_id, source, acquired_by, use_note)
    values (p_event, p_team, p_item, 'admin', club.my_member_id(), null) returning id into inv;
    insert into event.activity_logs (event_id, team_id, activity_code, inventory_id, memo, created_by)
    values (p_event, p_team, 'grant_item', inv,
            (select name from event.items where event_id = p_event and item_id = p_item) || coalesce(' · ' || nullif(btrim(p_note), ''), ''),
            club.my_member_id());
    return inv;
end $$;

create function event.grant_stat(p_event bigint, p_member bigint, p_stat text, p_delta int, p_memo text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    team bigint;
    id bigint;
begin
    perform event.assert_manager(p_event);
    if not event.is_stat(p_event, p_stat) then raise exception '없는 능력치예요'; end if;
    if coalesce(p_delta, 0) = 0 then raise exception '0이 아닌 값을 넣어주세요'; end if;
    select team_id into team from event.event_participants where event_id = p_event and member_id = p_member;
    if team is null then raise exception '팀 배정된 참가자가 아니에요'; end if;
    insert into event.activity_logs (event_id, team_id, member_id, activity_code, stat_code, stat_delta, stat_source, memo, created_by)
    values (p_event, team, p_member, 'adjust', p_stat, p_delta, 'admin', nullif(btrim(p_memo), ''), club.my_member_id())
    returning activity_logs.id into id;
    return id;
end $$;

-- 장부 한 줄 취소 (관리자 / 본인이 직접 입력한 줄은 30분 안)
--   구매 취소: 아직 안 쓴 아이템이면 창고에서 빼고 쿠폰 환불
create function event.cancel_log(p_log_id bigint, p_reason text default null)
returns void
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    l event.activity_logs%rowtype;
    inv event.team_inventory%rowtype;
    me bigint := club.my_member_id();
begin
    select * into l from event.activity_logs where id = p_log_id for update;
    if not found or l.canceled_at is not null then raise exception '기록이 없어요'; end if;
    if not (event.is_event_manager(l.event_id)
            or (l.created_by = me and l.member_id = me and l.created_at > now() - interval '30 minutes'
                and l.activity_code not in ('purchase', 'checkin', 'levelup', 'bonus', 'adjust', 'grant_item'))) then
        raise exception '본인이 입력한 기록만 30분 안에 취소할 수 있어요';
    end if;
    if l.activity_code in ('purchase', 'grant_item') and l.inventory_id is not null then
        select * into inv from event.team_inventory where id = l.inventory_id for update;
        if inv.used_at is not null then raise exception '이미 사용한 아이템이라 취소할 수 없어요'; end if;
        update event.activity_logs set inventory_id = null where inventory_id = inv.id;
        delete from event.team_inventory where id = inv.id;
    end if;
    update event.activity_logs set canceled_at = now(), canceled_by = me, cancel_reason = nullif(btrim(p_reason), '')
     where id = p_log_id;
end $$;

-- 상태 효과 걸기 / 풀기 (관리자) — 석화, 디멘터 등
create function event.set_effect(p_event bigint, p_code text, p_team bigint default null, p_member bigint default null,
                                  p_minutes int default null, p_note text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare id bigint;
begin
    perform event.assert_manager(p_event);
    if p_team is null and p_member is null then raise exception '대상 팀이나 멤버를 골라주세요'; end if;
    insert into event.participant_effects (event_id, effect_code, target_team_id, target_member_id, ends_at, note, created_by)
    values (p_event, p_code, p_team, p_member, case when p_minutes is not null then now() + make_interval(mins => p_minutes) end,
            nullif(btrim(p_note), ''), club.my_member_id())
    returning participant_effects.id into id;
    return id;
end $$;

create function event.clear_effect(p_effect_id bigint)
returns void
language plpgsql security definer set search_path = club, event, extensions as $$
declare e bigint;
begin
    select event_id into e from event.participant_effects where id = p_effect_id;
    if e is null then raise exception '효과가 없어요'; end if;
    perform event.assert_manager(e);
    update event.participant_effects set cleared_at = now(), cleared_by = club.my_member_id() where id = p_effect_id and cleared_at is null;
end $$;

-- =====================================================================
--  함수 실행 권한
--   내부 도우미(refresh_level, grant_reward, assert_*)는 외부에서 직접 못 부름
-- =====================================================================
revoke execute on all functions in schema club from public, anon;
revoke execute on all functions in schema event from public, anon;

grant execute on function
    club.my_member_id(), club.has_perm(text), club.is_member(),
    club.list_claimable_members(), club.my_account(), club.request_account(text, bigint, text),
    club.decide_account(uuid, boolean, bigint, text, text), club.upsert_member(bigint, text, text, text, text),
    club.unlink_member_account(bigint), club.set_member_role(bigint, text),
    event.is_event_manager(bigint), event.can_view_event(bigint), event.my_team_id(bigint),
    event.event_tz(bigint), event.event_month_start(bigint, timestamptz), event.event_day_start(bigint, timestamptz),
    event.is_stat(bigint, text), event.effect_active(bigint, text, bigint, bigint, timestamptz),
    event.team_balances(bigint),
    event.submit_activity(bigint, text, text, bigint),
    event.claim_mission(bigint, bigint, text, text, bigint),
    event.award_mission(bigint, bigint, bigint, bigint, text, text),
    event.claim_ability(bigint, text, text, text, text, text),
    event.check_in(bigint, timestamptz[], boolean), event.cancel_checkin(bigint, text),
    event.buy_item(bigint, bigint), event.use_item(bigint, bigint, bigint, text), event.resolve_item_use(bigint, text),
    event.capture_cell(bigint, text, bigint, text), event.cancel_capture(bigint),
    event.adjust_coupons(bigint, bigint, int, text), event.grant_item(bigint, bigint, bigint, text),
    event.grant_stat(bigint, bigint, text, int, text), event.cancel_log(bigint, text),
    event.set_effect(bigint, text, bigint, bigint, int, text), event.clear_effect(bigint)
to authenticated;

-- Supabase 는 새 함수에 authenticated 실행 권한을 기본으로 주므로 내부 함수는 따로 회수
revoke execute on function
    event.team_balance(bigint, bigint), event.assert_player(bigint, bigint), event.assert_manager(bigint),
    event.refresh_level(bigint, bigint), event.grant_reward(bigint, bigint, bigint, event.missions, text, text, text),
    event.fn_events_created_by(), event.fn_participants_guard()
from authenticated;

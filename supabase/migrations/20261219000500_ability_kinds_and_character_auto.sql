-- =====================================================================
--  와글 공용 DB · 5. 능력 종류 확장 + 참가자 캐릭터 자동 생성
--
--  능력(abilities) 설정에 쓸 수 있는 키
--    points           : 능력치 점수 (고정)
--    points_by_month  : {"1":1,"3":2,"5":3} 월별 점수 (없는 달은 points)
--    dice             : [0,0,1,1,2,3]  서버가 하나를 무작위로 골라 점수로 (주사위)
--    coupon           : 능력치 대신 팀 쿠폰 지급 (월 능력 점수 상한에는 안 들어감)
--    monthly_max      : 한 달에 받을 수 있는 횟수
--    borrow           : ["trait_a:willow:A", ...] 다른 속성 능력 빌려 쓰기
--  점수·쿠폰이 모두 없으면 운영진이 처리하는 능력 (면역 등) — 직접 받기 불가
-- =====================================================================

create or replace function event.claim_ability(p_event bigint, p_kind text, p_code text, p_ability text, p_stat text,
                                                p_memo text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me     bigint := club.my_member_id();
    p      event.event_participants;
    ch     event.characters%rowtype;
    opt    event.event_options%rowtype;
    ab     jsonb;
    via    jsonb;
    via_key text;
    pts    int;
    cpn    int;
    used   int;
    cap    int;
    month_sum int;
    id     bigint;
    ms     timestamptz;
    mon    text;
    rolled boolean := false;
begin
    p := event.assert_player(p_event);
    if p_kind not in ('trait_a', 'trait_b') then raise exception '속성 종류가 잘못됐어요'; end if;
    select * into ch from event.characters where event_id = p_event and member_id = me;
    if not found then raise exception '아직 캐릭터(지팡이)가 없어요'; end if;
    select * into opt from event.event_options where event_id = p_event and kind = p_kind and code = p_code;
    if not found then raise exception '없는 속성이에요'; end if;
    select value into ab from jsonb_array_elements(coalesce(opt.config -> 'abilities', '[]'::jsonb)) where value ->> 'code' = p_ability;
    if ab is null then raise exception '없는 능력이에요'; end if;

    ms  := event.event_month_start(p_event);
    mon := extract(month from now() at time zone event.event_tz(p_event))::int::text;
    cpn := coalesce((ab ->> 'coupon')::int, 0);
    if jsonb_typeof(ab -> 'dice') = 'array' and jsonb_array_length(ab -> 'dice') > 0 then
        pts := (ab -> 'dice' ->> floor(random() * jsonb_array_length(ab -> 'dice'))::int)::int;
        rolled := true;
    else
        pts := coalesce((ab -> 'points_by_month' ->> mon)::int, (ab ->> 'points')::int, 0);
    end if;
    if pts <= 0 and cpn <= 0 and not rolled then raise exception '직접 받는 능력이 아니에요 (운영진이 처리)'; end if;
    if (pts > 0 or rolled) and cpn = 0 and not event.is_stat(p_event, p_stat) then raise exception '능력치를 골라주세요'; end if;

    -- 내 속성이 아니면 '빌리기' 능력으로만
    if (p_kind = 'trait_a' and ch.trait_a is distinct from p_code) or (p_kind = 'trait_b' and ch.trait_b is distinct from p_code) then
        select b.value, o.kind || ':' || o.code || ':' || (b.value ->> 'code') into via, via_key
          from event.event_options o, jsonb_array_elements(coalesce(o.config -> 'abilities', '[]'::jsonb)) b
         where o.event_id = p_event
           and ((o.kind = 'trait_a' and o.code = ch.trait_a) or (o.kind = 'trait_b' and o.code = ch.trait_b))
           and b.value -> 'borrow' ? (p_kind || ':' || p_code || ':' || p_ability)
         limit 1;
        if via is null then raise exception '내 지팡이 능력이 아니에요'; end if;
        select count(*) into used from event.activity_logs
         where event_id = p_event and member_id = me and activity_code = 'ability' and canceled_at is null
           and created_at >= ms and meta ->> 'via' = via_key;
        if used >= coalesce((via ->> 'monthly_max')::int, 1) then raise exception '능력 빌리기는 이번 달 이미 썼어요'; end if;
    end if;

    if ab ? 'monthly_max' then
        select count(*) into used from event.activity_logs
         where event_id = p_event and member_id = me and activity_code = 'ability' and canceled_at is null
           and created_at >= ms and meta ->> 'kind' = p_kind and meta ->> 'code' = p_code and meta ->> 'ability' = p_ability;
        if used >= (ab ->> 'monthly_max')::int then
            raise exception '「%」은(는) 이번 달 %번 모두 받았어요', ab ->> 'title', ab ->> 'monthly_max';
        end if;
    end if;

    if cpn = 0 then
        cap := (select (settings -> 'stats' ->> 'ability_monthly_cap')::int from event.events where event_id = p_event);
        if cap is not null then
            select coalesce(sum(stat_delta), 0) into month_sum from event.activity_logs
             where event_id = p_event and member_id = me and stat_source = 'ability' and canceled_at is null and created_at >= ms;
            if month_sum >= cap or (not rolled and month_sum + pts > cap) then
                raise exception '지팡이 능력 점수는 한 달 %점까지예요 (이번 달 %점 받음)', cap, month_sum;
            end if;
            pts := least(pts, cap - month_sum);   -- 주사위는 남은 만큼만
        end if;
    end if;

    insert into event.activity_logs (event_id, team_id, member_id, activity_code, coupon_delta, stat_code, stat_delta, stat_source, meta, memo, created_by)
    values (p_event, p.team_id, me, 'ability', cpn,
            case when cpn = 0 and pts > 0 then p_stat end, case when cpn = 0 then greatest(pts, 0) else 0 end,
            case when cpn = 0 and pts > 0 then 'ability' end,
            jsonb_build_object('kind', p_kind, 'code', p_code, 'ability', p_ability, 'via', via_key, 'dice', case when rolled then pts end),
            coalesce(nullif(btrim(p_memo), ''), opt.label || ' ' || p_ability || '. ' || (ab ->> 'title'))
              || case when rolled then ' 🎲 ' || pts else '' end, me)
    returning activity_logs.id into id;
    return id;
end $$;

-- 참가자가 생기면 빈 캐릭터를 같이 만든다 (기본 능력치 = settings.character.base_stats)
create function event.fn_participant_character() returns trigger
language plpgsql security definer set search_path = club, event, extensions as $$
begin
    insert into event.characters (event_id, member_id, base_stats)
    select new.event_id, new.member_id, coalesce(e.settings -> 'character' -> 'base_stats', '{}'::jsonb)
      from event.events e where e.event_id = new.event_id
    on conflict do nothing;
    return new;
end $$;
create trigger trg_participant_character after insert on event.event_participants
    for each row execute function event.fn_participant_character();

revoke execute on function event.fn_participant_character() from public, anon, authenticated;

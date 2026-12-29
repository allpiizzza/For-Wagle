-- =====================================================================
--  와글 공용 DB · 3. 이벤트 권한(RLS) + 게임 규칙 함수(RPC)
--
--  읽기   : 승인된 멤버는 진행 중 이벤트를 볼 수 있다 (draft 는 관리자만)
--           단, 다른 팀의 1회용 아이템과 구매 기록은 비공개
--  설정   : 이벤트 관리자는 팀·참가자·아이템·미션·코드표를 테이블에 직접 쓴다
--  게임   : 쿠폰·능력치·창고·프리덤·보드판은 아래 함수로만 바뀐다 (금액 위조 방지)
-- =====================================================================

-- =====================================================================
--  내부 도우미
-- =====================================================================
create function event.is_event_manager(p_event bigint) returns boolean
language sql stable security definer set search_path = club, event, extensions as $$
    select club.has_perm('event.manage_all')
        or exists (select 1 from event.event_participants p
                    where p.event_id = p_event and p.member_id = club.my_member_id() and p.event_role = 'manager');
$$;
comment on function event.is_event_manager(bigint) is '이 이벤트 관리자인지 (모임 권한 event.manage_all 또는 이벤트 역할 manager)';

create function event.can_view_event(p_event bigint) returns boolean
language sql stable security definer set search_path = club, event, extensions as $$
    select club.is_member()
       and exists (select 1 from event.events e where e.event_id = p_event
                    and (e.status <> 'draft' or event.is_event_manager(p_event)));
$$;

create function event.my_team_id(p_event bigint) returns bigint
language sql stable security definer set search_path = club, event, extensions as $$
    select team_id from event.event_participants
     where event_id = p_event and member_id = club.my_member_id();
$$;

create function event.event_tz(p_event bigint) returns text
language sql stable security definer set search_path = club, event, extensions as $$
    select coalesce((select settings ->> 'timezone' from event.events where event_id = p_event), 'Asia/Seoul');
$$;

-- 이벤트 시간대 기준 그 달 1일 0시
create function event.event_month_start(p_event bigint, p_at timestamptz default now()) returns timestamptz
language sql stable security definer set search_path = club, event, extensions as $$
    select date_trunc('month', p_at at time zone event.event_tz(p_event)) at time zone event.event_tz(p_event);
$$;

create function event.event_day_start(p_event bigint, p_at timestamptz default now()) returns timestamptz
language sql stable security definer set search_path = club, event, extensions as $$
    select date_trunc('day', p_at at time zone event.event_tz(p_event)) at time zone event.event_tz(p_event);
$$;

create function event.team_balance(p_event bigint, p_team bigint) returns int
language sql stable security definer set search_path = club, event, extensions as $$
    select coalesce(sum(coupon_delta), 0)::int from event.activity_logs
     where event_id = p_event and team_id = p_team and canceled_at is null;
$$;

create function event.is_stat(p_event bigint, p_code text) returns boolean
language sql stable security definer set search_path = club, event, extensions as $$
    select exists (select 1 from event.event_options where event_id = p_event and kind = 'stat' and code = p_code);
$$;

create function event.effect_active(p_event bigint, p_code text, p_team bigint, p_member bigint, p_at timestamptz default now())
returns boolean
language sql stable security definer set search_path = club, event, extensions as $$
    select exists (
        select 1 from event.participant_effects f
         where f.event_id = p_event and f.effect_code = p_code and f.cleared_at is null
           and f.starts_at <= p_at and (f.ends_at is null or f.ends_at > p_at)
           and ((p_team is not null and f.target_team_id = p_team) or (p_member is not null and f.target_member_id = p_member)));
$$;

-- 쓰기 가능 상태 확인 → 참가 정보 반환
--   active : 참가자·관리자 모두 / draft : 관리자만 / closed : 아무도
create function event.assert_player(p_event bigint, p_member bigint default null)
returns event.event_participants
language plpgsql stable security definer set search_path = club, event, extensions as $$
declare
    st  text;
    who bigint := coalesce(p_member, club.my_member_id());
    p   event.event_participants%rowtype;
begin
    if club.my_member_id() is null then raise exception '승인된 멤버만 할 수 있어요'; end if;
    select status into st from event.events where event_id = p_event;
    if st is null then raise exception '이벤트가 없어요'; end if;
    if st = 'closed' then raise exception '종료된 이벤트예요'; end if;
    if st = 'draft' and not event.is_event_manager(p_event) then raise exception '아직 시작 전인 이벤트예요'; end if;
    select * into p from event.event_participants where event_id = p_event and member_id = who;
    if not found then raise exception '이벤트 참가자가 아니에요'; end if;
    if p.team_id is null then raise exception '팀 배정 후에 할 수 있어요'; end if;
    return p;
end $$;

create function event.assert_manager(p_event bigint) returns void
language plpgsql stable security definer set search_path = club, event, extensions as $$
begin
    if not event.is_event_manager(p_event) then raise exception '이벤트 관리자만 할 수 있어요'; end if;
    if exists (select 1 from event.events where event_id = p_event and status = 'closed') then
        raise exception '종료된 이벤트예요';
    end if;
end $$;

-- =====================================================================
--  레벨업 (settings.levels / settings.level_overrides 기준, 자동)
--   levels: [{"level":2,"requires":{"transcribe":10},"bonus":{"stat":"mana","value":2}}, ...]
--   requires 키: activity_types.code (취소 안 된 기록 수) 또는 "checkin" (참여 시간대 수)
--   level_overrides: {"trait_b:dragon": {"2":{"transcribe":8}, "3":{...}}}  속성별 완화
-- =====================================================================
create function event.refresh_level(p_event bigint, p_member bigint) returns int
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    s      jsonb;
    ch     event.characters%rowtype;
    lv     jsonb;
    req    jsonb;
    k      text;
    need   int;
    have   int;
    reached int := 1;
    ok     boolean;
    team   bigint;
begin
    select settings into s from event.events where event_id = p_event;
    select * into ch from event.characters where event_id = p_event and member_id = p_member for update;
    if not found or s -> 'levels' is null then return null; end if;
    select team_id into team from event.event_participants where event_id = p_event and member_id = p_member;

    for lv in select value from jsonb_array_elements(s -> 'levels') order by (value ->> 'level')::int loop
        req := coalesce(
            s -> 'level_overrides' -> ('trait_b:' || coalesce(ch.trait_b, '')) -> (lv ->> 'level'),
            s -> 'level_overrides' -> ('trait_a:' || coalesce(ch.trait_a, '')) -> (lv ->> 'level'),
            lv -> 'requires', '{}'::jsonb);
        ok := true;
        for k, need in select key, value::int from jsonb_each_text(req) loop
            if k = 'checkin' then
                select count(*) into have from event.checkins where event_id = p_event and member_id = p_member;
            else
                select count(*) into have from event.activity_logs
                 where event_id = p_event and member_id = p_member and activity_code = k and canceled_at is null;
            end if;
            if have < need then ok := false; exit; end if;
        end loop;
        exit when not ok;
        reached := (lv ->> 'level')::int;

        if lv -> 'bonus' is not null and team is not null and event.is_stat(p_event, lv -> 'bonus' ->> 'stat') then
            insert into event.activity_logs (event_id, team_id, member_id, activity_code, stat_code, stat_delta, stat_source, ref_key, memo)
            values (p_event, team, p_member, 'levelup', lv -> 'bonus' ->> 'stat', (lv -> 'bonus' ->> 'value')::int, 'levelup',
                    p_member || ':' || reached, '지팡이 Lv' || reached || ' 달성')
            on conflict do nothing;
        end if;
    end loop;

    if reached > ch.level then
        update event.characters set level = reached, updated_at = now() where event_id = p_event and member_id = p_member;
    end if;
    return greatest(reached, ch.level);
end $$;

-- 보상 지급 (미션 공용)
create function event.grant_reward(p_event bigint, p_team bigint, p_member bigint, p_mission event.missions,
                                    p_stat text, p_memo text, p_activity text default 'mission')
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    inv bigint;
    id  bigint;
    st  text;
begin
    if p_mission.reward_kind = 'stat' then
        if p_member is null then raise exception '능력치 보상은 받을 멤버가 필요해요'; end if;
        st := coalesce(p_mission.reward_stat, p_stat);
        if st is null or not event.is_stat(p_event, st) then raise exception '능력치를 골라주세요'; end if;
    elsif p_mission.reward_kind = 'item' then
        if p_mission.reward_item_id is null then raise exception '보상 아이템이 정해지지 않았어요'; end if;
        insert into event.team_inventory (event_id, team_id, item_id, source, acquired_by)
        values (p_event, p_team, p_mission.reward_item_id, 'reward', p_member) returning team_inventory.id into inv;
    end if;

    insert into event.activity_logs (event_id, team_id, member_id, activity_code, mission_id, inventory_id,
                                      coupon_delta, stat_code, stat_delta, stat_source, memo, created_by)
    values (p_event, p_team, p_member, p_activity, p_mission.mission_id, inv,
            case when p_mission.reward_kind = 'coupon' then coalesce(p_mission.reward_value, 0) else 0 end,
            st, case when p_mission.reward_kind = 'stat' then coalesce(p_mission.reward_value, 0) else 0 end,
            case when p_mission.reward_kind = 'stat' then 'mission' end,
            coalesce(nullif(btrim(p_memo), ''), p_mission.title), club.my_member_id())
    returning activity_logs.id into id;
    return id;
end $$;

-- =====================================================================
--  RLS : 읽기
-- =====================================================================
alter table event.events              enable row level security;
alter table event.teams               enable row level security;
alter table event.event_participants  enable row level security;
alter table event.event_options       enable row level security;
alter table event.activity_types      enable row level security;
alter table event.characters          enable row level security;
alter table event.items               enable row level security;
alter table event.team_inventory      enable row level security;
alter table event.missions            enable row level security;
alter table event.activity_logs       enable row level security;
alter table event.checkins            enable row level security;
alter table event.board_cells         enable row level security;
alter table event.board_captures      enable row level security;
alter table event.participant_effects enable row level security;

create policy events_read on event.events for select to authenticated
    using (club.is_member() and (status <> 'draft' or event.is_event_manager(event_id)));

create policy teams_read               on event.teams               for select to authenticated using (event.can_view_event(event_id));
create policy participants_read        on event.event_participants  for select to authenticated using (event.can_view_event(event_id));
create policy options_read             on event.event_options       for select to authenticated using (event.can_view_event(event_id));
create policy activity_types_read      on event.activity_types      for select to authenticated using (event.can_view_event(event_id));
create policy characters_read          on event.characters          for select to authenticated using (event.can_view_event(event_id));
create policy items_read               on event.items               for select to authenticated using (event.can_view_event(event_id));
create policy missions_read            on event.missions            for select to authenticated using (event.can_view_event(event_id));
create policy checkins_read            on event.checkins            for select to authenticated using (event.can_view_event(event_id));
create policy board_cells_read         on event.board_cells         for select to authenticated using (event.can_view_event(event_id));
create policy board_captures_read      on event.board_captures      for select to authenticated using (event.can_view_event(event_id));
create policy effects_read             on event.participant_effects for select to authenticated using (event.can_view_event(event_id));

-- 창고: 우리 팀 것 / 공개 증표 / 우리 팀을 겨냥해 쓴 아이템 / 관리자
create policy inventory_read on event.team_inventory for select to authenticated using (
    event.can_view_event(event_id) and (
        team_id = event.my_team_id(event_id)
        or (used_at is not null and target_team_id = event.my_team_id(event_id))
        or exists (select 1 from event.items i where i.event_id = team_inventory.event_id and i.item_id = team_inventory.item_id and i.kind = 'badge')
        or event.is_event_manager(event_id)));

-- 장부: 다른 팀의 구매 기록은 비공개 (어떤 아이템을 샀는지 숨김). 잔액은 team_balances() 로
create policy logs_read on event.activity_logs for select to authenticated using (
    event.can_view_event(event_id) and (
        activity_code <> 'purchase' or team_id = event.my_team_id(event_id) or event.is_event_manager(event_id)));

-- =====================================================================
--  RLS : 관리자 설정 쓰기 (테이블 직접)
-- =====================================================================
create policy events_insert on event.events for insert to authenticated with check (club.has_perm('event.create'));
create policy events_update on event.events for update to authenticated using (event.is_event_manager(event_id)) with check (event.is_event_manager(event_id));
create policy events_delete on event.events for delete to authenticated using (club.has_perm('event.manage_all'));

do $$
declare t text;
begin
    foreach t in array array['teams', 'event_participants', 'event_options', 'activity_types', 'characters', 'items', 'missions', 'board_cells'] loop
        execute format('create policy %I on event.%I for insert to authenticated with check (event.is_event_manager(event_id))', t || '_mgr_insert', t);
        execute format('create policy %I on event.%I for update to authenticated using (event.is_event_manager(event_id)) with check (event.is_event_manager(event_id))', t || '_mgr_update', t);
        execute format('create policy %I on event.%I for delete to authenticated using (event.is_event_manager(event_id))', t || '_mgr_delete', t);
    end loop;
end $$;

revoke all on event.events, event.teams, event.event_participants, event.event_options, event.activity_types,
    event.characters, event.items, event.team_inventory, event.missions, event.activity_logs, event.checkins,
    event.board_cells, event.board_captures, event.participant_effects, event.v_character_stats from anon;

grant select on event.events, event.teams, event.event_participants, event.event_options, event.activity_types,
    event.characters, event.items, event.team_inventory, event.missions, event.activity_logs, event.checkins,
    event.board_cells, event.board_captures, event.participant_effects, event.v_character_stats to authenticated;

grant insert, update, delete on event.events, event.teams, event.event_participants, event.event_options,
    event.activity_types, event.characters, event.items, event.missions, event.board_cells to authenticated;

-- 이벤트 만든 사람 자동 기록
create function event.fn_events_created_by() returns trigger
language plpgsql security definer set search_path = club, event, extensions as $$
begin
    new.created_by := coalesce(new.created_by, club.my_member_id());
    return new;
end $$;
create trigger trg_events_created_by before insert on event.events
    for each row execute function event.fn_events_created_by();

-- 관리자도 본인 이벤트 역할은 직접 못 바꿈 (모임 권한자는 예외) — 실수로 관리 권한 잃는 것 방지
create function event.fn_participants_guard() returns trigger
language plpgsql security definer set search_path = club, event, extensions as $$
begin
    if auth.uid() is not null and old.member_id = club.my_member_id()
       and new.event_role is distinct from old.event_role and not club.has_perm('event.manage_all') then
        raise exception '본인 이벤트 역할은 바꿀 수 없어요';
    end if;
    return new;
end $$;
create trigger trg_participants_guard before update on event.event_participants
    for each row execute function event.fn_participants_guard();

-- =====================================================================
--  RPC : 조회
-- =====================================================================
create function event.team_balances(p_event bigint)
returns table (team_id bigint, coupons int)
language sql stable security definer set search_path = club, event, extensions as $$
    select t.team_id, event.team_balance(p_event, t.team_id)
      from event.teams t
     where t.event_id = p_event and event.can_view_event(p_event)
     order by t.sort_order, t.team_id;
$$;
comment on function event.team_balances(bigint) is '팀별 쿠폰 잔액 (비공개 구매 기록까지 합산)';

-- =====================================================================
--  RPC : 활동 입력 (쿠폰)
-- =====================================================================
create function event.submit_activity(p_event bigint, p_activity text, p_memo text default null, p_member bigint default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me   bigint := club.my_member_id();
    who  bigint := coalesce(p_member, club.my_member_id());
    p    event.event_participants;
    a    event.activity_types%rowtype;
    used int;
    id   bigint;
begin
    if who is distinct from me and not event.is_event_manager(p_event) then
        raise exception '다른 사람 기록은 관리자만 입력할 수 있어요';
    end if;
    p := event.assert_player(p_event, who);

    select * into a from event.activity_types where event_id = p_event and code = p_activity;
    if not found or a.is_system then raise exception '입력할 수 없는 활동이에요'; end if;
    if not a.self_report and not event.is_event_manager(p_event) then raise exception '관리자만 입력하는 항목이에요'; end if;

    if a.daily_limit is not null then
        select count(*) into used from event.activity_logs
         where event_id = p_event and member_id = who and activity_code = p_activity and canceled_at is null
           and created_at >= event.event_day_start(p_event);
        if used >= a.daily_limit then raise exception '「%」은(는) 하루 %번까지예요', a.label, a.daily_limit; end if;
    end if;

    insert into event.activity_logs (event_id, team_id, member_id, activity_code, coupon_delta, memo, created_by)
    values (p_event, p.team_id, who, p_activity, a.coupon_delta, nullif(btrim(p_memo), ''), me)
    returning activity_logs.id into id;

    perform event.refresh_level(p_event, who);
    return id;
end $$;

-- =====================================================================
--  RPC : 미션
-- =====================================================================
-- 서브미션 보상 받기 (참가자 본인, 지팡이에 능력치 주입)
create function event.claim_mission(p_event bigint, p_mission bigint, p_stat text default null, p_memo text default null,
                                     p_member bigint default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me   bigint := club.my_member_id();
    who  bigint := coalesce(p_member, club.my_member_id());
    p    event.event_participants;
    m    event.missions%rowtype;
    used int;
    id   bigint;
begin
    if who is distinct from me and not event.is_event_manager(p_event) then
        raise exception '다른 사람 보상은 관리자만 입력할 수 있어요';
    end if;
    p := event.assert_player(p_event, who);
    select * into m from event.missions where event_id = p_event and mission_id = p_mission for update;
    if not found then raise exception '미션이 없어요'; end if;
    if m.type <> 'sub' or m.scope <> 'member' then raise exception '이 미션 보상은 관리자가 지급해요'; end if;
    if not m.is_active then raise exception '지금은 받을 수 없는 미션이에요'; end if;
    if (m.starts_at is not null and now() < m.starts_at) or (m.ends_at is not null and now() > m.ends_at) then
        raise exception '미션 기간이 아니에요';
    end if;
    if m.claim_limit is not null then
        select count(*) into used from event.activity_logs
         where event_id = p_event and mission_id = p_mission and member_id = who and canceled_at is null;
        if used >= m.claim_limit then raise exception '이미 받은 미션이에요 (최대 %번)', m.claim_limit; end if;
    end if;

    id := event.grant_reward(p_event, p.team_id, who, m, p_stat, p_memo);
    perform event.refresh_level(p_event, who);
    return id;
end $$;

-- 메인·팀 미션 보상 지급 (관리자)
create function event.award_mission(p_event bigint, p_mission bigint, p_team bigint, p_member bigint default null,
                                     p_stat text default null, p_memo text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    m    event.missions%rowtype;
    used int;
begin
    perform event.assert_manager(p_event);
    select * into m from event.missions where event_id = p_event and mission_id = p_mission;
    if not found then raise exception '미션이 없어요'; end if;
    if not exists (select 1 from event.teams where event_id = p_event and team_id = p_team) then raise exception '팀이 없어요'; end if;
    if p_member is not null and not exists (select 1 from event.event_participants
                                             where event_id = p_event and member_id = p_member and team_id = p_team) then
        raise exception '그 팀 참가자가 아니에요';
    end if;
    if m.claim_limit is not null then
        select count(*) into used from event.activity_logs
         where event_id = p_event and mission_id = p_mission and team_id = p_team and canceled_at is null
           and (m.scope = 'team' or member_id is not distinct from p_member);
        if used >= m.claim_limit then raise exception '이미 지급한 미션이에요 (최대 %번)', m.claim_limit; end if;
    end if;
    return event.grant_reward(p_event, p_team, p_member, m, p_stat, p_memo);
end $$;

-- =====================================================================
--  RPC : 캐릭터(지팡이) 능력 점수 받기
--   event_options(kind=trait_a/trait_b).config.abilities = [
--     {"code":"A","title":"..","points":1,"monthly_max":2},
--     {"code":"C","title":"능력 빌리기","borrow":["trait_a:willow:A",...],"monthly_max":1}  ← 다른 속성 능력 빌리기
--   ]
--   settings.stats.ability_monthly_cap : 능력 점수 월 합계 상한 (예: 8)
-- =====================================================================
create function event.claim_ability(p_event bigint, p_kind text, p_code text, p_ability text, p_stat text,
                                     p_memo text default null)
returns bigint
language plpgsql security definer set search_path = club, event, extensions as $$
declare
    me     bigint := club.my_member_id();
    p      event.event_participants;
    ch     event.characters%rowtype;
    opt    event.event_options%rowtype;
    ab     jsonb;
    via    jsonb;      -- 빌려 쓰는 경우 빌리기 능력
    via_key text;
    pts    int;
    used   int;
    cap    int;
    month_sum int;
    id     bigint;
    ms     timestamptz;
begin
    p := event.assert_player(p_event);
    if p_kind not in ('trait_a', 'trait_b') then raise exception '속성 종류가 잘못됐어요'; end if;
    select * into ch from event.characters where event_id = p_event and member_id = me;
    if not found then raise exception '아직 캐릭터(지팡이)가 없어요'; end if;
    select * into opt from event.event_options where event_id = p_event and kind = p_kind and code = p_code;
    if not found then raise exception '없는 속성이에요'; end if;
    select value into ab from jsonb_array_elements(coalesce(opt.config -> 'abilities', '[]'::jsonb)) where value ->> 'code' = p_ability;
    if ab is null then raise exception '없는 능력이에요'; end if;
    pts := coalesce((ab ->> 'points')::int, 0);
    if pts <= 0 then raise exception '점수로 받는 능력이 아니에요 (운영진이 처리)'; end if;
    if not event.is_stat(p_event, p_stat) then raise exception '능력치를 골라주세요'; end if;
    ms := event.event_month_start(p_event);

    -- 내 속성이 아니면 '빌리기' 능력으로만 가능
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

    cap := (select (settings -> 'stats' ->> 'ability_monthly_cap')::int from event.events where event_id = p_event);
    if cap is not null then
        select coalesce(sum(stat_delta), 0) into month_sum from event.activity_logs
         where event_id = p_event and member_id = me and stat_source = 'ability' and canceled_at is null and created_at >= ms;
        if month_sum + pts > cap then
            raise exception '지팡이 능력 점수는 한 달 %점까지예요 (이번 달 %점 받음)', cap, month_sum;
        end if;
    end if;

    insert into event.activity_logs (event_id, team_id, member_id, activity_code, stat_code, stat_delta, stat_source, meta, memo, created_by)
    values (p_event, p.team_id, me, 'ability', p_stat, pts, 'ability',
            jsonb_build_object('kind', p_kind, 'code', p_code, 'ability', p_ability, 'via', via_key),
            coalesce(nullif(btrim(p_memo), ''), opt.label || ' ' || p_ability || '. ' || (ab ->> 'title')), me)
    returning activity_logs.id into id;
    return id;
end $$;


-- =====================================================================
--  와글 공용 DB · 10. 연도별 온라인 프로그램 + 출석체크 (2027년부터 DB)
--
--  2026년까지 출석체크는 노션 DB (와글러 1명 = 1행, 달마다 다중 선택 속성).
--  2027년부터는 아래 테이블로 옮긴다. 노션 구조를 그대로 옮기되 "달 × 속성" 대신 행으로 펼쳤다.
--
--  programs          : 연도별 온라인 프로그램 (예: 2027 해리포터, 호스트 동글)
--  program_sessions  : 프로그램 회차 (날짜 · 책)
--  attendance_items  : 출첵 항목표. 노션의 다중 선택 옵션에 해당
--                      category = offline(오프라인 프로) / online(온라인 프로 회차) / activity(활동)
--                                 / chongdae(총대) / penalty(패널티, 점수에 안 들어감)
--                      month 가 null 이면 그해 모든 달에 고를 수 있음. online 은 회차 달에만
--                      points 가 null 이면 아직 점수가 정해지지 않은 항목
--  attendance_records: 와글러가 고른 항목 (노션에서 태그 1개를 켠 것 = 1행)
--  exemptions        : 면제권. source = point(포인트 30점마다 발급) / received(받은 면제권: 생일 등)
--                      used_at 이 있으면 사용함 (노션의 "사용했어요 면제권")
--
--  포인트 = 그해 고른 항목 points 합계 - 30 × 그해 포인트 면제권 수 (노션 수식과 같은 방식)
--  조회는 로그인 없이도 되게 함수(attendance_board, attendance_member)로만 연다 (노션 출첵 페이지와 같은 공개 범위)
-- =====================================================================

create table club.programs (
    program_id     bigint generated always as identity primary key,
    year           smallint not null check (year between 2000 and 2100),
    name           text not null,
    host_member_id bigint references club.members(member_id) on delete set null,
    host_name      text,
    sort_order     int not null default 0,
    created_at     timestamptz not null default now(),
    unique (year, name)
);
comment on table  club.programs is '연도별 온라인 프로그램';
comment on column club.programs.host_name is '호스트 닉네임 (멤버와 연결 전에도 표시용)';

create table club.program_sessions (
    session_id  bigint generated always as identity primary key,
    program_id  bigint not null references club.programs(program_id) on delete cascade,
    held_on     date not null,
    title       text not null,
    short_title text,
    author      text,
    pages       int check (pages > 0),
    publisher   text,
    unique (program_id, held_on, title)
);
comment on table  club.program_sessions is '온라인 프로그램 회차 (책 1권 또는 분량 1번)';
comment on column club.program_sessions.short_title is '책등 등에 쓰는 짧은 제목';
create index on club.program_sessions (held_on);

create table club.attendance_items (
    item_id    bigint generated always as identity primary key,
    year       smallint not null check (year between 2000 and 2100),
    month      smallint check (month between 1 and 12),
    category   text not null check (category in ('offline', 'online', 'activity', 'chongdae', 'penalty')),
    name       text not null,
    points     numeric(5, 1),
    session_id bigint references club.program_sessions(session_id) on delete cascade,
    sort_order int not null default 0,
    is_active  boolean not null default true,
    check (category <> 'online' or month is not null)
);
comment on table  club.attendance_items is '출첵 항목표 (노션 다중 선택 옵션). month null = 그해 매달';
comment on column club.attendance_items.points is '항목 1개당 포인트. null = 아직 미정 (합계에서 0)';
create unique index attendance_items_uniq on club.attendance_items (year, coalesce(month, 0), category, name);

create table club.attendance_records (
    record_id  bigint generated always as identity primary key,
    member_id  bigint not null references club.members(member_id) on delete cascade,
    item_id    bigint not null references club.attendance_items(item_id) on delete restrict,
    year       smallint not null,
    month      smallint not null check (month between 1 and 12),
    created_by bigint references club.members(member_id) on delete set null,
    created_at timestamptz not null default now(),
    unique (member_id, item_id, year, month)
);
comment on table club.attendance_records is '와글러가 그 달에 고른 출첵 항목 (노션 태그 1개 = 1행)';
create index on club.attendance_records (year, month);

create table club.exemptions (
    exemption_id bigint generated always as identity primary key,
    member_id    bigint not null references club.members(member_id) on delete cascade,
    year         smallint not null,
    name         text not null,
    source       text not null check (source in ('point', 'received')),
    issued_at    timestamptz not null default now(),
    used_at      timestamptz,
    used_note    text,
    unique (member_id, name)
);
comment on table  club.exemptions is '면제권. point=포인트 30점마다 자동 발급 / received=받은 면제권(생일 등). used_at 있으면 사용함';

alter table club.programs           enable row level security;
alter table club.program_sessions   enable row level security;
alter table club.attendance_items   enable row level security;
alter table club.attendance_records enable row level security;
alter table club.exemptions         enable row level security;

-- 직접 읽기는 승인된 멤버만. 로그인 없는 조회는 아래 함수로
create policy programs_read           on club.programs           for select to authenticated using (club.is_member());
create policy program_sessions_read   on club.program_sessions   for select to authenticated using (club.is_member());
create policy attendance_items_read   on club.attendance_items   for select to authenticated using (club.is_member());
create policy attendance_records_read on club.attendance_records for select to authenticated using (club.is_member());
create policy exemptions_read         on club.exemptions         for select to authenticated using (club.is_member());

revoke all on club.programs, club.program_sessions, club.attendance_items, club.attendance_records, club.exemptions from anon;
revoke insert, update, delete, truncate, references, trigger
    on club.programs, club.program_sessions, club.attendance_items, club.attendance_records, club.exemptions from authenticated;
grant select on club.programs, club.program_sessions, club.attendance_items, club.attendance_records, club.exemptions to authenticated;

-- 포인트 (연도별)
create function club.attendance_point(p_member bigint, p_year smallint) returns numeric
language sql stable security definer set search_path = club, extensions as $$
    select coalesce((select sum(coalesce(i.points, 0)) from club.attendance_records r
                       join club.attendance_items i on i.item_id = r.item_id
                      where r.member_id = p_member and r.year = p_year and i.category <> 'penalty'), 0)
         - 30 * (select count(*) from club.exemptions e
                  where e.member_id = p_member and e.year = p_year and e.source = 'point');
$$;

-- 전체 현황 (chulcheckList 용). 노션 API 의 ?list=1 응답과 같은 모양
create function club.attendance_board(p_year int) returns jsonb
language sql stable security definer set search_path = club, extensions as $$
    with months as (
        select coalesce(array_agg(distinct m order by m), '{}') as ms from (
            select month as m from club.attendance_items where year = p_year and month is not null
            union select month from club.attendance_records where year = p_year) x
    ), mem as (
        select m.member_id, m.name from club.members m
         where m.status = 'active'
            or exists (select 1 from club.attendance_records r where r.member_id = m.member_id and r.year = p_year)
    )
    select jsonb_build_object(
        'year', p_year,
        'months', to_jsonb((select ms from months)),
        'rows', coalesce(jsonb_agg(jsonb_build_object(
            'name', mem.name,
            'point', club.attendance_point(mem.member_id, p_year::smallint),
            'exemptions', (select count(*) from club.exemptions e where e.member_id = mem.member_id and e.used_at is null),
            'months', (select coalesce(jsonb_object_agg(mo, jsonb_build_object(
                    'offline',  coalesce((select jsonb_agg(i.name order by i.sort_order, i.name) from club.attendance_records r join club.attendance_items i on i.item_id = r.item_id
                                            where r.member_id = mem.member_id and r.year = p_year and r.month = mo and i.category = 'offline'), '[]'),
                    'online',   coalesce((select jsonb_agg(i.name order by i.sort_order, i.name) from club.attendance_records r join club.attendance_items i on i.item_id = r.item_id
                                            where r.member_id = mem.member_id and r.year = p_year and r.month = mo and i.category = 'online'), '[]'),
                    'activity', coalesce((select jsonb_agg(i.name order by i.sort_order, i.name) from club.attendance_records r join club.attendance_items i on i.item_id = r.item_id
                                            where r.member_id = mem.member_id and r.year = p_year and r.month = mo and i.category = 'activity'), '[]'),
                    'penalty',  coalesce((select jsonb_agg(i.name order by i.sort_order, i.name) from club.attendance_records r join club.attendance_items i on i.item_id = r.item_id
                                            where r.member_id = mem.member_id and r.year = p_year and r.month = mo and i.category = 'penalty'), '[]'),
                    'chongdae', (select count(*) from club.attendance_records r join club.attendance_items i on i.item_id = r.item_id
                                  where r.member_id = mem.member_id and r.year = p_year and r.month = mo and i.category = 'chongdae'))), '{}')
                from unnest((select ms from months)) mo)
        ) order by mem.name), '[]'))
    from mem;
$$;

-- 한 사람 기록 (chulcheck 용). 노션 API 의 ?name= 응답과 같은 모양 (항목표 + 고른 것)
create function club.attendance_member(p_year int, p_name text) returns jsonb
language plpgsql stable security definer set search_path = club, extensions as $$
declare
    mid  bigint;
    ms   smallint[];
    out  jsonb := '{}'::jsonb;
    mo   smallint;
    cat  text;
    month_j jsonb;
begin
    select member_id into mid from club.members where name = btrim(p_name);
    if mid is null then raise exception '출석체크 명단에 없는 이름이에요'; end if;
    select coalesce(array_agg(distinct month order by month), '{}') into ms
      from club.attendance_items where year = p_year and month is not null;
    foreach mo in array ms loop
        month_j := '{}'::jsonb;
        foreach cat in array array['offline', 'online', 'activity', 'penalty'] loop
            month_j := month_j || jsonb_build_object(cat, (
                select case when count(*) = 0 then null else jsonb_build_object(
                    'options',  jsonb_agg(i.name order by i.sort_order, i.name),
                    'selected', coalesce(jsonb_agg(i.name order by i.sort_order, i.name)
                                         filter (where exists (select 1 from club.attendance_records r where r.item_id = i.item_id
                                                                 and r.member_id = mid and r.year = p_year and r.month = mo)), '[]')) end
                  from club.attendance_items i
                 where i.year = p_year and i.category = cat and i.is_active and (i.month = mo or i.month is null)));
        end loop;
        month_j := month_j || jsonb_build_object('chongdae', (
            select coalesce(jsonb_agg(exists (select 1 from club.attendance_records r where r.item_id = i.item_id
                                               and r.member_id = mid and r.year = p_year and r.month = mo) order by i.sort_order, i.name), '[]')
              from club.attendance_items i
             where i.year = p_year and i.category = 'chongdae' and i.is_active and (i.month = mo or i.month is null)));
        out := out || jsonb_build_object(mo::text, month_j);
    end loop;
    return jsonb_build_object(
        'year', p_year, 'name', btrim(p_name), 'readonly', true,
        'point', club.attendance_point(mid, p_year::smallint),
        'months', out,
        'exemptions', jsonb_build_object(
            'owned', coalesce((select jsonb_agg(jsonb_build_object('name', e.name, 'from', e.source) order by e.year, e.name)
                                 from club.exemptions e where e.member_id = mid and e.used_at is null), '[]'),
            'used',  coalesce((select jsonb_agg(e.name order by e.used_at) from club.exemptions e
                                where e.member_id = mid and e.used_at is not null), '[]')));
end $$;

-- 명단 (콤보박스용)
create function club.attendance_names() returns jsonb
language sql stable security definer set search_path = club, extensions as $$
    select coalesce(jsonb_agg(name order by name), '[]') from club.members where status = 'active';
$$;

revoke execute on function club.attendance_point(bigint, smallint) from public, anon, authenticated;
revoke execute on function club.attendance_board(int), club.attendance_member(int, text), club.attendance_names() from public;
grant execute on function club.attendance_board(int), club.attendance_member(int, text), club.attendance_names() to anon, authenticated;

-- =====================================================================
--  club.schedules : 타임트리 일정 동기화
--
--  · 타임트리가 정본입니다. 이 테이블은 GitHub Actions 배치
--    (scripts/timetree-sync/sync.py)가 6시간마다 채우고, 앱은 읽기만 합니다.
--  · club 스키마와 club.is_member()가 먼저 있어야 합니다
--    (club/event 스키마 마이그레이션 이후에 실행).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 일정 (타임트리 일정 1건 = 1행)
-- ---------------------------------------------------------------------
create table club.schedules (
    timetree_uid   text primary key,
    calendar_code  text not null,
    title          text not null,
    all_day        boolean not null default false,
    start_at       timestamptz,
    end_at         timestamptz,
    start_date     date,
    end_date       date,
    timezone       text not null default 'Asia/Seoul',
    location       text,
    description    text,
    labels         text[] not null default '{}',
    recurrence     text[] not null default '{}',
    related_uid     text,
    source_updated_at timestamptz,
    raw_hash       text not null,
    first_seen_at  timestamptz not null default now(),
    last_seen_at   timestamptz not null default now(),
    updated_at     timestamptz not null default now(),
    deleted_at     timestamptz,
    constraint schedules_time_shape check (
        (all_day and start_date is not null and end_date is not null)
        or (not all_day and start_at is not null and end_at is not null)
    )
);
comment on table  club.schedules is '타임트리 일정 (정본은 타임트리, 배치가 동기화)';
comment on column club.schedules.timetree_uid is '타임트리 일정 uuid (ICS UID)';
comment on column club.schedules.calendar_code is '타임트리 캘린더 코드 (캘린더 주소에 있는 값)';
comment on column club.schedules.start_date is '종일 일정 시작일';
comment on column club.schedules.end_date is '종일 일정 종료일 (다음 날, ICS처럼 미포함)';
comment on column club.schedules.timezone is '일정 시간대 (반복 일정 전개 기준)';
comment on column club.schedules.labels is '타임트리 라벨 이름';
comment on column club.schedules.recurrence is '반복 규칙 원문 (RRULE, EXDATE, RDATE 줄)';
comment on column club.schedules.related_uid is '타임트리가 이어 둔 원래 일정 uid (반복 일정 중 하루만 고친 경우 등)';
comment on column club.schedules.last_seen_at is '마지막으로 타임트리에서 확인된 시각';
comment on column club.schedules.updated_at is '내용이 바뀐 시각';
comment on column club.schedules.deleted_at is '타임트리에서 사라진 시각 (null = 살아 있음)';

create index schedules_active_start_at   on club.schedules (start_at)   where deleted_at is null;
create index schedules_active_start_date on club.schedules (start_date) where deleted_at is null;
create index schedules_calendar          on club.schedules (calendar_code) where deleted_at is null;

-- ---------------------------------------------------------------------
-- 실제 날짜 (반복 일정을 펼친 결과. 기간 조회는 여기서)
-- ---------------------------------------------------------------------
create table club.schedule_occurrences (
    occurrence_id bigint generated always as identity primary key,
    timetree_uid  text not null references club.schedules(timetree_uid) on delete cascade,
    occurs_on     date not null,
    start_at      timestamptz not null,
    end_at        timestamptz not null,
    all_day       boolean not null,
    unique (timetree_uid, start_at)
);
comment on table  club.schedule_occurrences is '일정이 실제로 잡힌 날짜들. 반복 일정은 오늘 기준 앞뒤 약 1년치를 펼쳐 둠';
comment on column club.schedule_occurrences.occurs_on is '한국 시간 기준 시작일';
comment on column club.schedule_occurrences.start_at is '종일 일정은 그 날 00:00 (일정 시간대 기준)';

create index schedule_occurrences_on on club.schedule_occurrences (occurs_on);

-- 화면용: 살아 있는 일정의 날짜별 목록
create view club.schedule_calendar
with (security_invoker = true) as
select o.occurrence_id,
       o.occurs_on,
       o.start_at,
       o.end_at,
       o.all_day,
       s.timetree_uid,
       s.calendar_code,
       s.title,
       s.location,
       s.description,
       s.labels,
       (cardinality(s.recurrence) > 0) as is_recurring
  from club.schedule_occurrences o
  join club.schedules s on s.timetree_uid = o.timetree_uid
 where s.deleted_at is null;
comment on view club.schedule_calendar is '살아 있는 일정의 날짜별 목록 (occurs_on 범위로 조회)';

-- ---------------------------------------------------------------------
-- 동기화 전용 계정 (이 두 테이블만 쓸 수 있음)
--   로그인 비밀번호는 마이그레이션에 넣지 않습니다.
--   SQL Editor에서 직접:  alter role timetree_sync with password '...';
-- ---------------------------------------------------------------------
do $$
begin
    if not exists (select 1 from pg_roles where rolname = 'timetree_sync') then
        create role timetree_sync login noinherit;
    end if;
end $$;
grant usage on schema club to timetree_sync;
grant select, insert, update on club.schedules to timetree_sync;
grant select, insert, update, delete on club.schedule_occurrences to timetree_sync;

-- ---------------------------------------------------------------------
-- 권한 · RLS : 멤버는 읽기만, 쓰기는 동기화 계정만
-- ---------------------------------------------------------------------
alter table club.schedules            enable row level security;
alter table club.schedule_occurrences enable row level security;

revoke all on club.schedules, club.schedule_occurrences, club.schedule_calendar from anon, authenticated;
revoke all on sequence club.schedule_occurrences_occurrence_id_seq from anon, authenticated;
grant select on club.schedules, club.schedule_occurrences, club.schedule_calendar to authenticated;

create policy schedules_member_read on club.schedules
    for select to authenticated using ((select club.is_member()));
create policy schedule_occurrences_member_read on club.schedule_occurrences
    for select to authenticated using ((select club.is_member()));

create policy schedules_sync_all on club.schedules
    for all to timetree_sync using (true) with check (true);
create policy schedule_occurrences_sync_all on club.schedule_occurrences
    for all to timetree_sync using (true) with check (true);

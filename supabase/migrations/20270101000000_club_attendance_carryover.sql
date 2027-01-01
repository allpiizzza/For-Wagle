-- 전년에서 넘어온 시작 포인트 (연도별 시작 잔액)
-- 2027 부터 그해 포인트 = 시작 잔액(전년 마무리 나머지) + 그해 쌓은 포인트 - 30 × 그해 포인트 면제권 수
-- year = 이 잔액이 "시작점"이 되는 해 (예: 2026 마무리 25점 → (member, 2027, 25))
-- 계산은 api/attendance.js. 값은 supabase/data/2026_points_carryover.sql 에서 넣음
-- 여러 번 돌려도 안전

create table if not exists club.attendance_carryover (
    member_id bigint   not null references club.members(member_id) on delete cascade,
    year      smallint not null check (year between 2000 and 2100),
    point     numeric(6, 1) not null default 0,
    note      text,
    primary key (member_id, year)
);
comment on table club.attendance_carryover is '전년에서 넘어온 시작 포인트(연도별 시작 잔액). year=이 잔액이 시작점이 되는 해. 계산은 /api/attendance';

-- 읽기·쓰기 모두 서버 전용 키(service_role)로만. 공개 키(anon)·로그인 사용자는 막음 (보기 함수도 서버가 대신 읽음)
alter table club.attendance_carryover enable row level security;
revoke all on club.attendance_carryover from anon, authenticated;

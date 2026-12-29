-- 2027 출첵 점수표 (2026-12-29 JJ가 정한 규칙)
-- 점수 계산은 api/attendance.js (TS) 에서 함. DB 에는 규칙 표와 항목 연결만 둠
--
-- attendance_point_rules : 점수 규칙 1줄 = 항목 묶음 1개
--   points     : per_count 번 고를 때마다 주는 점수
--   per_count  : 몇 번에 points 점인지 (책 대여 지원은 2회 = 1점)
--   max_points : 한 달 최대 점수 (null 이면 제한 없음)
-- attendance_items.rule_code : 이 항목이 속한 묶음. null 이면 0점 (총대, 패널티, 아직 안 정한 항목)
-- 여러 번 돌려도 안전

create table if not exists club.attendance_point_rules (
    rule_id    bigint generated always as identity primary key,
    year       smallint not null check (year between 2000 and 2100),
    code       text not null,
    label      text not null,
    points     numeric(5, 1) not null check (points >= 0),
    per_count  int not null default 1 check (per_count > 0),
    max_points numeric(5, 1) check (max_points >= 0),
    sort_order int not null default 0,
    unique (year, code)
);
comment on table club.attendance_point_rules is '출첵 점수 규칙 (연도별). 계산은 /api/attendance';

alter table club.attendance_point_rules enable row level security;
revoke all on club.attendance_point_rules from anon, authenticated;

alter table club.attendance_items add column if not exists rule_code text;
comment on column club.attendance_items.rule_code is '점수 규칙(attendance_point_rules.code). null = 0점';

insert into club.attendance_point_rules (year, code, label, points, per_count, max_points, sort_order) values
    (2027, 'sincere',  '성실상',                             1, 1, null, 1),
    (2027, 'all',      '한 달 일정 ALL참석',                  3, 1, null, 2),
    (2027, 'rec2',     '책추천 2명',                          1, 1, null, 3),
    (2027, 'rec3',     '책추천 3명',                          2, 1, null, 4),
    (2027, 'rec5',     '책추천 5명',                          3, 1, null, 5),
    (2027, 'like5',    '책후기 따봉 5개',                     1, 1, null, 6),
    (2027, 'like7',    '책후기 따봉 7개',                     2, 1, null, 7),
    (2027, 'like10',   '책후기 따봉 10개',                    3, 1, null, 8),
    (2027, 'online',   '온라인 프로그램 1개',                 1, 1, 3,    9),
    (2027, 'insta',    '인스타그램 피드 5회 이상',            1, 1, 2,    10),
    (2027, 'sarak',    '와글 사락 피드 업로드',               1, 1, 3,    11),
    (2027, 'lend',     '책 대여 지원 2회',                    1, 2, 2,    12),
    (2027, 'offline',  '오프라인 모임 1개',                   1, 1, 3,    13),
    (2027, 'idea',     '모임·책밥 아이디어, 새 장소 채택',    2, 1, 4,    14)
on conflict (year, code) do update
    set label = excluded.label, points = excluded.points, per_count = excluded.per_count,
        max_points = excluded.max_points, sort_order = excluded.sort_order;

-- 새 항목 (활동, 매달). 이름 끝의 a/b/c 는 화면에서 한 줄로 묶임
insert into club.attendance_items (year, month, category, name, sort_order, rule_code) values
    (2027, null, 'activity', '인스타 피드 5회 a',      27, 'insta'),
    (2027, null, 'activity', '인스타 피드 5회 b',      28, 'insta'),
    (2027, null, 'activity', '와글 사락 피드 a',       29, 'sarak'),
    (2027, null, 'activity', '와글 사락 피드 b',       30, 'sarak'),
    (2027, null, 'activity', '와글 사락 피드 c',       31, 'sarak'),
    (2027, null, 'activity', '아이디어·장소 채택 a',   32, 'idea'),
    (2027, null, 'activity', '아이디어·장소 채택 b',   33, 'idea')
on conflict do nothing;

-- 기존 항목을 규칙에 연결
update club.attendance_items set rule_code = case
        when category = 'online' then 'online'
        when category = 'offline' and name !~ '^(체험판|휴식기)' then 'offline'
        when name = '성실상' then 'sincere'
        when name = 'ALL참석' then 'all'
        when name ~ '^책추천 2명' then 'rec2'
        when name ~ '^책추천 3명' then 'rec3'
        when name ~ '^책추천 5명' then 'rec5'
        when name ~ '^책따봉 5개' then 'like5'
        when name ~ '^책따봉 7개' then 'like7'
        when name ~ '^책따봉 10개' then 'like10'
        when name ~ '^책 대여 지원' then 'lend'
        when name ~ '^인스타 피드' then 'insta'
        when name ~ '^와글 사락 피드' then 'sarak'
        when name ~ '^아이디어·장소 채택' then 'idea'
        else null   -- 총대, 패널티, 독서기부, 체험판, 휴식기 = 0점
    end
 where year = 2027;

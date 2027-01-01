-- 2026 노션 출첵 마무리 포인트를 2027 시작 포인트로 승계
-- 2027-01-01 기준 /api/chulcheck?list=1 의 "2026 포인트" 값 (노션 이름의 (휴식기)/(날짜) 접미사는 뗌)
-- "2026 포인트" 는 30점마다 포인트 면제권이 빠진 나머지(0~29)라 그대로 2027 시작 잔액이 됨
--   (그 면제권들은 2026_exemptions_carryover.sql 에서 source='carried' 로 이미 넘어와 있음)
-- 예외) 주니: 노션 40점인데 30점짜리 면제권이 노션에서 자동 발급 안 돼, 2026_exemptions_carryover.sql 에서
--       '2026 포인트 면제권 1' 을 carried 로 따로 넣었음 → 중복 계산 막으려 시작 잔액은 40-30=10
-- 다시 돌려도 (member_id, year) 가 같으면 값만 갱신
insert into club.attendance_carryover (member_id, year, point, note)
select m.member_id, 2027, v.point, '2026 포인트 승계'
from (values
    ('고래',   20),
    ('구마',   20.5),
    ('난수',   21),
    ('당근',   26.5),
    ('동글',   22),
    ('따란',   5.5),
    ('또랭',   7),
    ('모모',   29),
    ('모아나', 7.5),
    ('무난',   0),
    ('밍보',   28),
    ('새벽',   2),
    ('송',     16),
    ('수리',   10),
    ('스물',   14.5),
    ('신디',   26),
    ('써니',   6),
    ('에스',   29.5),
    ('영원',   8),
    ('유누',   23.5),
    ('유재',   1),
    ('윤슬',   22.5),
    ('임유월', 18),
    ('제임스', 24),
    ('주니',   10),   -- 노션 40점, 30점 면제권 1장이 carried 로 넘어가 40-30=10
    ('채채',   5.5),
    ('초록',   16.5),
    ('최리',   4.5),
    ('최미노', 4),
    ('코무',   4)
) v(member_name, point)
join club.members m on m.name = v.member_name
on conflict (member_id, year) do update set point = excluded.point, note = excluded.note;

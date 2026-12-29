-- 2027 출첵 점수표 보완 (2026-12-29 JJ 답)
-- - "최대 N점"은 한 달 기준 (20261229001800 그대로)
-- - 책 대여 지원: 칸 d 추가 → 한 달 4회 = 2점까지
-- - 토론 책 선정 (내가 고른 책이 토론 책으로 뽑힘) 1점: 항목 추가
-- - 독서기부 1등 10점 / 2등 5점 / 3등 3점
-- - 퇴책(퇴책1~5, 온라인 퇴책1~4)은 0점. 체험판·휴식기 0점
-- - 온라인 책밥1~4: JJ도 뭔지 모름 → 일단 0점 (2026 노션 7·8월 옵션에서 가져온 항목)
-- 여러 번 돌려도 안전

insert into club.attendance_point_rules (year, code, label, points, per_count, max_points, sort_order) values
    (2027, 'pick', '토론 책 선정',   1,  1, null, 15),
    (2027, 'don1', '독서기부 1등',  10,  1, null, 16),
    (2027, 'don2', '독서기부 2등',   5,  1, null, 17),
    (2027, 'don3', '독서기부 3등',   3,  1, null, 18)
on conflict (year, code) do update
    set label = excluded.label, points = excluded.points, per_count = excluded.per_count,
        max_points = excluded.max_points, sort_order = excluded.sort_order;

insert into club.attendance_items (year, month, category, name, sort_order, rule_code) values
    (2027, null, 'activity', '책 대여 지원 d', 26, 'lend'),
    (2027, null, 'activity', '토론 책 선정',   34, 'pick')
on conflict do nothing;

update club.attendance_items set rule_code = case
        when name = '독서기부 1등' then 'don1'
        when name = '독서기부 2등' then 'don2'
        when name = '독서기부 3등' then 'don3'
        when name = '토론 책 선정' then 'pick'
        when name ~ '^책 대여 지원' then 'lend'
        else null   -- 퇴책, 온라인 퇴책, 온라인 책밥 = 0점
    end
 where year = 2027
   and (name ~ '^(독서기부|토론 책 선정|책 대여 지원)' or name ~ '^(퇴책|온라인 퇴책|온라인 책밥)');

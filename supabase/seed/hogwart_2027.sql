-- =====================================================================
--  초기 데이터 : 호그와트 독서모임 (2027 상반기)
--
--  실행 순서 : supabase/migrations/*.sql → 이 파일
--  여러 번 실행해도 중복으로 쌓이지 않음 (on conflict / not exists)
--  ID 를 하드코딩하지 않고 code·name 으로 찾아 넣음
--
--  기준 회의록
--   - 호그와트 독서모임 기획서 2차 피드백 (지팡이 · 레벨업 · 쿠폰 받는 방법 · 상점 운영)
--   - 해리포터 상점 물품 2차 피드백 (아이템 · 가격)
--   - 체스판 미션2 (완독 미션 목록, 2026-11-21)
--  TODO 표시는 회의에서 아직 정하지 않은 값
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. 이벤트 + 규칙
-- ---------------------------------------------------------------------
insert into public.events (code, name, description, starts_on, ends_on, status, settings)
values ('hogwart-2027', '호그와트 독서모임',
        '6월 볼드모트를 어느 기숙사가 먼저 처치하나. 쿠폰은 기숙사 공용, 지팡이는 개인 성장',
        '2027-01-01', '2027-06-30', 'active',
        $json${
          "timezone": "Asia/Seoul",
          "labels": {"team": "기숙사", "team_seq": "학년", "character": "지팡이", "coupon": "버터맥주", "trait_a": "목재", "trait_b": "심재"},
          "shop": {"open_days": [0, 2], "force_open": false, "low_seq_max": 2, "low_seq_monthly_limit": 1},
          "checkin": {"slot_minutes": 60, "backfill_hours": 48,
                      "solo": {"kind": "trait_b", "code": "phoenix", "monthly_limit": 3}},
          "stats": {"ability_monthly_cap": 8},
          "character": {"base_stats": {"mana": 0, "curse": 0, "defense": 0, "speed": 0, "luck": 0}},
          "levels": [
            {"level": 2, "requires": {"transcribe": 10}, "bonus": {"stat": "mana", "value": 2}},
            {"level": 3, "requires": {"offline_pro": 3, "checkin": 20}, "bonus": {"stat": "mana", "value": 2}}
          ],
          "level_overrides": {"trait_b:dragon": {"2": {"transcribe": 8}, "3": {"offline_pro": 2, "checkin": 16}}},
          "attack_success_bonus": {"team_code": "slytherin", "stat": "mana", "value": 1},
          "board": {"cols": 8, "rows": 8, "center": ["D4", "E4", "D5", "E5"]}
        }$json$::jsonb)
on conflict (code) do nothing;


-- ---------------------------------------------------------------------
-- 2. 기숙사
-- ---------------------------------------------------------------------
insert into public.teams (event_id, code, name, icon, color, color_light, sort_order)
select e.event_id, t.code, t.name, t.icon, t.color, t.light, t.ord
  from public.events e
 cross join (values
    ('gryffindor', '그리핀도르', '🦁', '#7a1419', '#f87171', 1),
    ('slytherin',  '슬리데린',   '🐍', '#123d30', '#34d399', 2),
    ('ravenclaw',  '래번클로',   '🦅', '#142f57', '#60a5fa', 3),
    ('hufflepuff', '후플푸프',   '🦡', '#8a6400', '#fbbf24', 4)
 ) as t(code, name, icon, color, light, ord)
 where e.code = 'hogwart-2027'
on conflict (event_id, code) do nothing;


-- ---------------------------------------------------------------------
-- 3. 코드표 — 능력치 5종
--    6월 볼드모트 처치 때 능력치별 가산점 (예: 저주강화 30점 이상이면 데미지 추가) — TODO 처치 규칙
-- ---------------------------------------------------------------------
insert into public.event_options (event_id, kind, code, label, icon, color, sort_order)
select e.event_id, 'stat', s.code, s.label, s.icon, s.color, s.ord
  from public.events e
 cross join (values
    ('mana',    '기본 마력', '🔮', '#fbbf24', 1),
    ('curse',   '저주 강화', '💀', '#c084fc', 2),
    ('defense', '수호 방어', '🛡️', '#38bdf8', 3),
    ('speed',   '영창 속도', '⚡', '#f97316', 4),
    ('luck',    '신비 행운', '🍀', '#4ade80', 5)
 ) as s(code, label, icon, color, ord)
 where e.code = 'hogwart-2027'
on conflict (event_id, kind, code) do nothing;


-- ---------------------------------------------------------------------
-- 4. 코드표 — 목재(trait_a, 패시브) 5종 · 심재(trait_b, 월 단위) 5종
--    능력 키: points / points_by_month / dice / coupon / monthly_max / borrow
--    점수·쿠폰이 없는 능력은 운영진 처리 (면역, 자가해제 등)
--    능력 점수 월 합계 상한 8점 (settings.stats.ability_monthly_cap)
-- ---------------------------------------------------------------------
insert into public.event_options (event_id, kind, code, label, icon, description, config, sort_order)
select e.event_id, o.kind, o.code, o.label, o.icon, o.description, o.config::jsonb, o.ord
  from public.events e
 cross join (values
    ('trait_a', 'willow', '버드나무', '🌿', '유연함 · 성장 · 잠재력 — 갈수록 커지는 지팡이. 꾸준히 하면 강해지는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "메인 미션 성장 보너스", "desc": "월 메인 미션 클리어 시 1~2월 +1 / 3~4월 +2 / 5월 +3 (실패 시 0점)", "points_by_month": {"1": 1, "2": 1, "3": 2, "4": 2, "5": 3}, "monthly_max": 1},
       {"code": "B", "title": "레벨업 보너스", "desc": "한 달 동안 같은 기숙사원과 매주 최소 1회 이상 프리덤 빠짐없이 참여하면 월말에 +2", "points": 2, "monthly_max": 1},
       {"code": "C", "title": "전월 대비 성장", "desc": "프리덤 횟수가 전월보다 2회 이상 증가 → +2. 월 18회 이상이면 유지만 해도 인정. 1월은 월 10회 이상이면 +2", "points": 2, "monthly_max": 1}
     ]}$j$, 1),
    ('trait_a', 'mugunghwa', '무궁화', '🌺', '우아함 · 독특함 · 강력함 — 고르는 안목과 취향이 드러나는 지팡이', $j$
     {"abilities": [
       {"code": "A", "title": "필사", "desc": "인정 필사(5문장 또는 200자 이상) 월 3회 +1 / 월 5회 +2 (3회째와 5회째에 한 번씩 받기). 권당 최대 2번", "points": 1, "monthly_max": 2},
       {"code": "B", "title": "로케이션 독서", "desc": "평소 안 가는 장소에서 프리덤 사진 인증 +1 (같은 장소 중복 불가). 제외: 집·회사·학교·출퇴근 교통수단·도서관", "points": 1, "monthly_max": 2},
       {"code": "C", "title": "원작 비교 후기", "desc": "책의 영화·드라마·연극·전시 등을 접하고 책과 비교하는 후기 1편 +1", "points": 1, "monthly_max": 2}
     ]}$j$, 2),
    ('trait_a', 'holly', '호랑가시나무', '🛡️', '보호 · 용기 · 경계 — 페널티 피하며 안정적으로 가는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "면역", "desc": "본인 한정, 월 1회 디멘터/석화 면역 (운영진 처리)", "monthly_max": 1},
       {"code": "B", "title": "무사고 달", "desc": "한 달 동안 프리덤 10회 이상 참여 및 온라인 프로 페널티 한 번도 안 받으면 +2", "points": 2, "monthly_max": 1},
       {"code": "C", "title": "총대 보너스", "desc": "오프/번개 온라인 프로 총대하면 +2", "points": 2}
     ]}$j$, 3),
    ('trait_a', 'yew', '주목나무', '🌑', '생과 사 · 어둠 · 강력함 — 어렵고 큰 도전을 즐기는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "하드 모드", "desc": "책후기 따봉 5개 이상 +2. 석화 시 본인 프리덤 1회로 자가해제 (운영진 처리)", "points": 2},
       {"code": "B", "title": "벽돌책 정복", "desc": "프로그램 책 외에 500쪽 이상 책 1권 완독 + 후기 +2", "points": 2, "monthly_max": 2},
       {"code": "C", "title": "부활 보너스", "desc": "한 달 동안 프리덤 5회 이상 참여 및 하차했던 책 완독 후기 올리면 +2", "points": 2, "monthly_max": 1}
     ]}$j$, 4),
    ('trait_a', 'ash', '물푸레나무', '🍃', '신념 · 끈기 · 결속 — 정한 걸 끝까지 가고 사람과 이어지는 지팡이', $j$
     {"abilities": [
       {"code": "A", "title": "오프 참석", "desc": "모든 종류의 오프 1회 참석 시 +1", "points": 1, "monthly_max": 2},
       {"code": "B", "title": "꼬리 물기", "desc": "책 속에서 언급된 책·작가의 책 1권 완독 + 후기 +1", "points": 1, "monthly_max": 2},
       {"code": "C", "title": "맹세", "desc": "같은 기숙사원 1명과 월초에 목표(프리덤 월 8회 / 필사 월 10회 / 같은 오프 참석 / 같은 서브 미션 3회 클리어) 중 1개를 골라 둘 다 달성하면 각자 +2", "points": 2, "monthly_max": 1}
     ]}$j$, 5),

    ('trait_b', 'dragon', '용의 심금', '🐉', '강력함 · 빠른 습득 — 시작이 빠르고 몰아서 해내는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "횟수 인정", "desc": "프리덤 진행 시 쿠폰 2 (월 최대 3회)", "coupon": 2, "monthly_max": 3},
       {"code": "B", "title": "선두 주자", "desc": "서브 미션 3번째 안에 클리어 +1", "points": 1, "monthly_max": 2},
       {"code": "C", "title": "레벨업 가속", "desc": "레벨업 조건 완화: Lv2 필사 10→8회 / Lv3 오프 3→2회, 프리덤 20→16회 (자동 적용)"}
     ]}$j$, 11),
    ('trait_b', 'veela', '벨라의 머리카락', '💫', '독특함 · 까다로운 성질 — 취향이 확고하고 고집 있는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "목표 선언", "desc": "다른 사람이 추천한 책 읽고 후기 쓰면 +1 (월 최대 2점)", "points": 1, "monthly_max": 2},
       {"code": "B", "title": "주사위", "desc": "서브 미션 2회 클리어하면 6면 주사위 (1~2 → 0점 / 3~4 → +1 / 5 → +2 / 6 → +3)", "dice": [0, 0, 1, 1, 2, 3], "monthly_max": 1},
       {"code": "C", "title": "독서 테마 결산", "desc": "월초에 나만의 테마 선언 (예: 이별), 완독 후기 +1", "points": 1, "monthly_max": 2}
     ]}$j$, 12),
    ('trait_b', 'thestral', '세스트랄의 꼬리털', '💀', '죽음 · 강력한 힘 · 신비로움 — 남들이 잘 안 보는 걸 보는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "시간을 건너온 목소리", "desc": "이미 세상을 떠난 작가의 책 1권 완독 + 후기 +1 (프로그램 책 제외)", "points": 1, "monthly_max": 2},
       {"code": "B", "title": "숨은 힘", "desc": "같은 달에 오프 1회 + 온라인 프로 1회 참석 시 +2", "points": 2, "monthly_max": 1},
       {"code": "C", "title": "강력한 힘", "desc": "소지자가 참석한 오프 1회의 오프 쿠폰 2배 (추가 쿠폰 3)", "coupon": 3, "monthly_max": 1}
     ]}$j$, 13),
    ('trait_b', 'phoenix', '불사조의 깃털', '🔥', '독립성 · 폭넓은 잠재력 — 혼자서도 해내고 여러 활동에 고르게 손대는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "혼자 짝 프리덤", "desc": "월 3회, 혼자 프리덤해도 짝 프리덤으로 인정 (프리덤 자습실의 🔥 혼자 인정 버튼)"},
       {"code": "B", "title": "월 올라운더", "desc": "프리덤 주 3회 달성한 주 3주 이상 / 필사 인정 2회 / 오프 1회 / 메인 미션 클리어 중 3개 이상 달성 +2", "points": 2, "monthly_max": 1},
       {"code": "C", "title": "능력 빌리기", "desc": "월 1회, 버드나무 A / 무궁화 A / 물푸레 A / 벨라 A / 유니콘 A 중 하나를 그달 한 번 사용", "monthly_max": 1,
        "borrow": ["trait_a:willow:A", "trait_a:mugunghwa:A", "trait_a:ash:A", "trait_b:veela:A", "trait_b:unicorn:A"]}
     ]}$j$, 14),
    ('trait_b', 'unicorn', '유니콘의 털', '🦄', '안정성 · 일관성 — 흔들림 없이 같은 리듬을 지키는 사람용', $j$
     {"abilities": [
       {"code": "A", "title": "한 작가 몰아읽기", "desc": "한 작가(또는 시리즈) 책을 2권 이상 읽고 후기 +2", "points": 2, "monthly_max": 1},
       {"code": "B", "title": "고정 요일 프리덤", "desc": "월초에 요일 1개 선언, 4주 모두 그 요일에 프리덤 인증 +2", "points": 2, "monthly_max": 1},
       {"code": "C", "title": "단골 자리", "desc": "월초에 단골 장소 1곳 선언, 그 장소에서 프리덤 3회 사진 인증 +1. 인정: 카페·공원·서점·도서관", "points": 1, "monthly_max": 2}
     ]}$j$, 15)
 ) as o(kind, code, label, icon, description, config, ord)
 where e.code = 'hogwart-2027'
on conflict (event_id, kind, code) do nothing;


-- ---------------------------------------------------------------------
-- 5. 활동 종류 = 쿠폰 받는 방법 (기획서 2차 피드백)
-- ---------------------------------------------------------------------
insert into public.activity_types (event_id, code, label, icon, hint, coupon_delta, self_report, daily_limit, is_system, sort_order)
select e.event_id, a.code, a.label, a.icon, a.hint, a.coupon, a.self_report, a.daily_limit, a.is_system, a.ord
  from public.events e
 cross join (values
    ('online_pro',     '온라인 프로',              '💻', null,                             2, true,  1::int,    false, 1),
    ('offline_pro',    '오프라인 프로 (모든 종류)', '🏰', null,                             3, true,  1,         false, 2),
    ('review_short',   '책후기 (400쪽 이하)',       '📖', '온라인 프로 책 제외',              2, true,  2,         false, 3),
    ('review_long',    '책후기 (400쪽 이상)',       '📚', '온라인 프로 책 제외',              3, true,  2,         false, 4),
    ('bookbap',        '책밥 당일 완독 후기',        '🍚', '1권만 인정',                       2, true,  1,         false, 5),
    ('photo',          '사진작가 (#예언자일보)',     '📸', null,                             2, true,  1,         false, 6),
    ('transcribe',     '필사',                     '✒️', null,                             1, true,  1,         false, 7),
    ('penalty_cup',    '일회용품 사용 감점',         '🥤', null,                            -5, false, null,      false, 20),
    ('penalty_jpbook', '일본책 감점',               '⛔', '비문학 여성 작가 등 예외는 회의록 기준', -8, false, null, false, 21),
    ('checkin',        '프리덤 (같은 시간 같은 기숙사 2명↑)', '📖', '프리덤 자습실에서 자동', 1, false, null, true, 90)
 ) as a(code, label, icon, hint, coupon, self_report, daily_limit, is_system, ord)
 where e.code = 'hogwart-2027'
on conflict (event_id, code) do nothing;


-- ---------------------------------------------------------------------
-- 6. 아이템 — 위즐리 자매 장난감 가게 (상점 물품 2차 피드백) + 보상 증표
--    price null = 가격 미정 / on_sale false = 준비중·보류
-- ---------------------------------------------------------------------
insert into public.items (event_id, kind, category, name, name_en, description, price, on_sale, stock_limit,
                          image_url, effect_type, effect, sort_order)
select e.event_id, i.kind, i.category, i.name, i.name_en, i.description, i.price, i.on_sale, i.stock_limit,
       i.image_url, i.effect_type, i.effect::jsonb, i.ord
  from public.events e
 cross join (values
    ('consumable', '허니듀크 & 폼프리 병동', '도비의 자유 양말', 'Dobby''s Sock',
     '이번 주 서브 미션 1회를 우리 기숙사원 1명이 성공할 수 있는 프리패스권. 온라인 프로 페널티에서도 자유',
     7, true, null::int, 'assets/item/socks.png', 'support', '{"target":"own_member"}', 101),
    ('consumable', '허니듀크 & 폼프리 병동', '버터맥주 이용권', 'Butterbeer Pass',
     '오프라인 모임에서 우리 기숙사원 1명이 일회용 컵을 사용해도 감점 패널티를 받지 않는 면책권',
     2, true, null, 'assets/item/ticket.png', 'support', '{"target":"own_member"}', 102),
    ('consumable', '허니듀크 & 폼프리 병동', '엑스펙토 패트로눔', 'Expecto Patronum',
     '지도 위에 출몰해 우리 기숙사 활동을 가로막는 디멘터(패널티 구역)를 은빛 수호신으로 몰아낸다',
     3, true, null, 'assets/item/patronus.png', 'support', null, 103),

    ('consumable', '종코의 장난감 가게 & 결투 클럽', '어둠의 가루', 'Instant Darkness Powder',
     '단톡방에 뿌려 1시간 동안 다른 기숙사 전체의 프리덤 인증 및 스킬 발동을 봉인',
     2, true, null, null, 'attack', '{"effect":"checkin_block","target":"other_teams","minutes":60}', 201),
    ('consumable', '종코의 장난감 가게 & 결투 클럽', '스투페파이', 'Stupefy',
     '다른 기숙사 멤버 1명의 다음 프리덤 인증 타이밍을 3시간 동안 얼린다',
     2, true, null, null, 'attack', '{"effect":"checkin_block","target":"member","minutes":180}', 202),
    ('consumable', '종코의 장난감 가게 & 결투 클럽', '익스펠리아르무스', 'Expelliarmus',
     '다른 기숙사가 우리 기숙사(또는 기숙사원)에게 쓴 공격성 방해 아이템이나 지팡이 스킬을 즉시 쳐내 무력화',
     3, true, null, 'assets/item/wand.png', 'defense', '{"target":"team"}', 203),
    ('consumable', '종코의 장난감 가게 & 결투 클럽', '펜리르의 이빨', 'Fenrir''s Tooth',
     '다른 기숙사가 우리에게 쓴 방해 아이템을 반사해 그 저주 효과를 상대 기숙사에게 고스란히 되돌린다',
     4, true, null, null, 'defense', '{"target":"team"}', 204),
    ('consumable', '종코의 장난감 가게 & 결투 클럽', '임페리우스 저주', 'Imperius Curse',
     '다른 기숙사 멤버 1명을 조종해 그 사람의 인증을 우리 기숙사의 인증 1회로 복제 인정',
     3, true, null, null, 'attack', '{"target":"member"}', 205),

    ('consumable', '스크리벤샤프트 & 도서관', '루모스 맥시마', 'Lumos Maxima',
     '오늘 하루 동안 우리 기숙사원들이 올리는 프리덤 인증의 획득 포인트를 2배로',
     3, true, null, 'assets/item/golden.png', 'support', '{"effect":"checkin_double","target":"own_team","until":"day_end"}', 301),

    ('consumable', '올리반더스 & 마법 공방', '쌍둥이 코어 공명석', 'Priori Incantatem Stone',
     '같은 목재나 심재를 가진 기숙사원 2명이 결속해, 이번 주 둘 중 한 명만 미션을 성공해도 둘 다 성공 인정',
     2, true, null, 'assets/item/stone.png', 'support', null, 401),          -- TODO 나중에 3~4개로 인상 검토
    ('consumable', '올리반더스 & 마법 공방', '복제 마법', 'Geminio',
     '우리 기숙사 금고에 보유 중인 일반 소모품 쿠폰 1개를 똑같이 1개 더 복제',
     null, false, null, null, 'support', null, 402),                         -- 상시 판매 X, 때가 되면 가끔. TODO 가격
    ('consumable', '올리반더스 & 마법 공방', '사랑의 묘약 피오니', 'Amortentia Drop',
     '같은 기숙사원 2명을 지정해 둘 다 서브미션 성공 시 보상 2배',
     2, true, null, 'assets/item/lovepotion.png', 'support', null, 403),

    ('consumable', '쓰리 브룸스틱스 & 보긴 앤 버크', '비명 지르는 요요', 'Screaming Yo-yo',
     '단톡방이 조용할 때 요요 이미지를 본방에 올리면 이벤트팀이 공지방에 미니게임을 열어 쿠폰을 뿌린다',
     1, true, null, null, 'fun', null, 501),
    ('consumable', '쓰리 브룸스틱스 & 보긴 앤 버크', '대형 질척이 늪', 'Grand Portable Swamp',
     '(보류)', null, false, null, null, 'attack', null, 502),
    ('consumable', '쓰리 브룸스틱스 & 보긴 앤 버크', '스컹크 냄새탄 세례', 'Dungbomb Barrage',
     '본방에 뿌리면 하루 사담날이 된다',
     1, true, null, 'assets/item/bomb.png', 'fun', null, 503),
    ('consumable', '쓰리 브룸스틱스 & 보긴 앤 버크', '속기 깃펜 군단', 'Auto-Quill Swarm',
     '스피드 퀴즈 최종 채점 시 우리 기숙사가 제출한 오답 중 2개를 정답 처리',
     10, true, null, null, 'support', null, 504),
    ('consumable', '쓰리 브룸스틱스 & 보긴 앤 버크', '추적 나침반', 'Horcrux Compass',
     '5월 말 발동. 6월 초 공개될 볼드모트 히든 공략 조건 중 1가지를 우리 기숙사만 2주 먼저 비공개 열람',
     null, false, 1, null, 'support', null, 505),                            -- 4월 말 판매, 1개 한정, 가격 아주 비싸게. TODO 가격·판매기간
    ('consumable', '쓰리 브룸스틱스 & 보긴 앤 버크', '맨드레이크 특효 회복약', 'Mandrake Restorative Draught',
     '2월 석화 미션 진행 시, 2인 프리덤 3회 없이 석화된 우리 기숙사원 1명을 즉시 해제해 그 주 점수를 정상 획득',
     2, true, null, 'assets/item/golden_potion.png', 'support', '{"effect":"clear","code":"petrified","target":"own_member"}', 506),

    ('badge', '보상', '투명 망토', 'Invisibility Cloak',
     '1월 메인 미션(체스판 영토점령전) 1등 기숙사 보상',
     null, false, null, 'assets/item/cloak.png', 'reward', null, 901)
 ) as i(kind, category, name, name_en, description, price, on_sale, stock_limit, image_url, effect_type, effect, ord)
 where e.code = 'hogwart-2027'
on conflict (event_id, name) do nothing;


-- ---------------------------------------------------------------------
-- 7. 미션
--   main  : 월 메인 미션 (기숙사 보상, 관리자 지급)
--   board : 체스판 칸 미션 = 체스판 미션2 완독 미션 (1~43, 48~61)
--   sub   : 서브 미션 (지팡이 능력치 보상, 참가자가 직접 받기) — 체스판 미션2 44~47 (3월)
-- ---------------------------------------------------------------------
insert into public.missions (event_id, type, code, month, title, description, scope, reward_kind, reward_item_id,
                             claim_limit, starts_at, ends_at, sort_order)
select e.event_id, 'main', 'main-01', 1, '마법사의 체스판 영토점령전',
       '한 달 동안 체스판 칸을 점령하는 기숙사 대항전. 칸마다 완독 미션을 하고 점령. 1등 기숙사에게 투명 망토',
       'team', 'item', i.item_id, 1, '2027-01-01 00:00+09', '2027-01-31 23:59:59+09', 1
  from public.events e
  join public.items i on i.event_id = e.event_id and i.name = '투명 망토'
 where e.code = 'hogwart-2027'
on conflict (event_id, type, code) do nothing;

insert into public.missions (event_id, type, code, title, description, scope, reward_kind, claim_limit, sort_order)
select e.event_id, 'board', m.code, m.title, m.descr, m.scope, 'none', null, m.code::int
  from public.events e
 cross join (values
    ('1',  '펜시브 기억 저장소', '에세이집 완독 후 후기 올리기', 'member'),
    ('2',  '아모르텐시아 연구소', '로맨스 소설 완독', 'member'),
    ('3',  '다이애건 앨리 현지 답사', '판타지 소설(마법, 이세계, 용 등) 완독', 'member'),
    ('4',  '움직이는 초상화', '인물 인터뷰집, 대담집, 구술사(말로 기록한 이야기) 완독', 'member'),
    ('5',  '마법 무선 라디오', '미디어, 언론, 방송, 커뮤니케이션을 다룬 책 완독', 'member'),
    ('6',  '도비의 작은 양말', '200쪽 이하 짧은 책 2권 완독', 'member'),
    ('7',  '마담 핀스의 사서 수첩', '책, 독서, 도서관, 서점, 글쓰기가 소재인 책 완독', 'member'),
    ('8',  '고대 룬 문자 해독반', '언어학, 문자, 번역, 어원 관련 책 완독', 'member'),
    ('9',  '산수점술 수업', '수학, 통계, 확률, 논리 퍼즐 책 완독', 'member'),
    ('10', '마법 지리학', '여행기, 기행문, 탐험기 완독', 'member'),
    ('11', '마법 미술관', '미술사, 화가 평전, 예술가 에세이 완독', 'member'),
    ('12', '호그와트 합창단', '음악, 음악가, 공연예술을 다룬 책 완독', 'member'),
    ('13', '움직이는 계단', '건축, 도시, 집, 공간을 다룬 책 완독', 'member'),
    ('14', '비터의 방망이', '스포츠 논픽션, 선수 이야기, 운동 에세이 완독', 'member'),
    ('15', '죽음의 성물 앞에서', '죽음, 상실, 애도, 삶의 마지막을 다룬 책 완독', 'member'),
    ('16', '순혈주의 깨기', '차별, 혐오, 소수자, 이민, 난민을 다룬 책 완독', 'member'),
    ('17', '마법부 장관 선거', '정치, 민주주의, 외교, 권력을 다룬 책 완독', 'member'),
    ('18', '그린델왈드의 전쟁', '전쟁을 다룬 소설이나 전쟁사 완독', 'member'),
    ('19', '버로우의 식탁', '가족(부모, 자식, 형제, 육아)을 다룬 소설이나 에세이 완독', 'member'),
    ('20', '호그와트 교수회의', '교육, 학교, 교사, 학습법을 다룬 책 완독', 'member'),
    ('21', '마법 세계 문학', '마술적 리얼리즘 소설(환상과 현실이 섞인 이야기) 완독', 'member'),
    ('22', '마법사 학위 수여식', '노벨문학상 수상 작가의 책 완독', 'member'),
    ('23', '머글 아이들의 동화', '동화, 그림책, 아동문학 완독', 'member'),
    ('24', '리디큘러스!', '유머, 코미디, 풍자 소설이나 에세이 완독', 'member'),
    ('25', '신입생 환영회', '청소년 소설, 성장소설 완독', 'member'),
    ('26', '호그와트 연극 동아리', '희곡, 시나리오, 대본집 완독', 'member'),
    ('27', '마음의 방어술 수업', '자기계발, 습관, 마음챙김 책 완독', 'member'),
    ('28', '도서관 장서 채우기', '기숙사원이 서로 다른 분류(총류, 철학, 종교, 사회과학, 자연과학, 기술과학, 예술, 언어, 문학, 역사) 책을 읽어서 10칸 중 8칸 채우기', 'team'),
    ('29', '보바통 아카데미', '프랑스어권 작가의 소설 완독', 'member'),
    ('30', '덤스트랭 마법학교', '러시아, 동유럽, 북유럽 작가의 소설 완독', 'member'),
    ('31', '마호도코로의 그림자', '일본의 제국주의, 식민 지배, 전쟁 책임, 일본 사회를 비판적으로 다룬 책 완독', 'member'),
    ('32', '우가두 마법학교', '아프리카, 중동, 남아시아 작가의 책 완독', 'member'),
    ('33', '1학년 성적표', '작가의 데뷔작(첫 책) 완독', 'member'),
    ('34', '올빼미 우편 신간 배달', '출간 6개월 이내 신간 완독', 'member'),
    ('35', '다국어 마법사', '외국어 원서 완독 (고난도)', 'member'),
    ('36', 'O.W.L. 진로 상담', '직업, 커리어, 진로를 다룬 책 완독', 'member'),
    ('37', '고드릭 골짜기 성당', '종교, 종교학, 영성, 경전을 다룬 책 완독', 'member'),
    ('38', '마법사 로브 재단사', '패션, 디자인, 사진을 다룬 책 완독', 'member'),
    ('39', '머글 영화관', '영화, 드라마, 대중문화를 다룬 책 완독', 'member'),
    ('40', '위저드 체스 대회', '게임, 체스, 바둑, 놀이를 다룬 책 완독', 'member'),
    ('41', '머글 발명품 연구소', '공학, 기술, 발명, 산업 관련 책 완독', 'member'),
    ('42', '기숙사 공통 교과서', '기숙사원 3명 이상이 같은 책 완독', 'team'),
    ('43', '시리즈 이어달리기', '기숙사원 3명이 같은 시리즈의 1권, 2권, 3권을 각각 완독', 'team'),
    ('48', '톰 리들의 일기장', '일기 형식으로 쓰인 소설이나 일기 모음집 완독', 'member'),
    ('49', '올빼미 편지함', '편지로만 이루어진 서간체 소설이나 편지 모음집 완독', 'member'),
    ('50', '폴리주스 마법약', '제목에 사람 이름이 들어간 책 완독', 'member'),
    ('51', '애니마구스', '동물이 주인공이거나 화자인 소설 완독', 'member'),
    ('52', '니콜라스 플라멜의 노후', '노인이 주인공인 소설 완독', 'member'),
    ('53', '거의 목 없는 닉', '제목에 신체 부위(머리, 눈, 손, 심장 등)가 들어간 책 완독', 'member'),
    ('54', '호그와트 급행열차', '기숙학교, 학원, 합숙 생활이 배경인 소설 완독', 'member'),
    ('55', '나의 호그스미드', '내가 가본 적 있는 도시가 배경인 책 완독', 'member'),
    ('56', '7개의 호크룩스', '제목에 숫자가 들어간 책 완독', 'member'),
    ('57', '스핑크스의 수수께끼', '제목이 질문 형태(물음표나 의문문)인 책 완독', 'member'),
    ('58', '룬 한 글자', '제목이 한 글자인 책 완독', 'member'),
    ('59', '이름 마법', '내 닉네임 첫 글자의 초성과 저자 이름 첫 글자의 초성이 같은 책 완독. 한국 작가는 성 기준, 번역서는 한글 표기 첫 글자. 쌍자음은 같은 자음 (ㄲ=ㄱ). 닉네임이 한글이 아니면 첫 한글 글자 기준', 'member'),
    ('60', '비밀의 방 서점', '독립출판물이나 독립서점에서 산 책 완독', 'member'),
    ('61', '2학년 진급', '이어지는 시리즈물의 2권 완독', 'member')
 ) as m(code, title, descr, scope)
 where e.code = 'hogwart-2027'
on conflict (event_id, type, code) do nothing;

-- 3월 서브 미션 (체스판 미션2 44~47). 점수·능력치는 회의에서 확정 → 확정 전이라 is_active=false
insert into public.missions (event_id, type, code, month, title, description, scope, reward_kind, reward_stat, reward_value,
                             claim_limit, is_active, sort_order)
select e.event_id, 'sub', m.code, 3, m.title, m.descr, 'member', 'stat', null, 1, 1, false, m.code::int
  from public.events e
 cross join (values
    ('44', '천문탑 별빛 필사', '읽은 책에서 별, 달, 밤하늘이 나오는 문장을 필사해서 인증하기'),
    ('45', '꿈 해석 숙제', '읽은 책에서 꿈이 나오는 장면 찾아 인증하기'),
    ('46', '패트로누스 주문 연습', '읽다가 행복했던 문장 1개 필사해서 인증하기'),
    ('47', '루핀 교수의 보름달 밤', '보름달 전후 1일 안, 밤 시간에 프리덤 인증하기 (밤 시간 기준은 회의에서 확정)')
 ) as m(code, title, descr)
 where e.code = 'hogwart-2027'
on conflict (event_id, type, code) do nothing;

-- 회의록에 나온 서브 미션 (서브 미션 보상 = 지팡이 능력치, 결투 클럽·쌍둥이 지팡이 = 기본마력)
insert into public.missions (event_id, type, code, month, title, description, scope, reward_kind, reward_stat, reward_value,
                             claim_limit, is_active, sort_order)
select e.event_id, 'sub', m.code, m.month, m.title, m.descr, 'member', 'stat', m.stat, m.val, m.lim, m.active, m.ord
  from public.events e
 cross join (values
    ('twin-wand', null::smallint, '쌍둥이 지팡이', '같은 심재끼리 월 1회 같은 책을 읽고 책후기를 남기면 기본마력 (점수 TODO)', 'mana', 2, 6, false, 101),
    ('duel-club', null::smallint, '결투 클럽', '기숙사별 같은 학년끼리 1주일간 프리덤 횟수 대결. 1~4등 순서대로 기본마력 +3/2/1/0 (관리실에서 순위대로 지급)', 'mana', 3, 1, false, 102)
 ) as m(code, month, title, descr, stat, val, lim, active, ord)
 where e.code = 'hogwart-2027'
on conflict (event_id, type, code) do nothing;


-- ---------------------------------------------------------------------
-- 8. 멤버 (전역) — forWitches/ollivanders.html 초안의 28명
--    TODO: 명단 최신화. 로그인 연결은 첫 로그인 후 관리실 > 멤버에서 승인
-- ---------------------------------------------------------------------
insert into public.members (name)
select n from unnest(array[
    '최미노', '밍보', '유재', '고래', '구마', '난수', '당근', '동글',
    '따란', '모모', '모아나', '새벽', '송', '수리', '스물', '신디',
    '써니', '에스', '영원', '유누', '윤슬', '이리', '임유월', '제임스',
    '주니', '채채', '초록', '최리'
]) as n
on conflict (name) do nothing;

-- 기숙사 배정(뽑기 결과)은 관리실 > 기숙사 배정에서. 아래처럼 SQL 로 넣어도 됨
-- insert into public.event_participants (event_id, member_id, team_id, team_seq, event_role)
-- select e.event_id, m.member_id, t.team_id, v.seq, case when v.seq = 7 then 'manager' else 'player' end
--   from (values ('gryffindor', '최미노', 1)) as v(team_code, member_name, seq)
--   join public.events e on e.code = 'hogwart-2027'
--   join public.teams t on t.event_id = e.event_id and t.code = v.team_code
--   join public.members m on m.name = v.member_name
-- on conflict (event_id, member_id) do nothing;


-- ---------------------------------------------------------------------
-- 9. 체스판 64칸 — 네 귀퉁이 2×2 는 각 기숙사 본진
-- ---------------------------------------------------------------------
insert into public.board_cells (event_id, coord, owner_team_id, is_base)
select e.event_id, c.coord, t.team_id, t.team_id is not null
  from public.events e
 cross join (select chr(64 + col) || r as coord from generate_series(1, 8) col, generate_series(1, 8) r) c
  left join (values
    ('A1', 'gryffindor'), ('A2', 'gryffindor'), ('B1', 'gryffindor'), ('B2', 'gryffindor'),
    ('G7', 'slytherin'),  ('G8', 'slytherin'),  ('H7', 'slytherin'),  ('H8', 'slytherin'),
    ('A7', 'ravenclaw'),  ('A8', 'ravenclaw'),  ('B7', 'ravenclaw'),  ('B8', 'ravenclaw'),
    ('G1', 'hufflepuff'), ('G2', 'hufflepuff'), ('H1', 'hufflepuff'), ('H2', 'hufflepuff')
  ) b(coord, team_code) on b.coord = c.coord
  left join public.teams t on t.event_id = e.event_id and t.code = b.team_code
 where e.code = 'hogwart-2027'
on conflict (event_id, coord) do nothing;

commit;

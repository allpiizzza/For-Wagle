-- =====================================================================
--  초기 데이터 : 호그와트 독서모임 이벤트 (2027 상반기)
--
--  실행 순서: schema.sql → 이 파일 (Supabase SQL Editor 에 통째로 붙여넣기)
--  ID 를 하드코딩하지 않고 events.code / teams.code / items.name 으로 찾아 넣는다.
--  여러 번 실행해도 중복으로 쌓이지 않도록 on conflict / not exists 처리.
--
--  출처
--   - 팀(기숙사)·본진 좌표 : forWitches/chess.html 초안
--   - 멤버 28명           : forWitches/ollivanders.html 초안 (DEFAULT_MEMBERS)
--   - 아이템·가격          : 위즐리 자매 장난감 가게 아이템 정리 문서
--   - 메인미션             : 기획 회의록 (1월 체스판 → 1등 팀 투명망토)
--
--  ⚠ 확인 필요 표시(TODO)는 회의에서 아직 정해지지 않은 값
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1. 이벤트
-- ---------------------------------------------------------------------
insert into events (code, name, starts_on, ends_on)
values ('hogwart-2027', '호그와트 독서모임', '2027-01-01', '2027-06-30')   -- TODO: 시작·종료일 확인
on conflict (code) do nothing;


-- ---------------------------------------------------------------------
-- 2. 팀 (4개 기숙사)
-- ---------------------------------------------------------------------
insert into teams (event_id, code, name, icon, color, sort_order)
select e.event_id, t.code, t.name, t.icon, t.color, t.ord
  from events e
 cross join (values
    ('gryffindor', '그리핀도르', '🦁', '#7a1419', 1),
    ('slytherin',  '슬리데린',   '🐍', '#123d30', 2),
    ('ravenclaw',  '래번클로',   '🦅', '#142f57', 3),
    ('hufflepuff', '후플푸프',   '🦡', '#8a6400', 4)
 ) as t(code, name, icon, color, ord)
 where e.code = 'hogwart-2027'
on conflict (event_id, code) do nothing;


-- ---------------------------------------------------------------------
-- 3. 멤버 (전역) — 초안의 28명. 모임 권한은 기본 member
--    TODO: 명단 최신화, 전체관리자(super_admin)·이벤트 관리자(event_admin) 지정
-- ---------------------------------------------------------------------
insert into members (name)
select n from unnest(array[
    '최미노', '밍보', '유재', '고래', '구마', '난수', '당근', '동글',
    '따란', '모모', '모아나', '새벽', '송', '수리', '스물', '신디',
    '써니', '에스', '영원', '유누', '윤슬', '이리', '임유월', '제임스',
    '주니', '채채', '초록', '최리'
]) as n
on conflict (name) do nothing;

-- 예) 권한 지정
-- update members set role = 'super_admin' where name in ('...');
-- update members set role = 'event_admin' where name in ('...');


-- ---------------------------------------------------------------------
-- 4. 팀 배정 (teams_members) — 랜덤 뽑기 후 채우기
--    팀당 7명, 순번(grade) 1~7, 7번 = 관리자(이벤트팀)
--    TODO: 뽑기 결과로 아래 values 를 채운 뒤 주석 해제
-- ---------------------------------------------------------------------
-- insert into teams_members (event_id, team_id, member_id, grade, role)
-- select e.event_id, t.team_id, m.member_id, v.grade,
--        case when v.grade = 7 then 'admin' else 'member' end
--   from (values
--         ('gryffindor', '최미노', 1),
--         ('gryffindor', '밍보',   2)
--         -- ...
--        ) as v(team_code, member_name, grade)
--   join events  e on e.code = 'hogwart-2027'
--   join teams   t on t.event_id = e.event_id and t.code = v.team_code
--   join members m on m.name = v.member_name
-- on conflict (event_id, member_id) do nothing;


-- ---------------------------------------------------------------------
-- 5. 아이템 (위즐리 자매 장난감 가게 + 보상용 증표)
--    price = 버터맥주 쿠폰 개수, null = 가격 미정/비매품
--    image_url 은 hogwart/ 페이지 기준 상대경로 (forWitches/assets/item 복사 예정)
-- ---------------------------------------------------------------------
insert into items (event_id, kind, category, name, name_en, description, price, on_sale, stock_limit, image_url, sort_order)
select e.event_id, i.kind, i.category, i.name, i.name_en, i.description, i.price, i.on_sale, i.stock_limit, i.image_url, i.ord
  from events e
 cross join (values
    -- 1. 허니듀크 & 폼프리 병동 (휴식·보호·위기 구제)
    ('toy', '허니듀크 & 폼프리 병동', '도비의 자유 양말', 'Dobby''s Sock',
     '이번 주 서브 미션 1회를 우리 팀원 1명이 성공 처리할 수 있는 프리패스권. 온라인 프로 페널티에서도 자유',
     7, true, null::int, 'assets/item/socks.png', 101),
    ('toy', '허니듀크 & 폼프리 병동', '버터맥주 이용권', 'Butterbeer Pass',
     '오프라인 모임에서 우리 팀원 1명이 일회용 컵을 사용해도 감점 패널티를 받지 않는 면책권',
     2, true, null, 'assets/item/ticket.png', 102),
    ('toy', '허니듀크 & 폼프리 병동', '엑스펙토 패트로눔', 'Expecto Patronum',
     '지도 위에 출몰해 우리 팀 활동을 가로막는 디멘터(패널티 구역)를 몰아낸다',
     3, true, null, 'assets/item/patronus.png', 103),

    -- 2. 종코의 장난감 가게 & 결투 클럽 (대항전·견제·방어)
    ('toy', '종코의 장난감 가게 & 결투 클럽', '어둠의 가루', 'Instant Darkness Powder',
     '단톡방에 뿌려 1시간 동안 다른 팀 전체의 프리덤 인증 및 스킬 발동을 봉인',
     2, true, null, null, 201),
    ('toy', '종코의 장난감 가게 & 결투 클럽', '스투페파이', 'Stupefy',
     '다른 팀 멤버 1명의 다음 프리덤 인증 타이밍을 3시간 동안 얼린다',
     2, true, null, null, 202),
    ('toy', '종코의 장난감 가게 & 결투 클럽', '익스펠리아르무스', 'Expelliarmus',
     '다른 팀이 우리 팀(또는 팀원)에게 쓴 공격성 방해 아이템이나 지팡이 스킬을 즉시 무력화',
     3, true, null, null, 203),
    ('toy', '종코의 장난감 가게 & 결투 클럽', '펜리르의 이빨', 'Fenrir''s Tooth',
     '다른 팀이 우리에게 쓴 방해 아이템을 반사해 그 효과를 상대 팀에게 되돌린다',
     4, true, null, null, 204),
    ('toy', '종코의 장난감 가게 & 결투 클럽', '임페리우스 저주', 'Imperius Curse',
     '다른 팀 멤버 1명의 인증을 우리 팀의 인증 1회로 복제 인정',
     3, true, null, null, 205),

    -- 3. 스크리벤샤프트 & 도서관 (퀴즈·정보전·지식 특권)
    ('toy', '스크리벤샤프트 & 도서관', '루모스 맥시마', 'Lumos Maxima',
     '오늘 하루 동안 우리 팀원들이 올리는 프리덤 인증의 획득 포인트를 2배로',
     3, true, null, null, 301),

    -- 4. 올리반더스 & 마법 공방 (지팡이 성장·시너지)
    ('toy', '올리반더스 & 마법 공방', '쌍둥이 코어 공명석', 'Priori Incantatem Stone',
     '같은 목재나 심재를 가진 팀원 2명이 결속해, 이번 주 둘 중 한 명만 미션을 성공해도 둘 다 성공 인정',
     2, true, null, 'assets/item/stone.png', 401),                       -- 추후 3~4개로 인상 검토
    ('toy', '올리반더스 & 마법 공방', '복제 마법', 'Geminio',
     '우리 팀 금고에 보유 중인 일반 소모품 1개를 똑같이 1개 더 복제',
     null, false, null, null, 402),                                       -- 상시 판매 X, 때때로 오픈. TODO: 가격
    ('toy', '올리반더스 & 마법 공방', '사랑의 묘약 피오니', 'Amortentia Drop',
     '같은 팀원 2명을 지정해 둘 다 서브미션 성공 시 보상 2배',
     2, true, null, 'assets/item/lovepotion.png', 403),

    -- 5. 쓰리 브룸스틱스 & 보긴 앤 버크 (친목·결속·비밀 암시장)
    ('toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '비명 지르는 요요', 'Screaming Yo-yo',
     '단톡방이 조용할 때 요요 이미지를 올리면 이벤트팀이 공지방에 미니게임을 열어 쿠폰을 뿌린다',
     1, true, null, null, 501),
    ('toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '대형 질척이 늪', 'Grand Portable Swamp',
     '(보류)',
     null, false, null, null, 502),                                       -- 보류
    ('toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '스컹크 냄새탄 세례', 'Dungbomb Barrage',
     '본방에 뿌리면 하루 사담날이 된다',
     1, true, null, 'assets/item/bomb.png', 503),
    ('toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '속기 깃펜 군단', 'Auto-Quill Swarm',
     '스피드 퀴즈 최종 채점 시 우리 팀 오답 중 2개를 정답 처리',
     10, true, null, null, 504),
    ('toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '추적 나침반', 'Horcrux Compass',
     '5월 말 발동. 6월 초 공개될 볼드모트 히든 공략 조건 중 1가지를 우리 팀만 2주 먼저 비공개 열람',
     null, false, 1, null, 505),                                          -- 4월 말 판매, 1개 한정. TODO: 가격·판매기간
    ('toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '맨드레이크 특효 회복약', 'Mandrake Restorative Draught',
     '2월 석화 미션 진행 시, 2인 프리덤 3회 없이 석화된 우리 팀원 1명을 즉시 해제해 그 주 점수를 정상 획득',
     2, true, null, null, 506),

    -- 보상 전용 증표 (영구·공개, 비매품)
    ('badge', '보상', '투명 망토', 'Invisibility Cloak',
     '1월 메인미션(체스판 영토점령전) 1등 팀 보상',
     null, false, null, 'assets/item/cloak.png', 901)
 ) as i(kind, category, name, name_en, description, price, on_sale, stock_limit, image_url, ord)
 where e.code = 'hogwart-2027'
   and not exists (select 1 from items x where x.event_id = e.event_id and x.name = i.name);


-- ---------------------------------------------------------------------
-- 6. 퀘스트 — 메인미션
--    TODO: 2~6월 메인미션, 서브미션은 확정되면 퀘스트 관리자 페이지에서 추가
-- ---------------------------------------------------------------------
insert into quests (event_id, type, month, title, description, reward_kind, reward_item_id, starts_at, ends_at, sort_order)
select e.event_id, 'main', 1, '마법사의 체스판 영토점령전',
       '한 달 동안 체스판 칸을 점령하는 팀 대항전. 1등 팀에게 투명 망토 지급',
       'item', i.item_id, '2027-01-01 00:00+09', '2027-01-31 23:59+09', 1
  from events e
  join items i on i.event_id = e.event_id and i.name = '투명 망토'
 where e.code = 'hogwart-2027'
   and not exists (select 1 from quests q where q.event_id = e.event_id and q.type = 'main' and q.month = 1);


-- ---------------------------------------------------------------------
-- 7. 체스판 64칸 — 네 귀퉁이 2×2 는 각 팀 본진
-- ---------------------------------------------------------------------
insert into chesspan (event_id, coord, owner_team_id, is_base)
select e.event_id, c.coord, t.team_id, t.team_id is not null
  from events e
 cross join (
    select chr(64 + col) || row as coord
      from generate_series(1, 8) col, generate_series(1, 8) row
 ) c
  left join (values
    ('A1', 'gryffindor'), ('A2', 'gryffindor'), ('B1', 'gryffindor'), ('B2', 'gryffindor'),
    ('G7', 'slytherin'),  ('G8', 'slytherin'),  ('H7', 'slytherin'),  ('H8', 'slytherin'),
    ('A7', 'ravenclaw'),  ('A8', 'ravenclaw'),  ('B7', 'ravenclaw'),  ('B8', 'ravenclaw'),
    ('G1', 'hufflepuff'), ('G2', 'hufflepuff'), ('H1', 'hufflepuff'), ('H2', 'hufflepuff')
  ) b(coord, team_code) on b.coord = c.coord
  left join teams t on t.event_id = e.event_id and t.code = b.team_code
 where e.code = 'hogwart-2027'
on conflict (event_id, coord) do nothing;

commit;


-- ---------------------------------------------------------------------
-- 확인용
-- ---------------------------------------------------------------------
-- select * from teams   where event_id = (select event_id from events where code = 'hogwart-2027');
-- select category, name, price, on_sale from items order by sort_order;
-- select coord, owner_team_id, is_base from chesspan where is_base;

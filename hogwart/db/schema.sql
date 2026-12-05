-- =====================================================================
--  hogwart 이벤트 DB 스키마 (PostgreSQL / Supabase)
--
--  모든 테이블에 event_id 를 두고 events(이벤트 마스터)로 회차를 구분한다.
--  같은 테이블을 다음 이벤트에서도 그대로 재사용한다.
--
--  자식 테이블은 (event_id, xxx_id) 복합 FK 로 부모를 참조한다.
--  → 다른 이벤트의 팀/멤버/아이템이 섞여 들어가는 것을 DB가 막아준다.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. events : 이벤트 마스터
-- ---------------------------------------------------------------------
create table events (
    event_id    bigint generated always as identity primary key,
    code        text not null unique,              -- 예: 'hogwart-2027'
    name        text not null,                     -- 예: '호그와트 독서모임'
    starts_on   date,
    ends_on     date,
    is_active   boolean not null default true,
    created_at  timestamptz not null default now()
);

comment on table events is '이벤트 마스터. 테이블을 이벤트마다 재사용하기 위한 회차 구분';
comment on column events.event_id        is '이벤트 ID (PK)';
comment on column events.code            is '이벤트 코드 (예: hogwart-2027), 유일';
comment on column events.name            is '이벤트 이름';
comment on column events.starts_on       is '시작일';
comment on column events.ends_on         is '종료일';
comment on column events.is_active       is '진행 중 여부';
comment on column events.created_at      is '생성 시각';

-- ---------------------------------------------------------------------
-- 1. members : 와글 멤버 (이벤트와 무관한 전역 테이블) + 모임 권한
--    이벤트 참가·팀 배정은 teams_members 가 담당
-- ---------------------------------------------------------------------
create table members (
    member_id   bigint generated always as identity primary key,
    name        text not null,
    nickname    text,
    role        text not null default 'member'
                check (role in ('super_admin', 'event_admin', 'member')),
                -- 모임 권한 (이벤트와 무관)
                -- super_admin : 전체관리자 — 모임 전체·모든 이벤트 관리
                -- event_admin : 이벤트 관리자 — 이벤트 생성·운영 가능
                -- member      : 팀원 — 일반 참가자
                -- (특정 이벤트 안에서의 관리자 지정은 teams_members.role)
    is_active   boolean not null default true,
    created_at  timestamptz not null default now(),
    unique (name)
);

comment on table members is '와글 멤버 (이벤트와 무관한 전역 테이블). 이벤트 참가·팀 배정은 teams_members';
comment on column members.member_id       is '멤버 ID (PK)';
comment on column members.name            is '이름, 유일';
comment on column members.nickname        is '닉네임';
comment on column members.role            is '모임 권한: super_admin=전체관리자 / event_admin=이벤트 관리자 / member=팀원. 특정 이벤트 안의 관리자 지정은 teams_members.role';
comment on column members.is_active       is '활동 중 여부';
comment on column members.created_at      is '생성 시각';

-- ---------------------------------------------------------------------
-- 2. teams : 팀
-- ---------------------------------------------------------------------
create table teams (
    team_id     bigint generated always as identity primary key,
    event_id    bigint not null references events(event_id) on delete cascade,
    code        text not null,                     -- 'gryffindor' 등
    name        text not null,                     -- '그리핀도르'
    icon        text,
    color       text,
    sort_order  int not null default 0,
    unique (event_id, code),
    unique (event_id, team_id)
);

comment on table teams is '팀 (이벤트별)';
comment on column teams.team_id         is '팀 ID (PK)';
comment on column teams.event_id        is '이벤트 ID (→ events)';
comment on column teams.code            is '팀 코드 (예: gryffindor), 이벤트 내 유일';
comment on column teams.name            is '팀 이름 (예: 그리핀도르)';
comment on column teams.icon            is '아이콘(이모지)';
comment on column teams.color           is '대표 색상 (hex)';
comment on column teams.sort_order      is '표시 순서';

-- ---------------------------------------------------------------------
-- 3. teams_members : 멤버-팀 관계 (이벤트별 참가 + 팀 배정 + 학년)
--    이벤트마다 팀이 바뀌므로 여기서 (event_id, member_id) → team 을 관리.
--    이 표에 있는 멤버 = 해당 이벤트 참가자. 학년은 팀 정하고 1회 뽑기(고정)
-- ---------------------------------------------------------------------
create table teams_members (
    event_id    bigint not null,
    team_id     bigint not null,
    member_id   bigint not null,
    grade       smallint check (grade between 1 and 7),   -- 7학년 = 이벤트팀
    role        text not null default 'member'
                check (role in ('member', 'admin')),
                -- 이벤트별 권한
                -- member : 일반 팀원
                -- admin  : 이 이벤트의 관리자 (이번 이벤트에선 7학년/이벤트팀)
    joined_at   timestamptz not null default now(),
    primary key (event_id, member_id),                      -- 한 이벤트에 한 팀
    unique (event_id, team_id, grade),                      -- 팀 내 학년 중복 불가
    unique (event_id, member_id, team_id),                  -- 하위 테이블의 팀 일치 검사용
    foreign key (event_id, team_id) references teams(event_id, team_id) on delete cascade,
    foreign key (member_id)         references members(member_id)       on delete cascade
);

comment on table teams_members is '멤버-팀 관계. 이벤트별 참가 + 팀 배정 + 학년 + 이벤트 권한. 이 표에 있는 멤버 = 해당 이벤트 참가자';
comment on column teams_members.event_id        is '이벤트 ID (PK, → events)';
comment on column teams_members.team_id         is '배정된 팀 (→ teams)';
comment on column teams_members.member_id       is '멤버 ID (PK, → members)';
comment on column teams_members.grade           is '학년 1~7. 팀 정하고 1회 뽑기(고정), 팀 내 중복 불가. 7학년 = 이벤트팀';
comment on column teams_members.role            is '이벤트별 권한: member=일반 팀원 / admin=이 이벤트 관리자 (이번엔 7학년)';
comment on column teams_members.joined_at       is '배정 시각';

-- ---------------------------------------------------------------------
-- 4. items : 증표 / 장난감 메타
-- ---------------------------------------------------------------------
create table items (
    item_id     bigint generated always as identity primary key,
    event_id    bigint not null references events(event_id) on delete cascade,
    kind        text not null check (kind in ('toy', 'badge')),
                -- toy   : 1회성, 다른 팀에 비공개
                -- badge : 영구, 다른 팀에도 공개
    name        text not null,
    name_en     text,
    category    text,                              -- '허니듀크 & 폼프리 병동' 등 진열 구역
    description text,
    price       int check (price >= 0),            -- 버터맥주 쿠폰 개수, null = 비매품
    image_url   text,
    on_sale     boolean not null default true,
    stock_limit int check (stock_limit > 0),       -- 전체 판매 한정 수량 (예: 추적 나침반 1개)
    sale_from   timestamptz,
    sale_to     timestamptz,
    sort_order  int not null default 0,
    unique (event_id, item_id)
);

comment on table items is '증표·장난감 아이템 메타 (위즐리 자매 장난감 가게 진열 상품)';
comment on column items.item_id         is '아이템 ID (PK)';
comment on column items.event_id        is '이벤트 ID (→ events)';
comment on column items.kind            is '종류: toy=장난감(1회성, 다른 팀에 비공개) / badge=팀 증표(영구, 공개)';
comment on column items.name            is '아이템 이름';
comment on column items.name_en         is '영문 이름';
comment on column items.category        is '진열 구역 (예: 허니듀크 & 폼프리 병동)';
comment on column items.description     is '효과 설명';
comment on column items.price           is '가격 (버터맥주 쿠폰 개수). null = 비매품';
comment on column items.image_url       is '이미지 경로';
comment on column items.on_sale         is '판매 중 여부';
comment on column items.stock_limit     is '전체 판매 한정 수량 (예: 추적 나침반 1개). null = 무제한';
comment on column items.sale_from       is '판매 시작 시각. null = 제한 없음';
comment on column items.sale_to         is '판매 종료 시각. null = 제한 없음';
comment on column items.sort_order      is '표시 순서';

-- ---------------------------------------------------------------------
-- 5. teams_items : 팀 공용 창고
-- ---------------------------------------------------------------------
create table teams_items (
    id            bigint generated always as identity primary key,
    event_id      bigint not null,
    team_id       bigint not null,
    item_id       bigint not null,
    source        text not null default 'purchase'
                  check (source in ('purchase', 'admin', 'reward')),
    bought_by     bigint,                          -- 구매/지급 처리한 멤버
    acquired_at   timestamptz not null default now(),
    used_at       timestamptz,                     -- 사용·삭제 시 기록 (soft delete)
    memo          text,
    foreign key (event_id, team_id)   references teams(event_id, team_id)     on delete cascade,
    foreign key (event_id, item_id)   references items(event_id, item_id)     on delete cascade,
    foreign key (bought_by)           references members(member_id)           on delete set null
);
create index on teams_items (event_id, team_id) where used_at is null;

comment on table teams_items is '팀 공용 창고. 구매·관리자 지급·보상으로 받은 아이템 1개당 1행';
comment on column teams_items.id              is '보유 아이템 ID (PK)';
comment on column teams_items.event_id        is '이벤트 ID';
comment on column teams_items.team_id         is '보유 팀 (→ teams)';
comment on column teams_items.item_id         is '아이템 (→ items)';
comment on column teams_items.source          is '획득 경로: purchase=구매 / admin=관리자 지급 / reward=미션 보상';
comment on column teams_items.bought_by       is '구매·지급 처리한 멤버 (→ members)';
comment on column teams_items.acquired_at     is '획득 시각';
comment on column teams_items.used_at         is '사용(삭제) 시각. null = 보유 중 (soft delete)';
comment on column teams_items.memo            is '메모 (사용 대상 등)';

-- ---------------------------------------------------------------------
-- 6. quests : 메인미션 / 서브미션 / 지팡이(일일) 퀘스트 메타
-- ---------------------------------------------------------------------
create table quests (
    quest_id      bigint generated always as identity primary key,
    event_id      bigint not null references events(event_id) on delete cascade,
    type          text not null check (type in ('main', 'sub', 'wand')),
    month         smallint check (month between 1 and 12),
    title         text not null,
    description   text,
    reward_kind   text check (reward_kind in ('coupon', 'stat', 'item', 'none')),
    reward_stat   text check (reward_stat in ('mana', 'curse', 'defense', 'speed', 'luck')),
    reward_value  int,
    reward_item_id bigint,
    starts_at     timestamptz,
    ends_at       timestamptz,
    is_active     boolean not null default true,
    sort_order    int not null default 0,
    unique (event_id, quest_id),
    foreign key (event_id, reward_item_id) references items(event_id, item_id) on delete set null (reward_item_id)
);

comment on table quests is '메인미션·서브미션·지팡이(일일) 퀘스트 메타. 퀘스트 관리자 페이지에서 관리';
comment on column quests.quest_id        is '퀘스트 ID (PK)';
comment on column quests.event_id        is '이벤트 ID (→ events)';
comment on column quests.type            is '종류: main=월 메인미션 / sub=서브미션 / wand=지팡이 일일퀘스트';
comment on column quests.month           is '해당 월 (1~12)';
comment on column quests.title           is '제목';
comment on column quests.description     is '설명';
comment on column quests.reward_kind     is '보상 종류: coupon=버터맥주 쿠폰 / stat=지팡이 능력치 / item=아이템 / none';
comment on column quests.reward_stat     is '보상 능력치: mana / curse / defense / speed / luck';
comment on column quests.reward_value    is '보상 수치 (쿠폰 개수 또는 능력치 점수)';
comment on column quests.reward_item_id  is '보상 아이템 (→ items)';
comment on column quests.starts_at       is '시작 시각';
comment on column quests.ends_at         is '종료 시각';
comment on column quests.is_active       is '활성 여부';
comment on column quests.sort_order      is '표시 순서';

-- ---------------------------------------------------------------------
-- 7. wands : 멤버별 지팡이 (기본 스탯)
--    누적 스탯은 v_wand_stats 뷰에서 activity 의 stat_delta 를 합산해 계산
-- ---------------------------------------------------------------------
create table wands (
    event_id    bigint not null,
    member_id   bigint not null,
    wood        text check (wood in ('birch', 'mugunghwa', 'holly', 'yew', 'ash')),
                -- 버드나무 / 무궁화 / 호랑가시나무 / 주목나무 / 물푸레나무
    core        text check (core in ('dragon', 'veela', 'thestral', 'phoenix', 'unicorn')),
                -- 용의 심금 / 벨라의 머리카락 / 세스트랄의 꼬리털 / 불사조의 깃털 / 유니콘의 털
    name        text,
    image_url   text,
    level       smallint not null default 1 check (level between 1 and 3),
    base_mana    int not null default 0,
    base_curse   int not null default 0,
    base_defense int not null default 0,
    base_speed   int not null default 0,
    base_luck    int not null default 0,
    updated_at  timestamptz not null default now(),
    primary key (event_id, member_id),
    foreign key (event_id, member_id) references teams_members(event_id, member_id) on delete cascade
);

comment on table wands is '멤버별 지팡이 (이벤트별). 최종 능력치는 v_wand_stats 뷰에서 계산';
comment on column wands.event_id        is '이벤트 ID (PK)';
comment on column wands.member_id       is '멤버 ID (PK, → teams_members)';
comment on column wands.wood            is '목재: birch=버드나무 / mugunghwa=무궁화 / holly=호랑가시나무 / yew=주목나무 / ash=물푸레나무';
comment on column wands.core            is '심재: dragon=용의 심금 / veela=벨라의 머리카락 / thestral=세스트랄의 꼬리털 / phoenix=불사조의 깃털 / unicorn=유니콘의 털';
comment on column wands.name            is '지팡이 이름';
comment on column wands.image_url       is '지팡이 사진';
comment on column wands.level           is '지팡이 레벨 (1~3)';
comment on column wands.base_mana       is '기본 마력 (기본값)';
comment on column wands.base_curse      is '저주 강화 (기본값)';
comment on column wands.base_defense    is '수호 방어 (기본값)';
comment on column wands.base_speed      is '영창 속도 (기본값)';
comment on column wands.base_luck       is '신비 행운 (기본값)';
comment on column wands.updated_at      is '수정 시각';

-- ---------------------------------------------------------------------
-- 8. teams_activity_history : 쿠폰 장부 + 활동/퀘스트 기록
--    - 정규수업 출석 버튼 → 활동 선택 + 퀘스트 입력이 여기 한 줄로 쌓임
--    - 쿠폰(coupon_delta)은 팀 공용, 스탯(stat_delta)은 개인 지팡이
--    - 장난감 가게 구매도 coupon_delta 음수로 기록 → 쿠폰 잔액 연동
-- ---------------------------------------------------------------------
create table teams_activity_history (
    id            bigint generated always as identity primary key,
    event_id      bigint not null,
    team_id       bigint not null,
    member_id     bigint,                          -- 팀 단위 기록이면 null
    activity      text not null check (activity in (
                    'freedom',          -- 프리덤 (같은 시간 같은 팀 2명↑) +1
                    'online_pro',       -- 온라인 프로 +2
                    'offline_pro',      -- 오프라인 프로 +3
                    'review_short',     -- 책후기 400쪽 이하 +2
                    'review_long',      -- 책후기 400쪽 이상 +3
                    'bookbap',          -- 책밥 당일 완독 후기 +2
                    'photo',            -- 사진작가 +2
                    'transcribe',       -- 필사 +1
                    'penalty_cup',      -- 일회용품 -5
                    'penalty_jpbook',   -- 일본책 -8
                    'quest',            -- 퀘스트 완료 (쿠폰 또는 스탯 보상)
                    'purchase',         -- 장난감 가게 구매 (음수)
                    'adjust'            -- 관리자 수동 조정
                  )),
    quest_id      bigint,
    teams_item_id bigint references teams_items(id) on delete set null,
    coupon_delta  int not null default 0,
    stat          text check (stat in ('mana', 'curse', 'defense', 'speed', 'luck')),
    stat_delta    int not null default 0,
    memo          text,
    freedom_key   text,                            -- 프리덤 중복 지급 방지용 (slot)
    created_by    bigint,                          -- 입력한 멤버 (관리자 입력 추적)
    created_at    timestamptz not null default now(),
    check (stat_delta = 0 or (stat is not null and member_id is not null)),
    foreign key (event_id, team_id)    references teams(event_id, team_id)     on delete cascade,
    foreign key (event_id, member_id, team_id) references teams_members(event_id, member_id, team_id) on delete set null (member_id),
    foreign key (event_id, quest_id)   references quests(event_id, quest_id)   on delete set null (quest_id),
    foreign key (created_by)           references members(member_id)           on delete set null
);
create index on teams_activity_history (event_id, team_id, created_at desc);
create index on teams_activity_history (event_id, member_id);
-- 같은 팀·같은 프리덤 시간대에는 쿠폰 1번만
create unique index uq_freedom_once
    on teams_activity_history (event_id, team_id, freedom_key)
    where activity = 'freedom';

comment on table teams_activity_history is '쿠폰·활동 장부. 출석 버튼 입력, 프리덤 자동 지급, 구매 차감, 퀘스트 보상이 모두 쌓임. 쿠폰 잔액 = coupon_delta 합계';
comment on column teams_activity_history.id              is '기록 ID (PK)';
comment on column teams_activity_history.event_id        is '이벤트 ID';
comment on column teams_activity_history.team_id         is '팀 (→ teams)';
comment on column teams_activity_history.member_id       is '활동한 멤버 (→ teams_members). null = 팀 단위 기록';
comment on column teams_activity_history.activity        is '활동 종류: freedom, online_pro, offline_pro, review_short(400쪽↓), review_long(400쪽↑), bookbap, photo, transcribe, penalty_cup, penalty_jpbook, quest, purchase, adjust';
comment on column teams_activity_history.quest_id        is '함께 입력한 퀘스트 (→ quests)';
comment on column teams_activity_history.teams_item_id   is '구매로 생긴 창고 아이템 (→ teams_items)';
comment on column teams_activity_history.coupon_delta    is '팀 버터맥주 쿠폰 증감 (+획득 / -감점·구매)';
comment on column teams_activity_history.stat            is '변경된 지팡이 능력치: mana / curse / defense / speed / luck';
comment on column teams_activity_history.stat_delta      is '개인 지팡이 능력치 증감';
comment on column teams_activity_history.memo            is '메모';
comment on column teams_activity_history.freedom_key     is '프리덤 쿠폰 중복 지급 방지 키 (slot 기준)';
comment on column teams_activity_history.created_by      is '입력한 멤버 (→ members)';
comment on column teams_activity_history.created_at      is '기록 시각';

-- ---------------------------------------------------------------------
-- 9. members_freedom : 프리덤 참여 기록 (별도 페이지)
--    slot = 같은 시간대로 인정하는 단위 (예: 날짜 + 시작 시각)
--    is_phoenix = 불사조 심재 혼자 프리덤 (월 3회)
-- ---------------------------------------------------------------------
create table members_freedom (
    id          bigint generated always as identity primary key,
    event_id    bigint not null,
    member_id   bigint not null,
    team_id     bigint not null,
    slot        timestamptz not null,
    is_phoenix  boolean not null default false,
    photo_url   text,
    created_at  timestamptz not null default now(),
    unique (event_id, member_id, slot),
    foreign key (event_id, member_id, team_id) references teams_members(event_id, member_id, team_id) on delete cascade
);
create index on members_freedom (event_id, team_id, slot);

comment on table members_freedom is '프리덤 참여 기록. 같은 slot에 같은 팀 2명 이상이면 트리거로 쿠폰 +1';
comment on column members_freedom.id              is '기록 ID (PK)';
comment on column members_freedom.event_id        is '이벤트 ID';
comment on column members_freedom.member_id       is '참여 멤버 (→ teams_members)';
comment on column members_freedom.team_id         is '멤버의 팀 (→ teams_members)';
comment on column members_freedom.slot            is '같은 시간대로 인정하는 단위 (날짜 + 시작 시각)';
comment on column members_freedom.is_phoenix      is '불사조 심재 혼자 프리덤 (짝 프리덤으로 인정, 월 3회)';
comment on column members_freedom.photo_url       is '인증 사진';
comment on column members_freedom.created_at      is '입력 시각';

-- ---------------------------------------------------------------------
-- 10. chesspan : 체스판 칸 (위치, 점령팀, 퀘스트)
-- ---------------------------------------------------------------------
create table chesspan (
    event_id       bigint not null references events(event_id) on delete cascade,
    coord          text not null check (coord ~ '^[A-H][1-8]$'),
    owner_team_id  bigint,
    quest_id       bigint,
    is_base        boolean not null default false,
    captured_at    timestamptz,
    updated_at     timestamptz not null default now(),
    primary key (event_id, coord),
    foreign key (event_id, owner_team_id) references teams(event_id, team_id)   on delete set null (owner_team_id),
    foreign key (event_id, quest_id)      references quests(event_id, quest_id) on delete set null (quest_id)
);

comment on table chesspan is '체스판 칸 (1월 메인미션 영토점령전). 위치·점령 팀·퀘스트';
comment on column chesspan.event_id        is '이벤트 ID (PK)';
comment on column chesspan.coord           is '칸 좌표 A1~H8 (PK)';
comment on column chesspan.owner_team_id   is '점령한 팀 (→ teams). null = 빈 칸';
comment on column chesspan.quest_id        is '칸에 걸린 퀘스트 (→ quests)';
comment on column chesspan.is_base         is '팀 본진 칸 여부';
comment on column chesspan.captured_at     is '점령 시각';
comment on column chesspan.updated_at      is '수정 시각';


-- =====================================================================
--  뷰
-- =====================================================================

-- 팀별 버터맥주 쿠폰 잔액 (장부 합산 → 잔액 컬럼 따로 두지 않음)
create view v_team_coupons as
select t.event_id, t.team_id, t.name,
       coalesce(sum(h.coupon_delta), 0)::int as coupons
from teams t
left join teams_activity_history h
       on h.event_id = t.event_id and h.team_id = t.team_id
group by t.event_id, t.team_id, t.name;

-- 지팡이 최종 스탯 = 기본값 + 보상 누적
create view v_wand_stats as
select w.event_id, w.member_id, w.wood, w.core, w.level, w.name, w.image_url,
       w.base_mana    + coalesce(sum(h.stat_delta) filter (where h.stat = 'mana'),    0)::int as mana,
       w.base_curse   + coalesce(sum(h.stat_delta) filter (where h.stat = 'curse'),   0)::int as curse,
       w.base_defense + coalesce(sum(h.stat_delta) filter (where h.stat = 'defense'), 0)::int as defense,
       w.base_speed   + coalesce(sum(h.stat_delta) filter (where h.stat = 'speed'),   0)::int as speed,
       w.base_luck    + coalesce(sum(h.stat_delta) filter (where h.stat = 'luck'),    0)::int as luck
from wands w
left join teams_activity_history h
       on h.event_id = w.event_id and h.member_id = w.member_id and h.stat_delta <> 0
group by w.event_id, w.member_id;


-- =====================================================================
--  트리거 : 프리덤 → 쿠폰 자동 지급
--   같은 팀·같은 slot 에 2명 이상이 되거나, 불사조 혼자 프리덤이면
--   teams_activity_history 에 freedom +1 을 1번만 기록
-- =====================================================================
create function fn_freedom_coupon() returns trigger
language plpgsql as $$
declare
    cnt int;
    key text;
begin
    select count(*) into cnt
      from members_freedom
     where event_id = new.event_id and team_id = new.team_id and slot = new.slot;

    if new.is_phoenix then
        key := to_char(new.slot, 'YYYY-MM-DD"T"HH24:MI') || ':phoenix:' || new.member_id;
    elsif cnt >= 2 then
        key := to_char(new.slot, 'YYYY-MM-DD"T"HH24:MI');
    else
        return new;
    end if;

    insert into teams_activity_history
        (event_id, team_id, member_id, activity, coupon_delta, freedom_key, memo)
    values
        (new.event_id, new.team_id, case when new.is_phoenix then new.member_id end,
         'freedom', 1, key, case when new.is_phoenix then '불사조 혼자 프리덤' end)
    on conflict do nothing;

    return new;
end $$;

create trigger trg_freedom_coupon
after insert on members_freedom
for each row execute function fn_freedom_coupon();


-- =====================================================================
--  함수 : 장난감 가게 구매 (잔액 확인 + 창고 입고 + 쿠폰 차감을 한 번에)
--   select buy_item(event_id, team_id, item_id, member_id);
-- =====================================================================
create function buy_item(p_event bigint, p_team bigint, p_item bigint, p_member bigint)
returns bigint
language plpgsql as $$
declare
    it      items%rowtype;
    balance int;
    sold    int;
    new_id  bigint;
begin
    -- 같은 팀 동시 구매 직렬화
    perform pg_advisory_xact_lock(p_event::int, p_team::int);

    select * into it from items where event_id = p_event and item_id = p_item for update;
    if not found then raise exception '아이템이 없습니다'; end if;
    if not it.on_sale or it.price is null then raise exception '판매 중이 아닙니다'; end if;
    if (it.sale_from is not null and now() < it.sale_from)
       or (it.sale_to is not null and now() > it.sale_to) then
        raise exception '판매 기간이 아닙니다';
    end if;

    if it.stock_limit is not null then
        select count(*) into sold from teams_items
         where event_id = p_event and item_id = p_item and source = 'purchase';
        if sold >= it.stock_limit then raise exception '품절입니다'; end if;
    end if;

    select coupons into balance from v_team_coupons where event_id = p_event and team_id = p_team;
    if balance < it.price then
        raise exception '쿠폰이 부족합니다 (보유 %, 필요 %)', balance, it.price;
    end if;

    insert into teams_items (event_id, team_id, item_id, source, bought_by)
    values (p_event, p_team, p_item, 'purchase', p_member)
    returning id into new_id;

    insert into teams_activity_history
        (event_id, team_id, member_id, activity, teams_item_id, coupon_delta, created_by, memo)
    values
        (p_event, p_team, p_member, 'purchase', new_id, -it.price, p_member, it.name);

    return new_id;
end $$;


-- =====================================================================
--  뷰 · 함수 코멘트
-- =====================================================================
comment on view v_team_coupons is '팀별 버터맥주 쿠폰 잔액 = teams_activity_history.coupon_delta 합계';
comment on view v_wand_stats is '지팡이 최종 능력치 = wands.base_* + teams_activity_history.stat_delta 합계';
comment on function fn_freedom_coupon() is '프리덤 입력 시 같은 slot·같은 팀 2명 이상(또는 불사조)이면 쿠폰 +1을 1회만 기록';
comment on function buy_item(bigint, bigint, bigint, bigint) is '장난감 가게 구매: 잔액·판매기간·한정수량 확인 → teams_items 입고 + 쿠폰 차감. 인자 (event_id, team_id, item_id, member_id)';

-- =====================================================================
--  와글 공용 DB · 2. 이벤트 공통 테이블
--
--  모든 테이블은 event_id 로 회차를 나눈다. 다음 이벤트도 같은 테이블을 쓴다.
--  이벤트마다 달라지는 규칙(쿠폰 금액, 능력치 이름, 속성, 상점 요일 등)은
--  코드가 아니라 데이터(events.settings, event_options, activity_types)로 둔다.
--
--  events             : 이벤트 마스터 + 규칙(settings)
--  teams              : 팀 (해리포터 이벤트에선 기숙사)
--  event_participants : 멤버의 이벤트 참가 · 팀 배정 · 팀 내 순번(학년) · 이벤트 역할
--  event_options      : 이벤트별 코드표 (stat=능력치, trait_a/trait_b=캐릭터 속성 등)
--  activity_types     : 활동 종류와 쿠폰/능력치 지급량 (서버가 이 값으로만 지급)
--  characters         : 참가자 캐릭터 (해리포터 이벤트에선 지팡이)
--  items              : 상점·보상 아이템
--  team_inventory     : 팀 공용 창고 (아이템 1개 = 1행) + 사용 기록
--  missions           : 메인 · 서브 · 보드판 미션
--  activity_logs      : 쿠폰 · 능력치 장부 (모든 지급·차감이 한 줄씩)
--  checkins           : 시간대 함께 참여 기록 (와글 '프리덤')
--  board_cells        : 보드판 칸 (체스판 영토전)
--  board_captures     : 보드판 점령 기록
--  participant_effects: 상태 효과 (석화 · 인증 봉인 · 포인트 2배 등)
-- =====================================================================

-- ---------------------------------------------------------------------
-- events
-- ---------------------------------------------------------------------
create table public.events (
    event_id    bigint generated always as identity primary key,
    code        text not null unique,
    name        text not null,
    description text,
    starts_on   date,
    ends_on     date,
    status      text not null default 'draft' check (status in ('draft', 'active', 'closed')),
    settings    jsonb not null default '{}'::jsonb,
    created_by  bigint references public.members(member_id) on delete set null,
    created_at  timestamptz not null default now(),
    check (ends_on is null or starts_on is null or ends_on >= starts_on)
);
comment on table  public.events is '이벤트 마스터';
comment on column public.events.status   is 'draft=준비(관리자만 보임) / active=진행 / closed=종료(읽기 전용)';
comment on column public.events.settings is '이벤트 규칙 JSON. 키 설명은 docs (supabase/README.md) 참고';

-- ---------------------------------------------------------------------
-- teams
-- ---------------------------------------------------------------------
create table public.teams (
    team_id     bigint generated always as identity primary key,
    event_id    bigint not null references public.events(event_id) on delete cascade,
    code        text not null,
    name        text not null,
    icon        text,
    color       text,
    color_light text,
    sort_order  int not null default 0,
    unique (event_id, code),
    unique (event_id, team_id)
);
comment on table public.teams is '팀 (이벤트별). 해리포터 이벤트의 기숙사';

-- ---------------------------------------------------------------------
-- event_participants
-- ---------------------------------------------------------------------
create table public.event_participants (
    event_id    bigint not null references public.events(event_id) on delete cascade,
    member_id   bigint not null references public.members(member_id) on delete cascade,
    team_id     bigint,
    team_seq    smallint check (team_seq > 0),
    event_role  text not null default 'player' check (event_role in ('player', 'manager')),
    joined_at   timestamptz not null default now(),
    primary key (event_id, member_id),
    unique (event_id, team_id, team_seq),
    foreign key (event_id, team_id) references public.teams(event_id, team_id) on delete set null (team_id)
);
comment on table  public.event_participants is '이벤트 참가자. 팀 배정 · 팀 내 순번 · 이벤트 역할';
comment on column public.event_participants.team_seq   is '팀 내 순번 (해리포터 이벤트의 학년). 팀 안에서 중복 불가';
comment on column public.event_participants.event_role is 'player=참가자 / manager=이 이벤트 관리자';
create index on public.event_participants (member_id);

-- ---------------------------------------------------------------------
-- event_options : 이벤트별 코드표
-- ---------------------------------------------------------------------
create table public.event_options (
    event_id    bigint not null references public.events(event_id) on delete cascade,
    kind        text not null,                -- stat / trait_a / trait_b / ...
    code        text not null,
    label       text not null,
    icon        text,
    color       text,
    description text,
    config      jsonb not null default '{}'::jsonb,
    sort_order  int not null default 0,
    primary key (event_id, kind, code)
);
comment on table  public.event_options is '이벤트별 코드표. kind=stat(능력치) / trait_a·trait_b(캐릭터 속성, 해리포터=목재·심재) 등';
comment on column public.event_options.config is '종류별 추가 설정. trait 의 abilities 배열 등';

-- ---------------------------------------------------------------------
-- activity_types : 활동별 지급량 (클라이언트가 금액을 정하지 못하게)
-- ---------------------------------------------------------------------
create table public.activity_types (
    event_id      bigint not null references public.events(event_id) on delete cascade,
    code          text not null,
    label         text not null,
    icon          text,
    hint          text,
    coupon_delta  int not null default 0,
    self_report   boolean not null default true,   -- 참가자가 직접 입력 가능 (false = 관리자만)
    daily_limit   int check (daily_limit > 0),     -- 한 사람 하루 최대 횟수 (null = 제한 없음)
    is_system     boolean not null default false,  -- 시스템 전용 (checkin, purchase 등)
    sort_order    int not null default 0,
    primary key (event_id, code)
);
comment on table public.activity_types is '활동 종류와 쿠폰 지급량. 서버 함수가 이 값으로만 지급';

-- ---------------------------------------------------------------------
-- characters
-- ---------------------------------------------------------------------
create table public.characters (
    event_id    bigint not null,
    member_id   bigint not null,
    trait_a     text,
    trait_b     text,
    name        text,
    image_url   text,
    level       smallint not null default 1 check (level >= 1),
    base_stats  jsonb not null default '{}'::jsonb,
    updated_at  timestamptz not null default now(),
    primary key (event_id, member_id),
    foreign key (event_id, member_id) references public.event_participants(event_id, member_id) on delete cascade
);
comment on table  public.characters is '참가자 캐릭터 (해리포터 이벤트의 지팡이). trait_a=목재, trait_b=심재';
comment on column public.characters.base_stats is '기본 능력치 {"mana":5,...}. 최종값 = 기본 + activity_logs 합계 (v_character_stats)';

-- ---------------------------------------------------------------------
-- items
-- ---------------------------------------------------------------------
create table public.items (
    item_id     bigint generated always as identity primary key,
    event_id    bigint not null references public.events(event_id) on delete cascade,
    kind        text not null check (kind in ('consumable', 'badge')),
    name        text not null,
    name_en     text,
    category    text,
    description text,
    price       int check (price >= 0),
    image_url   text,
    on_sale     boolean not null default false,
    stock_limit int check (stock_limit > 0),
    sale_from   timestamptz,
    sale_to     timestamptz,
    effect_type text check (effect_type in ('support', 'attack', 'defense', 'fun', 'reward')),
    effect      jsonb,
    sort_order  int not null default 0,
    unique (event_id, name),
    unique (event_id, item_id)
);
comment on table  public.items is '아이템. consumable=1회용(다른 팀에 비공개) / badge=영구 증표(공개)';
comment on column public.items.stock_limit is '이벤트 전체 판매 한정 수량 (모든 팀 합계). null = 무제한';
comment on column public.items.effect_type is '분류: support=우리 팀 도움 / attack=다른 팀 방해 / defense=방어 / fun=친목 / reward=보상 증표';
comment on column public.items.effect      is '사용 시 자동 효과 (선택). 예 {"effect":"checkin_block","target":"other_teams","minutes":60}';

-- ---------------------------------------------------------------------
-- team_inventory
-- ---------------------------------------------------------------------
create table public.team_inventory (
    id               bigint generated always as identity primary key,
    event_id         bigint not null,
    team_id          bigint not null,
    item_id          bigint not null,
    source           text not null default 'purchase' check (source in ('purchase', 'admin', 'reward')),
    acquired_by      bigint references public.members(member_id) on delete set null,
    acquired_at      timestamptz not null default now(),
    used_at          timestamptz,
    used_by          bigint references public.members(member_id) on delete set null,
    target_team_id   bigint,
    target_member_id bigint references public.members(member_id) on delete set null,
    use_note         text,
    result           text check (result in ('success', 'failed', 'blocked')),
    resolved_by      bigint references public.members(member_id) on delete set null,
    resolved_at      timestamptz,
    foreign key (event_id, team_id)        references public.teams(event_id, team_id) on delete cascade,
    foreign key (event_id, item_id)        references public.items(event_id, item_id) on delete cascade,
    foreign key (event_id, target_team_id) references public.teams(event_id, team_id) on delete set null (target_team_id)
);
comment on table  public.team_inventory is '팀 공용 창고. 아이템 1개당 1행. used_at 이 있으면 사용함';
comment on column public.team_inventory.result is '방해 아이템 결과 (관리자 판정): success / failed / blocked(막힘)';
create index on public.team_inventory (event_id, team_id) where used_at is null;
create index on public.team_inventory (event_id, item_id);

-- ---------------------------------------------------------------------
-- missions
-- ---------------------------------------------------------------------
create table public.missions (
    mission_id     bigint generated always as identity primary key,
    event_id       bigint not null references public.events(event_id) on delete cascade,
    type           text not null check (type in ('main', 'sub', 'board')),
    code           text,
    month          smallint check (month between 1 and 12),
    title          text not null,
    description    text,
    scope          text not null default 'member' check (scope in ('member', 'team')),
    reward_kind    text not null default 'none' check (reward_kind in ('coupon', 'stat', 'item', 'none')),
    reward_stat    text,
    reward_value   int,
    reward_item_id bigint,
    claim_limit    int default 1 check (claim_limit > 0),
    starts_at      timestamptz,
    ends_at        timestamptz,
    is_active      boolean not null default true,
    sort_order     int not null default 0,
    unique (event_id, mission_id),
    unique (event_id, type, code),
    foreign key (event_id, reward_item_id) references public.items(event_id, item_id) on delete set null (reward_item_id)
);
comment on table  public.missions is '미션. main=월 메인(팀 보상, 관리자 지급) / sub=서브(참가자가 직접 받기, 보통 능력치) / board=보드판 칸 미션';
comment on column public.missions.reward_stat is '능력치 보상 코드 (event_options kind=stat). null 이면 받는 사람이 고름';
comment on column public.missions.claim_limit is '한 사람(팀 미션이면 한 팀)이 받을 수 있는 횟수. null = 무제한';

-- ---------------------------------------------------------------------
-- activity_logs : 쿠폰 · 능력치 장부
-- ---------------------------------------------------------------------
create table public.activity_logs (
    id            bigint generated always as identity primary key,
    event_id      bigint not null,
    team_id       bigint not null,
    member_id     bigint references public.members(member_id) on delete set null,
    activity_code text not null,
    mission_id    bigint,
    inventory_id  bigint references public.team_inventory(id) on delete set null,
    coupon_delta  int not null default 0,
    stat_code     text,
    stat_delta    int not null default 0,
    stat_source   text check (stat_source in ('mission', 'ability', 'levelup', 'bonus', 'admin')),
    ref_key       text,
    meta          jsonb,
    memo          text,
    created_by    bigint references public.members(member_id) on delete set null,
    created_at    timestamptz not null default now(),
    canceled_at   timestamptz,
    canceled_by   bigint references public.members(member_id) on delete set null,
    cancel_reason text,
    check (stat_delta = 0 or (stat_code is not null and member_id is not null)),
    foreign key (event_id, team_id)    references public.teams(event_id, team_id) on delete cascade,
    foreign key (event_id, mission_id) references public.missions(event_id, mission_id) on delete set null (mission_id)
);
comment on table  public.activity_logs is '쿠폰·능력치 장부. 팀 쿠폰 잔액 = coupon_delta 합계, 능력치 = stat_delta 합계 (취소된 줄 제외)';
comment on column public.activity_logs.activity_code is 'activity_types.code 또는 시스템 코드: checkin, purchase, mission, ability, levelup, adjust, bonus';
comment on column public.activity_logs.ref_key       is '중복 지급 방지 키 (같은 event·activity·ref_key 는 1번만)';
comment on column public.activity_logs.meta          is '추가 정보 (예: 지팡이 능력 {"kind":"trait_a","code":"willow","ability":"A"})';
comment on column public.activity_logs.canceled_at   is '취소 시각 (soft delete). 합계에서 빠짐';
create index on public.activity_logs (event_id, team_id, created_at desc);
create index on public.activity_logs (event_id, member_id, created_at desc);
create unique index activity_logs_ref_once on public.activity_logs (event_id, activity_code, ref_key)
    where ref_key is not null and canceled_at is null;

-- ---------------------------------------------------------------------
-- checkins : 시간대 함께 참여 (와글 프리덤)
-- ---------------------------------------------------------------------
create table public.checkins (
    id          bigint generated always as identity primary key,
    event_id    bigint not null,
    member_id   bigint not null references public.members(member_id) on delete cascade,
    team_id     bigint not null,
    slot        timestamptz not null,
    is_solo     boolean not null default false,
    photo_url   text,
    created_at  timestamptz not null default now(),
    unique (event_id, member_id, slot),
    foreign key (event_id, team_id) references public.teams(event_id, team_id) on delete cascade
);
comment on table  public.checkins is '시간대 참여 기록 (프리덤). 같은 slot·같은 팀 2명 이상이면 팀 쿠폰 지급';
comment on column public.checkins.is_solo is '혼자 참여를 짝 참여로 인정 (해리포터: 불사조 심재, 월 횟수 제한은 settings)';
create index on public.checkins (event_id, team_id, slot);

-- ---------------------------------------------------------------------
-- board_cells / board_captures
-- ---------------------------------------------------------------------
create table public.board_cells (
    event_id      bigint not null references public.events(event_id) on delete cascade,
    coord         text not null check (coord ~ '^[A-Z][0-9]{1,2}$'),
    owner_team_id bigint,
    mission_id    bigint,
    is_base       boolean not null default false,
    captured_at   timestamptz,
    captured_by   bigint references public.members(member_id) on delete set null,
    updated_at    timestamptz not null default now(),
    primary key (event_id, coord),
    foreign key (event_id, owner_team_id) references public.teams(event_id, team_id) on delete set null (owner_team_id),
    foreign key (event_id, mission_id)    references public.missions(event_id, mission_id) on delete set null (mission_id)
);
comment on table  public.board_cells is '보드판 칸. 좌표는 열 알파벳 + 행 숫자 (A1)';
comment on column public.board_cells.mission_id is '칸에 고정된 미션 (null = 미션 풀에서 고름)';

create table public.board_captures (
    id            bigint generated always as identity primary key,
    event_id      bigint not null,
    coord         text not null,
    team_id       bigint not null,
    prev_team_id  bigint,
    member_id     bigint references public.members(member_id) on delete set null,
    mission_id    bigint,
    note          text,
    created_at    timestamptz not null default now(),
    canceled_at   timestamptz,
    foreign key (event_id, coord)      references public.board_cells(event_id, coord) on delete cascade,
    foreign key (event_id, team_id)    references public.teams(event_id, team_id) on delete cascade,
    foreign key (event_id, mission_id) references public.missions(event_id, mission_id) on delete set null (mission_id)
);
comment on table public.board_captures is '보드판 점령 기록. 같은 팀은 같은 미션으로 한 번만 점령';
create unique index board_captures_mission_once on public.board_captures (event_id, team_id, mission_id)
    where mission_id is not null and canceled_at is null;
create index on public.board_captures (event_id, created_at desc);

-- ---------------------------------------------------------------------
-- participant_effects : 상태 효과
-- ---------------------------------------------------------------------
create table public.participant_effects (
    id               bigint generated always as identity primary key,
    event_id         bigint not null references public.events(event_id) on delete cascade,
    effect_code      text not null,     -- checkin_block / checkin_double / petrified / immune ...
    target_team_id   bigint,
    target_member_id bigint references public.members(member_id) on delete cascade,
    inventory_id     bigint references public.team_inventory(id) on delete set null,
    starts_at        timestamptz not null default now(),
    ends_at          timestamptz,
    cleared_at       timestamptz,
    cleared_by       bigint references public.members(member_id) on delete set null,
    note             text,
    created_by       bigint references public.members(member_id) on delete set null,
    created_at       timestamptz not null default now(),
    check (target_team_id is not null or target_member_id is not null),
    foreign key (event_id, target_team_id) references public.teams(event_id, team_id) on delete cascade
);
comment on table  public.participant_effects is '팀·멤버 상태 효과. 활성 = starts_at <= now < ends_at(또는 null) 이고 cleared_at 없음';
comment on column public.participant_effects.effect_code is 'checkin_block=프리덤 인증 봉인 / checkin_double=프리덤 쿠폰 2배 / petrified=석화 / 그 밖은 표시용';
create index on public.participant_effects (event_id, effect_code) where cleared_at is null;

-- =====================================================================
--  뷰 (security_invoker: 보는 사람 권한으로 RLS 적용)
-- =====================================================================
create view public.v_character_stats with (security_invoker = true) as
select c.event_id, c.member_id, c.trait_a, c.trait_b, c.name, c.image_url, c.level,
       s.code as stat_code,
       coalesce((c.base_stats ->> s.code)::int, 0)
         + coalesce((select sum(l.stat_delta) from public.activity_logs l
                      where l.event_id = c.event_id and l.member_id = c.member_id
                        and l.stat_code = s.code and l.canceled_at is null), 0)::int as value
  from public.characters c
  join public.event_options s on s.event_id = c.event_id and s.kind = 'stat';
comment on view public.v_character_stats is '캐릭터 최종 능력치 (능력치 하나당 1행) = base_stats + activity_logs.stat_delta 합계';

/* =====================================================================
   hogwart 데이터 계층 (현재: 목업 / 나중에: Supabase)

   - 테이블 구조는 hogwart/db/schema.sql 과 같다 (events, teams, members, ...)
   - 페이지는 HWData.* 함수만 쓴다 → 나중에 이 파일 안만 Supabase 호출로 바꾸면 됨
   - 목업 데이터는 db/seed_hogwart_2027.sql + forWitches 초안을 참고해 만들었고
     브라우저 localStorage 에 저장된다 (페이지 간 공유). 초기화: HWData.reset()
   ===================================================================== */
(function () {
  const KEY = 'hogwart_mock_v1';

  /* ---------- 이벤트 고유 설정 (코드 상수) ---------- */
  const STATS = {
    mana:    { label: '기본 마력', icon: '🔮', color: '#fbbf24' },
    curse:   { label: '저주 강화', icon: '💀', color: '#c084fc' },
    defense: { label: '수호 방어', icon: '🛡️', color: '#38bdf8' },
    speed:   { label: '영창 속도', icon: '⚡', color: '#f97316' },
    luck:    { label: '신비 행운', icon: '🍀', color: '#4ade80' },
  };
  const WOODS = {
    birch:     { label: '버드나무',     icon: '🌿', trait: '유연함 · 성장 · 잠재력', line: '갈수록 커지는 지팡이. 꾸준히 하면 강해지는 사람용' },
    mugunghwa: { label: '무궁화',       icon: '🌺', trait: '우아함 · 독특함 · 강력함', line: '고르는 안목과 취향이 드러나는 지팡이' },
    holly:     { label: '호랑가시나무', icon: '🛡️', trait: '보호 · 용기 · 경계', line: '방어와 조심성의 지팡이. 페널티 피하며 안정적으로 가는 사람용' },
    yew:       { label: '주목나무',     icon: '🌑', trait: '생과 사 · 어둠 · 강력함', line: '시련을 정면으로 마주하는 지팡이. 큰 도전을 즐기는 사람용' },
    ash:       { label: '물푸레나무',   icon: '🍃', trait: '신념 · 끈기 · 결속', line: '정한 걸 끝까지 가고 사람과 이어지는 지팡이' },
  };
  const CORES = {
    dragon:   { label: '용의 심금',         icon: '🐉', trait: '강력함 · 빠른 습득', line: '빠르게 치고 나가는 지팡이' },
    veela:    { label: '벨라의 머리카락',   icon: '💫', trait: '독특함 · 까다로운 성질', line: '자기 기준이 뚜렷한 지팡이' },
    thestral: { label: '세스트랄의 꼬리털', icon: '💀', trait: '죽음 · 강한 힘 · 신비로움', line: '남들이 잘 안 보는 걸 보는 사람용' },
    phoenix:  { label: '불사조의 깃털',     icon: '🔥', trait: '독립성 · 폭넓은 잠재력', line: '혼자서도 해내고 고르게 손대는 사람용 (혼자 프리덤 인정 월 3회)' },
    unicorn:  { label: '유니콘의 털',       icon: '🦄', trait: '안정성 · 일관성', line: '흔들림 없이 같은 리듬을 지키는 지팡이' },
  };
  /* 쿠폰 받는 방법 (회의록) — admin: 관리자만 입력 */
  const ACTIVITIES = {
    attend:         { label: '정규수업 출석',          coupon: 0,  icon: '🪄', hint: '퀘스트 입력용 (쿠폰 없음)' },
    online_pro:     { label: '온라인 프로',            coupon: 2,  icon: '💻' },
    offline_pro:    { label: '오프라인 프로 (모든 종류)', coupon: 3,  icon: '🏰' },
    review_short:   { label: '책후기 (400쪽 이하)',    coupon: 2,  icon: '📖', hint: '온라인 프로 책 제외' },
    review_long:    { label: '책후기 (400쪽 이상)',    coupon: 3,  icon: '📚', hint: '온라인 프로 책 제외' },
    bookbap:        { label: '책밥 당일 완독 후기',    coupon: 2,  icon: '🍚', hint: '1권만 인정' },
    photo:          { label: '사진작가 (#예언자일보)', coupon: 2,  icon: '📸' },
    transcribe:     { label: '필사',                   coupon: 1,  icon: '✒️' },
    penalty_cup:    { label: '일회용품 사용 감점',     coupon: -5, icon: '🥤', admin: true },
    penalty_jpbook: { label: '일본책 감점',            coupon: -8, icon: '⛔', admin: true },
    freedom:        { label: '프리덤 (같은 시간 2명↑)', coupon: 1,  icon: '📖', system: true },
    purchase:       { label: '장난감 가게 구매',       coupon: 0,  icon: '🛍️', system: true },
    quest:          { label: '퀘스트 보상',            coupon: 0,  icon: '✨', system: true },
    adjust:         { label: '관리자 조정',            coupon: 0,  icon: '🔧', system: true },
  };
  const SHOP_OPEN_DAYS = [0, 2]; // 일, 화 (사담날)

  /* ---------- 초기 목업 데이터 ---------- */
  function seed() {
    const event = { event_id: 1, code: 'hogwart-2027', name: '호그와트 독서모임', starts_on: '2027-01-01', ends_on: '2027-06-30', is_active: true };
    const teams = [
      { team_id: 1, code: 'gryffindor', name: '그리핀도르', icon: '🦁', color: '#7a1419', light: '#f87171', gem: '루비' },
      { team_id: 2, code: 'slytherin',  name: '슬리데린',   icon: '🐍', color: '#123d30', light: '#34d399', gem: '에메랄드' },
      { team_id: 3, code: 'ravenclaw',  name: '래번클로',   icon: '🦅', color: '#142f57', light: '#60a5fa', gem: '사파이어' },
      { team_id: 4, code: 'hufflepuff', name: '후플푸프',   icon: '🦡', color: '#8a6400', light: '#fbbf24', gem: '토파즈' },
    ];
    const names = ['최미노', '밍보', '유재', '고래', '구마', '난수', '당근', '동글', '따란', '모모', '모아나', '새벽', '송', '수리',
      '스물', '신디', '써니', '에스', '영원', '유누', '윤슬', '이리', '임유월', '제임스', '주니', '채채', '초록', '최리'];
    const members = names.map((name, i) => ({ member_id: i + 1, name, nickname: null, role: i === 0 ? 'super_admin' : 'member', is_active: true }));
    // 임시 팀 배정: forWitches/houseBoard.html 초안의 HOUSE_STUDENTS 그대로 (팀당 7명, 7학년 = 관리자)
    const teams_members = members.map((m, i) => {
      const grade = (i % 7) + 1;
      return { event_id: 1, team_id: Math.floor(i / 7) + 1, member_id: m.member_id, grade, role: grade === 7 ? 'admin' : 'member' };
    });
    const woodKeys = Object.keys(WOODS), coreKeys = Object.keys(CORES);
    const wands = members.map((m, i) => ({
      event_id: 1, member_id: m.member_id,
      wood: woodKeys[(i * 3) % 5], core: coreKeys[(i * 2 + 1) % 5],
      name: m.name + '의 수호 지팡이', image_url: '', level: 1 + (i % 3 === 0 ? 1 : 0),
      base_mana: 5, base_curse: 2, base_defense: 4, base_speed: 3, base_luck: 3,
    }));
    const I = (item_id, kind, category, name, name_en, description, price, on_sale, stock_limit, image_url) =>
      ({ item_id, event_id: 1, kind, category, name, name_en, description, price, on_sale, stock_limit, image_url, sort_order: item_id });
    const items = [
      I(1, 'toy', '허니듀크 & 폼프리 병동', '도비의 자유 양말', "Dobby's Sock", '이번 주 서브 미션 1회를 우리 팀원 1명이 성공 처리할 수 있는 프리패스권. 온라인 프로 페널티에서도 자유', 7, true, null, 'assets/item/socks.png'),
      I(2, 'toy', '허니듀크 & 폼프리 병동', '버터맥주 이용권', 'Butterbeer Pass', '오프라인 모임에서 우리 팀원 1명이 일회용 컵을 사용해도 감점 패널티를 받지 않는 면책권', 2, true, null, 'assets/item/ticket.png'),
      I(3, 'toy', '허니듀크 & 폼프리 병동', '엑스펙토 패트로눔', 'Expecto Patronum', '지도 위에 출몰해 우리 팀 활동을 가로막는 디멘터(패널티 구역)를 몰아낸다', 3, true, null, 'assets/item/patronus.png'),
      I(4, 'toy', '종코의 장난감 가게 & 결투 클럽', '어둠의 가루', 'Instant Darkness Powder', '단톡방에 뿌려 1시간 동안 다른 팀 전체의 프리덤 인증 및 스킬 발동을 봉인', 2, true, null, ''),
      I(5, 'toy', '종코의 장난감 가게 & 결투 클럽', '스투페파이', 'Stupefy', '다른 팀 멤버 1명의 다음 프리덤 인증 타이밍을 3시간 동안 얼린다', 2, true, null, ''),
      I(6, 'toy', '종코의 장난감 가게 & 결투 클럽', '익스펠리아르무스', 'Expelliarmus', '다른 팀이 우리 팀(또는 팀원)에게 쓴 공격성 방해 아이템이나 지팡이 스킬을 즉시 무력화', 3, true, null, 'assets/item/wand.png'),
      I(7, 'toy', '종코의 장난감 가게 & 결투 클럽', '펜리르의 이빨', "Fenrir's Tooth", '다른 팀이 우리에게 쓴 방해 아이템을 반사해 그 효과를 상대 팀에게 되돌린다', 4, true, null, ''),
      I(8, 'toy', '종코의 장난감 가게 & 결투 클럽', '임페리우스 저주', 'Imperius Curse', '다른 팀 멤버 1명의 인증을 우리 팀의 인증 1회로 복제 인정', 3, true, null, ''),
      I(9, 'toy', '스크리벤샤프트 & 도서관', '루모스 맥시마', 'Lumos Maxima', '오늘 하루 동안 우리 팀원들이 올리는 프리덤 인증의 획득 포인트를 2배로', 3, true, null, 'assets/item/golden.png'),
      I(10, 'toy', '올리반더스 & 마법 공방', '쌍둥이 코어 공명석', 'Priori Incantatem Stone', '같은 목재나 심재를 가진 팀원 2명이 결속해, 이번 주 둘 중 한 명만 미션을 성공해도 둘 다 성공 인정', 2, true, null, 'assets/item/stone.png'),
      I(11, 'toy', '올리반더스 & 마법 공방', '복제 마법', 'Geminio', '우리 팀 금고에 보유 중인 일반 소모품 1개를 똑같이 1개 더 복제', null, false, null, ''),
      I(12, 'toy', '올리반더스 & 마법 공방', '사랑의 묘약 피오니', 'Amortentia Drop', '같은 팀원 2명을 지정해 둘 다 서브미션 성공 시 보상 2배', 2, true, null, 'assets/item/lovepotion.png'),
      I(13, 'toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '비명 지르는 요요', 'Screaming Yo-yo', '단톡방이 조용할 때 요요 이미지를 올리면 이벤트팀이 공지방에 미니게임을 열어 쿠폰을 뿌린다', 1, true, null, ''),
      I(14, 'toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '대형 질척이 늪', 'Grand Portable Swamp', '(보류)', null, false, null, ''),
      I(15, 'toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '스컹크 냄새탄 세례', 'Dungbomb Barrage', '본방에 뿌리면 하루 사담날이 된다', 1, true, null, 'assets/item/bomb.png'),
      I(16, 'toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '속기 깃펜 군단', 'Auto-Quill Swarm', '스피드 퀴즈 최종 채점 시 우리 팀 오답 중 2개를 정답 처리', 10, true, null, ''),
      I(17, 'toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '추적 나침반', 'Horcrux Compass', '5월 말 발동. 6월 초 공개될 볼드모트 히든 공략 조건 중 1가지를 우리 팀만 2주 먼저 비공개 열람', null, false, 1, ''),
      I(18, 'toy', '쓰리 브룸스틱스 & 보긴 앤 버크', '맨드레이크 특효 회복약', 'Mandrake Restorative Draught', '2월 석화 미션 진행 시, 2인 프리덤 3회 없이 석화된 우리 팀원 1명을 즉시 해제', 2, true, null, 'assets/item/golden_potion.png'),
      I(19, 'badge', '보상', '투명 망토', 'Invisibility Cloak', '1월 메인미션(체스판 영토점령전) 1등 팀 보상', null, false, null, 'assets/item/cloak.png'),
      I(20, 'badge', '보상', '그리핀도르 용기의 문장', 'Crest of Courage', '[예시] 팀 증표 — 다른 팀에도 공개되는 영구 아이템', null, false, null, 'assets/item/grf.png'),
    ];
    const Q = (quest_id, type, month, title, description, reward_kind, reward_stat, reward_value, reward_item_id) =>
      ({ quest_id, event_id: 1, type, month, title, description, reward_kind, reward_stat, reward_value, reward_item_id, is_active: true, sort_order: quest_id });
    const quests = [
      Q(1, 'main', 1, '마법사의 체스판 영토점령전', '한 달 동안 체스판 칸을 점령하는 팀 대항전. 1등 팀에게 투명 망토 지급', 'item', null, null, 19),
      Q(2, 'main', 2, '[예시] 비밀의 방 — 석화 해제', '같은 팀원 2인 프리덤 3회로 석화된 팀원을 해제 (확정 전)', 'coupon', null, 3, null),
      Q(3, 'sub', 1, '[예시] 결투 클럽', '팀별 같은 순번끼리 1주일간 프리덤 횟수 대결. 순위대로 기본마력 +3/2/1/0', 'stat', 'mana', 3, null),
      Q(4, 'sub', 1, '[예시] 쌍둥이 지팡이', '같은 심재끼리 월 1회 같은 책을 읽고 책후기 남기기', 'stat', 'mana', 2, null),
      Q(5, 'sub', 1, '[예시] 시리우스에게 쓰는 편지', '후기를 편지 형식으로 작성', 'stat', 'luck', 2, null),
      Q(6, 'wand', 1, '[예시] 오늘의 지팡이 퀘스트: 3글자 대사 찾기', '딱 3글자로 된 대사를 찾아 출석 때 입력', 'stat', 'speed', 1, null),
      Q(7, 'wand', 1, '[예시] 오늘의 지팡이 퀘스트: 책갈피 자랑', '가장 어이없는 내 책갈피 사진 올리기', 'stat', 'luck', 1, null),
    ];
    const chesspan = [];
    const bases = { gryffindor: ['A1', 'A2', 'B1', 'B2'], slytherin: ['G7', 'G8', 'H7', 'H8'], ravenclaw: ['A7', 'A8', 'B7', 'B8'], hufflepuff: ['G1', 'G2', 'H1', 'H2'] };
    for (const c of 'ABCDEFGH') for (let r = 1; r <= 8; r++) {
      const coord = c + r;
      const t = teams.find(t => (bases[t.code] || []).includes(coord));
      chesspan.push({ event_id: 1, coord, owner_team_id: t ? t.team_id : null, quest_id: null, is_base: !!t, captured_at: null });
    }
    // 예시 점령
    [['C2', 1], ['C1', 1], ['F7', 2], ['C7', 3], ['F2', 4], ['F1', 4]].forEach(([coord, tid]) => {
      const cell = chesspan.find(x => x.coord === coord); cell.owner_team_id = tid; cell.captured_at = '2027-01-05T21:00:00+09:00';
    });

    const now = Date.now(), h = 3600e3;
    const iso = t => new Date(t).toISOString();
    let id = 0;
    const L = (team_id, member_id, activity, coupon_delta, ago, extra = {}) => ({
      id: ++id, event_id: 1, team_id, member_id, activity, quest_id: null, teams_item_id: null,
      coupon_delta, stat: null, stat_delta: 0, memo: '', freedom_key: null, created_by: member_id, created_at: iso(now - ago * h), ...extra,
    });
    const teams_activity_history = [
      L(1, 1, 'offline_pro', 3, 50), L(1, 2, 'review_long', 3, 40), L(1, 3, 'transcribe', 1, 30), L(1, 4, 'online_pro', 2, 20),
      L(2, 8, 'online_pro', 2, 45), L(2, 9, 'bookbap', 2, 26), L(2, 10, 'penalty_cup', -5, 12, { memo: '오프 모임 일회용 컵' }), L(2, 11, 'offline_pro', 3, 6),
      L(3, 15, 'photo', 2, 33), L(3, 16, 'review_short', 2, 22), L(3, 17, 'offline_pro', 3, 10),
      L(4, 22, 'transcribe', 1, 28), L(4, 23, 'online_pro', 2, 18), L(4, 24, 'review_long', 3, 4),
      L(1, 1, 'quest', 0, 15, { quest_id: 3, stat: 'mana', stat_delta: 3, memo: '결투 클럽 1위' }),
      L(3, 15, 'quest', 0, 9, { quest_id: 5, stat: 'luck', stat_delta: 2 }),
    ];
    const teams_items = [
      { id: 1, event_id: 1, team_id: 1, item_id: 2, source: 'purchase', bought_by: 1, acquired_at: iso(now - 25 * h), used_at: null, memo: '' },
      { id: 2, event_id: 1, team_id: 1, item_id: 20, source: 'admin', bought_by: 1, acquired_at: iso(now - 24 * h), used_at: null, memo: '' },
      { id: 3, event_id: 1, team_id: 2, item_id: 5, source: 'purchase', bought_by: 8, acquired_at: iso(now - 20 * h), used_at: null, memo: '' },
      { id: 4, event_id: 1, team_id: 3, item_id: 9, source: 'purchase', bought_by: 15, acquired_at: iso(now - 30 * h), used_at: iso(now - 8 * h), memo: '' },
    ];
    // 오늘 프리덤 예시
    const day = new Date(); day.setMinutes(0, 0, 0);
    const slot = hh => { const d = new Date(day); d.setHours(hh); return d.toISOString(); };
    const members_freedom = [
      { id: 1, event_id: 1, member_id: 1, team_id: 1, slot: slot(7), is_phoenix: false, created_at: slot(7) },
      { id: 2, event_id: 1, member_id: 5, team_id: 1, slot: slot(7), is_phoenix: false, created_at: slot(7) },
      { id: 3, event_id: 1, member_id: 8, team_id: 2, slot: slot(7), is_phoenix: false, created_at: slot(7) },
      { id: 4, event_id: 1, member_id: 15, team_id: 3, slot: slot(21), is_phoenix: false, created_at: slot(21) },
    ];
    teams_activity_history.push(L(1, null, 'freedom', 1, 1, { freedom_key: slot(7), memo: '최미노·구마' }));
    return {
      events: [event], teams, members, teams_members, wands, items, quests, chesspan,
      teams_activity_history, teams_items, members_freedom,
      session: { member_id: 1 },
    };
  }

  /* ---------- 저장소 ---------- */
  let db;
  function load() { try { db = JSON.parse(localStorage.getItem(KEY)); } catch (e) { db = null; } if (!db) { db = seed(); save(); } }
  function save() { localStorage.setItem(KEY, JSON.stringify(db)); }
  const nextId = (rows, k = 'id') => rows.reduce((m, r) => Math.max(m, r[k] || 0), 0) + 1;
  load();
  window.addEventListener('storage', e => { if (e.key === KEY) load(); });

  const ev = () => db.events.find(e => e.is_active) || db.events[0];

  /* ---------- 조회 ---------- */
  function context() {
    const member = db.members.find(m => m.member_id === db.session.member_id) || db.members[0];
    const tm = db.teams_members.find(x => x.event_id === ev().event_id && x.member_id === member.member_id) || null;
    const team = tm ? db.teams.find(t => t.team_id === tm.team_id) : null;
    const isAdmin = member.role === 'super_admin' || member.role === 'event_admin' || (tm && tm.role === 'admin');
    return { event: ev(), member, tm, team, isAdmin };
  }
  const team = id => db.teams.find(t => t.team_id === id);
  const member = id => db.members.find(m => m.member_id === id);
  const item = id => db.items.find(i => i.item_id === id);
  const coupons = teamId => db.teams_activity_history.filter(h => h.team_id === teamId).reduce((s, h) => s + h.coupon_delta, 0);
  function teamMembers(teamId) {
    return db.teams_members.filter(x => x.team_id === teamId)
      .sort((a, b) => a.grade - b.grade)
      .map(x => ({ ...x, member: member(x.member_id) }));
  }
  function ledger(teamId, limit = 50) {
    return db.teams_activity_history.filter(h => teamId == null || h.team_id === teamId)
      .sort((a, b) => b.created_at.localeCompare(a.created_at)).slice(0, limit);
  }
  /* 팀 창고: 다른 팀이면 증표(badge)만 */
  function teamItems(teamId, viewerTeamId) {
    return db.teams_items.filter(ti => ti.team_id === teamId && !ti.used_at)
      .map(ti => ({ ...ti, item: item(ti.item_id) }))
      .filter(ti => teamId === viewerTeamId || ti.item.kind === 'badge');
  }
  function wandStats(memberId) {
    const w = db.wands.find(x => x.member_id === memberId);
    const s = { mana: w.base_mana, curse: w.base_curse, defense: w.base_defense, speed: w.base_speed, luck: w.base_luck };
    const gains = db.teams_activity_history.filter(h => h.member_id === memberId && h.stat_delta);
    gains.forEach(h => { if (h.stat in s) s[h.stat] += h.stat_delta; });
    return { wand: w, stats: s, total: Object.values(s).reduce((a, b) => a + b, 0), gains };
  }

  /* ---------- 변경 ---------- */
  function addActivity({ member_id, activity, quest_id = null, memo = '' }) {
    const tm = db.teams_members.find(x => x.member_id === member_id);
    const a = ACTIVITIES[activity];
    const q = quest_id ? db.quests.find(x => x.quest_id === quest_id) : null;
    const row = {
      id: nextId(db.teams_activity_history), event_id: ev().event_id, team_id: tm.team_id, member_id, activity,
      quest_id, teams_item_id: null, coupon_delta: a.coupon, stat: null, stat_delta: 0, memo,
      freedom_key: null, created_by: context().member.member_id, created_at: new Date().toISOString(),
    };
    db.teams_activity_history.push(row);
    if (q && q.reward_kind === 'stat' && q.reward_stat) {
      db.teams_activity_history.push({ ...row, id: row.id + 1, activity: 'quest', coupon_delta: 0, stat: q.reward_stat, stat_delta: q.reward_value || 0, memo: q.title });
    }
    if (q && q.reward_kind === 'coupon') {
      db.teams_activity_history.push({ ...row, id: row.id + 1, activity: 'quest', coupon_delta: q.reward_value || 0, memo: q.title });
    }
    save(); return row;
  }
  /* 프리덤: 같은 slot 같은 팀 2명↑ 또는 불사조 → 쿠폰 +1 (1회) — DB 트리거와 같은 규칙 */
  function addFreedom({ member_id, slot, is_phoenix = false }) {
    const tm = db.teams_members.find(x => x.member_id === member_id);
    if (db.members_freedom.some(f => f.member_id === member_id && f.slot === slot)) throw new Error('이미 이 시간대에 참여했어요');
    db.members_freedom.push({ id: nextId(db.members_freedom), event_id: ev().event_id, member_id, team_id: tm.team_id, slot, is_phoenix, created_at: new Date().toISOString() });
    const same = db.members_freedom.filter(f => f.team_id === tm.team_id && f.slot === slot);
    const key = is_phoenix ? slot + ':phoenix:' + member_id : slot;
    let rewarded = false;
    if ((is_phoenix || same.length >= 2) && !db.teams_activity_history.some(h => h.activity === 'freedom' && h.team_id === tm.team_id && h.freedom_key === key)) {
      db.teams_activity_history.push({
        id: nextId(db.teams_activity_history), event_id: ev().event_id, team_id: tm.team_id, member_id: is_phoenix ? member_id : null,
        activity: 'freedom', quest_id: null, teams_item_id: null, coupon_delta: 1, stat: null, stat_delta: 0,
        memo: is_phoenix ? '혼자 인정 프리덤' : same.map(f => member(f.member_id).name).join('·'), freedom_key: key, created_by: member_id, created_at: new Date().toISOString(),
      });
      rewarded = true;
    }
    save(); return { rewarded, count: same.length };
  }
  function buyItem(item_id) {
    const c = context(), it = item(item_id);
    if (!c.team) throw new Error('팀 배정이 안 되어 있어요');
    if (!it.on_sale || it.price == null) throw new Error('판매 중이 아니에요');
    if (it.stock_limit && db.teams_items.filter(x => x.item_id === item_id && x.source === 'purchase').length >= it.stock_limit) throw new Error('품절이에요');
    if (coupons(c.team.team_id) < it.price) throw new Error(`쿠폰이 부족해요 (보유 ${coupons(c.team.team_id)}, 필요 ${it.price})`);
    const ti = { id: nextId(db.teams_items), event_id: ev().event_id, team_id: c.team.team_id, item_id, source: 'purchase', bought_by: c.member.member_id, acquired_at: new Date().toISOString(), used_at: null, memo: '' };
    db.teams_items.push(ti);
    db.teams_activity_history.push({
      id: nextId(db.teams_activity_history), event_id: ev().event_id, team_id: c.team.team_id, member_id: c.member.member_id,
      activity: 'purchase', quest_id: null, teams_item_id: ti.id, coupon_delta: -it.price, stat: null, stat_delta: 0, memo: it.name,
      freedom_key: null, created_by: c.member.member_id, created_at: new Date().toISOString(),
    });
    save(); return ti;
  }
  function useTeamItem(id, memo = '') { const ti = db.teams_items.find(x => x.id === id); ti.used_at = new Date().toISOString(); ti.memo = memo; save(); }
  function grantItem(team_id, item_id) {
    db.teams_items.push({ id: nextId(db.teams_items), event_id: ev().event_id, team_id, item_id, source: 'admin', bought_by: context().member.member_id, acquired_at: new Date().toISOString(), used_at: null, memo: '' });
    save();
  }
  function adjustCoupons(team_id, delta, memo) {
    db.teams_activity_history.push({
      id: nextId(db.teams_activity_history), event_id: ev().event_id, team_id, member_id: null, activity: 'adjust', quest_id: null, teams_item_id: null,
      coupon_delta: delta, stat: null, stat_delta: 0, memo, freedom_key: null, created_by: context().member.member_id, created_at: new Date().toISOString(),
    });
    save();
  }
  function saveQuest(q) {
    if (q.quest_id) Object.assign(db.quests.find(x => x.quest_id === q.quest_id), q);
    else db.quests.push({ ...q, quest_id: nextId(db.quests, 'quest_id'), event_id: ev().event_id, is_active: true, sort_order: 99 });
    save();
  }
  function deleteQuest(id) { db.quests = db.quests.filter(q => q.quest_id !== id); save(); }
  function saveItem(it) {
    if (it.item_id) Object.assign(item(it.item_id), it);
    else db.items.push({ ...it, item_id: nextId(db.items, 'item_id'), event_id: ev().event_id, sort_order: 999 });
    save();
  }
  function setTeamMember(member_id, team_id, grade, role) {
    const tm = db.teams_members.find(x => x.member_id === member_id);
    if (tm) Object.assign(tm, { team_id, grade, role });
    else db.teams_members.push({ event_id: ev().event_id, team_id, member_id, grade, role });
    save();
  }
  function saveWand(member_id, patch) { Object.assign(db.wands.find(w => w.member_id === member_id), patch, { updated_at: new Date().toISOString() }); save(); }
  function setMemberRole(member_id, role) { member(member_id).role = role; save(); }
  function captureCell(coord, team_id) {
    const cell = db.chesspan.find(c => c.coord === coord);
    cell.owner_team_id = team_id; cell.captured_at = new Date().toISOString(); save();
  }
  function setCellQuest(coord, quest_id) { db.chesspan.find(c => c.coord === coord).quest_id = quest_id; save(); }
  function setSession(member_id) { db.session.member_id = member_id; save(); }
  function reset() { localStorage.removeItem(KEY); load(); }

  window.HWData = {
    STATS, WOODS, CORES, ACTIVITIES, SHOP_OPEN_DAYS,
    get db() { return db; },
    context, team, member, item, coupons, teamMembers, ledger, teamItems, wandStats,
    addActivity, addFreedom, buyItem, useTeamItem, grantItem, adjustCoupons,
    saveQuest, deleteQuest, saveItem, saveWand, setTeamMember, setMemberRole, captureCell, setCellQuest,
    setSession, reset,
  };
})();

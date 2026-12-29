/* =====================================================================
   hogwart 데이터 계층 (Supabase)

   - 스키마 : supabase/migrations/*.sql  (이벤트 공용 테이블 + 멤버 권한)
   - 페이지는 HWData.* 만 쓴다. 쓰기는 모두 DB 함수(RPC)로 → 금액·횟수 검사는 서버가 한다
   - 사용 순서
       await HWData.start();        // 로그인 확인 → (필요하면 로그인/가입 신청 화면) → 이벤트 데이터 로드
       HWData.context()             // 나 / 우리 팀 / 관리자 여부
       await HWData.buyItem(id)     // 쓰기 후 HWData.refresh() 로 다시 읽기
   - 의존 : supabase-js v2 (CDN), js/config.js
   ===================================================================== */
(function () {
  const CFG = window.HW_CONFIG;
  // 로그인 정보는 호그와트 전용 키에 저장 → 같은 사이트의 다른 와글 페이지 로그인과 섞이지 않음
  const sb = window.supabase.createClient(CFG.SUPABASE_URL, CFG.SUPABASE_KEY, {
    auth: { storageKey: 'wagle-hogwart-auth', persistSession: true, detectSessionInUrl: true }
  });
  const embed = new URLSearchParams(location.search).has('embed');
  // DB 스키마 : club = 멤버·역할·권한 등 모임 공통 / event = 이벤트 전용. 이름으로 스키마를 골라 부른다
  const CLUB_OBJECTS = new Set(['members', 'roles', 'permissions', 'role_permissions', 'account_requests',
    'my_account', 'request_account', 'update_my_name', 'decide_account', 'upsert_member', 'unlink_member_account', 'set_member_role']);
  const schemaOf = name => CLUB_OBJECTS.has(name) ? 'club' : 'event';
  const from = table => sb.schema(schemaOf(table)).from(table);


  /* 이벤트 데이터 캐시 (RLS 로 이미 걸러진 값만 들어옴) */
  const S = {
    account: null, event: null, teams: [], parts: [], members: [], options: [], acts: [], items: [], missions: [],
    chars: [], stats: [], cells: [], captures: [], effects: [], inventory: [], balances: {},
  };

  /* 시스템 활동 표시용 (activity_types 에 없는 코드) */
  const SYSTEM_ACTS = {
    checkin:    { label: '프리덤', icon: '📖' },
    purchase:   { label: '장난감 가게 구매', icon: '🛍️' },
    mission:    { label: '미션 보상', icon: '✨' },
    ability:    { label: '지팡이 능력', icon: '🪄' },
    levelup:    { label: '지팡이 레벨업', icon: '⭐' },
    bonus:      { label: '보너스', icon: '🐍' },
    adjust:     { label: '관리자 조정', icon: '🔧' },
    grant_item: { label: '아이템 지급', icon: '🎁' },
  };

  /* ---------- 공통 ---------- */
  function err(e) {
    const m = (e && (e.message || e.error_description)) || String(e);
    if (/JWT|jwt expired|invalid token/.test(m)) return new Error('로그인이 만료됐어요. 새로고침해 주세요');
    if (/permission denied/.test(m)) return new Error('권한이 없어요');
    if (/row-level security/.test(m)) return new Error('권한이 없어요 (관리자만 할 수 있어요)');
    if (/Failed to fetch|NetworkError/.test(m)) return new Error('네트워크 연결을 확인해 주세요');
    if (/duplicate key/.test(m)) return new Error('이미 있는 값이에요 (중복)');
    return new Error(m);
  }
  async function q(builder) { const { data, error } = await builder; if (error) throw err(error); return data; }
  async function all(make) {   // 1000행 넘는 표도 끝까지
    const out = [];
    for (let from = 0; ; from += 1000) {
      const rows = await q(make().range(from, from + 999));
      out.push(...rows); if (rows.length < 1000) return out;
    }
  }
  async function rpc(name, args) { const { data, error } = await sb.schema(schemaOf(name)).rpc(name, args); if (error) throw err(error); return data; }

  /* ---------- 로그인 ---------- */
  async function loadAccount() {
    // 로그인 전(anon)에는 DB 함수를 부를 수 없게 막아 뒀으므로, 세션부터 확인
    const { data: { session } } = await sb.auth.getSession();
    if (!session) { S.account = { signed_in: false }; return S.account; }
    S.account = await rpc('my_account'); return S.account;
  }
  async function signIn() {
    const redirectTo = location.href.replace(/[?&]embed=1/, '').split('#')[0];
    const { error } = await sb.auth.signInWithOAuth({ provider: 'google', options: { redirectTo } });
    if (error) throw err(error);
  }
  async function signOut() { await sb.auth.signOut(); (window.top || window).location.href = CFG.LOBBY; }

  /* ---------- 이벤트 데이터 읽기 ---------- */
  async function loadEvent() {
    const ev = await q(from('events').select('*').eq('code', CFG.EVENT_CODE).maybeSingle());
    S.event = ev;
    if (!ev) return null;
    const id = ev.event_id, by = t => from(t).select('*').eq('event_id', id);
    const [teams, parts, members, options, acts, items, missions] = await Promise.all([
      q(by('teams').order('sort_order')),
      q(by('event_participants')),
      all(() => from('members').select('member_id, name, nickname, avatar_url, role_code, status').order('name')),
      q(by('event_options').order('sort_order')),
      q(by('activity_types').order('sort_order')),
      q(by('items').order('sort_order')),
      q(by('missions').order('sort_order')),
    ]);
    Object.assign(S, { teams, parts, members, options, acts, items, missions });
    await refresh();
    return ev;
  }
  /* 자주 바뀌는 것만 다시 읽기 (쓰기 후 호출) */
  async function refresh() {
    if (!S.event) return;
    const id = S.event.event_id;
    const [bal, inventory, stats, chars, cells, captures, effects] = await Promise.all([
      rpc('team_balances', { p_event: id }),
      all(() => from('team_inventory').select('*').eq('event_id', id).order('acquired_at', { ascending: false })),
      all(() => from('v_character_stats').select('member_id, stat_code, value').eq('event_id', id)),
      q(from('characters').select('*').eq('event_id', id)),
      q(from('board_cells').select('*').eq('event_id', id)),
      q(from('board_captures').select('*').eq('event_id', id).is('canceled_at', null).order('created_at', { ascending: false }).limit(50)),
      q(from('participant_effects').select('*').eq('event_id', id).is('cleared_at', null).order('created_at', { ascending: false })),
    ]);
    S.balances = Object.fromEntries(bal.map(b => [b.team_id, b.coupons]));
    Object.assign(S, { inventory, stats, chars, cells, captures, effects: effects.filter(f => !f.ends_at || new Date(f.ends_at) > new Date()) });
  }

  /* 장부 (최근 n개). teamId 없으면 RLS 가 허락한 전체 */
  async function fetchLogs({ teamId = null, memberId = null, statOnly = false, limit = 50, includeCanceled = false } = {}) {
    let b = from('activity_logs').select('*').eq('event_id', S.event.event_id).order('created_at', { ascending: false }).limit(limit);
    if (!includeCanceled) b = b.is('canceled_at', null);
    if (teamId) b = b.eq('team_id', teamId);
    if (memberId) b = b.eq('member_id', memberId);
    if (statOnly) b = b.neq('stat_delta', 0);
    return q(b);
  }
  async function fetchCheckins(fromIso, toIso) {
    return all(() => from('checkins').select('*').eq('event_id', S.event.event_id).gte('slot', fromIso).lt('slot', toIso).order('slot'));
  }
  async function fetchRequests() { return q(from('account_requests').select('*').order('created_at', { ascending: false })); }
  async function fetchRoles() { return q(from('roles').select('*').order('rank')); }
  async function fetchUsedItems(limit = 50) {
    return q(from('team_inventory').select('*').eq('event_id', S.event.event_id).not('used_at', 'is', null).order('used_at', { ascending: false }).limit(limit));
  }

  /* ---------- 코드표 ---------- */
  const optMap = kind => Object.fromEntries(S.options.filter(o => o.kind === kind).map(o => [o.code, o]));
  const label = (key, fallback) => (S.event && S.event.settings.labels && S.event.settings.labels[key]) || fallback;

  /* ---------- 조회 ---------- */
  function context() {
    const a = S.account || {};
    const member = a.member || null;
    const perms = a.perms || [];
    const part = member ? S.parts.find(p => p.member_id === member.member_id) || null : null;
    const team = part && part.team_id ? S.teams.find(t => t.team_id === part.team_id) : null;
    const isManager = perms.includes('event.manage_all') || (part && part.event_role === 'manager');
    return { event: S.event, member, perms, part, tm: part, team, isAdmin: !!isManager, can: p => perms.includes(p) };
  }
  const team = id => S.teams.find(t => t.team_id === id);
  const member = id => S.members.find(m => m.member_id === id) || { member_id: id, name: '(알 수 없음)' };
  const item = id => S.items.find(i => i.item_id === id);
  const mission = id => S.missions.find(m => m.mission_id === id);
  const part = id => S.parts.find(p => p.member_id === id);
  const coupons = teamId => S.balances[teamId] ?? 0;
  function teamMembers(teamId) {
    return S.parts.filter(p => p.team_id === teamId).sort((a, b) => (a.team_seq || 99) - (b.team_seq || 99))
      .map(p => ({ ...p, grade: p.team_seq, member: member(p.member_id) }));
  }
  /* 창고: RLS 덕분에 우리 팀 것 + 공개 증표 + 우리를 겨냥한 사용 기록만 들어있음 */
  function teamItems(teamId, { includeUsed = false } = {}) {
    return S.inventory.filter(x => x.team_id === teamId && (includeUsed || !x.used_at)).map(x => ({ ...x, item: item(x.item_id) }));
  }
  function character(memberId) { return S.chars.find(c => c.member_id === memberId) || null; }
  function charStats(memberId) {
    const stats = {}; Object.keys(optMap('stat')).forEach(k => stats[k] = 0);
    S.stats.filter(s => s.member_id === memberId).forEach(s => stats[s.stat_code] = s.value);
    return { char: character(memberId), stats, total: Object.values(stats).reduce((a, b) => a + b, 0) };
  }
  function actInfo(code) {
    const a = S.acts.find(x => x.code === code);
    return a ? { label: a.label, icon: a.icon || '•', coupon: a.coupon_delta } : (SYSTEM_ACTS[code] || { label: code, icon: '•' });
  }
  function activeEffects({ teamId = null, memberId = null, code = null } = {}) {
    return S.effects.filter(f => (!code || f.effect_code === code) &&
      ((teamId && f.target_team_id === teamId) || (memberId && f.target_member_id === memberId)));
  }
  function eventNow() { return new Date(new Date().toLocaleString('en-US', { timeZone: (S.event && S.event.settings.timezone) || 'Asia/Seoul' })); }
  function shopOpenToday() {
    const s = (S.event.settings && S.event.settings.shop) || {};
    if (s.force_open || !s.open_days || !s.open_days.length) return true;
    return s.open_days.includes(eventNow().getDay());
  }

  /* ---------- 쓰기 (게임 = RPC / 설정 = 관리자 테이블 쓰기) ---------- */
  const E = () => S.event.event_id;
  const W = {
    submitActivity: (activity, memo, memberId = null) => rpc('submit_activity', { p_event: E(), p_activity: activity, p_memo: memo || null, p_member: memberId }),
    claimMission: (missionId, stat, memo, memberId = null) => rpc('claim_mission', { p_event: E(), p_mission: missionId, p_stat: stat || null, p_memo: memo || null, p_member: memberId }),
    awardMission: (missionId, teamId, memberId = null, stat = null, memo = null) => rpc('award_mission', { p_event: E(), p_mission: missionId, p_team: teamId, p_member: memberId, p_stat: stat, p_memo: memo }),
    claimAbility: (kind, code, ability, stat, memo) => rpc('claim_ability', { p_event: E(), p_kind: kind, p_code: code, p_ability: ability, p_stat: stat || null, p_memo: memo || null }),
    checkIn: (slots, solo = false) => rpc('check_in', { p_event: E(), p_slots: slots, p_solo: solo }),
    cancelCheckin: (id, reason) => rpc('cancel_checkin', { p_checkin_id: id, p_reason: reason || null }),
    buyItem: itemId => rpc('buy_item', { p_event: E(), p_item: itemId }),
    useItem: (invId, targetTeam = null, targetMember = null, note = null) => rpc('use_item', { p_inventory_id: invId, p_target_team: targetTeam, p_target_member: targetMember, p_note: note }),
    resolveItemUse: (invId, result) => rpc('resolve_item_use', { p_inventory_id: invId, p_result: result }),
    captureCell: (coord, missionId, note) => rpc('capture_cell', { p_event: E(), p_coord: coord, p_mission: missionId || null, p_note: note || null }),
    cancelCapture: id => rpc('cancel_capture', { p_capture_id: id }),
    adjustCoupons: (teamId, delta, memo) => rpc('adjust_coupons', { p_event: E(), p_team: teamId, p_delta: delta, p_memo: memo || null }),
    grantItem: (teamId, itemId, note) => rpc('grant_item', { p_event: E(), p_team: teamId, p_item: itemId, p_note: note || null }),
    grantStat: (memberId, stat, delta, memo) => rpc('grant_stat', { p_event: E(), p_member: memberId, p_stat: stat, p_delta: delta, p_memo: memo || null }),
    cancelLog: (id, reason) => rpc('cancel_log', { p_log_id: id, p_reason: reason || null }),
    setEffect: (code, teamId, memberId, minutes, note) => rpc('set_effect', { p_event: E(), p_code: code, p_team: teamId || null, p_member: memberId || null, p_minutes: minutes || null, p_note: note || null }),
    clearEffect: id => rpc('clear_effect', { p_effect_id: id }),
    // 멤버 · 계정
    requestAccount: (name, note) => rpc('request_account', { p_display_name: name || null, p_note: note || null }),
    updateMyName: async name => { const v = await rpc('update_my_name', { p_name: name }); await loadAccount(); return v; },
    decideAccount: (uid, approve, memberId = null, newName = null) => rpc('decide_account', { p_auth_user_id: uid, p_approve: approve, p_member_id: memberId, p_new_name: newName }),
    upsertMember: (id, name, nickname, status) => rpc('upsert_member', { p_member_id: id || null, p_name: name, p_nickname: nickname || null, p_status: status || 'active', p_avatar_url: null }),
    unlinkMember: id => rpc('unlink_member_account', { p_member_id: id }),
    setMemberRole: (id, role) => rpc('set_member_role', { p_member_id: id, p_role_code: role }),
    // 관리자 설정 (RLS 가 이벤트 관리자만 허용)
    saveMission: m => m.mission_id
      ? q(from('missions').update(m).eq('mission_id', m.mission_id))
      : q(from('missions').insert({ ...m, event_id: E() })),
    deleteMission: id => q(from('missions').delete().eq('mission_id', id)),
    saveItem: it => it.item_id
      ? q(from('items').update(it).eq('item_id', it.item_id))
      : q(from('items').insert({ ...it, event_id: E() })),
    setParticipant: (memberId, teamId, seq, role) => q(from('event_participants').upsert(
      { event_id: E(), member_id: memberId, team_id: teamId || null, team_seq: seq || null, event_role: role || 'player' },
      { onConflict: 'event_id,member_id' })),
    removeParticipant: memberId => q(from('event_participants').delete().eq('event_id', E()).eq('member_id', memberId)),
    saveCharacter: (memberId, patch) => q(from('characters').update({ ...patch, updated_at: new Date().toISOString() }).eq('event_id', E()).eq('member_id', memberId)),
    saveActivity: (code, patch) => q(from('activity_types').update(patch).eq('event_id', E()).eq('code', code)),
    saveSettings: settings => q(from('events').update({ settings }).eq('event_id', E())),
  };

  /* ---------- 로그인 · 가입 신청 화면 ---------- */
  const GATE_CSS = `
  .hw-gate{position:fixed;inset:0;z-index:9999;display:grid;place-items:center;padding:20px;color:#fbf3f4;font-family:inherit;background:radial-gradient(ellipse 70% 50% at 20% 0%,rgba(226,83,107,.45),transparent 70%),radial-gradient(ellipse 60% 50% at 100% 100%,rgba(246,196,83,.14),transparent 65%),linear-gradient(180deg,#22101a,#170a12)}
  .hw-gate .box{width:min(420px,100%);background:linear-gradient(160deg,rgba(255,255,255,.08),rgba(255,255,255,.025)),#2a1520;border:1px solid rgba(255,255,255,.14);border-radius:28px;padding:32px 26px 28px;text-align:center;box-shadow:0 30px 80px -24px rgba(0,0,0,.85)}
  .hw-gate h2{margin:14px 0 8px;font-size:22px;font-weight:900;letter-spacing:-.03em}.hw-gate p{margin:0 0 16px;line-height:1.6;font-size:14.5px;color:#e3cfd5}
  .hw-gate .ic{display:inline-grid;place-items:center;width:72px;height:72px;border-radius:24px;font-size:38px;background:linear-gradient(135deg,#f6c453,#e08a2c);box-shadow:0 14px 30px -12px rgba(246,196,83,.8)}
  .hw-gate button,.hw-gate a.b{display:inline-flex;gap:8px;align-items:center;justify-content:center;width:100%;min-height:50px;padding:12px 16px;border-radius:16px;border:0;font-weight:800;font-size:15.5px;cursor:pointer;background:linear-gradient(135deg,#ff9aa8,#e2536b 55%);color:#fff;text-decoration:none;margin-top:10px;font-family:inherit;box-shadow:0 12px 28px -12px rgba(226,83,107,.9),inset 0 1px 0 rgba(255,255,255,.3)}
  .hw-gate button.ghost{background:rgba(255,255,255,.06);color:#fbf3f4;border:1px solid rgba(255,255,255,.18);font-weight:700;box-shadow:none}
  .hw-gate select,.hw-gate input{width:100%;min-height:48px;padding:11px 14px;border-radius:14px;border:1px solid rgba(255,255,255,.18);background:rgba(0,0,0,.28);color:#fff;font-size:15px;margin-top:6px;font-family:inherit}
  .hw-gate input:focus{outline:3px solid rgba(226,83,107,.35);border-color:#e2536b}
  .hw-gate select option{color:#000}.hw-gate label{display:block;text-align:left;font-size:13px;font-weight:700;margin-top:14px;color:#e3cfd5}
  .hw-gate .err{color:#ff9d9d;font-size:13px;margin-top:10px;min-height:1em}`;
  function gateBox(html) {
    let g = document.getElementById('hw-gate');
    if (!g) {
      const st = document.createElement('style'); st.textContent = GATE_CSS; document.head.appendChild(st);
      g = document.createElement('div'); g.id = 'hw-gate'; g.className = 'hw-gate'; document.body.appendChild(g);
    }
    g.innerHTML = `<div class="box">${html}</div>`;
    // 입학 전(로그인·신청 화면)에는 탭 제목에도 '호그와트'를 안 보여줌
    if (!g.dataset.title) g.dataset.title = document.title;
    document.title = '입학확인';
    return g;
  }
  const escH = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  function closeGate() {
    const g = document.getElementById('hw-gate');
    if (g) { if (g.dataset.title) document.title = g.dataset.title; g.remove(); }
  }

  async function gate() {
    for (;;) {
      const a = await loadAccount();
      if (!a.signed_in) {
        if (embed) {
          gateBox(`<div class="ic">🦉</div><h2>로그인이 필요해요</h2><p>로비에서 구글 계정으로 로그인한 뒤 다시 열어주세요.</p><a class="b" href="${CFG.LOBBY}" target="_top">로비로 가기</a>`);
          return false;
        }
        const g = gateBox(`<div class="ic">🦉</div><h2>입학확인</h2><p>와글 멤버만 들어올 수 있어요.<br>구글 계정으로 로그인해 주세요.</p>
          <button id="gGo">🔑 구글로 로그인</button><div class="err" id="gErr"></div>`);
        g.querySelector('#gGo').onclick = async () => { try { await signIn(); } catch (e) { g.querySelector('#gErr').textContent = e.message; } };
        return false;   // 로그인하면 페이지가 다시 열림
      }
      if (a.member && a.member.status === 'active') { closeGate(); return true; }
      if (a.member) {
        gateBox(`<div class="ic">🌙</div><h2>휴면 계정이에요</h2><p>${escH(a.member.name)}님 계정은 지금 쉬는 중이에요. 운영진에게 말해주세요.</p><button class="ghost" id="gOut">로그아웃</button>`)
          .querySelector('#gOut').onclick = signOut;
        return false;
      }
      if (a.request && a.request.status === 'pending') {
        const g = gateBox(`<div class="ic">📨</div><h2>입학 허가를 기다리는 중</h2>
          <p><b>${escH(a.request.display_name || '')}</b>(으)로 신청했어요. 운영진이 확인하면 들어올 수 있어요.</p>
          <button id="gRe">🔄 다시 확인</button><button class="ghost" id="gEdit">신청 내용 고치기</button><button class="ghost" id="gOut">로그아웃</button>`);
        g.querySelector('#gOut').onclick = signOut;
        const r = await new Promise(res => { g.querySelector('#gRe').onclick = () => res('re'); g.querySelector('#gEdit').onclick = () => res('edit'); });
        if (r === 're') continue;
      }
      // 신청서: 와글에서 쓰는 닉네임만 적는다
      const prev = a.request ? a.request.display_name || '' : '';
      const g = gateBox(`<div class="ic">✉️</div><h2>입학 신청</h2>
        <p>${a.request && a.request.status === 'rejected' ? '이전 신청이 반려됐어요. 다시 신청해 주세요.<br>' : ''}와글에서 쓰는 닉네임을 적어주세요. 운영진이 승인하면 들어올 수 있어요.</p>
        <label for="gName">와글 닉네임</label><input id="gName" maxlength="20" placeholder="예: 초록" value="${escH(prev)}">
        <button id="gSend">입학 신청</button><button class="ghost" id="gOut">로그아웃</button><div class="err" id="gErr"></div>`);
      g.querySelector('#gOut').onclick = signOut;
      await new Promise(res => {
        const send = async () => {
          const name = g.querySelector('#gName').value.trim();
          if (!name) { g.querySelector('#gErr').textContent = '닉네임을 적어주세요'; return; }
          try { await W.requestAccount(name); res(); }
          catch (e) { g.querySelector('#gErr').textContent = e.message; }
        };
        g.querySelector('#gSend').onclick = send;
        g.querySelector('#gName').onkeydown = e => { if (e.key === 'Enter' && !e.isComposing) send(); };
      });
    }
  }

  /* 페이지 시작: 로그인 확인 → 이벤트 로드. 실패하면 false (안내 화면이 떠 있음) */
  async function start() {
    try {
      if (!(await gate())) return false;
      if (!(await loadEvent())) {
        gateBox(`<div class="ic">🗓️</div><h2>진행 중인 이벤트가 없어요</h2><p>아직 문이 열리지 않았어요. 공지를 기다려 주세요.</p><button class="ghost" id="gOut">로그아웃</button>`)
          .querySelector('#gOut').onclick = signOut;
        return false;
      }
      return true;
    } catch (e) {
      gateBox(`<div class="ic">⚠️</div><h2>불러오지 못했어요</h2><p>${escH(e.message)}</p><button id="gRe">다시 시도</button>`)
        .querySelector('#gRe').onclick = () => location.reload();
      return false;
    }
  }

  window.HWData = {
    sb, from, start, refresh, reload: loadEvent, signOut,
    get db() { return S; },
    get STATS() { return optMap('stat'); },
    get WOODS() { return optMap('trait_a'); },
    get CORES() { return optMap('trait_b'); },
    get ACTIVITIES() { return Object.fromEntries(S.acts.map(a => [a.code, a])); },
    label, context, team, member, item, mission, part, coupons, teamMembers, teamItems, character, charStats, actInfo,
    activeEffects, eventNow, shopOpenToday, fetchLogs, fetchCheckins, fetchRequests, fetchRoles, fetchUsedItems,
    ...W,
  };
})();

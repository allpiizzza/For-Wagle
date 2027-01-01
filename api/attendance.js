// api/attendance.js
// Vercel Serverless Function - 2027년부터 와글 DB 출석체크 보기·저장
// 포인트는 점수 규칙 표(club.attendance_point_rules)로 여기서 계산함 (한 달 최대 점수 포함)
//
// 보기 : 출첵 페이지 → GET /api/attendance?year=&(list=1 | name=) → 명단·전체 현황·한 사람 기록
// 저장 흐름: 출첵 페이지 → POST /api/attendance → (서버 전용 키로) club 테이블에 직접 씀
// - 브라우저의 공개(publishable) 키로는 DB에 쓸 수 없게 막아두고, 쓰기는 이 서버 함수만 함
// - 저장 규칙은 전부 여기 있음: 입력 검사, 명단·항목표 확인, 한 달 기록 덮어쓰기, 총대,
//   30점마다 "YYYY 포인트 면제권 N" 발급, 면제권 사용
// - DB 에는 테이블·제약만 둠. 면제권이 두 번 나가는 건 exemptions 의 unique(member_id, name) 가 막음
//   (동시에 저장해도 같은 번호를 만들게 되므로 두 번째는 무시됨)
//
// 환경변수 (Vercel → Settings → Environment Variables)
// - SUPABASE_SECRET_KEY : Supabase 서버 전용 키 (sb_secret_... 또는 예전 service_role 키). 절대 브라우저 코드에 넣지 않음
// - SUPABASE_URL        : 없으면 for_wagle 프로젝트 주소를 씀

const DEFAULT_SUPABASE_URL = 'https://skpmxrgewpdmlvckzekh.supabase.co';
const FIRST_DB_YEAR = 2027;
const CATEGORIES = ['offline', 'online', 'activity', 'penalty'];
const MAX_ITEMS = 60;      // 한 분류에 고를 수 있는 항목 수 상한
const MAX_TEXT = 100;      // 항목·이름 글자 수 상한
const MAX_CHONGDAE = 10;

function setCors(res) {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
}

class BadRequest extends Error {}

function cleanName(v) {
    if (typeof v !== 'string' || !v.trim()) throw new BadRequest('와글러 이름을 선택해주세요.');
    const name = v.trim();
    if (name.length > MAX_TEXT) throw new BadRequest('이름이 너무 길어요.');
    return name;
}

function cleanYear(v) {
    const year = Number(v);
    const maxYear = new Date().getFullYear() + 1;
    if (!Number.isInteger(year) || year < FIRST_DB_YEAR || year > maxYear) {
        throw new BadRequest(`${FIRST_DB_YEAR}년부터 저장할 수 있어요.`);
    }
    return year;
}

// 보내지 않은 분류는 null (그 분류는 건드리지 않음), 보낸 분류는 그 상태로 덮어씀
function cleanList(v, label) {
    if (v === undefined || v === null) return null;
    if (!Array.isArray(v) || v.length > MAX_ITEMS) throw new BadRequest(`${label} 항목을 다시 골라주세요.`);
    const out = [];
    for (const item of v) {
        if (typeof item !== 'string' || !item.trim() || item.length > MAX_TEXT) {
            throw new BadRequest(`${label} 항목을 다시 골라주세요.`);
        }
        out.push(item.trim());
    }
    return [...new Set(out)];
}

function cleanChongdae(v) {
    if (v === undefined || v === null) return null;
    if (!Array.isArray(v) || v.length > MAX_CHONGDAE || v.some((b) => typeof b !== 'boolean')) {
        throw new BadRequest('총대 체크를 다시 확인해주세요.');
    }
    return v;
}

const LABELS = { offline: '오프라인 프로', online: '온라인 프로', activity: '활동', penalty: '패널티' };

// 저장 요청 검사
export function saveArgs(body) {
    const month = Number(body.month);
    if (!Number.isInteger(month) || month < 1 || month > 12) throw new BadRequest('1~12월 중에서 선택해주세요.');
    const args = {
        year: cleanYear(body.year),
        name: cleanName(body.name),
        month,
        chongdae: cleanChongdae(body.chongdae),
    };
    for (const c of CATEGORIES) args[c] = cleanList(body[c], LABELS[c]);
    return args;
}

// 면제권 사용 요청 검사
export function useExemptionArgs(body) {
    const year = cleanYear(body.year);
    const ticket = typeof body.ticket === 'string' ? body.ticket.trim() : '';
    if (!ticket || ticket.length > MAX_TEXT) throw new BadRequest('사용할 면제권을 선택해주세요.');
    return { year, name: cleanName(body.name), ticket };
}

// ---------------------------------------------------------------------
// PostgREST (club 스키마) 호출 도우미 — 서버 전용 키
// ---------------------------------------------------------------------
class DbError extends Error {}

function makeDb({ url, key }) {
    const base = {
        apikey: key,
        'Content-Type': 'application/json',
        'Content-Profile': 'club',
        'Accept-Profile': 'club',
    };
    // 예전 service_role 키(JWT)는 Authorization 헤더도 있어야 함. 새 sb_secret_ 키는 apikey 만으로 됨
    if (key.startsWith('eyJ')) base.Authorization = `Bearer ${key}`;

    async function call(method, path, { body, prefer } = {}) {
        const headers = { ...base };
        if (prefer) headers.Prefer = prefer;
        const response = await fetch(`${url}/rest/v1/${path}`, {
            method, headers, body: body === undefined ? undefined : JSON.stringify(body),
        });
        const text = await response.text();
        let data = null;
        try { data = text ? JSON.parse(text) : null; } catch (e) { data = null; }
        if (!response.ok) {
            const err = new DbError('DB 저장에 실패했어요. 잠시 후 다시 시도해주세요.');
            err.detail = `${method} ${path.split('?')[0]} ${response.status} ${data?.message || text.slice(0, 200)}`;
            throw err;
        }
        return data;
    }
    const q = encodeURIComponent;
    const inList = (arr) => `in.(${arr.join(',')})`;
    return { call, q, inList };
}

// 이름 → 활동 중인 멤버 id
async function findMember(db, name) {
    const rows = await db.call('GET', `members?select=member_id&status=eq.active&name=eq.${db.q(name)}`);
    if (!rows?.length) throw new BadRequest('출석체크 명단에 없는 이름이에요.');
    return rows[0].member_id;
}

// 그해 그 달에 고를 수 있는 항목표 (month 가 null 이면 매달)
async function loadItems(db, year, month) {
    return db.call('GET',
        `attendance_items?select=item_id,category,name,is_active,sort_order` +
        `&year=eq.${year}&or=(month.eq.${month},month.is.null)&order=sort_order.asc,name.asc`);
}

// ---------------------------------------------------------------------
// 포인트 계산 (점수 규칙 club.attendance_point_rules)
// - 항목마다 rule_code 로 규칙 묶음에 속함. rule_code 가 없으면 0점 (총대·패널티 등)
// - 한 달에 묶음별로: floor(고른 수 / per_count) × points, max_points 가 있으면 그 이상 안 줌
// - 그해 포인트 = 전년에서 넘어온 시작 잔액 + 달마다 더한 합계 - 30 × 그해 포인트 면제권 수
//   (시작 잔액은 club.attendance_carryover, year=그해. 2026→2027 은 data/2026_points_carryover.sql)
// ---------------------------------------------------------------------
async function loadRules(db, year) {
    const rows = await db.call('GET',
        `attendance_point_rules?select=code,points,per_count,max_points&year=eq.${year}`);
    return new Map((rows || []).map((r) => [r.code, r]));
}

// 전년에서 넘어온 시작 포인트 (club.attendance_carryover). member_id → 점수
async function loadCarryover(db, year, memberId) {
    const filter = memberId ? `&member_id=eq.${memberId}` : '';
    const rows = await db.call('GET', `attendance_carryover?select=member_id,point&year=eq.${year}${filter}`);
    return new Map((rows || []).map((r) => [r.member_id, Number(r.point) || 0]));
}

// records: [{ month, rule_code }]
export function rawPoint(records, rules) {
    const counts = new Map();   // "month|rule" → 고른 수
    for (const r of records) {
        if (!r.rule_code || !rules.has(r.rule_code)) continue;
        const k = `${r.month}|${r.rule_code}`;
        counts.set(k, (counts.get(k) || 0) + 1);
    }
    let sum = 0;
    for (const [k, n] of counts) {
        const rule = rules.get(k.split('|')[1]);
        let pts = Math.floor(n / Number(rule.per_count || 1)) * Number(rule.points);
        if (rule.max_points !== null && rule.max_points !== undefined) pts = Math.min(pts, Number(rule.max_points));
        sum += pts;
    }
    return sum;
}

export const POINTS_PER_EXEMPTION = 30;

async function pointOf(db, memberId, year) {
    const [recs, rules, ex, carry] = await Promise.all([
        db.call('GET', `attendance_records?select=month,attendance_items(rule_code)&member_id=eq.${memberId}&year=eq.${year}`),
        loadRules(db, year),
        db.call('GET', `exemptions?select=name&member_id=eq.${memberId}&year=eq.${year}&source=eq.point`),
        loadCarryover(db, year, memberId),
    ]);
    const raw = rawPoint((recs || []).map((r) => ({ month: r.month, rule_code: r.attendance_items?.rule_code })), rules);
    const point = (carry.get(memberId) || 0) + raw - POINTS_PER_EXEMPTION * ex.length;
    return { point, pointNames: ex.map((e) => e.name) };
}

// 한 분류를 보낸 상태로 맞춤: 새로 고른 건 넣고(이미 있으면 그대로), 빠진 건 지움.
// 넣기를 먼저 해서 중간에 실패해도 기존 기록이 사라지지 않게 함
async function syncCategory(db, { memberId, year, month, allIds, keepIds }) {
    if (keepIds.length) {
        await db.call('POST', 'attendance_records?on_conflict=member_id,item_id,year,month', {
            body: keepIds.map((item_id) => ({ member_id: memberId, item_id, year, month })),
            prefer: 'resolution=ignore-duplicates,return=minimal',
        });
    }
    const dropIds = allIds.filter((id) => !keepIds.includes(id));
    if (dropIds.length) {
        await db.call('DELETE',
            `attendance_records?member_id=eq.${memberId}&year=eq.${year}&month=eq.${month}&item_id=${db.inList(dropIds)}`,
            { prefer: 'return=minimal' });
    }
}

// 30점마다 "YYYY 포인트 면제권 N" 발급.
// 동시에 두 번 저장돼도 같은 번호를 만들게 되므로 DB 의 unique(member_id, name) 가 두 번째를 막음
async function issuePointExemptions(db, memberId, year) {
    const { point, pointNames } = await pointOf(db, memberId, year);
    const count = Math.floor(point / POINTS_PER_EXEMPTION);
    if (count <= 0) return [];
    const re = new RegExp(`^${year} 포인트 면제권 (\\d+)$`);
    const maxNo = pointNames.reduce((m, n) => Math.max(m, Number(n.match(re)?.[1] || 0)), 0);
    const rows = [];
    for (let i = 1; i <= count; i++) {
        rows.push({ member_id: memberId, year, name: `${year} 포인트 면제권 ${maxNo + i}`, source: 'point' });
    }
    const inserted = await db.call('POST', 'exemptions?on_conflict=member_id,name&select=name', {
        body: rows, prefer: 'resolution=ignore-duplicates,return=representation',
    });
    return (inserted || []).map((r) => r.name);
}

// ---------------------------------------------------------------------
// 보기 (예전 DB 함수 attendance_board / attendance_member / attendance_names 와 같은 모양)
// ---------------------------------------------------------------------
const VIEW_CATS = ['offline', 'online', 'activity', 'penalty'];
const byOrder = (a, b) => (a.sort_order - b.sort_order) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
const byName = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

async function loadYear(db, year, { memberIds } = {}) {
    const recFilter = memberIds ? `&member_id=${db.inList(memberIds)}` : '';
    const [items, rules, records, carryover] = await Promise.all([
        db.call('GET', `attendance_items?select=item_id,month,category,name,sort_order,is_active,rule_code&year=eq.${year}`),
        loadRules(db, year),
        db.call('GET', `attendance_records?select=member_id,item_id,month&year=eq.${year}${recFilter}`),
        loadCarryover(db, year),
    ]);
    return { items: items || [], rules, records: records || [], carryover };
}

function itemMonths(items) {
    return [...new Set(items.filter((i) => i.month !== null).map((i) => i.month))].sort((a, b) => a - b);
}

function memberPoint(memberId, year, ctx, exemptions) {
    const itemById = new Map(ctx.items.map((i) => [i.item_id, i]));
    const recs = ctx.records.filter((r) => r.member_id === memberId)
        .map((r) => ({ month: r.month, rule_code: itemById.get(r.item_id)?.rule_code }));
    const issued = exemptions.filter((e) => e.member_id === memberId && e.year === year && e.source === 'point').length;
    const carry = ctx.carryover?.get(memberId) || 0;
    return carry + rawPoint(recs, ctx.rules) - POINTS_PER_EXEMPTION * issued;
}

// 명단 + 그해 점수 규칙 (출첵 화면 위쪽 "포인트 규칙" 설명용)
export async function namesView(db, year) {
    const [rows, rules] = await Promise.all([
        db.call('GET', 'members?select=name&status=eq.active'),
        db.call('GET', `attendance_point_rules?select=label,points,per_count,max_points,sort_order&year=eq.${year}&order=sort_order.asc`),
    ]);
    return {
        names: (rows || []).map((r) => r.name).sort(byName),
        rules: (rules || []).map((r) => ({
            label: r.label,
            points: Number(r.points),
            per: r.per_count,
            max: r.max_points === null ? null : Number(r.max_points),
        })),
        perExemption: POINTS_PER_EXEMPTION,
    };
}

export async function memberView(db, year, name) {
    // DB(시드니)까지 한 번만 다녀오게 다섯 개를 동시에 보냄.
    // 기록·면제권은 member_id 대신 멤버 이름으로 바로 거름 (members 를 inner join)
    const who = db.q(name);
    const [rows, items, rules, records, exemptions, carry] = await Promise.all([
        db.call('GET', `members?select=member_id,name&name=eq.${who}`),
        db.call('GET', `attendance_items?select=item_id,month,category,name,sort_order,is_active,rule_code&year=eq.${year}`),
        loadRules(db, year),
        db.call('GET', `attendance_records?select=member_id,item_id,month,m:members!attendance_records_member_id_fkey!inner(name)` +
            `&year=eq.${year}&m.name=eq.${who}`),
        db.call('GET', `exemptions?select=member_id,year,name,source,note,used_at,m:members!inner(name)&m.name=eq.${who}`),
        db.call('GET', `attendance_carryover?select=member_id,point,m:members!inner(name)&year=eq.${year}&m.name=eq.${who}`),
    ]);
    if (!rows?.length) throw new BadRequest('출석체크 명단에 없는 이름이에요.');
    const { member_id: mid } = rows[0];
    const carryover = new Map((carry || []).map((r) => [r.member_id, Number(r.point) || 0]));
    const ctx = { items: items || [], rules, records: records || [], carryover };
    const picked = new Set(ctx.records.map((r) => `${r.item_id}|${r.month}`));
    const months = {};
    for (const mo of itemMonths(ctx.items)) {
        const usable = ctx.items.filter((i) => i.is_active && (i.month === mo || i.month === null)).sort(byOrder);
        const m = {};
        for (const cat of VIEW_CATS) {
            const opts = usable.filter((i) => i.category === cat);
            m[cat] = opts.length ? {
                options: opts.map((i) => i.name),
                selected: opts.filter((i) => picked.has(`${i.item_id}|${mo}`)).map((i) => i.name),
            } : null;
        }
        m.chongdae = usable.filter((i) => i.category === 'chongdae').map((i) => picked.has(`${i.item_id}|${mo}`));
        months[String(mo)] = m;
    }
    const ex = exemptions || [];
    return {
        year,
        name: rows[0].name,
        readonly: false,
        point: memberPoint(mid, year, ctx, ex),
        months,
        exemptions: {
            owned: ex.filter((e) => !e.used_at)
                .sort((a, b) => (a.year - b.year) || byName(a.name, b.name))
                .map((e) => ({ name: e.name, from: e.source, note: e.note || null })),
            used: ex.filter((e) => e.used_at)
                .sort((a, b) => byName(a.used_at, b.used_at))
                .map((e) => e.name),
        },
    };
}

export async function boardView(db, year) {
    const [ctx, members, exemptions] = await Promise.all([
        loadYear(db, year),
        db.call('GET', 'members?select=member_id,name,status'),
        db.call('GET', 'exemptions?select=member_id,year,source,used_at'),
    ]);
    const itemById = new Map(ctx.items.map((i) => [i.item_id, i]));
    const withRecords = new Set(ctx.records.map((r) => r.member_id));
    const mem = (members || []).filter((m) => m.status === 'active' || withRecords.has(m.member_id))
        .sort((a, b) => byName(a.name, b.name));
    const months = [...new Set([...itemMonths(ctx.items), ...ctx.records.map((r) => r.month)])].sort((a, b) => a - b);
    const ex = exemptions || [];
    const rows = mem.map((m) => {
        const mine = ctx.records.filter((r) => r.member_id === m.member_id);
        const perMonth = {};
        for (const mo of months) {
            const its = mine.filter((r) => r.month === mo).map((r) => itemById.get(r.item_id)).filter(Boolean).sort(byOrder);
            const cell = {};
            for (const cat of VIEW_CATS) cell[cat] = its.filter((i) => i.category === cat).map((i) => i.name);
            cell.chongdae = its.filter((i) => i.category === 'chongdae').length;
            perMonth[String(mo)] = cell;
        }
        return {
            name: m.name,
            point: memberPoint(m.member_id, year, ctx, ex),
            exemptions: ex.filter((e) => e.member_id === m.member_id && !e.used_at).length,
            months: perMonth,
        };
    });
    return { year, months, rows };
}

export async function saveRecord(db, args) {
    const { year, name, month } = args;
    const memberId = await findMember(db, name);
    const items = await loadItems(db, year, month);
    if (!items.length) throw new BadRequest(`${year}년 ${month}월은 아직 기록할 수 없어요.`);

    for (const c of CATEGORIES) {
        const picked = args[c];
        if (picked === null) continue;   // 보내지 않은 분류는 그대로 둠
        const all = items.filter((i) => i.category === c);
        const active = all.filter((i) => i.is_active);
        const bad = picked.filter((n) => !active.some((i) => i.name === n));
        if (bad.length) throw new BadRequest(`항목표에 없는 값이에요: ${bad.join(', ')}`);
        await syncCategory(db, {
            memberId, year, month,
            allIds: all.map((i) => i.item_id),
            keepIds: active.filter((i) => picked.includes(i.name)).map((i) => i.item_id),
        });
    }

    if (args.chongdae !== null) {
        const all = items.filter((i) => i.category === 'chongdae');
        const active = all.filter((i) => i.is_active);   // 순서: sort_order, name
        await syncCategory(db, {
            memberId, year, month,
            allIds: all.map((i) => i.item_id),
            keepIds: active.filter((_, n) => args.chongdae[n] === true).map((i) => i.item_id),
        });
    }

    const issued = await issuePointExemptions(db, memberId, year);
    const view = await memberView(db, year, name);
    return { view, issued };
}

export async function useExemption(db, { year, name, ticket }) {
    const memberId = await findMember(db, name);
    const rows = await db.call('PATCH',
        `exemptions?member_id=eq.${memberId}&name=eq.${db.q(ticket)}&used_at=is.null&select=year`, {
            body: { used_at: new Date().toISOString() },
            prefer: 'return=representation',
        });
    if (!rows?.length) throw new BadRequest(`'${ticket}'은(는) 이미 사용했거나 없는 면제권이에요. 새로고침해주세요.`);
    return memberView(db, Math.max(rows[0].year, year), name);
}

export default async function handler(req, res) {
    setCors(res);
    if (req.method === 'OPTIONS') return res.status(200).end();
    if (req.method !== 'POST' && req.method !== 'GET') {
        res.setHeader('Allow', ['GET', 'POST', 'OPTIONS']);
        return res.status(405).json({ error: `허용되지 않는 메서드: ${req.method}` });
    }

    const key = process.env.SUPABASE_SECRET_KEY;
    const url = (process.env.SUPABASE_URL || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
    if (!key) return res.status(500).json({ error: '서버에 SUPABASE_SECRET_KEY 환경변수가 설정되지 않았어요.' });

    const body = req.body && typeof req.body === 'object' ? req.body : {};
    const db = makeDb({ url, key });
    try {
        // 보기: GET ?year=2027 → 명단 / &list=1 → 전체 현황 / &name= → 한 사람 기록
        if (req.method === 'GET') {
            res.setHeader('Cache-Control', 'no-store');
            const q = req.query || {};
            const year = cleanYear(q.year);
            if (q.list) return res.status(200).json(await boardView(db, year));
            if (q.name) return res.status(200).json(await memberView(db, year, cleanName(q.name)));
            return res.status(200).json(await namesView(db, year));
        }

        if (body.action === 'useExemption') {
            const view = await useExemption(db, useExemptionArgs(body));
            return res.status(200).json({ ok: true, point: view.point, exemptions: view.exemptions });
        }

        const args = saveArgs(body);
        const { view, issued } = await saveRecord(db, args);
        return res.status(200).json({
            ok: true,
            month: args.month,
            point: view.point,
            record: view.months?.[args.month],
            exemptions: view.exemptions,
            issued,
        });
    } catch (e) {
        if (e instanceof BadRequest) return res.status(400).json({ error: e.message });
        if (e instanceof DbError) {
            console.error('[attendance]', e.detail);
            return res.status(502).json({ error: e.message });
        }
        console.error('[attendance]', e);
        return res.status(500).json({ error: '저장 중 문제가 생겼어요. 잠시 후 다시 시도해주세요.' });
    }
}

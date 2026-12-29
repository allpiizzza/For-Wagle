// api/attendance.js
// Vercel Serverless Function - 2027년부터 와글 DB 출석체크 저장 (보기는 브라우저가 공개 키로 직접 읽음)
//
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
    res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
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
        `attendance_items?select=item_id,category,name,points,is_active,sort_order` +
        `&year=eq.${year}&or=(month.eq.${month},month.is.null)&order=sort_order.asc,name.asc`);
}

// 포인트 = 그해 고른 항목 점수 합계(패널티 제외) - 30 × 그해 포인트 면제권 수
async function pointOf(db, memberId, year) {
    const recs = await db.call('GET',
        `attendance_records?select=attendance_items(points,category)&member_id=eq.${memberId}&year=eq.${year}`);
    const sum = (recs || []).reduce((acc, r) => {
        const it = r.attendance_items;
        return it && it.category !== 'penalty' ? acc + Number(it.points || 0) : acc;
    }, 0);
    const ex = await db.call('GET', `exemptions?select=name&member_id=eq.${memberId}&year=eq.${year}&source=eq.point`);
    return { point: sum - 30 * ex.length, pointNames: ex.map((e) => e.name) };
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
    const count = Math.floor(point / 30);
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

// 저장 화면에 돌려줄 한 사람 기록 (보기 함수 attendance_member 를 그대로 씀)
async function memberView(db, year, name) {
    return db.call('POST', 'rpc/attendance_member', { body: { p_year: year, p_name: name } });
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
    if (req.method !== 'POST') {
        res.setHeader('Allow', ['POST', 'OPTIONS']);
        return res.status(405).json({ error: `허용되지 않는 메서드: ${req.method}` });
    }

    const key = process.env.SUPABASE_SECRET_KEY;
    const url = (process.env.SUPABASE_URL || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
    if (!key) return res.status(500).json({ error: '서버에 SUPABASE_SECRET_KEY 환경변수가 설정되지 않았어요.' });

    const body = req.body && typeof req.body === 'object' ? req.body : {};
    const db = makeDb({ url, key });
    try {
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

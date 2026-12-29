// api/attendance.js
// Vercel Serverless Function - 2027년부터 와글 DB 출석체크 저장 (보기는 브라우저가 공개 키로 직접 읽음)
//
// 저장 흐름: 출첵 페이지 → POST /api/attendance → (서버 전용 키로) club.attendance_save / attendance_use_exemption
// - 브라우저의 공개(publishable) 키로는 DB에 쓸 수 없게 막아두고, 쓰기는 이 서버 함수만 함
// - 여기서 입력 모양(연도·이름·월·항목 목록)을 먼저 검사하고, 명단·항목이 실제로 있는지와
//   30점마다 "YYYY 포인트 면제권 N" 자동 발급은 DB 함수가 한 트랜잭션 안에서 처리함
//   (여러 번 나눠 쓰면 동시에 저장할 때 면제권이 두 번 나갈 수 있어서 DB 함수에 둠)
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

// 저장 요청 → attendance_save 인자
export function saveArgs(body) {
    const month = Number(body.month);
    if (!Number.isInteger(month) || month < 1 || month > 12) throw new BadRequest('1~12월 중에서 선택해주세요.');
    const args = {
        p_year: cleanYear(body.year),
        p_name: cleanName(body.name),
        p_month: month,
        p_chongdae: cleanChongdae(body.chongdae),
    };
    for (const c of CATEGORIES) args[`p_${c}`] = cleanList(body[c], LABELS[c]);
    return args;
}

// 면제권 사용 요청 → attendance_use_exemption 인자
export function useExemptionArgs(body) {
    cleanYear(body.year);
    const ticket = typeof body.ticket === 'string' ? body.ticket.trim() : '';
    if (!ticket || ticket.length > MAX_TEXT) throw new BadRequest('사용할 면제권을 선택해주세요.');
    return { p_name: cleanName(body.name), p_ticket: ticket };
}

// PostgREST 로 club 스키마 함수 호출 (서버 전용 키)
async function callClub(fn, args, { url, key }) {
    const headers = {
        apikey: key,
        'Content-Type': 'application/json',
        'Content-Profile': 'club',
        'Accept-Profile': 'club',
    };
    // 예전 service_role 키(JWT)는 Authorization 헤더도 있어야 함. 새 sb_secret_ 키는 apikey 만으로 됨
    if (key.startsWith('eyJ')) headers.Authorization = `Bearer ${key}`;

    const response = await fetch(`${url}/rest/v1/rpc/${fn}`, { method: 'POST', headers, body: JSON.stringify(args) });
    const text = await response.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch (e) { data = null; }
    if (!response.ok) {
        // DB 함수가 raise exception 으로 낸 안내(P0001)는 그대로 보여줌
        const isUserError = data?.code === 'P0001';
        const err = new Error(isUserError ? data.message : 'DB 저장에 실패했어요. 잠시 후 다시 시도해주세요.');
        err.status = isUserError ? 400 : 502;
        err.detail = data?.message || text.slice(0, 200);
        throw err;
    }
    return data;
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
    try {
        if (body.action === 'useExemption') {
            const result = await callClub('attendance_use_exemption', useExemptionArgs(body), { url, key });
            return res.status(200).json({ ok: true, point: result.point, exemptions: result.exemptions });
        }

        const args = saveArgs(body);
        const result = await callClub('attendance_save', args, { url, key });
        return res.status(200).json({
            ok: true,
            month: result.month,
            point: result.point,
            record: result.months?.[result.month],
            exemptions: result.exemptions,
            issued: result.issued || [],
        });
    } catch (e) {
        if (e instanceof BadRequest) return res.status(400).json({ error: e.message });
        if (e.status) {
            if (e.status >= 500) console.error('[attendance]', e.detail);
            return res.status(e.status).json({ error: e.message });
        }
        console.error('[attendance]', e);
        return res.status(500).json({ error: '저장 중 문제가 생겼어요. 잠시 후 다시 시도해주세요.' });
    }
}

// api/schedules.js
// Vercel Serverless Function - 다가오는 모임 (메인 페이지 카드가 읽음)
//
// GET /api/schedules            → 오늘부터 다음 주 일요일까지 (한국 시간)
// GET /api/schedules?days=21    → 오늘부터 N일 (1~60)
// → { from, to, items: [{ date, start, end, allDay, title, labels }] }
//
// - 타임트리에서 6시간마다 동기화되는 club.schedule_calendar 를 서버 전용 키로 읽기만 함
// - 메인 페이지는 누구나 열 수 있으니 날짜·시간·제목·라벨만 내보냄 (메모·장소는 안 보냄)
//
// 환경변수: SUPABASE_SECRET_KEY (서버 전용 키), SUPABASE_URL (없으면 for_wagle 프로젝트 주소)

const DEFAULT_SUPABASE_URL = 'https://skpmxrgewpdmlvckzekh.supabase.co';
const MAX_DAYS = 60;

// 한국 날짜(YYYY-MM-DD) 계산용
function kstDate(d) {
    return new Date(d.getTime() + 9 * 3600 * 1000).toISOString().slice(0, 10);
}
function addDays(ymd, n) {
    const d = new Date(`${ymd}T00:00:00Z`);
    d.setUTCDate(d.getUTCDate() + n);
    return d.toISOString().slice(0, 10);
}
// 오늘(한국)부터 다음 주 일요일까지. 주는 월~일.
function thisAndNextWeek(now = new Date()) {
    const today = kstDate(now);
    const dow = new Date(`${today}T00:00:00Z`).getUTCDay(); // 0=일
    const toSunday = dow === 0 ? 0 : 7 - dow;
    return { from: today, to: addDays(today, toSunday + 7) };
}

export default async function handler(req, res) {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
    if (req.method === 'OPTIONS') return res.status(200).end();
    if (req.method !== 'GET') {
        res.setHeader('Allow', ['GET', 'OPTIONS']);
        return res.status(405).json({ error: `허용되지 않는 메서드: ${req.method}` });
    }

    let { from, to } = thisAndNextWeek();
    if (req.query.days !== undefined) {
        const days = Number(req.query.days);
        if (!Number.isInteger(days) || days < 1 || days > MAX_DAYS) {
            return res.status(400).json({ error: `days는 1~${MAX_DAYS} 사이로 주세요.` });
        }
        to = addDays(from, days - 1);
    }

    const key = process.env.SUPABASE_SECRET_KEY;
    const url = (process.env.SUPABASE_URL || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
    if (!key) return res.status(500).json({ error: '서버에 SUPABASE_SECRET_KEY 환경변수가 설정되지 않았어요.' });

    const headers = { apikey: key, 'Accept-Profile': 'club' };
    if (key.startsWith('eyJ')) headers.Authorization = `Bearer ${key}`; // 예전 service_role 키

    const q = new URLSearchParams({
        select: 'occurs_on,start_at,end_at,all_day,title,labels',
        and: `(occurs_on.gte.${from},occurs_on.lte.${to})`,
        order: 'start_at.asc,title.asc',
        limit: '200',
    });

    try {
        const response = await fetch(`${url}/rest/v1/schedule_calendar?${q}`, { headers });
        const rows = await response.json().catch(() => null);
        if (!response.ok || !Array.isArray(rows)) {
            console.error('[schedules]', response.status, rows?.message);
            return res.status(502).json({ error: '모임 일정을 불러오지 못했어요. 잠시 후 다시 시도해주세요.' });
        }

        const items = rows.map((r) => ({
            date: r.occurs_on,
            start: r.start_at,
            end: r.end_at,
            allDay: r.all_day,
            title: r.title,
            labels: r.labels || [],
        }));

        // 동기화가 6시간마다라 5분 캐시면 충분
        res.setHeader('Cache-Control', 'public, s-maxage=300, stale-while-revalidate=600');
        return res.status(200).json({ from, to, items });
    } catch (e) {
        console.error('[schedules]', e);
        return res.status(500).json({ error: '모임 일정을 불러오는 중 문제가 생겼어요.' });
    }
}

export { thisAndNextWeek };

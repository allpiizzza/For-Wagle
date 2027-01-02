// api/programs.js
// Vercel Serverless Function - 연도별 온라인 프로그램 일정 (notice/2027program.html 이 읽음)
//
// GET /api/programs?year=2027
// → { year, programs: [{ name, host, sessions: [[날짜, 책 제목, 작가, 쪽수, 출판사, 짧은 제목, 총대]] }] }
//   총대: 회차 총대가 있으면 그 사람, 없으면 프로그램 총대 (책마다 총대가 다른 프로그램이 있어서)
// - 와글 DB club.programs / club.program_sessions 를 서버 전용 키로 읽기만 함 (쓰기 없음)
// - 출첵 2027 온라인 프로 항목도 같은 회차에서 만들어지므로, 일정은 DB 한 곳만 고치면 됨
//
// 환경변수: SUPABASE_SECRET_KEY (서버 전용 키), SUPABASE_URL (없으면 for_wagle 프로젝트 주소)

const DEFAULT_SUPABASE_URL = 'https://skpmxrgewpdmlvckzekh.supabase.co';
const MIN_YEAR = 2027;

export default async function handler(req, res) {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
    if (req.method === 'OPTIONS') return res.status(200).end();
    if (req.method !== 'GET') {
        res.setHeader('Allow', ['GET', 'OPTIONS']);
        return res.status(405).json({ error: `허용되지 않는 메서드: ${req.method}` });
    }

    const year = Number(req.query.year || MIN_YEAR);
    if (!Number.isInteger(year) || year < MIN_YEAR || year > new Date().getFullYear() + 1) {
        return res.status(400).json({ error: `${MIN_YEAR}년부터 볼 수 있어요.` });
    }

    const key = process.env.SUPABASE_SECRET_KEY;
    const url = (process.env.SUPABASE_URL || DEFAULT_SUPABASE_URL).replace(/\/+$/, '');
    if (!key) return res.status(500).json({ error: '서버에 SUPABASE_SECRET_KEY 환경변수가 설정되지 않았어요.' });

    const headers = { apikey: key, 'Accept-Profile': 'club' };
    if (key.startsWith('eyJ')) headers.Authorization = `Bearer ${key}`; // 예전 service_role 키

    const select = 'name,host_name,sort_order,program_sessions(held_on,title,author,pages,publisher,short_title,host_name,session_id)';
    const q = new URLSearchParams({
        select,
        year: `eq.${year}`,
        order: 'sort_order.asc,name.asc',
        'program_sessions.order': 'held_on.asc,session_id.asc',
    });

    try {
        const response = await fetch(`${url}/rest/v1/programs?${q}`, { headers });
        const rows = await response.json().catch(() => null);
        if (!response.ok || !Array.isArray(rows)) {
            console.error('[programs]', response.status, rows?.message);
            return res.status(502).json({ error: '프로그램 일정을 불러오지 못했어요. 잠시 후 다시 시도해주세요.' });
        }

        const programs = rows.map((p) => ({
            name: p.name,
            host: p.host_name || '',
            sessions: (p.program_sessions || []).map((s) => {
                return [s.held_on, s.title, s.author || '', s.pages ?? null, s.publisher || '',
                    s.short_title || null, s.host_name || p.host_name || ''];
            }),
        }));

        // 공지 페이지는 자주 안 바뀌니 잠깐 캐시 (일정을 고치면 최대 5분 뒤 반영)
        res.setHeader('Cache-Control', 'public, s-maxage=300, stale-while-revalidate=600');
        return res.status(200).json({ year, programs });
    } catch (e) {
        console.error('[programs]', e);
        return res.status(500).json({ error: '프로그램 일정을 불러오는 중 문제가 생겼어요.' });
    }
}

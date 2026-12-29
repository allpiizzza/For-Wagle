// 출석체크 연도별 데이터 (chulcheck.html, chulcheckList.html 이 같이 씀)
// - 2026년 : 노션 출석체크 DB → /api/chulcheck (지금까지와 똑같이 보기·저장 가능)
// - 2027년부터 : 와글 Supabase DB (for_wagle 프로젝트 club 스키마) → 노션 때처럼 이름 골라 보기·저장
//   보기·저장 모두 /api/attendance (서버 전용 키). 포인트 계산과 저장 규칙은 그 서버 코드에 있음
//   노션 API 와 같은 모양으로 돌려줌

(function () {
    const API_CHULCHECK = '/api/chulcheck';
    const API_ATTENDANCE = '/api/attendance';
    const NOTION_YEAR = 2026;
    const FIRST_DB_YEAR = 2027;
    const YEAR_KEY = 'wagle.chulcheckYear';

    // 고를 수 있는 연도: 2026(노션) ~ 올해 (최소 2027까지)
    const thisYear = new Date().getFullYear();
    const YEARS = [];
    for (let y = NOTION_YEAR; y <= Math.max(thisYear, FIRST_DB_YEAR); y++) YEARS.push(y);

    async function postJson(url, body) {
        const response = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
        const data = await response.json();
        if (!response.ok) throw new Error(data.error || '저장 실패');
        return data;
    }
    async function getJson(url) {
        const response = await fetch(url);
        const data = await response.json();
        if (!response.ok) throw new Error(data.error || '불러오기 실패');
        return data;
    }

    function read(key) { try { return localStorage.getItem(key) || ''; } catch (e) { return ''; } }
    function write(key, value) { try { localStorage.setItem(key, value); } catch (e) {} }

    // URL ?year= → 마지막으로 고른 연도 → 올해(목록에 없으면 마지막 연도)
    function initialYear() {
        const fromUrl = parseInt(new URLSearchParams(location.search).get('year'), 10);
        if (YEARS.includes(fromUrl)) return fromUrl;
        const saved = parseInt(read(YEAR_KEY), 10);
        if (YEARS.includes(saved)) return saved;
        return YEARS.includes(thisYear) ? thisYear : YEARS[YEARS.length - 1];
    }
    function rememberYear(year) {
        write(YEAR_KEY, String(year));
        const url = new URL(location.href);
        url.searchParams.set('year', year);
        history.replaceState(null, '', url);
    }

    window.ChulData = {
        YEARS,
        NOTION_YEAR,
        initialYear,
        rememberYear,
        isDb: (year) => year >= FIRST_DB_YEAR,
        // 2026은 노션 하반기(7~12월), 2027부터는 1~12월
        monthRange: (months) => months.length ? `${months[0]}~${months[months.length - 1]}월` : '',

        // 전체 현황 { months, rows }
        async list(year) {
            if (year === NOTION_YEAR) return getJson(`${API_CHULCHECK}?list=1`);
            return getJson(`${API_ATTENDANCE}?${new URLSearchParams({ year, list: 1 })}`);
        },
        // 명단 { names }
        async names(year) {
            if (year === NOTION_YEAR) return getJson(API_CHULCHECK);
            return getJson(`${API_ATTENDANCE}?${new URLSearchParams({ year })}`);
        },
        // 한 사람 기록 { name, point, months, exemptions, readonly }
        async record(year, name) {
            if (year === NOTION_YEAR) return getJson(`${API_CHULCHECK}?${new URLSearchParams({ name })}`);
            return getJson(`${API_ATTENDANCE}?${new URLSearchParams({ year, name })}`);
        },

        // 한 달 저장 → { month, point, record, exemptions, issued }
        async save(year, body) {
            if (year === NOTION_YEAR) return postJson(API_CHULCHECK, body);
            return postJson(API_ATTENDANCE, { ...body, year });
        },
        // 면제권 사용 → { point, exemptions }
        async useExemption(year, name, ticket, from) {
            if (year === NOTION_YEAR) return postJson(API_CHULCHECK, { action: 'useExemption', name, ticket, from });
            return postJson(API_ATTENDANCE, { action: 'useExemption', year, name, ticket });
        },

        // 연도 콤보박스 <select> 채우기
        fillYearSelect(select, year) {
            select.innerHTML = YEARS.map(y => `<option value="${y}"${y === year ? ' selected' : ''}>${y}년</option>`).join('');
        },
    };
})();

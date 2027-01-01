// middleware.js
// Vercel Routing Middleware - 백룸 책 표지 찾기 (backrooms.html 이 부름)
// ⚠️ Hobby 플랜은 api/ 함수가 12개까지라 api/ 에 넣지 않고 미들웨어로 만들었다.
//    아래 config.matcher 의 주소 하나에서만 돈다 (다른 페이지·api 에는 영향 없음)
//
// GET /api/book-cover?title=상수리나무 아래&author=김수지
// → { cover: "https://search1.kakaocdn.net/..." | "", candidates: [{ cover, title, authors, publisher }] }
// - cover: 제목(과 작가)이 맞는 책의 표지. 확실하지 않으면 "" (빈 표지로 두는 게 엉뚱한 표지보다 낫다)
// - candidates: "표지 바꾸기"에서 고를 수 있는 표지들 (표지가 있는 검색 결과만)
// - 카카오 책 검색(다음 검색) API를 서버에서만 부른다. 키는 브라우저로 나가지 않는다
// - 다른 사이트에서 이 주소를 쓰지 못하게, 브라우저가 보낸 요청은 같은 사이트에서 온 것만 받는다
//
// 환경변수: KAKAO_REST_API_KEY (카카오 디벨로퍼스 > 내 애플리케이션 > 앱 키 > REST API 키)

const KAKAO_URL = 'https://dapi.kakao.com/v3/search/book';

// 띄어쓰기·기호·대소문자 차이를 없앤 비교용 글자
const squash = (s) => String(s || '').toLowerCase().replace(/[\s\p{P}\p{S}]/gu, '');

// 권수·화수·세트 같은 꼬리: "상수리나무 아래 1권", "상수리나무 아래 (외전)", "… 세트" 도 같은 작품으로 본다
const TAIL = /^(\d+|\d+(권|화|부|편|장)|세트|합본|완결|외전|특별외전|개정판|무삭제판|단행본|연재|완전판|애장판|\d+(권|화)?완결)*$/;

function titleMatch(ours, theirs) {
    const a = squash(ours);
    const b = squash(String(theirs).replace(/\[[^\]]*\]/g, ''));   // [단독], [연재] 같은 머리말 빼기
    if (!a || !b) return 0;
    if (a === b) return 3;
    const tail = b.slice(a.length);
    if (!b.startsWith(a) || !TAIL.test(tail)) return 0;
    return /^1(권|화|부|편)?(\D|$)/.test(tail) ? 2.5 : 2;   // 시리즈면 1권 표지를 먼저
}

const people = (s) => String(s || '').split(/\s*[,/·&]\s*/).map(squash).filter(Boolean);
function authorMatch(ours, theirs) {
    const a = people(ours);
    const b = (theirs || []).flatMap(people);
    if (!a.length || !b.length) return null;             // 비교할 수 없음
    return a.some((x) => b.some((y) => x === y || x.includes(y) || y.includes(x)));
}

// 카카오 미리보기 주소만 받는다 (페이지의 CSP 도 이 주소만 허용)
const safeCover = (u) => (/^https:\/\/[a-z0-9.-]+\.kakaocdn\.net\//.test(u || '') ? u : '');

export function pickCover(title, author, docs) {
    let best = null;
    for (const d of docs) {
        const cover = safeCover(d.thumbnail);
        if (!cover) continue;
        const t = titleMatch(title, d.title);
        if (!t) continue;
        const au = authorMatch(author, d.authors);
        if (au === false) continue;                        // 작가가 다르면 다른 책
        // 작가를 모르면 제목이 아주 짧을 때(예: "루시아") 남의 책일 수 있어 고르지 않는다
        if (au === null && squash(title).length <= 4) continue;
        const score = t * 2 + (au ? 3 : 0);
        if (!best || score > best.score) best = { score, cover };
    }
    return best ? best.cover : '';
}

export const config = { matcher: '/api/book-cover', runtime: 'edge' };   // edge 로 둬야 함수 개수에 안 들어간다

const json = (body, status, headers = {}) => new Response(JSON.stringify(body), {
    status, headers: { 'Content-Type': 'application/json; charset=utf-8', ...headers },
});

export default async function middleware(request) {
    if (request.method !== 'GET') return json({ error: `허용되지 않는 메서드: ${request.method}` }, 405, { Allow: 'GET' });
    const site = request.headers.get('sec-fetch-site');
    if (site && site !== 'same-origin') return json({ error: '이 사이트에서만 쓸 수 있어요.' }, 403);

    const params = new URL(request.url).searchParams;
    const title = String(params.get('title') || '').trim().slice(0, 200);
    const author = String(params.get('author') || '').trim().slice(0, 100);
    if (!title) return json({ error: '책 제목이 필요해요.' }, 400);

    const key = process.env.KAKAO_REST_API_KEY;
    if (!key) return json({ error: '서버에 KAKAO_REST_API_KEY 환경변수가 설정되지 않았어요.' }, 503);

    // 괄호 속 부제("(숨신록 외전)")는 검색을 흐리므로 빼고 찾는다
    const query = title.replace(/\s*[([][^)\]]*[)\]]\s*/g, ' ').trim() || title;
    const q = new URLSearchParams({ query, target: 'title', size: '20' });
    const fail = () => json({ error: '표지를 찾지 못했어요. 잠시 후 다시 시도해주세요.' }, 502);
    try {
        const response = await fetch(`${KAKAO_URL}?${q}`, { headers: { Authorization: `KakaoAK ${key}` } });
        const body = await response.json().catch(() => null);
        if (!response.ok || !Array.isArray(body?.documents)) {
            console.error('[book-cover]', response.status, body?.message || body?.errorType);
            return fail();
        }
        const docs = body.documents;
        const seen = new Set();
        const candidates = docs
            .map((d) => ({ cover: safeCover(d.thumbnail), title: d.title, authors: d.authors || [], publisher: d.publisher || '' }))
            .filter((c) => c.cover && !seen.has(c.cover) && seen.add(c.cover))
            .slice(0, 12);
        // 같은 책을 다시 열 때를 위해 브라우저에 한 시간만 둔다 (카카오 정책: 오래 쌓아두지 않기)
        return json({ cover: pickCover(title, author, docs), candidates }, 200, { 'Cache-Control': 'private, max-age=3600' });
    } catch (err) {
        console.error('[book-cover]', err);
        return fail();
    }
}

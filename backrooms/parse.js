// AI 답변(글) → 책 목록. 코드 블록 표시, 앞뒤 설명, 둥근 따옴표, 끝 쉼표가 섞여 있어도 읽는다.
const BOOK_KEYS = {
    title: ['제목', '책제목', '도서명', '책이름', 'title', 'name'],
    author: ['작가', '저자', '지은이', '글쓴이', 'author', 'authors', 'writer'],
    category: ['분류', '1차분류', '종류', '카테고리', 'category', 'type'],
    genre: ['장르', '2차분류', 'genre'],
    hold: ['소장', '소장여부', '소장구분', '소장수량', '보유', '보유수량', 'holding', 'owned'],
    total: ['총수량', '전체수량', '총권수', '총화수', 'total']
};
const BOOK_MAX = { title: 200, author: 100, category: 30, genre: 30, hold: 60, total: 60 };

// 1차 분류는 이 중에서만 고른다
const KINDS = ['웹소설', '웹툰', '만화', '일반도서', '기타'];
function toKind(text) {
    const t = text.replace(/\s/g, '');
    return KINDS.includes(t) ? t : { '만화책': '만화', '도서': '일반도서', '일반': '일반도서' }[t] ?? '';
}

// 가진 수량. "50권" "120화" "1~50권"처럼 적거나 숫자만 적는다.
// 숫자만 있으면 분류로 단위를 정한다: 웹소설·웹툰은 화, 나머지는 권
function toAmount(text, category) {
    const m = [...text.replace(/[,\s]/g, '').matchAll(/(\d+)(권|화)?/g)].pop();
    if (!m || +m[1] < 1 || +m[1] > 99999) return null;
    return { owned_count: +m[1], owned_unit: m[2] || (['웹소설', '웹툰'].includes(category) ? '화' : '권') };
}

// AI 답변의 소장·총수량 칸. "전체" → 전체 소장, "총 100권 중 50권" → 일부 소장 50권
// 총수량(플랫폼에 나온 만큼, 체험판 제외)을 알면 AI의 판단 대신 숫자를 비교한다: 다 가졌으면 전체 소장
function toHolding(text, category, totalText = '') {
    const none = { owned_count: null, owned_unit: '권' };
    if (/^(전체|전권|완결)/.test(text)) return { holding: '전체', ...none };
    const amount = toAmount(text, category);
    if (amount) {
        const total = toAmount(totalText, category);
        const same = total?.owned_unit === amount.owned_unit;      // 권과 화는 서로 비교할 수 없다
        const note = `가진 것 ${amount.owned_count}${amount.owned_unit}, ` + (total ? `플랫폼 총 ${total.owned_count}${total.owned_unit}` : '총 수량은 못 찾음');
        return same && amount.owned_count >= total.owned_count ? { holding: '전체', ...none, note } : { holding: '일부', ...amount, note };
    }
    return { holding: text.startsWith('일부') ? '일부' : '', ...none };
}

function parseBooks(text) {
    if (!text.trim()) throw new Error('AI의 답변을 붙여 넣어 주세요.');
    const start = text.search(/[[{]/);
    const end = Math.max(text.lastIndexOf(']'), text.lastIndexOf('}'));
    if (start < 0 || end < start) throw new Error('책 목록을 찾지 못했습니다. AI의 답변을 처음부터 끝까지 복사했는지 확인해 주세요.');
    const raw = text.slice(start, end + 1)
        .replace(/\]\s*(?:```[^[\]{}]*)?\[(?=\s*\{)/g, ',');         // 여러 답변으로 나눠 준 목록을 이어 붙인 경우

    const noTrailing = s => s.replace(/,(\s*[\]}])/g, '$1');
    let data;
    for (const attempt of [raw, noTrailing(raw), noTrailing(raw.replace(/[“”„]/g, '"'))]) {
        try { data = JSON.parse(attempt); break; } catch { /* 다음 방법 */ }
    }
    if (!data) throw new Error('목록이 중간에 끊겼거나 형식이 다릅니다. AI에게 "JSON만 처음부터 다시 줘"라고 요청해 보세요.');

    // {"books": [...]} 처럼 한 번 감싼 형태
    if (!Array.isArray(data)) data = Object.values(data).find(Array.isArray) ?? [data];

    const pick = (item, field) => {
        for (const [k, v] of Object.entries(item)) {
            if (BOOK_KEYS[field].includes(k.replace(/[\s_]/g, '').toLowerCase()) && v != null) {
                return (Array.isArray(v) ? v.join(', ') : String(v)).trim().slice(0, BOOK_MAX[field]);
            }
        }
        return '';
    };
    const all = data.filter(x => x && typeof x === 'object')
        .map(x => {
            const category = toKind(pick(x, 'category'));
            return { title: pick(x, 'title'), author: pick(x, 'author'), category, genre: pick(x, 'genre'), ...toHolding(pick(x, 'hold'), category, pick(x, 'total')) };
        });
    const books = all.filter(b => b.title);
    if (!books.length) throw new Error('제목이 있는 책을 찾지 못했습니다. 위의 요청문으로 다시 받아 주세요.');
    if (books.length > 1000) throw new Error('한 번에 1000작품까지 추가할 수 있습니다. 나눠서 붙여 넣어 주세요.');
    return { books, dropped: data.length - books.length };
}

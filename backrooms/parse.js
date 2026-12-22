// AI 답변(글) → 책 목록. 코드 블록 표시, 앞뒤 설명, 둥근 따옴표, 끝 쉼표가 섞여 있어도 읽는다.
const BOOK_KEYS = {
    title: ['제목', '책제목', '도서명', '책이름', 'title', 'name'],
    author: ['작가', '저자', '지은이', '글쓴이', 'author', 'authors', 'writer'],
    category: ['분류', '카테고리', '장르', 'category', 'genre']
};
const BOOK_MAX = { title: 200, author: 100, category: 30 };

function parseBooks(text) {
    if (!text.trim()) throw new Error('AI의 답변을 붙여 넣어 주세요.');
    const start = text.search(/[[{]/);
    const end = Math.max(text.lastIndexOf(']'), text.lastIndexOf('}'));
    if (start < 0 || end < start) throw new Error('책 목록을 찾지 못했습니다. AI의 답변을 처음부터 끝까지 복사했는지 확인해 주세요.');
    const raw = text.slice(start, end + 1);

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
        .map(x => ({ title: pick(x, 'title'), author: pick(x, 'author'), category: pick(x, 'category') }));
    const books = all.filter(b => b.title);
    if (!books.length) throw new Error('제목이 있는 책을 찾지 못했습니다. 위의 요청문으로 다시 받아 주세요.');
    if (books.length > 1000) throw new Error('한 번에 1000권까지 추가할 수 있습니다. 나눠서 붙여 넣어 주세요.');
    return { books, dropped: data.length - books.length };
}

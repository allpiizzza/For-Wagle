// 프로필 사진 대신 쓰는 그림. 이름으로 정해지므로 같은 사람은 언제 어디서 봐도 같은 그림이다.
const avatars = (() => {
    const SHAPES = [
        // 꽃
        '<g><circle cx="50" cy="24" r="17"/><circle cx="50" cy="76" r="17"/><circle cx="24" cy="50" r="17"/><circle cx="76" cy="50" r="17"/><circle cx="32" cy="32" r="17"/><circle cx="68" cy="32" r="17"/><circle cx="32" cy="68" r="17"/><circle cx="68" cy="68" r="17"/><circle cx="50" cy="50" r="28"/></g>',
        // 하트
        '<path d="M50 88C24 68 10 54 10 35c0-14 10-23 22-23 8 0 15 5 18 12 3-7 10-12 18-12 12 0 22 9 22 23 0 19-14 33-40 53z"/>',
        // 별
        '<path d="M50 12l11 24 26 3-19 18 5 26-23-13-23 13 5-26-19-18 26-3z" stroke-width="12" stroke-linejoin="round"/>',
        // 고양이
        '<path d="M18 16l20 12h24l20-12v42c0 17-14 28-32 28S18 75 18 58z" stroke-width="6" stroke-linejoin="round"/>',
        // 곰
        '<g><circle cx="25" cy="27" r="14"/><circle cx="75" cy="27" r="14"/><circle cx="50" cy="53" r="35"/></g>',
        // 토끼
        '<g><rect x="27" y="4" width="17" height="46" rx="8.5"/><rect x="56" y="4" width="17" height="46" rx="8.5"/><ellipse cx="50" cy="60" rx="33" ry="29"/></g>',
        // 구름
        '<g><circle cx="28" cy="58" r="19"/><circle cx="72" cy="58" r="19"/><circle cx="50" cy="42" r="25"/><rect x="26" y="50" width="48" height="27" rx="13"/></g>',
        // 유령
        '<path d="M18 50c0-20 14-34 32-34s32 14 32 34v36l-11-9-10 9-11-9-11 9-10-9-11 9z" stroke-width="4" stroke-linejoin="round"/>'
    ];
    // 바탕, 몸, 얼굴
    const COLORS = [
        ['#f8bcd3', '#c63d2b', '#fffaf0'], ['#b5cdec', '#fffaf0', '#2b1a16'], ['#fad77c', '#c63d2b', '#fffaf0'],
        ['#b9c26a', '#fad77c', '#2b1a16'], ['#c63d2b', '#f8bcd3', '#2b1a16'], ['#fad77c', '#fffaf0', '#2b1a16'], ['#b5cdec', '#f8bcd3', '#2b1a16']
    ];
    const FACES = [
        '<path d="M43 60q7 7 14 0"/>',                                            // 미소
        '<path d="M42 58h16q-1 10-8 10t-8-10z" fill="FACE"/>',                    // 활짝
        '<path d="M43 59q3.5 5 7 0q3.5 5 7 0"/>',                                 // 고양이 입
        '<circle cx="50" cy="62" r="3"/>'                                         // 오
    ];
    const LOOKS = SHAPES.length * COLORS.length;      // 입 모양만 다르면 같은 그림으로 친다
    const TOTAL = SHAPES.length * COLORS.length * FACES.length;

    function pick(name) {
        let h = 2166136261;
        for (const c of name) h = Math.imul(h ^ c.codePointAt(0), 16777619);
        h = Math.imul(h ^ (h >>> 15), 2246822507);
        return ((h ^ (h >>> 13)) >>> 0) % TOTAL;
    }

    function svg(n) {
        const [bg, body, face] = COLORS[n % COLORS.length];
        const shape = SHAPES[Math.floor(n / COLORS.length) % SHAPES.length];
        const mouth = FACES[Math.floor(n / COLORS.length / SHAPES.length)].replace('FACE', face);
        return `<svg class="avatar" viewBox="0 0 100 100" aria-hidden="true"><circle cx="50" cy="50" r="50" fill="${bg}"/>
            <g transform="translate(13 13) scale(.74)"><g fill="${body}" stroke="${body}" stroke-width="0">${shape}</g>
            <g fill="none" stroke="${face}" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"><path d="M38 49v1M62 49v1" stroke-width="9"/>${mouth}</g></g></svg>`;
    }

    // 이름 목록 → 이름별 그림. 우연히 겹치면 뒤에 온 사람이 다음 그림을 쓴다
    return names => {
        const used = new Set(), result = new Map();
        for (const name of names) {
            if (result.has(name)) continue;
            let n = pick(name);
            while (used.has(n % LOOKS) && used.size < LOOKS) n = (n + 1) % TOTAL;
            used.add(n % LOOKS);
            result.set(name, svg(n));
        }
        return result;
    };
})();

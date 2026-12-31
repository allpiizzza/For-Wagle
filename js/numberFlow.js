// 숫자가 바뀔 때 자릿수가 굴러가듯 바뀌게 해주는 공통 코드 (NumberFlow, /js/vendor/number-flow.mjs)
// 쓰는 법: 숫자를 <span data-flow="키">12</span> 로 그리고, 화면을 다시 그린 뒤 NumberRoll.apply(감싼요소)
//  - 같은 키는 이전 값에서 새 값으로 굴러감 (예: 달 탭을 바꾸면 그 사람 점수가 3 → 5)
//  - 처음 보는 키는 그냥 보여줌 (첫 화면이 한꺼번에 움직이면 정신없어서)
//  - 라이브러리를 못 불러오면 span 글자 그대로 보임. 움직임 줄이기 설정이면 라이브러리가 알아서 안 움직임
(function () {
    const last = new Map(); // 키 → 마지막으로 보여준 값
    let ready = null;

    function load() {
        if (!ready) {
            ready = import('/js/vendor/number-flow.mjs')
                .then(() => customElements.whenDefined('number-flow'))
                .catch(() => false);
        }
        return ready;
    }

    function apply(root) {
        const items = [...(root || document).querySelectorAll('span[data-flow]')].map(el => {
            const key = el.dataset.flow;
            const to = Number(el.textContent.replace(/,/g, ''));
            const from = last.get(key);
            last.set(key, to);
            return { el, to, from };
        }).filter(it => Number.isFinite(it.to));
        if (!items.length) return;

        load().then(ok => {
            if (ok === false) return;
            items.forEach(({ el, to, from }) => {
                if (!el.isConnected) return; // 그새 화면을 또 다시 그렸음
                const nf = document.createElement('number-flow');
                nf.locales = 'ko-KR';
                nf.className = el.className;
                nf.update(Number.isFinite(from) ? from : to); // 붙이기 전엔 안 움직이고 바로 그려짐
                el.replaceWith(nf);
                if (Number.isFinite(from) && from !== to) requestAnimationFrame(() => nf.update(to));
            });
        });
    }

    window.NumberRoll = { apply, preload: load };
})();

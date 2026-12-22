// 고르는 칸(select, list 가 달린 input)의 펼침 목록을 직접 그린다.
// 값은 원래 칸이 그대로 갖고 있으므로 다른 코드는 평소처럼 value 와 change 만 쓰면 된다.
const picker = (() => {
    const menu = document.createElement('div');
    menu.className = 'menu';
    menu.id = 'pickerMenu';
    menu.tabIndex = -1;
    menu.setAttribute('role', 'listbox');
    let box = null, field = null, items = [], at = -1, typed = '', typedAt = 0;
    const squash = s => s.toLowerCase().replace(/\s/g, '');
    const isInput = () => field.tagName === 'INPUT';

    // 새로 그린 칸에도 부를 수 있다. 이미 감싼 칸은 건너뛴다
    function enhance(root = document) {
        root.querySelectorAll('select, input[list]').forEach(el => {
            const wrap = document.createElement('span');
            wrap.className = 'pick';
            if (el.tagName === 'SELECT') {
                if (el.parentElement.classList.contains('pick')) return;
            } else {
                el.dataset.list = el.getAttribute('list');
                el.removeAttribute('list');          // 브라우저 기본 추천 목록 끄기
                el.autocomplete = 'off';
                el.setAttribute('role', 'combobox');
                el.setAttribute('aria-autocomplete', 'list');
                el.setAttribute('aria-expanded', 'false');
            }
            el.replaceWith(wrap);
            wrap.append(el);
        });
    }

    function readItems(all) {
        const source = isInput() ? document.getElementById(field.dataset.list) : field;
        const list = [...source.querySelectorAll('option')].map((o, index) =>
            ({ index, text: isInput() ? o.value : o.text, color: o.dataset.color, selected: isInput() ? o.value === field.value : o.selected }));
        const q = isInput() && !all ? squash(field.value) : '';
        return q ? list.filter(i => squash(i.text).includes(q)) : list;
    }

    function open(wrap, all = true) {
        if (box && box !== wrap) close();
        box = wrap;
        field = wrap.firstElementChild;
        items = readItems(all);
        if (!items.length) return close();
        menu.replaceChildren(...items.map((item, i) => {
            const row = document.createElement('div');
            row.id = 'pickerItem' + i;
            row.setAttribute('role', 'option');
            row.setAttribute('aria-selected', item.selected);
            if (item.color) {
                const dot = document.createElement('i');
                dot.style.background = item.color;
                row.append(dot);
            }
            row.append(item.text);
            return row;
        }));
        const name = field.getAttribute('aria-label') || field.labels?.[0]?.textContent;
        menu.setAttribute('aria-label', name || '목록');
        if (!menu.isConnected || !wrap.classList.contains('open')) {
            (wrap.closest('dialog') || document.body).append(menu);   // 팝업 안의 칸이면 팝업 안에 띄워야 눌린다
            if (menu.showPopover) { menu.popover = 'manual'; menu.showPopover(); }
            wrap.classList.add('open');
        }
        place();
        at = -1;
        mark(isInput() ? -1 : Math.max(0, items.findIndex(i => i.selected)));
        if (isInput()) {
            field.setAttribute('aria-expanded', 'true');
            field.setAttribute('aria-controls', menu.id);
        } else menu.focus({ preventScroll: true });
    }

    function close(refocus = false) {
        if (!box) return;
        const was = field;
        box.classList.remove('open');
        if (isInput()) {
            field.setAttribute('aria-expanded', 'false');
            field.removeAttribute('aria-activedescendant');
        }
        box = field = null;
        if (refocus) was.focus({ preventScroll: true });
        menu.remove();
    }

    function place() {
        const r = box.getBoundingClientRect();
        const view = window.visualViewport;
        const top = view?.offsetTop ?? 0, bottom = top + (view?.height ?? innerHeight), wide = document.documentElement.clientWidth;
        if (r.bottom < top || r.top > bottom) return close();
        const below = bottom - r.bottom - 14, above = r.top - top - 14;
        const up = below < 220 && above > below;
        menu.style.minWidth = Math.max(r.width, 168) + 'px';
        menu.style.maxHeight = Math.min(340, up ? above : below) + 'px';
        menu.style.left = Math.max(8, Math.min(r.left, wide - menu.offsetWidth - 8)) + 'px';
        menu.style.top = (up ? r.top - menu.offsetHeight - 6 : r.bottom + 6) + 'px';
    }

    function mark(i) {
        menu.children[at]?.classList.remove('at');
        at = i;
        const row = menu.children[i];
        const owner = isInput() ? field : menu;
        if (!row) return owner.removeAttribute('aria-activedescendant');
        row.classList.add('at');
        owner.setAttribute('aria-activedescendant', row.id);
        if (row.offsetTop < menu.scrollTop + 6) menu.scrollTop = row.offsetTop - 6;
        else if (row.offsetTop + row.offsetHeight > menu.scrollTop + menu.clientHeight - 6) menu.scrollTop = row.offsetTop + row.offsetHeight - menu.clientHeight + 6;
    }

    function choose(i) {
        const el = field, item = items[i];
        if (!item) return;
        const changed = isInput() ? el.value !== item.text : el.selectedIndex !== item.index;
        if (isInput()) el.value = item.text; else el.selectedIndex = item.index;
        close(true);
        if (changed) el.dispatchEvent(new Event('change', { bubbles: true }));
    }

    // 목록이 열려 있을 때의 키. 처리했으면 true
    function key(e) {
        const last = items.length - 1;
        if (e.key === 'ArrowDown') mark(at >= last ? 0 : at + 1);
        else if (e.key === 'ArrowUp') mark(at <= 0 ? last : at - 1);
        else if (e.key === 'Escape') close(true);
        else if (e.key === 'Enter' && at >= 0) choose(at);
        else if (e.key === 'Tab') { close(!isInput()); return false; }
        else if (isInput()) return false;
        else if (e.key === 'Home') mark(0);
        else if (e.key === 'End') mark(last);
        else if (e.key === ' ') choose(at);
        else if (e.key.length === 1 && !e.ctrlKey && !e.metaKey) {      // 글자를 치면 그 글자로 시작하는 항목으로
            typed = (Date.now() - typedAt < 700 ? typed : '') + e.key;
            typedAt = Date.now();
            const hit = items.findIndex(i => squash(i.text).startsWith(squash(typed)));
            if (hit >= 0) mark(hit);
        } else return false;
        return true;
    }

    document.addEventListener('click', e => {
        const wrap = e.target.closest?.('.pick');
        if (!wrap) return;
        if (wrap === box && !(isInput() && !menu.isConnected)) return wrap.firstElementChild.tagName === 'SELECT' ? close(true) : undefined;
        open(wrap);
    });
    document.addEventListener('pointerdown', e => {
        if (box && !box.contains(e.target) && !menu.contains(e.target)) close();
    });
    document.addEventListener('keydown', e => {
        if (e.isComposing) return;                                       // 한글 조합 중
        if (box) { if (key(e)) { e.preventDefault(); e.stopPropagation(); } return; }
        const wrap = e.target.closest?.('.pick');
        if (!wrap) return;
        const opens = e.target.tagName === 'SELECT' ? ['ArrowDown', 'ArrowUp', 'Enter', ' '] : ['ArrowDown'];
        if (opens.includes(e.key)) { e.preventDefault(); open(wrap); }
    }, true);
    document.addEventListener('input', e => {
        if (e.isTrusted && e.target.dataset?.list) open(e.target.parentElement, false);
    });
    document.addEventListener('focusout', e => {
        if (box && isInput() && e.target === field) close();
    });
    menu.addEventListener('pointerdown', e => { if (isInput()) e.preventDefault(); });
    menu.addEventListener('mousedown', e => e.preventDefault());         // 입력 칸의 커서를 뺏지 않게
    menu.addEventListener('pointermove', e => {
        const row = e.target.closest('[role=option]');
        if (row && e.pointerType === 'mouse' && !row.classList.contains('at')) mark([...menu.children].indexOf(row));
    });
    menu.addEventListener('click', e => {
        const row = e.target.closest('[role=option]');
        if (row) choose([...menu.children].indexOf(row));
    });
    addEventListener('scroll', e => { if (box && !menu.contains(e.target)) place(); }, true);
    addEventListener('resize', () => box && place());
    window.visualViewport?.addEventListener('resize', () => box && place());
    document.addEventListener('close', () => close(), true);             // 팝업이 닫히면 목록도 닫기

    enhance();
    return { enhance };
})();

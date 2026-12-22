// backrooms 공용: DB 함수 호출 + 입장 세션
// 테이블·함수 정의: backrooms/db/backrooms.sql
const SUPABASE_URL = 'https://dutjivcufmeofejiwfqo.supabase.co';
const SUPABASE_KEY = 'sb_publishable_ufafxd5d6grVb1GSmtXzFQ_5zmPrzwx';

const $ = id => document.getElementById(id);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);

const session = {
    get token() { return sessionStorage.getItem('backrooms_token'); },
    set token(v) { v ? sessionStorage.setItem('backrooms_token', v) : sessionStorage.removeItem('backrooms_token'); }
};

// 이름·마지막 선택처럼 편의용 값만 저장 (저장이 막힌 브라우저에서도 동작)
const remember = {
    get(k) { try { return localStorage.getItem('backrooms_' + k) || ''; } catch { return ''; } },
    set(k, v) { try { localStorage.setItem('backrooms_' + k, v); } catch { /* 무시 */ } }
};

async function rpc(name, args) {
    let res;
    try {
        res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
            method: 'POST',
            headers: { apikey: SUPABASE_KEY, 'Content-Type': 'application/json', 'Content-Profile': 'brooms' },
            body: JSON.stringify(args)
        });
    } catch {
        throw new Error('인터넷 연결을 확인하고 다시 시도해 주세요.');
    }
    const text = await res.text();
    if (res.ok) return text ? JSON.parse(text) : null;

    let body = {};
    try { body = JSON.parse(text); } catch { /* 본문 없음 */ }
    console.error(name, res.status, body);
    if (body.message === 'SESSION_EXPIRED') {
        session.token = null;
        onSessionExpired();
        throw new Error('입장 시간이 끝났습니다. 비밀번호를 다시 입력해 주세요.');
    }
    if (body.code === '23505') throw new Error('이미 등록되어 있습니다.');
    if (body.code === '23503') throw new Error('이미 삭제된 항목입니다. 새로고침해 주세요.');
    if (/^PT/.test(body.code)) throw new Error(body.message);
    throw new Error('처리하지 못했습니다. 잠시 후 다시 시도해 주세요.');
}
const api = (name, args = {}) => rpc(name, { p_token: session.token, ...args });

// 페이지마다 바꿔 쓴다: 세션이 끊겼을 때 할 일
let onSessionExpired = () => {};

function say(el, text, ok = false) {
    el.textContent = text;
    el.classList.toggle('ok', ok);
}

// 처리 중 버튼 잠금 + 오류 표시
async function run(button, messageEl, job) {
    button.disabled = true;
    say(messageEl, '');
    try { await job(); }
    catch (err) { say(messageEl, err.message); }
    finally { button.disabled = false; }
}

async function copyText(text) {
    try { await navigator.clipboard.writeText(text); return true; }
    catch { return false; }
}

document.addEventListener('click', e => {
    const btn = e.target.closest('[data-close]');
    if (btn) btn.closest('dialog').close();
});

// 확인 팝업. 확인하면 true, 취소·ESC·바깥 누르기는 false
function ask({ title, text = '', yes, no = '취소' }) {
    const box = document.createElement('dialog');
    box.className = 'ask';
    box.setAttribute('role', 'alertdialog');
    box.setAttribute('aria-labelledby', 'askTitle');
    box.setAttribute('aria-describedby', 'askText');
    box.innerHTML = `<h2 id="askTitle">${esc(title)}</h2><p id="askText">${esc(text)}</p>
        <div class="actions"><button type="button" class="btn" data-no>${esc(no)}</button><button type="button" class="btn primary" data-yes>${esc(yes)}</button></div>`;
    document.body.append(box);
    box.showModal();                                  // 첫 버튼인 취소에 초점이 간다
    return new Promise(done => {
        box.addEventListener('click', e => {
            if (e.target.closest('[data-yes]')) box.close('yes');
            else if (e.target === box || e.target.closest('[data-no]')) box.close();
        });
        box.addEventListener('close', () => { done(box.returnValue === 'yes'); box.remove(); });
    });
}

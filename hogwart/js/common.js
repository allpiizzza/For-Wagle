/* =====================================================================
   hogwart 공통 UI
   - 로비 → 하위 페이지: PC(768px↑)는 팝업(iframe), 모바일은 전체화면 이동
   - 팝업 안에서 열린 페이지(?embed=1)는 '로비로 돌아가기' 숨김
   - 모달 / 토스트 / 시간 포맷 헬퍼
   ===================================================================== */
(function () {
  const params = new URLSearchParams(location.search);
  const embed = params.has('embed');
  if (embed) document.documentElement.classList.add('hw-embed');

  const POPUP_MIN_WIDTH = 768;
  const isDesktop = () => window.matchMedia(`(min-width: ${POPUP_MIN_WIDTH}px)`).matches;

  /* ---------- 로비용: 페이지 열기 ---------- */
  function openPage(url, onClose) {
    if (!isDesktop()) { location.href = url; return; }
    let dlg = document.getElementById('hw-page-popup');
    if (!dlg) {
      dlg = document.createElement('dialog');
      dlg.id = 'hw-page-popup';
      dlg.className = 'hw-page-popup';
      dlg.innerHTML = '<button class="hw-popup-close" aria-label="닫기">✕</button><iframe title="페이지"></iframe>';
      document.body.appendChild(dlg);
      dlg.querySelector('.hw-popup-close').onclick = () => dlg.close();
      dlg.addEventListener('click', e => { if (e.target === dlg) dlg.close(); });  // 바깥 클릭 닫기
    }
    dlg.onclose = () => { dlg.querySelector('iframe').src = 'about:blank'; onClose && onClose(); };
    dlg.querySelector('iframe').src = url + (url.includes('?') ? '&' : '?') + 'embed=1';
    dlg.showModal();
  }

  /* ---------- 모달 ---------- */
  function openModal(id) { const m = document.getElementById(id); m.classList.add('open'); document.body.classList.add('hw-noscroll'); }
  function closeModal(id) { const m = document.getElementById(id); m.classList.remove('open'); if (!document.querySelector('.hw-modal.open')) document.body.classList.remove('hw-noscroll'); }
  document.addEventListener('click', e => {
    const c = e.target.closest('[data-close]');
    if (c) closeModal(c.dataset.close);
    if (e.target.classList && e.target.classList.contains('hw-modal')) closeModal(e.target.id);
  });
  document.addEventListener('keydown', e => { if (e.key === 'Escape') document.querySelectorAll('.hw-modal.open').forEach(m => closeModal(m.id)); });

  /* ---------- 토스트 ---------- */
  function toast(msg, type = '') {
    let box = document.getElementById('hw-toasts');
    if (!box) { box = document.createElement('div'); box.id = 'hw-toasts'; document.body.appendChild(box); }
    const t = document.createElement('div');
    t.className = 'hw-toast ' + type; t.textContent = msg; box.appendChild(t);
    setTimeout(() => t.classList.add('out'), 2400); setTimeout(() => t.remove(), 2900);
  }

  /* ---------- 포맷 ---------- */
  const pad = n => String(n).padStart(2, '0');
  function fmtTime(iso) { const d = new Date(iso); return `${d.getMonth() + 1}/${d.getDate()} ${pad(d.getHours())}:${pad(d.getMinutes())}`; }
  function fmtAgo(iso) {
    const s = (Date.now() - new Date(iso)) / 1000;
    if (s < 60) return '방금'; if (s < 3600) return Math.floor(s / 60) + '분 전';
    if (s < 86400) return Math.floor(s / 3600) + '시간 전'; return Math.floor(s / 86400) + '일 전';
  }
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const signed = n => (n > 0 ? '+' : '') + n;

  /* ---------- 머리 사진: data-img-src 파일이 있으면 배경으로, 없으면 그라데이션 그대로 ---------- */
  function loadHeroImages() {
    document.querySelectorAll('[data-img-src]').forEach(el => {
      const im = new Image();
      im.onload = () => { el.style.backgroundImage = `url('${el.dataset.imgSrc}')`; el.setAttribute('data-img', ''); };
      im.src = el.dataset.imgSrc;
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', loadHeroImages); else loadHeroImages();

  /* ---------- 버튼 실행: 누르는 동안 잠그고, 에러는 토스트로 ---------- */
  async function run(btn, fn, okMsg) {
    if (btn && btn.disabled) return;
    const label = btn && btn.innerHTML;
    if (btn) { btn.disabled = true; btn.classList.add('is-busy'); }
    try { const r = await fn(); if (okMsg) toast(typeof okMsg === 'function' ? okMsg(r) : okMsg, 'ok'); return r; }
    catch (e) { toast(e.message || String(e), 'err'); throw e; }
    finally { if (btn) { btn.disabled = false; btn.classList.remove('is-busy'); btn.innerHTML = label; } }
  }

  window.HW = { embed, isDesktop, openPage, openModal, closeModal, toast, fmtTime, fmtAgo, esc, signed, run };
})();

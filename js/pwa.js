// For Wagle 홈 화면 앱(PWA) 공통 스크립트.
// 1) 서비스 워커 등록  2) 앱으로 열었을 때 하위 페이지에 '홈' 버튼  3) 메인 페이지에 설치 안내 카드
(function () {
  'use strict';

  var isStandalone =
    (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) ||
    window.navigator.standalone === true;
  var ua = navigator.userAgent || '';
  var isIOS = /iPhone|iPad|iPod/.test(ua) || (ua.indexOf('Macintosh') > -1 && 'ontouchend' in document);
  var isKakao = /KAKAOTALK/i.test(ua);
  var isInApp = isKakao || /NAVER\(inapp|Instagram|FBAN|FBAV|Line\//i.test(ua);
  var HINT_KEY = 'wagle_pwa_hint_closed';

  if (isStandalone) document.documentElement.classList.add('is-app');

  // 1) 서비스 워커
  if ('serviceWorker' in navigator) {
    window.addEventListener('load', function () {
      navigator.serviceWorker.register('/sw.js').catch(function () {});
    });
  }

  function css(text) {
    var s = document.createElement('style');
    s.textContent = text;
    document.head.appendChild(s);
  }

  function onReady(fn) {
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', fn);
    else fn();
  }

  // 2) 앱으로 열었을 때: 주소창이 없으니 하위 페이지에서 메인으로 돌아갈 버튼
  function addHomeButton() {
    if (!isStandalone || window.top !== window) return; // iframe(호그와트 embed) 안에서는 안 띄움
    if (location.pathname === '/' || location.pathname === '/index.html') return;
    // 이미 메인으로 가는 링크(← 메인으로, 홈으로 등)가 있는 페이지는 그대로 둠
    var links = document.querySelectorAll('a[href]');
    for (var i = 0; i < links.length; i++) {
      var u = new URL(links[i].href, location.href);
      if (u.origin === location.origin && (u.pathname === '/' || u.pathname === '/index.html')) return;
    }
    css(
      '.wagle-home-btn{position:fixed;left:calc(12px + env(safe-area-inset-left));bottom:calc(14px + env(safe-area-inset-bottom));' +
      'z-index:2147483000;width:44px;height:44px;border-radius:50%;display:flex;align-items:center;justify-content:center;' +
      'background:rgba(255,255,255,.92);box-shadow:0 4px 14px rgba(15,23,42,.22);font-size:20px;text-decoration:none;' +
      '-webkit-tap-highlight-color:transparent;border:1px solid rgba(15,23,42,.08)}' +
      '.wagle-home-btn:active{transform:scale(.94)}'
    );
    var a = document.createElement('a');
    a.className = 'wagle-home-btn';
    a.href = '/';
    a.setAttribute('aria-label', '와글와글 메인으로');
    a.textContent = '🏠';
    document.body.appendChild(a);
    // 호그와트처럼 화면 아래에 고정 버튼(.mobile-cta)이 있으면 그 위로 올림
    function lift() {
      var cta = document.querySelector('.mobile-cta');
      var h = cta && cta.getBoundingClientRect().height;
      a.style.bottom = h ? Math.round(h + 12) + 'px' : '';
    }
    lift();
    window.addEventListener('resize', lift);
  }

  // 3) 메인 페이지 설치 안내
  var deferredPrompt = null;
  window.addEventListener('beforeinstallprompt', function (e) {
    e.preventDefault();
    deferredPrompt = e;
    renderHint();
  });
  window.addEventListener('appinstalled', function () {
    deferredPrompt = null;
    var box = document.getElementById('wagle-install');
    if (box) box.remove();
  });

  function hintClosed() {
    try { return localStorage.getItem(HINT_KEY) === '1'; } catch (e) { return false; }
  }

  function renderHint() {
    if (isStandalone || hintClosed()) return;
    var anchor = document.querySelector('[data-pwa-install]');
    if (!anchor) return;

    var body, action = '';
    if (isKakao) {
      body = '카카오톡 안에서는 설치가 안 돼요. 다른 브라우저로 연 뒤 설치해 주세요.';
      action = '<button type="button" data-act="external">브라우저로 열기</button>';
    } else if (isInApp) {
      body = '앱 안의 브라우저에서는 설치가 안 돼요. 오른쪽 위 메뉴에서 <b>다른 브라우저로 열기</b>를 눌러 주세요.';
    } else if (isIOS) {
      body = 'Safari 아래쪽 <b>공유 버튼</b>(네모에 화살표)을 누르고 <b>홈 화면에 추가</b>를 고르면 앱처럼 쓸 수 있어요.';
    } else if (deferredPrompt) {
      body = '홈 화면에 와글와글 아이콘을 만들어 앱처럼 쓸 수 있어요.';
      action = '<button type="button" data-act="install">설치하기</button>';
    } else {
      return; // 설치할 수 없는 브라우저(PC 사파리 등)에는 안내를 띄우지 않음
    }

    var box = document.getElementById('wagle-install');
    if (!box) {
      css(
        '.wagle-install{display:flex;gap:12px;align-items:flex-start;background:#eff6ff;border:1px solid #bfdbfe;border-radius:14px;' +
        'padding:12px 14px;margin:8px 0 2px;font-size:.86rem;line-height:1.45;color:#1e3a8a}' +
        '.wagle-install .wi-icon{flex-shrink:0;width:36px;height:36px;border-radius:10px;background:url(/assets/app/icon-192.png) center/cover}' +
        '.wagle-install .wi-text{flex:1;min-width:0}.wagle-install .wi-title{font-weight:800;margin-bottom:2px;color:#1e40af}' +
        '.wagle-install .wi-actions{display:flex;gap:8px;margin-top:8px}' +
        '.wagle-install button{border:0;border-radius:9px;padding:7px 12px;font-size:.82rem;font-weight:700;cursor:pointer;font-family:inherit}' +
        '.wagle-install [data-act=install],.wagle-install [data-act=external]{background:#2563eb;color:#fff}' +
        '.wagle-install [data-act=close]{background:transparent;color:#64748b}'
      );
      box = document.createElement('div');
      box.id = 'wagle-install';
      box.className = 'wagle-install';
      anchor.appendChild(box);
      box.addEventListener('click', onHintClick);
    }
    box.innerHTML =
      '<span class="wi-icon" aria-hidden="true"></span>' +
      '<div class="wi-text"><div class="wi-title">📲 와글와글을 앱으로 설치하기</div>' + body +
      '<div class="wi-actions">' + action + '<button type="button" data-act="close">다음에</button></div></div>';
  }

  function onHintClick(e) {
    var btn = e.target.closest('button');
    if (!btn) return;
    var act = btn.getAttribute('data-act');
    var box = document.getElementById('wagle-install');
    if (act === 'install' && deferredPrompt) {
      deferredPrompt.prompt();
      deferredPrompt.userChoice.finally(function () {
        deferredPrompt = null;
        if (box) box.remove();
      });
    } else if (act === 'external') {
      location.href = 'kakaotalk://web/openExternal?url=' + encodeURIComponent(location.href);
    } else if (act === 'close') {
      try { localStorage.setItem(HINT_KEY, '1'); } catch (err) {}
      if (box) box.remove();
    }
  }

  onReady(function () {
    addHomeButton();
    renderHint();
  });
})();

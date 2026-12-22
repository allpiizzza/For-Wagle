/* =====================================================================
   기숙사 보석 기둥 — 유리 원통 안에 팀 색 보석이 쏟아져 쌓인다 (이미지 없이 캔버스로 그림)
   HWHourglass.mount(container, teams)  : 처음 그리기
   HWHourglass.update(values)           : 값이 바뀌면 늘어난 만큼만 떨어진다
     teams  = [{ id, color, light }]
     values = { [id]: number }  (보통 팀 쿠폰 수)
   쌓이는 높이 = 값 ÷ (가장 큰 값, 최소 MIN_SCALE)
   ===================================================================== */
(function () {
  const MIN_SCALE = 10;      // 쿠폰이 적을 때 너무 꽉 차 보이지 않게
  const FILL_MAX = .9;       // 1등 팀이 원통을 채우는 비율
  const SPAWN_MS = 11;       // 보석 하나가 떨어지기 시작하는 간격
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const glasses = [];

  /* ---------- 색 도우미 ---------- */
  const hex = h => { h = h.replace('#', ''); if (h.length === 3) h = [...h].map(c => c + c).join(''); return [0, 2, 4].map(i => parseInt(h.slice(i, i + 2), 16)); };
  const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
  const css = (c, a = 1) => `rgba(${c[0]},${c[1]},${c[2]},${a})`;

  /* ---------- 보석 한 알 (위에서 본 라운드 브릴리언트 컷) ---------- */
  function makeGemSprite(team, px) {
    const S = Math.ceil(px * 2.6 + 4), cv = document.createElement('canvas');
    cv.width = cv.height = S;
    const g = cv.getContext('2d'), c = S / 2, R = px, N = 8;
    const base = hex(team.light), deep = hex(team.color), white = [255, 255, 255], black = [0, 0, 0];
    const ring = k => [...Array(N)].map((_, i) => { const a = -Math.PI / 2 + Math.PI / N + i * 2 * Math.PI / N; return [c + Math.cos(a) * R * k, c + Math.sin(a) * R * k]; });
    const outer = ring(1), table = ring(.52);
    const poly = (pts, fill) => { g.beginPath(); pts.forEach(([x, y], i) => i ? g.lineTo(x, y) : g.moveTo(x, y)); g.closePath(); g.fillStyle = fill; g.fill(); };
    // 그림자
    g.save(); g.shadowColor = 'rgba(0,0,0,.6)'; g.shadowBlur = R * .35; g.shadowOffsetY = R * .15; poly(outer, css(deep)); g.restore();
    // 바깥 면: 빛이 왼쪽 위에서 온다고 보고 면마다 밝기를 다르게
    for (let i = 0; i < N; i++) {
      const j = (i + 1) % N, mx = (outer[i][0] + outer[j][0]) / 2 - c, my = (outer[i][1] + outer[j][1]) / 2 - c;
      const light = (-mx - my) / (R * 1.42);                     // -1 ~ 1
      const col = light > 0 ? mix(base, white, light * .55) : mix(base, mix(deep, black, .35), -light * .8);
      poly([outer[i], outer[j], table[j], table[i]], css(col));
      const mid = [(outer[i][0] + outer[j][0]) / 2, (outer[i][1] + outer[j][1]) / 2];
      poly([outer[i], mid, table[i]], css(mix(col, white, .14)));  // 면을 둘로 나누는 컷
    }
    // 테이블 (가운데 큰 면)
    const tg = g.createLinearGradient(c - R * .5, c - R * .5, c + R * .5, c + R * .5);
    tg.addColorStop(0, css(mix(base, white, .5))); tg.addColorStop(.55, css(base)); tg.addColorStop(1, css(mix(base, deep, .5)));
    poly(table, tg);
    g.strokeStyle = css(mix(deep, black, .3), .6); g.lineWidth = Math.max(.6, R * .06);
    g.beginPath(); outer.forEach(([x, y], i) => i ? g.lineTo(x, y) : g.moveTo(x, y)); g.closePath(); g.stroke();
    // 하이라이트
    g.fillStyle = 'rgba(255,255,255,.85)';
    g.beginPath(); g.ellipse(c - R * .22, c - R * .25, R * .2, R * .09, -Math.PI / 4, 0, Math.PI * 2); g.fill();
    g.fillStyle = 'rgba(255,255,255,.5)';
    g.beginPath(); g.arc(c + R * .3, c + R * .28, R * .06, 0, Math.PI * 2); g.fill();
    return cv;
  }

  /* ---------- 원통 모양 ---------- */
  function shape(W, H) {
    const capH = Math.max(8, H * .06), x0 = W * .16, x1 = W * .84, tw = x1 - x0, ry = tw * .13;
    const top = capH + ry, bot = H - capH - ry * .4;
    return { W, H, capH, x0, x1, tw, ry, top, bot, cx: W / 2 };
  }
  function slots(s, r) {
    const out = [], dy = r * 1.62;
    for (let row = 0, y = s.bot - r * .9; y > s.top + r; row++, y -= dy) {
      const off = row % 2 ? r : 0;
      for (let x = s.x0 + r * 1.05 + off; x <= s.x1 - r * 1.05; x += r * 2) {
        out.push({ x: x + (Math.random() - .5) * r * .5, y: y + (Math.random() - .5) * r * .35, rot: Math.random() * Math.PI * 2, v: (Math.random() * 3) | 0 });
      }
    }
    const key = p => (s.bot - p.y) + Math.abs(p.x - s.cx) * .35;   // 아래부터, 가운데가 조금 먼저 (봉긋한 윗면)
    out.sort((a, b) => key(a) - key(b));
    return out;
  }
  function tubePath(ctx, s, topY) {
    const { x0, x1, tw, ry, bot, cx } = s;
    ctx.beginPath(); ctx.moveTo(x0, topY); ctx.lineTo(x0, bot); ctx.ellipse(cx, bot, tw / 2, ry, 0, Math.PI, 0, true); ctx.lineTo(x1, topY); ctx.closePath();
  }

  /* ---------- 유리와 금속 ---------- */
  function drawBack(ctx, s) {
    const glass = ctx.createLinearGradient(s.x0, 0, s.x1, 0);
    glass.addColorStop(0, 'rgba(255,255,255,.10)'); glass.addColorStop(.35, 'rgba(255,255,255,.03)'); glass.addColorStop(1, 'rgba(255,255,255,.08)');
    ctx.fillStyle = glass; tubePath(ctx, s, s.top); ctx.fill();
    ctx.strokeStyle = 'rgba(255,255,255,.18)'; ctx.lineWidth = 1;
    ctx.beginPath(); ctx.ellipse(s.cx, s.top, s.tw / 2, s.ry, 0, Math.PI, Math.PI * 2); ctx.stroke();
  }
  function drawFront(ctx, s) {
    const { x0, x1, tw, ry, top, bot, cx, capH, H } = s;
    ctx.strokeStyle = 'rgba(255,255,255,.38)'; ctx.lineWidth = 1.2;
    tubePath(ctx, s, top); ctx.stroke();
    ctx.beginPath(); ctx.ellipse(cx, top, tw / 2, ry, 0, 0, Math.PI); ctx.stroke();
    // 반사광
    const hl = ctx.createLinearGradient(0, top, 0, bot);
    hl.addColorStop(0, 'rgba(255,255,255,0)'); hl.addColorStop(.2, 'rgba(255,255,255,.28)'); hl.addColorStop(.8, 'rgba(255,255,255,.22)'); hl.addColorStop(1, 'rgba(255,255,255,0)');
    ctx.fillStyle = hl; ctx.fillRect(x0 + tw * .1, top + 4, Math.max(2, tw * .07), bot - top - 8);
    ctx.fillStyle = 'rgba(255,255,255,.12)';
    ctx.fillRect(x0 + tw * .22, top + 10, Math.max(1, tw * .025), bot - top - 20);
    ctx.fillRect(x1 - tw * .12, top + 6, Math.max(1, tw * .03), bot - top - 12);
    // 금색 뚜껑 · 받침
    const gold = ctx.createLinearGradient(x0 - 6, 0, x1 + 6, 0);
    gold.addColorStop(0, '#6e4f12'); gold.addColorStop(.28, '#e8c46a'); gold.addColorStop(.45, '#fff1c2'); gold.addColorStop(.62, '#d8ae4f'); gold.addColorStop(1, '#6e4f12');
    const ex = Math.max(3, tw * .05), capRy = ry * 1.05;
    const cap = (yTop, h) => {
      ctx.fillStyle = gold;
      ctx.beginPath(); ctx.moveTo(x0 - ex, yTop); ctx.lineTo(x0 - ex, yTop + h);
      ctx.ellipse(cx, yTop + h, tw / 2 + ex, capRy, 0, Math.PI, 0, true); ctx.lineTo(x1 + ex, yTop); ctx.closePath(); ctx.fill();
      ctx.beginPath(); ctx.ellipse(cx, yTop, tw / 2 + ex, capRy, 0, 0, Math.PI * 2);
      const tg = ctx.createLinearGradient(0, yTop - capRy, 0, yTop + capRy);
      tg.addColorStop(0, '#fff3c9'); tg.addColorStop(1, '#b88a2c'); ctx.fillStyle = tg; ctx.fill();
      ctx.strokeStyle = 'rgba(80,55,10,.6)'; ctx.lineWidth = 1; ctx.stroke();
    };
    cap(capRy, capH - capRy * .3);
    ctx.fillStyle = 'rgba(20,12,4,.85)';                              // 보석이 나오는 구멍
    ctx.beginPath(); ctx.ellipse(cx, capRy, tw * .16, capRy * .45, 0, 0, Math.PI * 2); ctx.fill();
    cap(H - capH - capRy * .2, capH - capRy * .9);
  }
  function sparkle(ctx, x, y, r, a) {
    ctx.save(); ctx.globalAlpha = a; ctx.fillStyle = '#fff';
    ctx.beginPath();
    ctx.moveTo(x, y - r); ctx.quadraticCurveTo(x, y, x + r, y); ctx.quadraticCurveTo(x, y, x, y + r);
    ctx.quadraticCurveTo(x, y, x - r, y); ctx.quadraticCurveTo(x, y, x, y - r); ctx.fill();
    ctx.restore();
  }

  function Glass(el, team) {
    this.el = el; this.team = team; this.canvas = el.querySelector('canvas'); this.ctx = this.canvas.getContext('2d');
    this.shown = 0; this.target = 0; this.falling = []; this.twinkles = []; this.resize();
  }
  Glass.prototype.resize = function () {
    const dpr = window.devicePixelRatio || 1, w = this.canvas.clientWidth, h = this.canvas.clientHeight;
    if (!w || !h) return;
    this.canvas.width = w * dpr; this.canvas.height = h * dpr;
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    this.dpr = dpr;
    this.s = shape(w, h);
    this.r = Math.max(3, this.s.tw * .075);
    this.pos = slots(this.s, this.r);
    this.cap = this.pos.length;
    this.sprites = [1, .88, 1.1].map(k => makeGemSprite(this.team, this.r * k * dpr));
  };
  Glass.prototype.setFraction = function (f, delay) {
    const n = Math.round(Math.max(0, Math.min(1, f)) * this.cap * FILL_MAX);
    if (n <= this.shown || reduce) { this.shown = this.target = n; this.falling = []; return; }
    const now = performance.now() + (delay || 0), s = this.s;
    for (let i = this.target; i < n; i++) {
      const p = this.pos[i];
      this.falling.push({ i, x0: s.cx + (Math.random() - .5) * s.tw * .24, tx: p.x, ty: p.y, spin: (Math.random() - .5) * .02, t0: now + (i - this.target) * SPAWN_MS });
    }
    this.target = n;
  };
  Glass.prototype.gem = function (x, y, rot, v) {
    const sp = this.sprites[v], w = sp.width / this.dpr, ctx = this.ctx;
    ctx.save(); ctx.translate(x, y); ctx.rotate(rot); ctx.drawImage(sp, -w / 2, -w / 2, w, w); ctx.restore();
  };
  Glass.prototype.draw = function (now) {
    const { ctx, s } = this;
    ctx.clearRect(0, 0, s.W, s.H);
    drawBack(ctx, s);
    ctx.save(); tubePath(ctx, s, 0); ctx.clip();                       // 원통 밖으로 안 나가게
    for (let i = 0; i < this.shown; i++) { const p = this.pos[i]; this.gem(p.x, p.y, p.rot, p.v); }
    const g = .0000105 * s.H, still = [];
    for (const f of this.falling) {
      const t = now - f.t0;
      if (t < 0) { still.push(f); continue; }
      const y = s.capH * .6 + .5 * g * t * t;
      if (y >= f.ty) continue;
      const k = Math.min(1, y / f.ty), p = this.pos[f.i];
      this.gem(f.x0 + (f.tx - f.x0) * k * k, y, p.rot + t * f.spin, p.v);
      still.push(f);
    }
    // 쌓인 보석 위로 가끔 별빛
    if (!reduce && this.shown > 3 && Math.random() < .07) this.twinkles.push({ i: (Math.random() * this.shown) | 0, t0: now });
    this.twinkles = this.twinkles.filter(tw => now - tw.t0 < 700 && tw.i < this.shown);
    for (const tw of this.twinkles) { const p = this.pos[tw.i], k = (now - tw.t0) / 700; sparkle(ctx, p.x - this.r * .2, p.y - this.r * .3, this.r * (.4 + Math.sin(k * Math.PI) * .7), Math.sin(k * Math.PI)); }
    ctx.restore();
    drawFront(ctx, s);
    this.shown = still.length ? Math.min(...still.map(f => f.i)) : this.target;  // 앞 순서가 공중이면 뒤는 아직 안 쌓임
    this.falling = still;
  };

  let raf = 0, last = 0;
  function loop(now) {
    raf = requestAnimationFrame(loop);
    const busy = glasses.some(gl => gl.falling.length);
    if (!busy && now - last < 50) return;          // 다 쌓인 뒤에는 반짝임만 초당 20번
    last = now;
    glasses.forEach(gl => gl.s && gl.draw(now));
  }
  const start = () => { if (!raf && !reduce) raf = requestAnimationFrame(loop); };
  const drawOnce = () => glasses.forEach(gl => gl.s && gl.draw(performance.now()));
  document.addEventListener('visibilitychange', () => { if (document.hidden) { cancelAnimationFrame(raf); raf = 0; } else start(); });

  function mount(container, teams) {
    glasses.length = 0;
    container.querySelectorAll('[data-hg]').forEach(el => {
      const t = teams.find(x => String(x.id) === el.dataset.hg);
      if (t) glasses.push(new Glass(el, t));
    });
  }
  function update(values) {
    const max = Math.max(MIN_SCALE, ...Object.values(values));
    glasses.forEach((gl, i) => gl.setFraction((values[gl.team.id] || 0) / max, gl.shown ? 0 : i * 140));
    if (reduce) drawOnce(); else start();
  }
  let rt;
  window.addEventListener('resize', () => {
    clearTimeout(rt);
    rt = setTimeout(() => {
      glasses.forEach(gl => { const keep = gl.target / (gl.cap || 1); gl.resize(); gl.shown = gl.target = Math.round(keep * gl.cap); gl.falling = []; });
      if (reduce) drawOnce();
    }, 150);
  });
  window.HWHourglass = { mount, update };
})();

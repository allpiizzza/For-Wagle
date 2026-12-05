/* =====================================================================
   기숙사 모래시계 — 팀 색 보석이 위에서 아래로 쏟아진다
   HWHourglass.mount(container, teams)  : 처음 그리기
   HWHourglass.update(values)           : 값이 바뀌면 늘어난 만큼만 떨어진다
     teams  = [{ id, color, light }]
     values = { [id]: number }  (보통 팀 쿠폰 수)
   아래 칸에 쌓이는 양 = 값 ÷ (가장 큰 값, 최소 MIN_SCALE)
   ===================================================================== */
(function () {
  const MIN_SCALE = 10;      // 쿠폰이 적을 때 너무 꽉 차 보이지 않게
  const FILL_MAX = .88;      // 1등 팀이 아래 칸을 채우는 비율
  const SPAWN_MS = 13;       // 보석 하나가 떨어지기 시작하는 간격
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const glasses = [];

  function shape(W, H) {
    const plate = Math.max(6, H * .045), top = plate + 2, bot = H - plate - 2, mid = H / 2;
    const maxHalf = W * .40, neck = Math.max(2.2, W * .035);
    // y 위치의 안쪽 반폭 (위/아래 대칭, 목 부분이 가장 좁다)
    const hw = y => {
      const t = Math.min(1, Math.abs(y - mid) / (mid - top));
      return neck + (maxHalf - neck) * Math.pow(Math.sin(t * Math.PI / 2), .55);
    };
    return { W, H, plate, top, bot, mid, maxHalf, neck, hw };
  }

  /* 아래 칸 · 위 칸 보석 자리 (육각 쌓기) */
  function slots(s, r) {
    const cx = s.W / 2, dy = r * 1.72, bottom = [], upper = [];
    for (let row = 0, y = s.bot - r; y > s.mid + r * 2.2; row++, y -= dy) {
      const half = s.hw(y) - r * 1.05, off = row % 2 ? r : 0;
      for (let x = cx - half + off; x <= cx + half + .01; x += r * 2) bottom.push({ x, y });
    }
    // 가운데부터 쌓여 작은 산 모양이 되게
    const key = p => (s.bot - p.y) + Math.abs(p.x - cx) * .55;
    bottom.sort((a, b) => key(a) - key(b));
    for (let row = 0, y = s.mid - r * 2.4; y > s.top + r; row++, y -= dy) {
      const half = s.hw(y) - r * 1.05, off = row % 2 ? r : 0;
      for (let x = cx - half + off; x <= cx + half + .01; x += r * 2) upper.push({ x, y });
    }
    upper.sort((a, b) => b.y - a.y);            // 목에 가까운 것부터
    return { bottom, upper };
  }

  function gemPath(ctx, x, y, r) {
    ctx.beginPath();
    ctx.moveTo(x, y - r); ctx.lineTo(x + r * .9, y); ctx.lineTo(x, y + r); ctx.lineTo(x - r * .9, y); ctx.closePath();
  }
  function drawGem(ctx, g, x, y, r, seed) {
    gemPath(ctx, x, y, r);
    ctx.fillStyle = seed % 3 === 0 ? g.color : g.light; ctx.fill();
    ctx.fillStyle = 'rgba(255,255,255,.55)';
    ctx.beginPath(); ctx.moveTo(x, y - r); ctx.lineTo(x + r * .45, y - r * .1); ctx.lineTo(x, y); ctx.closePath(); ctx.fill();
  }

  function drawFrame(ctx, s) {
    const { W, H, plate, top, bot, mid, hw } = s;
    // 유리
    ctx.beginPath();
    for (let y = top; y <= bot; y += 2) ctx.lineTo(W / 2 - hw(y), y);
    for (let y = bot; y >= top; y -= 2) ctx.lineTo(W / 2 + hw(y), y);
    ctx.closePath();
    ctx.fillStyle = 'rgba(255,255,255,.05)'; ctx.fill();
    ctx.strokeStyle = 'rgba(255,255,255,.35)'; ctx.lineWidth = 1.2; ctx.stroke();
    // 유리 반사광
    ctx.strokeStyle = 'rgba(255,255,255,.16)'; ctx.lineWidth = 2;
    ctx.beginPath(); for (let y = top + 8; y < mid - 14; y += 2) ctx.lineTo(W / 2 - hw(y) + 5, y); ctx.stroke();
    ctx.beginPath(); for (let y = mid + 14; y < bot - 8; y += 2) ctx.lineTo(W / 2 - hw(y) + 5, y); ctx.stroke();
    // 금색 받침과 기둥
    const gold = ctx.createLinearGradient(0, 0, W, 0);
    gold.addColorStop(0, '#8a6417'); gold.addColorStop(.5, '#f3d27a'); gold.addColorStop(1, '#8a6417');
    ctx.fillStyle = gold;
    const rr = (x, y, w, h) => { ctx.beginPath(); ctx.roundRect ? ctx.roundRect(x, y, w, h, h / 2.5) : ctx.rect(x, y, w, h); ctx.fill(); };
    rr(W * .04, 0, W * .92, plate); rr(W * .04, H - plate, W * .92, plate);
    ctx.fillRect(W * .07, plate, Math.max(2, W * .025), H - plate * 2);
    ctx.fillRect(W * .93 - Math.max(2, W * .025), plate, Math.max(2, W * .025), H - plate * 2);
  }

  function Glass(el, team) {
    this.el = el; this.team = team; this.canvas = el.querySelector('canvas'); this.ctx = this.canvas.getContext('2d');
    this.shown = 0; this.target = 0; this.falling = []; this.resize();
  }
  Glass.prototype.resize = function () {
    const dpr = window.devicePixelRatio || 1, w = this.canvas.clientWidth, h = this.canvas.clientHeight;
    if (!w || !h) return;
    this.canvas.width = w * dpr; this.canvas.height = h * dpr;
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    this.s = shape(w, h);
    this.r = Math.max(1.8, w * .032);
    this.pos = slots(this.s, this.r);
    this.cap = this.pos.bottom.length;
  };
  Glass.prototype.setFraction = function (f, delay) {
    const n = Math.round(Math.max(0, Math.min(1, f)) * this.cap * FILL_MAX);
    if (n <= this.shown || reduce) { this.shown = this.target = n; this.falling = []; return; }
    const now = performance.now() + (delay || 0);
    for (let i = this.target; i < n; i++) {
      const p = this.pos.bottom[i];
      this.falling.push({ i, x0: this.s.W / 2 + (Math.random() - .5) * this.s.neck * 1.6, tx: p.x, ty: p.y, t0: now + (i - this.target) * SPAWN_MS });
    }
    this.target = n;
  };
  Glass.prototype.draw = function (now) {
    const { ctx, s, r, team } = this;
    ctx.clearRect(0, 0, s.W, s.H);
    drawFrame(ctx, s);
    // 위 칸: 아직 안 떨어진 보석 (떨어질수록 줄어든다)
    const notStarted = this.falling.filter(f => now < f.t0).length;
    const left = (this.target - notStarted) / (this.cap * FILL_MAX || 1);
    const upperCount = Math.round(this.pos.upper.length * .8 * Math.max(0, 1 - left));
    for (let i = 0; i < upperCount; i++) { const p = this.pos.upper[i]; drawGem(ctx, team, p.x, p.y, r, i); }
    // 아래 칸: 쌓인 보석
    for (let i = 0; i < this.shown; i++) { const p = this.pos.bottom[i]; drawGem(ctx, team, p.x, p.y, r, i); }
    // 떨어지는 보석
    const g = .0000095 * s.H;  // px/ms² — 목에서 바닥까지 약 0.35초
    const still = [];
    for (const f of this.falling) {
      const t = now - f.t0;
      if (t < 0) { still.push(f); continue; }
      const y = s.mid + .5 * g * t * t;
      if (y >= f.ty) { this.shown = Math.max(this.shown, f.i + 1); continue; }
      const k = (y - s.mid) / (f.ty - s.mid);
      drawGem(ctx, team, f.x0 + (f.tx - f.x0) * k * k, y, r, f.i);
      still.push(f);
    }
    // 앞 순서가 아직 공중이면 뒤 보석을 먼저 쌓지 않게 shown 은 연속 구간만
    const pending = still.map(f => f.i);
    if (pending.length) this.shown = Math.min(this.shown, Math.min(...pending));
    this.falling = still;
    if (!still.length) this.shown = this.target;
    return still.length > 0;
  };

  let raf = 0;
  function loop() {
    raf = 0;
    const now = performance.now();
    let busy = false;
    glasses.forEach(gl => { if (gl.s && gl.draw(now)) busy = true; });
    if (busy) raf = requestAnimationFrame(loop);
  }
  const kick = () => { if (!raf) raf = requestAnimationFrame(loop); };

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
    kick();
  }
  let rt;
  window.addEventListener('resize', () => {
    clearTimeout(rt);
    rt = setTimeout(() => { glasses.forEach(gl => { const keep = gl.target; gl.resize(); gl.shown = gl.target = Math.min(keep, Math.round(gl.cap * FILL_MAX)); gl.falling = []; }); kick(); }, 150);
  });
  window.HWHourglass = { mount, update };
})();

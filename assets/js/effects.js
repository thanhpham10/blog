(function () {
  'use strict';
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  /* ---------- Reading progress bar ---------- */
  var bar = document.createElement('div');
  bar.id = 'reading-progress';
  document.body.appendChild(bar);
  function onScroll() {
    var h = document.documentElement;
    var max = h.scrollHeight - h.clientHeight;
    bar.style.width = (max > 0 ? (h.scrollTop / max) * 100 : 0) + '%';
  }
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();

  /* ---------- Animated Aurora background orbs ---------- */
  var aurora = document.createElement('div');
  aurora.id = 'bg-aurora';
  aurora.setAttribute('aria-hidden', 'true');
  aurora.innerHTML =
    '<span class="aurora-orb aurora-orb-1"></span>' +
    '<span class="aurora-orb aurora-orb-2"></span>' +
    '<span class="aurora-orb aurora-orb-3"></span>';
  document.body.appendChild(aurora);

  /* ---------- Fade-in on scroll (cards & lists only, smooth reading in posts) ---------- */
  var targets = document.querySelectorAll(
    '#post-list .card-wrapper, .archive .post, #tags .tag, #categories .card'
  );
  if (!reduce && 'IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) { e.target.classList.add('fx-in'); io.unobserve(e.target); }
      });
    }, { threshold: 0.08 });
    targets.forEach(function (el) { el.classList.add('fx-reveal'); io.observe(el); });
  }

  /* ---------- Collapsible long code blocks ---------- */
  var MAX_CODE_HEIGHT = 420;
  document.querySelectorAll("div[class^='language-']").forEach(function (box) {
    var hl = box.querySelector('.highlight');
    if (!hl || hl.scrollHeight <= MAX_CODE_HEIGHT) return;

    var codeEl = hl.querySelector('.rouge-code pre') || hl.querySelector('pre');
    var lineCount = codeEl ? codeEl.textContent.replace(/\n$/, '').split('\n').length : 0;

    box.classList.add('code-collapsible', 'code-collapsed');

    var btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'code-toggle-btn';
    btn.setAttribute('aria-expanded', 'false');

    function setLabel(expanded) {
      btn.innerHTML = expanded
        ? '<i class="fas fa-chevron-up"></i><span>Thu gọn</span>'
        : '<i class="fas fa-chevron-down"></i><span>Mở rộng' +
          (lineCount > 0 ? ' (' + lineCount + ' dòng)' : '') +
          '</span>';
    }
    setLabel(false);

    btn.addEventListener('click', function () {
      var expanded = box.classList.toggle('code-collapsed') === false;
      btn.setAttribute('aria-expanded', expanded ? 'true' : 'false');
      setLabel(expanded);
    });

    box.appendChild(btn);
  });

  /* ---------- Subtle glass spotlight on home cards ---------- */
  if (!reduce) {
    document.querySelectorAll('#post-list .card-wrapper.card').forEach(function (card) {
      card.addEventListener('mousemove', function (e) {
        var r = card.getBoundingClientRect();
        card.style.setProperty('--mx', (e.clientX - r.left) + 'px');
        card.style.setProperty('--my', (e.clientY - r.top) + 'px');
      });
    });
  }

  /* ---------- Connected particles background ---------- */
  if (reduce) return;
  var canvas = document.createElement('canvas');
  canvas.id = 'bg-particles';
  document.body.appendChild(canvas);
  var ctx = canvas.getContext('2d');
  var w, h, dpr = Math.min(window.devicePixelRatio || 1, 2);
  var pts = [], mouse = { x: -9999, y: -9999 };
  var LINK = 120, MOUSE_R = 150;

  function isDark() {
    var m = document.documentElement.getAttribute('data-mode');
    if (m) return m === 'dark';
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  }
  function resize() {
    w = window.innerWidth; h = window.innerHeight;
    canvas.width = w * dpr; canvas.height = h * dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    var n = Math.min(48, Math.floor((w * h) / 34000));
    pts = [];
    for (var i = 0; i < n; i++) {
      pts.push({ x: Math.random() * w, y: Math.random() * h,
                 vx: (Math.random() - 0.5) * 0.24, vy: (Math.random() - 0.5) * 0.24 });
    }
  }
  window.addEventListener('resize', resize);
  window.addEventListener('mousemove', function (e) { mouse.x = e.clientX; mouse.y = e.clientY; });
  window.addEventListener('mouseout', function () { mouse.x = mouse.y = -9999; });
  resize();

  var running = true;
  document.addEventListener('visibilitychange', function () {
    running = !document.hidden; if (running) frame();
  });

  function frame() {
    if (!running) return;
    ctx.clearRect(0, 0, w, h);
    var rgb = isDark() ? '62,207,142' : '16,185,129';
    var i, j, p, q, dx, dy, d;
    for (i = 0; i < pts.length; i++) {
      p = pts[i];
      p.x += p.vx; p.y += p.vy;
      if (p.x < 0 || p.x > w) p.vx *= -1;
      if (p.y < 0 || p.y > h) p.vy *= -1;
      dx = p.x - mouse.x; dy = p.y - mouse.y; d = Math.sqrt(dx * dx + dy * dy);
      if (d < MOUSE_R && d > 0) { p.x += (dx / d) * 0.7; p.y += (dy / d) * 0.7; }
      ctx.beginPath();
      ctx.arc(p.x, p.y, 1.4, 0, Math.PI * 2);
      ctx.fillStyle = 'rgba(' + rgb + ',0.38)';
      ctx.fill();
      for (j = i + 1; j < pts.length; j++) {
        q = pts[j]; dx = p.x - q.x; dy = p.y - q.y; d = Math.sqrt(dx * dx + dy * dy);
        if (d < LINK) {
          ctx.strokeStyle = 'rgba(' + rgb + ',' + (0.16 * (1 - d / LINK)) + ')';
          ctx.lineWidth = 0.9;
          ctx.beginPath(); ctx.moveTo(p.x, p.y); ctx.lineTo(q.x, q.y); ctx.stroke();
        }
      }
      // connect to mouse
      dx = p.x - mouse.x; dy = p.y - mouse.y; d = Math.sqrt(dx * dx + dy * dy);
      if (d < MOUSE_R * 1.25) {
        ctx.strokeStyle = 'rgba(' + rgb + ',' + (0.24 * (1 - d / (MOUSE_R * 1.25))) + ')';
        ctx.beginPath(); ctx.moveTo(p.x, p.y); ctx.lineTo(mouse.x, mouse.y); ctx.stroke();
      }
    }
    requestAnimationFrame(frame);
  }
  frame();
})();

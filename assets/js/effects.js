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

  /* ---------- Home post sort bar (Mới nhất / Cũ nhất / A–Z) ---------- */
  (function initPostSort() {
    var list = document.getElementById('post-list');
    if (!list) return;
    var cards = Array.prototype.slice.call(list.querySelectorAll(':scope > article.card-wrapper.card'));
    if (cards.length < 2) return;

    var items = cards.map(function (el, idx) {
      var titleEl = el.querySelector('.card-title');
      return {
        el: el,
        idx: idx,
        pinned: !!el.querySelector('.fa-thumbtack'),
        title: titleEl ? titleEl.textContent.trim() : ''
      };
    });

    var bar = document.createElement('div');
    bar.className = 'post-sort-bar';
    bar.innerHTML =
      '<span class="post-sort-label"><i class="fas fa-sliders-h"></i><span>Sắp xếp</span></span>' +
      '<div class="post-sort-group" role="group" aria-label="Sắp xếp bài viết">' +
        '<button type="button" class="post-sort-btn is-active" data-sort="newest">Mới nhất</button>' +
        '<button type="button" class="post-sort-btn" data-sort="oldest">Cũ nhất</button>' +
        '<button type="button" class="post-sort-btn" data-sort="az">A–Z</button>' +
      '</div>';
    list.parentNode.insertBefore(bar, list);

    function applySort(mode) {
      var sorted = items.slice().sort(function (a, b) {
        if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
        if (mode === 'oldest') return b.idx - a.idx;
        if (mode === 'az') return a.title.localeCompare(b.title, 'vi', { sensitivity: 'base' });
        return a.idx - b.idx;
      });
      sorted.forEach(function (it) {
        it.el.classList.add('fx-in');
        list.appendChild(it.el);
      });
      bar.querySelectorAll('.post-sort-btn').forEach(function (btn) {
        btn.classList.toggle('is-active', btn.getAttribute('data-sort') === mode);
      });
    }

    bar.addEventListener('click', function (e) {
      var btn = e.target.closest('.post-sort-btn');
      if (!btn) return;
      applySort(btn.getAttribute('data-sort'));
    });
  })();

  /* ---------- Ctrl+K / Cmd+K Command Palette ---------- */
  (function initCmdPalette() {
    var base = (location.pathname.indexOf('/blog/') === 0 || location.pathname === '/blog') ? '/blog' : '';
    var postsCache = null;
    var activeIdx = 0;
    var currentItems = [];

    var quickActions = [
      { title: 'Trang chủ', meta: 'Đi tới Home', icon: 'fas fa-home', url: base + '/' },
      { title: 'Categories', meta: 'Xem theo chuyên mục', icon: 'fas fa-stream', url: base + '/categories/' },
      { title: 'Tags', meta: 'Xem theo thẻ', icon: 'fas fa-tags', url: base + '/tags/' },
      { title: 'Archives', meta: 'Lưu trữ theo thời gian', icon: 'fas fa-archive', url: base + '/archives/' },
      { title: 'About', meta: 'Giới thiệu', icon: 'fas fa-info-circle', url: base + '/about/' },
      {
        title: 'Đổi chế độ Sáng / Tối',
        meta: 'Chuyển Dark / Light mode',
        icon: 'fas fa-adjust',
        action: function () {
          var toggleBtn = document.querySelector('#mode-toggle, button[aria-label="Switch Mode"]');
          if (toggleBtn) toggleBtn.click();
        }
      }
    ];

    var overlay = document.createElement('div');
    overlay.id = 'cmd-palette';
    overlay.setAttribute('aria-hidden', 'true');
    overlay.innerHTML =
      '<div class="cmd-box" role="dialog" aria-modal="true" aria-label="Quick Search">' +
        '<div class="cmd-input-wrap">' +
          '<i class="fas fa-search"></i>' +
          '<input type="text" class="cmd-input" placeholder="Tìm bài viết hoặc lệnh nhanh..." autocomplete="off" />' +
          '<kbd class="cmd-kbd">ESC</kbd>' +
        '</div>' +
        '<div class="cmd-list" role="listbox"></div>' +
        '<div class="cmd-footer">' +
          '<span><kbd>↑</kbd><kbd>↓</kbd> chọn</span>' +
          '<span><kbd>↵</kbd> mở</span>' +
          '<span><kbd>Ctrl</kbd>+<kbd>K</kbd> đóng/mở</span>' +
        '</div>' +
      '</div>';
    document.body.appendChild(overlay);

    var input = overlay.querySelector('.cmd-input');
    var listEl = overlay.querySelector('.cmd-list');

    function escapeHtml(s) {
      return String(s || '')
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;');
    }

    function loadPosts() {
      if (postsCache !== null) return Promise.resolve(postsCache);
      return fetch(base + '/assets/js/data/search.json')
        .then(function (r) { return r.ok ? r.json() : []; })
        .then(function (data) {
          postsCache = Array.isArray(data) ? data : [];
          return postsCache;
        })
        .catch(function () {
          postsCache = [];
          return postsCache;
        });
    }

    function render(query) {
      var q = (query || '').trim().toLowerCase();
      var items = [];
      if (postsCache && postsCache.length) {
        postsCache.forEach(function (p) {
          var hay = ((p.title || '') + ' ' + (p.categories || '') + ' ' + (p.tags || '') + ' ' + (p.snippet || '')).toLowerCase();
          if (!q || hay.indexOf(q) !== -1) {
            items.push({
              title: p.title || 'Untitled',
              meta: [p.categories, p.date ? p.date.slice(0, 10) : ''].filter(Boolean).join(' • '),
              icon: 'far fa-file-alt',
              url: p.url
            });
          }
        });
      }
      quickActions.forEach(function (a) {
        if (!q || (a.title + ' ' + a.meta).toLowerCase().indexOf(q) !== -1) {
          items.push(a);
        }
      });

      currentItems = items.slice(0, 10);
      activeIdx = 0;

      if (!currentItems.length) {
        listEl.innerHTML = '<div class="cmd-empty">Không tìm thấy kết quả phù hợp.</div>';
        return;
      }

      listEl.innerHTML = currentItems.map(function (it, idx) {
        return (
          '<button type="button" class="cmd-item' + (idx === 0 ? ' is-active' : '') + '" data-idx="' + idx + '">' +
            '<i class="' + escapeHtml(it.icon) + '"></i>' +
            '<span class="cmd-item-text">' +
              '<span class="cmd-item-title">' + escapeHtml(it.title) + '</span>' +
              (it.meta ? '<span class="cmd-item-meta">' + escapeHtml(it.meta) + '</span>' : '') +
            '</span>' +
          '</button>'
        );
      }).join('');
    }

    function updateActive() {
      var btns = listEl.querySelectorAll('.cmd-item');
      btns.forEach(function (b, i) {
        b.classList.toggle('is-active', i === activeIdx);
      });
      if (btns[activeIdx]) btns[activeIdx].scrollIntoView({ block: 'nearest' });
    }

    function execute(idx) {
      var item = currentItems[idx];
      if (!item) return;
      close();
      if (item.action) {
        item.action();
      } else if (item.url) {
        location.href = item.url;
      }
    }

    function open() {
      overlay.classList.add('is-open');
      overlay.setAttribute('aria-hidden', 'false');
      input.value = '';
      render('');
      input.focus();
      loadPosts().then(function () {
        if (overlay.classList.contains('is-open')) render(input.value);
      });
    }

    function close() {
      overlay.classList.remove('is-open');
      overlay.setAttribute('aria-hidden', 'true');
    }

    overlay.addEventListener('click', function (e) {
      if (e.target === overlay) close();
      var btn = e.target.closest('.cmd-item');
      if (btn) execute(parseInt(btn.getAttribute('data-idx'), 10));
    });

    input.addEventListener('input', function () { render(input.value); });

    input.addEventListener('keydown', function (e) {
      if (e.key === 'ArrowDown') {
        e.preventDefault();
        if (currentItems.length) { activeIdx = (activeIdx + 1) % currentItems.length; updateActive(); }
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        if (currentItems.length) { activeIdx = (activeIdx - 1 + currentItems.length) % currentItems.length; updateActive(); }
      } else if (e.key === 'Enter') {
        e.preventDefault();
        execute(activeIdx);
      } else if (e.key === 'Escape') {
        e.preventDefault();
        close();
      }
    });

    document.addEventListener('keydown', function (e) {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        if (overlay.classList.contains('is-open')) close(); else open();
      } else if (e.key === 'Escape' && overlay.classList.contains('is-open')) {
        close();
      }
    });
  })();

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

// moyur.saswatasg.com. The peacock's train on the first screen is laid
// out here and drawn by train.js; one more falls beside the page as it is
// scrolled; a wheel or a trackpad sends the page gliding rather than
// stepping; each scene holds Moyur's window still and changes it by as much
// as the page has been scrolled, never at a threshold; the dial's window is
// drawn, and its tools take their places one by one; numbers count up and
// rows of words cross as they come into view;
// code can be copied; the feedback form sends in
// place. No cookies, no analytics, and nothing sent anywhere but a message
// you send.
(function () {
  var root = document.documentElement;
  root.classList.add('js');
  var still = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  function once(el, run, share) {
    if (!el) return;
    if (!('IntersectionObserver' in window)) { run(); return; }
    var seen = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) { if (e.isIntersecting) { seen.disconnect(); run(); } });
    }, { threshold: share || 0, rootMargin: share ? '0px' : '0px 0px -8% 0px' });
    seen.observe(el);
  }
  document.querySelectorAll('.rise').forEach(function (el) { once(el, function () { el.classList.add('seen'); }); });

  // The bar at the top takes a ground of its own once the page moves.
  var top = document.querySelector('.top');
  function ground() { if (top && !top.hasAttribute('data-solid')) top.classList.toggle('solid', window.scrollY > 8); }
  window.addEventListener('scroll', ground, { passive: true });
  ground();

  // ——— The train. One feather is drawn once, barb by barb, into a picture
  // of its own; the train is that picture placed thirty-odd times round a
  // point below the screen. It opens when the page does, leans a little
  // toward the pointer, and folds as the page is scrolled and Moyur's window
  // comes up. Nothing is drawn unless something changed.
  var hero = document.querySelector('.hero');
  if (hero && hero.querySelector('canvas').getContext) (function () {
    var pin = hero.querySelector('.pin'), cv = hero.querySelector('canvas');
    var shot = hero.querySelector('.window');
    var words = hero.querySelector('.copy');
    var W = 0, H = 0, dpr = 1, sprite = null, feathers = [], pinned = true, ready = false;
    var began = 0, lean = 0, leaning = 0, p = 0, running = false;
    // Where the browser lets a canvas be drawn away from the page, the
    // train is drawn by a worker, so the page answers at once even while
    // it opens. Elsewhere it is drawn here, the same way.
    var worker = null, g = null, busy = false, again = false, latest = null;
    var script = document.querySelector('script[src*="/train.js"]');
    if (script && window.Worker && cv.transferControlToOffscreen) {
      try {
        worker = new Worker(script.src);
        var off = cv.transferControlToOffscreen();
        worker.postMessage({ canvas: off }, [off]);
        worker.onmessage = function (e) {
          if (e.data.ready) arrived();
          if (e.data.drawn) { busy = false; if (again) { again = false; send(); } }
        };
      } catch (err) { worker = null; }
    }
    if (!worker) g = cv.getContext('2d');
    function arrived() { if (!ready) began = 0; ready = true; ask(); }
    function send() { busy = true; worker.postMessage({ scene: latest }); }

    function size() {
      pinned = !still && window.getComputedStyle(pin).position === 'sticky';
      dpr = Math.min(2, window.devicePixelRatio || 1);
      W = cv.clientWidth; H = cv.clientHeight;
      var tall = Math.max(420, Math.min(900, (pinned ? H : 560) * 0.92));
      feathers = [];
      (W < 720 ? [[9, 1], [8, 0.8]] : [[13, 1], [12, 0.8], [9, 0.6]]).forEach(function (row, at) {
        for (var i = 0; i < row[0]; i++) {
          var u = i / (row[0] - 1) * 2 - 1;
          feathers.push({ a: u * (1.3 - at * 0.1), len: row[1] * (1 - 0.06 * u * u), row: at, u: u, wait: Math.abs(u) * 0.5 + at * 0.18 });
        }
      });
      feathers.sort(function (a, b) { return b.row - a.row || Math.abs(b.u) - Math.abs(a.u); });
      // The train opens from the moment its feather is ready.
      var across = Math.round(W * dpr), down = Math.round(H * dpr);
      if (worker) { worker.postMessage({ size: { w: across, h: down, tall: tall, dpr: dpr, feathers: feathers } }); return; }
      cv.width = across; cv.height = down;
      MoyurTrain.feather(tall, dpr, function (one) { sprite = one; arrived(); });
    }
    function draw(t) {
      var fold = Math.max(0, 1 - p / 0.7);
      fold = 1 - Math.pow(1 - fold, 2);
      // Pinned, the train stands behind the words. Where the page simply
      // flows (a phone, or motion turned down) it stands behind the window's
      // picture and shows above it, clear of the words.
      var px = W / 2, py = H * 1.12, R = Math.min(H * 1.08, W * 0.78);
      // On an upright or narrow screen the words take the width, so the
      // eyes stop under them instead of crossing the smallest lines.
      if (pinned && (W < H || W < 1100)) R = Math.min(R, py - words.offsetTop - words.offsetHeight - 8);
      if (!pinned) {
        var box = shot.getBoundingClientRect(), own = cv.getBoundingClientRect();
        py = box.top - own.top + box.height * 0.6;
        R = Math.min(W * 0.7, box.height * 0.6 + 150);
      }
      var scene = {
        W: W, H: H, dpr: dpr, t: t, lean: lean, fold: fold, pinned: pinned, px: px, py: py, R: R,
        wx: W / 2, wy: words.offsetTop + words.offsetHeight * 0.46, wr: Math.min(W * 0.46, 560)
      };
      if (!worker) { MoyurTrain.paint(g, sprite, feathers, scene); return; }
      latest = scene;
      if (busy) again = true; else send();
    }
    function frame(now) {
      running = false;
      if (!began || !ready) began = now;
      var t = still ? 60 : (now - began) / 1000;
      lean += (leaning - lean) * 0.06;
      draw(t);
      if (ready && (t < 3.6 || Math.abs(leaning - lean) > 0.002)) ask();
    }
    function ask() { if (!running) { running = true; window.requestAnimationFrame(frame); } }
    function scrolled() {
      var room = hero.offsetHeight - window.innerHeight;
      var next = pinned && room > 0 ? Math.min(1, Math.max(0, (window.scrollY - hero.offsetTop) / room)) : 0;
      if (next === p) return;
      p = next;
      // The words go first, the window is up by four fifths of the way, and
      // the last fifth holds it still.
      var up = Math.min(1, p / 0.8);
      hero.style.setProperty('--p', p.toFixed(4));
      hero.style.setProperty('--up', (1 - Math.pow(1 - up, 2)).toFixed(4));
      ask();
    }
    var settle = 0;
    window.addEventListener('resize', function () {
      window.clearTimeout(settle);
      settle = window.setTimeout(function () { size(); p = -1; scrolled(); ask(); }, 150);
    });
    window.addEventListener('scroll', scrolled, { passive: true });
    if (!still) window.addEventListener('pointermove', function (e) {
      if (p > 0.7 || e.pointerType === 'touch') return;
      leaning = e.clientX / window.innerWidth * 2 - 1;
      ask();
    }, { passive: true });
    size(); scrolled(); ask();
  })();

  // ——— The scenes. Each holds Moyur's window still while its track is
  // scrolled: the headline lifts away, the window comes up, and each
  // stretch of the track is a step (a layout, a stop on the dial), named on
  // the rail under the window. The themes pass in a row the same way.
  // Nothing here needs a press, though the rail's names take you to a step.
  // Where motion is unwelcome the steps stand one under another instead.
  var moves = !still && window.CSS && CSS.supports && CSS.supports('position', 'sticky') && CSS.supports('height', '1svh');
  if (moves) root.classList.add('moves');
  var parts = [], H = window.innerHeight;
  function unit(t) { return Math.min(1, Math.max(0, t)); }
  function smooth(t) { t = unit(t); return t * t * (3 - 2 * t); }

  // ——— The glide. A wheel or a trackpad moves the page toward where it
  // was sent and lets it coast there, so nothing arrives in notches. Touch,
  // the keyboard and the scroll bar are left as the browser has them, and
  // so is anything inside the page that scrolls by itself.
  var glide = moves && (function () {
    var to = window.scrollY, at = to, set = to, speed = 0, going = false, before = 0;
    function end() { return Math.max(0, root.scrollHeight - window.innerHeight); }
    function frame(now) {
      // Moved by something else (a key, the scroll bar, a link): let it.
      if (Math.abs(window.scrollY - set) > 2) { going = false; speed = 0; return; }
      var dt = before ? Math.min(0.05, (now - before) / 1000) : 1 / 60;
      before = now;
      // A spring with no bounce in it: the page gathers speed and sheds
      // it, so a new push never jolts what the last one left moving.
      var far = at - to, fade = Math.exp(-12 * dt), pull = (speed + 12 * far) * dt;
      at = to + (far + pull) * fade;
      speed = (speed - 12 * pull) * fade;
      if (Math.abs(to - at) < 0.3 && Math.abs(speed) < 4) { at = to; speed = 0; going = false; }
      window.scrollTo(0, at);
      set = window.scrollY;
      if (going) window.requestAnimationFrame(frame);
    }
    function go(y) {
      if (!going) { at = set = window.scrollY; speed = 0; before = 0; }
      to = Math.min(end(), Math.max(0, y));
      if (!going) { going = true; window.requestAnimationFrame(frame); }
    }
    function scrolls(el, dy) {
      for (; el && el.nodeType === 1 && el !== document.body && el !== root; el = el.parentElement) {
        if (el.scrollHeight <= el.clientHeight + 1) continue;
        var flow = window.getComputedStyle(el).overflowY;
        if (flow !== 'auto' && flow !== 'scroll') continue;
        if (dy < 0 ? el.scrollTop > 0 : el.scrollTop + el.clientHeight < el.scrollHeight - 1) return true;
      }
      return false;
    }
    window.addEventListener('wheel', function (e) {
      if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.shiftKey) return;
      if (Math.abs(e.deltaX) > Math.abs(e.deltaY)) return;
      var dy = e.deltaY * (e.deltaMode === 1 ? 40 : e.deltaMode === 2 ? window.innerHeight : 1);
      if (!dy || scrolls(e.target, dy)) return;
      e.preventDefault();
      go((going ? to : window.scrollY) + dy);
    }, { passive: false });
    // A link to a place on this page glides there too.
    document.addEventListener('click', function (e) {
      var a = e.target.closest && e.target.closest('a[href*="#"]');
      if (!a || e.defaultPrevented || e.button || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
      if (a.pathname !== window.location.pathname || a.host !== window.location.host || a.hash.length < 2) return;
      var goal = document.getElementById(decodeURIComponent(a.hash.slice(1)));
      if (!goal) return;
      e.preventDefault();
      window.history.pushState(null, '', a.hash);
      go(goal.getBoundingClientRect().top + window.scrollY - (goal.hasAttribute('data-scene') ? 0 : 80));
    });
    return go;
  })();

  if (moves) document.querySelectorAll('[data-scene]').forEach(function (scene) {
    var track = scene.querySelector('.track'), pin = scene.querySelector('.pin');
    var title = scene.querySelector('.title'), show = scene.querySelector('.show');
    var kind = scene.getAttribute('data-kind') || 'fade';
    var steps = Array.prototype.slice.call(scene.querySelectorAll('.step')), n = steps.length;
    var names = scene.querySelectorAll('.rail button');
    var strip = scene.querySelector('.strip');
    var words = steps.map(function (el) { return [el.querySelector('h3'), el.querySelector('p')]; });
    var frames = steps.map(function (el) { return el.querySelector('.frame'); });
    var mask = scene.querySelector('.mask'), masked = mask && mask.querySelector('img');
    var close = kind === 'zoom' && frames[0] && frames[0].querySelector('img');
    // The dial's window is drawn, not pictured: its tools, by the stop
    // each one arrives at and its turn among those that arrive with it.
    var win = scene.querySelector('[data-dial]');
    var tools = win ? Array.prototype.slice.call(win.querySelectorAll('[data-from]')) : [], turns = [];
    (function () {
      var seen = {};
      tools.forEach(function (el) {
        var from = +el.getAttribute('data-from');
        turns.push({ from: from, turn: seen[from] = (seen[from] || 0), of: 1 });
        seen[from]++;
      });
      turns.forEach(function (t) { t.of = seen[t.from]; });
    })();
    var near = -1, was = -1, primed = false, top = 0, span = 1, tall = 1, intro = 0.5, travel = 0;
    function measure() {
      tall = pin.offsetHeight;
      top = track.getBoundingClientRect().top + window.scrollY;
      span = Math.max(1, track.offsetHeight - tall);
      // The share of the track the headline takes: 0.8 of a screen, as the
      // stylesheet sizes it.
      intro = 0.8 * tall / span;
      if (strip) travel = Math.max(0, strip.scrollWidth - show.clientWidth);
    }
    // Where the scene stands among its steps: a whole number while a step
    // is held, and on its way to the next over the last of its stretch.
    function stand(q) {
      var x = q * n, i = Math.min(n - 1, Math.floor(x)), r = x - i, turn = 0.42;
      if (i >= n - 1) return n - 1;
      return i + smooth((r - (1 - turn)) / turn);
    }
    function draw(s) {
      if (Math.abs(s - was) < 0.0004) return;
      was = s;
      scene.style.setProperty('--at', s.toFixed(4));
      var by = Math.round(s);
      if (by !== near) {
        near = by;
        scene.setAttribute('data-at', by);
        names.forEach(function (el, k) { if (k === by) el.setAttribute('aria-current', 'step'); else el.removeAttribute('aria-current'); });
      }
      for (var k = 0; k < n; k++) {
        // A step's words leave before the next step's arrive.
        var w = smooth(1 - Math.abs(s - k) * 2).toFixed(3), lift = 'translate3d(0,' + ((k - s) * 22).toFixed(2) + 'px,0)';
        for (var j = 0; j < 2; j++) if (words[k][j]) { words[k][j].style.opacity = w; words[k][j].style.transform = lift; }
        // Its picture slides in from the right as the one before leaves by
        // the left: the two are never one on top of the other.
        if (kind === 'fade' && frames[k]) {
          frames[k].style.opacity = unit(2 - 2 * Math.abs(s - k)).toFixed(3);
          frames[k].style.transform = 'translate3d(' + ((k - s) * 106).toFixed(3) + '%,0,0)';
        }
      }
      if (kind === 'wipe' && mask) {
        var over = ((1 - unit(s)) * 100.5).toFixed(3);
        mask.style.transform = 'translate3d(-' + over + '%,0,0)';
        masked.style.transform = 'translate3d(' + over + '%,0,0)';
        mask.style.setProperty('--edge', Math.min(1, s * 30, (1 - s) * 30).toFixed(3));
      }
      if (close) {
        close.style.transform = 'scale(' + (1 + 1.15 * smooth(s / 0.72)).toFixed(4) + ')';
        if (frames[1]) frames[1].style.opacity = smooth((s - 0.6) / 0.4).toFixed(3);
      }
      if (win) {
        win.style.setProperty('--c', smooth(s).toFixed(4));
        win.style.setProperty('--b', smooth(s - 3).toFixed(4));
        // Each tool takes its place from below, and those above it make room.
        for (var t = tools.length - 1, under = 0; t >= 0; t--) {
          var it = turns[t], v = smooth((unit(s - it.from + 1) - it.turn * 0.5 / it.of) / 0.5);
          tools[t].style.opacity = v.toFixed(3);
          // The ones that came at this stop are lit until the next.
          tools[t].style.setProperty('--new', (v * unit(1 - (s - it.from))).toFixed(3));
          tools[t].style.transform = 'translate3d(' + ((v - 1) * 14).toFixed(2) + '%,' + (-under * 100).toFixed(2) + '%,0)';
          under += v;
        }
      }
    }
    function run(y) {
      // Its pictures are fetched before it is reached, so no step waits.
      if (!primed && y > top - 3 * tall) {
        primed = true;
        scene.querySelectorAll('img[loading=lazy]').forEach(function (img) { img.loading = 'eager'; });
      }
      if (y < top - tall || y > top + span + tall) return;
      var p = unit((y - top) / span), a = unit(p / intro), q = unit((p - intro) / (1 - intro)), up = smooth(a);
      title.style.opacity = (1 - smooth(a * 2.6)).toFixed(3);
      title.style.transform = 'translate3d(0,' + (-a * 96).toFixed(1) + 'px,0)';
      title.style.visibility = a > 0.4 ? 'hidden' : 'visible';
      show.style.opacity = smooth((a - 0.3) / 0.45).toFixed(3);
      show.style.transform = 'translate3d(0,' + ((1 - up) * 46).toFixed(2) + 'vh,0) scale(' + (0.9 + 0.1 * up).toFixed(4) + ')';
      show.style.visibility = a < 0.3 ? 'hidden' : 'visible';
      if (strip) strip.style.transform = 'translate3d(' + (-q * travel).toFixed(1) + 'px,0,0)';
      else draw(stand(q));
    }
    names.forEach(function (el, k) {
      el.addEventListener('click', function () {
        // The middle of the stretch where that step is held.
        var y = Math.round(top + (intro + (k + 0.29) / n * (1 - intro)) * span);
        if (glide) glide(y); else window.scrollTo(0, y);
      });
    });
    parts.push({ measure: measure, run: run });
  });

  // A scene's number counts up as it comes into view, and its bars grow
  // with it.
  if (moves) document.querySelectorAll('[data-stat]').forEach(function (box) {
    var figure = box.querySelector('[data-count]'), to = parseFloat(figure.getAttribute('data-count')), shown = to, top = 0;
    function measure() { top = box.getBoundingClientRect().top + window.scrollY; }
    function run(y) {
      if (y + H < top - H || y > top + H) return;
      var p = smooth((y + H * 0.9 - top) / (H * 0.55)), value = Math.round(to * p);
      box.style.setProperty('--in', p.toFixed(3));
      if (value !== shown) { shown = value; figure.textContent = value; }
    }
    parts.push({ measure: measure, run: run });
  });

  // Rows of words cross the screen as they pass through it, one row each way.
  if (moves) document.querySelectorAll('[data-drift]').forEach(function (box) {
    var rows = box.querySelectorAll('p'), top = 0, tall = 1, travel = [];
    function measure() {
      var r = box.getBoundingClientRect();
      top = r.top + window.scrollY; tall = r.height;
      travel = Array.prototype.map.call(rows, function (row) { return Math.max(0, row.scrollWidth - box.clientWidth); });
    }
    function run(y) {
      if (y + H < top - H || y > top + tall + H) return;
      var p = unit((y + H - top) / (H + tall));
      rows.forEach(function (row, k) { row.style.transform = 'translate3d(' + (-(k % 2 ? 1 - p : p) * travel[k]).toFixed(1) + 'px,0,0)'; });
    }
    parts.push({ measure: measure, run: run });
  });

  // Everything above follows the scroll a moment behind it and comes to
  // rest with it, so a jump in the scroll is never a jump on the page.
  if (parts.length) (function () {
    var live = false, settled = 0, eased = window.scrollY, before = 0;
    function tick(now) {
      var y = window.scrollY, dt = before ? Math.min(0.05, (now - before) / 1000) : 1 / 60;
      before = now;
      eased += (y - eased) * (1 - Math.exp(-dt / 0.07));
      if (Math.abs(y - eased) < 0.25) { eased = y; live = false; before = 0; }
      parts.forEach(function (part) { part.run(eased); });
      if (live) window.requestAnimationFrame(tick);
    }
    function ask() { if (!live) { live = true; window.requestAnimationFrame(tick); } }
    function measure() {
      H = window.innerHeight;
      eased = window.scrollY;
      parts.forEach(function (part) { part.measure(); part.run(eased); });
    }
    window.addEventListener('scroll', ask, { passive: true });
    window.addEventListener('resize', function () { window.clearTimeout(settled); settled = window.setTimeout(measure, 120); });
    window.addEventListener('load', measure);
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(measure);
    measure();
  })();

  // ——— The feather again, down the page. When the first screen lifts,
  // one feather is left behind: it falls beside the page the whole way,
  // rocking as the page is scrolled and crossing to the other side where
  // one section gives way to the next, and at the foot it comes down into
  // the train that opens there. It moves only when the page does.
  document.querySelectorAll('canvas[data-fall]').forEach(function (cv) {
    if (!cv.getContext || still) return;
    var marks = ['#tour', '#quiet', '#agents', '#themes', '#dial', '#more', '#switching', '#source', '#questions'].map(function (id) { return document.querySelector(id); }).filter(Boolean);
    var foot = document.querySelector('canvas[data-train]');
    var W = 0, H = 0, fh = 0, fw = 0, rest = 0, dim = 1, tops = [];
    var cur = null, running = false;
    function ease(t) { t = Math.min(1, Math.max(0, t)); return t * t * (3 - 2 * t); }
    function size() {
      W = document.documentElement.clientWidth; H = window.innerHeight;
      var dpr = Math.min(2, window.devicePixelRatio || 1);
      var tall = W >= 1100 ? 250 : W >= 720 ? 200 : 150;
      if (tall !== fh) {
        fh = tall; fw = fh * 0.5;
        MoyurTrain.feather(fh, dpr, function (one) {
          if (one.h !== fh) return;
          cv.width = one.canvas.width; cv.height = one.canvas.height;
          cv.style.width = one.w + 'px'; cv.style.height = one.h + 'px';
          cv.getContext('2d').drawImage(one.canvas, 0, 0);
        });
      }
      // Where it rests: in the margin beside the words where there is one,
      // and half off the edge where there isn't.
      var gutter = (W - Math.min(1120, W - 48)) / 2;
      rest = W / 2 - (W >= 1100 ? Math.max(gutter / 2, fw * 0.2) : 4);
      dim = W >= 1100 ? 1 : 0.5;
      measure();
    }
    function measure() {
      var y = window.scrollY;
      tops = marks.map(function (m) { return m.getBoundingClientRect().top + y; });
    }
    function aim() {
      var y = window.scrollY, line = y + H * 0.42, turns = 0;
      for (var i = 0; i < tops.length; i++) turns += ease((line - tops[i]) / (H * 0.6) + 0.5);
      var side = -Math.cos(Math.PI * turns);
      var out = { x: W / 2 + side * rest, y: H * 0.42 + Math.sin(y / 230) * H * 0.03, r: side * -12 + Math.sin(y / 170) * 9, a: dim, s: 1 };
      // The last stretch: across to the middle and down into the train.
      var max = document.documentElement.scrollHeight - H, end = ease((y - (max - H * 0.7)) / (H * 0.7));
      if (end > 0 && foot) {
        var box = foot.getBoundingClientRect();
        out.x += (box.left + box.width / 2 - out.x) * end;
        out.y += (box.top + box.height * 0.45 - out.y) * end;
        out.r *= 1 - end;
        out.s = 1 - 0.25 * end;
        out.a = dim * (1 - ease((end - 0.55) / 0.45));
      }
      return out;
    }
    function place() {
      cv.style.opacity = cur.a.toFixed(3);
      cv.style.transform = 'translate3d(' + (cur.x - fw / 2).toFixed(1) + 'px,' + (cur.y - fh / 2).toFixed(1) + 'px,0) rotate(' + (cur.r + cur.lean).toFixed(2) + 'deg) scale(' + cur.s.toFixed(3) + ')';
    }
    function frame() {
      running = false;
      var to = aim();
      if (!cur) { cur = to; cur.lean = 0; place(); return; }
      var dx = to.x - cur.x, dy = to.y - cur.y;
      cur.x += dx * 0.09; cur.y += dy * 0.12; cur.r += (to.r - cur.r) * 0.1; cur.a += (to.a - cur.a) * 0.2; cur.s += (to.s - cur.s) * 0.12;
      // It leans the way it is going.
      cur.lean += (Math.max(-55, Math.min(55, dx * 0.16)) - cur.lean) * 0.1;
      place();
      if (Math.abs(dx) > 0.4 || Math.abs(dy) > 0.4 || Math.abs(to.r - cur.r) > 0.1 || Math.abs(cur.lean) > 0.2 || Math.abs(to.a - cur.a) > 0.01) ask();
    }
    function ask() { if (!running) { running = true; window.requestAnimationFrame(frame); } }
    var settle = 0;
    window.addEventListener('scroll', function () { if (begun) ask(); }, { passive: true });
    window.addEventListener('resize', function () {
      window.clearTimeout(settle);
      settle = window.setTimeout(function () { if (begun) { size(); cur = null; ask(); } }, 150);
    });
    window.addEventListener('load', function () { if (fh) { measure(); ask(); } });
    // It is drawn when the page first moves: on the first screen it would
    // be hidden behind the train anyway.
    var begun = false;
    function begin() {
      if (begun) return;
      begun = true;
      window.removeEventListener('scroll', begin);
      size(); ask();
    }
    window.addEventListener('scroll', begin, { passive: true });
    if (window.scrollY > 0) begin();
  });
  document.querySelectorAll('canvas[data-train]').forEach(function (cv) {
    if (!cv.getContext) return;
    var g = cv.getContext('2d'), W = 0, H = 0, dpr = 1, sprite = null, list = [], began = 0, opened = false;
    function size() {
      dpr = Math.min(2, window.devicePixelRatio || 1);
      W = cv.clientWidth; H = cv.clientHeight;
      cv.width = Math.round(W * dpr); cv.height = Math.round(H * dpr);
      MoyurTrain.feather(Math.max(360, Math.min(640, H * 1.5)), dpr, function (one) {
        var first = !sprite;
        sprite = one;
        if (first) { if (still) draw(60); else window.requestAnimationFrame(frame); } else draw(60);
      });
      list = [];
      (W < 720 ? [[7, 1], [6, 0.8]] : [[11, 1], [10, 0.8]]).forEach(function (row, back) {
        for (var i = 0; i < row[0]; i++) {
          var u = i / (row[0] - 1) * 2 - 1;
          list.push({ a: u * (1.22 - back * 0.1), len: row[1] * (1 - 0.05 * u * u), back: back, wait: Math.abs(u) * 0.45 + back * 0.15 });
        }
      });
      list.sort(function (a, b) { return b.back - a.back || Math.abs(b.a) - Math.abs(a.a); });
    }
    function draw(t) {
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, W, H);
      if (!sprite) return;
      var R = Math.min(H * 1.5, W * 0.72), px = W / 2, py = H + R * 0.36;
      list.forEach(function (f) {
        var k = Math.min(1, Math.max(0, (t - f.wait) / 1.8));
        k = 1 - Math.pow(1 - k, 4);
        if (k <= 0) return;
        var scale = f.len * R / sprite.h * (0.6 + 0.4 * k);
        g.save();
        g.translate(px, py); g.rotate(f.a * k); g.scale(scale, scale);
        g.globalAlpha = k * (f.back ? 0.22 : 1);
        g.drawImage(sprite.canvas, -sprite.w / 2, -sprite.h, sprite.w, sprite.h);
        g.restore();
      });
    }
    function frame(now) {
      if (!began) began = now;
      var t = (now - began) / 1000;
      draw(t);
      if (t < 3.2) window.requestAnimationFrame(frame);
    }
    once(cv, function () { opened = true; size(); }, 0.25);
    var settled = 0;
    window.addEventListener('resize', function () {
      window.clearTimeout(settled);
      settled = window.setTimeout(function () { if (opened) { size(); draw(60); } }, 150);
    });
  });

  // ——— The download, kept in reach. A phone or a tablet can't open a
  // Mac's disk image, so there every download button sends the link on
  // through the device's own share sheet (or copies it), for the Mac.
  var far = /iPhone|iPad|iPod|Android/i.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
  var pill = document.querySelector('[data-pill]');
  if (far) root.classList.add('far');
  function send(el) {
    var url = window.location.origin + '/#download';
    function said(words) {
      var label = el.lastChild, was = label && label.nodeValue;
      if (!label || label.nodeType !== 3) return;
      label.nodeValue = ' ' + words;
      setTimeout(function () { label.nodeValue = was; }, 2200);
    }
    if (navigator.share) {
      navigator.share({ title: 'Moyur', text: 'Moyur, a calm browser for the Mac. Open this on your Mac to download it.', url: url }).catch(function () {});
    } else if (navigator.clipboard) {
      navigator.clipboard.writeText(url).then(function () { said('Link copied: open it on your Mac'); }, function () { said(url); });
    } else said(url);
  }
  if (far) {
    var shareIcon = pill && pill.querySelector('template[data-share-icon]');
    document.querySelectorAll('a[href$=".dmg"]').forEach(function (a) {
      a.removeAttribute('download');
      a.setAttribute('href', '/#download');
      if (a.classList.contains('button') && shareIcon) {
        a.textContent = '';
        a.appendChild(shareIcon.content.cloneNode(true));
        a.appendChild(document.createTextNode(' Send the link to my Mac'));
      }
      a.addEventListener('click', function (e) { e.preventDefault(); send(a); });
    });
  }
  if (pill) (function () {
    var button = pill.querySelector('[data-send]');
    if (button) button.addEventListener('click', function () { send(button); });
    pill.hidden = false;
    var hero = document.querySelector('.hero'), goal = document.getElementById('download');
    var tracks = moves ? Array.prototype.slice.call(document.querySelectorAll('[data-scene] .track')) : [];
    var open = [], shown = false, waiting = false;
    function measure() {
      var H = window.innerHeight;
      var after = hero ? hero.getBoundingClientRect().bottom + window.scrollY - H * 0.6 : H;
      var before = goal ? goal.getBoundingClientRect().top + window.scrollY - H * 0.85 : Infinity;
      // While a scene is held its rail is at the foot of the window: the
      // pill keeps out of the way from just before until the rail has gone.
      var held = tracks.map(function (t) {
        var top = t.getBoundingClientRect().top + window.scrollY;
        return [top - H * 0.25, top + t.offsetHeight - H + 160];
      }).sort(function (x, y) { return x[0] - y[0]; });
      // The stretches where it may show, less any too short to be worth
      // rising for: it would only blink.
      open = [];
      var from = after;
      held.concat([[before, Infinity]]).forEach(function (h) {
        if (h[0] - from > H * 0.8) open.push([from, Math.min(h[0], before)]);
        from = Math.max(from, h[1]);
      });
      check();
    }
    function check() {
      waiting = false;
      var y = window.scrollY, show = false;
      for (var k = 0; k < open.length; k++) if (y > open[k][0] && y < open[k][1]) show = true;
      if (show !== shown) { shown = show; pill.classList.toggle('shown', show); }
    }
    window.addEventListener('scroll', function () { if (!waiting) { waiting = true; window.requestAnimationFrame(check); } }, { passive: true });
    window.addEventListener('resize', measure);
    window.addEventListener('load', measure);
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(measure);
    measure();
  })();

  document.querySelectorAll('pre[data-copy]').forEach(function (pre) {
    var button = document.createElement('button');
    button.type = 'button';
    button.className = 'copy';
    button.textContent = 'Copy';
    button.addEventListener('click', function () {
      var text = pre.querySelector('code') ? pre.querySelector('code').innerText : pre.innerText;
      navigator.clipboard.writeText(text.trim()).then(function () {
        button.textContent = 'Copied';
        setTimeout(function () { button.textContent = 'Copy'; }, 1600);
      }, function () {});
    });
    pre.style.position = 'relative';
    pre.appendChild(button);
  });

  // The feedback form. Moyur's Send Feedback opens this page with its
  // details after the #, which never leaves this Mac for the server: they're
  // shown on the form, and go only if the box stays ticked when Send is
  // pressed. Sent from here, the page answers in place.
  var form = document.querySelector('form.feedback');
  if (form) {
    var given = new URLSearchParams(location.hash.slice(1));
    var kinds = form.querySelectorAll('input[name=kind]');
    var about = given.get('about');
    kinds.forEach(function (k) { if (k.value === about) k.checked = true; });
    if (given.get('site')) form.site.value = given.get('site').slice(0, 200);
    var shown = [];
    ['version', 'build', 'os', 'state'].forEach(function (name) {
      var value = (given.get(name) || '').slice(0, 80);
      form.elements[name].value = value;
    });
    if (given.get('version')) shown.push('Moyur ' + given.get('version') + (given.get('build') ? ', build ' + given.get('build') : ''));
    if (given.get('os')) shown.push('macOS ' + given.get('os'));
    if (given.get('state')) shown.push('Ads and trackers: ' + given.get('state'));
    if (shown.length) {
      var details = form.querySelector('.details');
      details.querySelector('.shown').textContent = shown.join(' · ');
      details.hidden = false;
    }
    if (given.has('about') || given.has('version')) history.replaceState(null, '', location.pathname);

    var status = form.querySelector('.status');
    var button = form.querySelector('button[type=submit]');
    var words = {
      empty: 'Write a few words first.',
      email: 'That email doesn’t look right. Check it, or leave it empty.',
      many: 'Too many messages just now. Try again in a few minutes.',
      origin: 'This form only sends from moyur.saswatasg.com.'
    };
    function say(text, bad) { status.textContent = text; status.classList.toggle('bad', !!bad); }
    form.addEventListener('submit', function (event) {
      event.preventDefault();
      form.message.removeAttribute('aria-invalid');
      form.email.removeAttribute('aria-invalid');
      if (form.message.value.trim().length < 3) {
        form.message.setAttribute('aria-invalid', 'true'); form.message.focus(); say(words.empty, true); return;
      }
      if (form.email.value && !form.email.checkValidity()) {
        form.email.setAttribute('aria-invalid', 'true'); form.email.focus(); say(words.email, true); return;
      }
      var body = {};
      new FormData(form).forEach(function (value, key) { body[key] = value; });
      body.details = form.details.checked ? 'on' : 'off';
      button.disabled = true;
      say('Sending…');
      var slow = setTimeout(function () { say('Still sending. It can take up to 20 seconds.'); }, 5000);
      fetch(form.action, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
        body: JSON.stringify(body)
      }).then(function (r) {
        return r.json().catch(function () { return {}; }).then(function (reply) { return { ok: r.ok && reply.ok, error: reply.error }; });
      }).then(function (result) {
        clearTimeout(slow);
        if (result.ok) {
          form.hidden = true;
          var sent = document.querySelector('.sent');
          sent.hidden = false;
          sent.focus();
          return;
        }
        button.disabled = false;
        if (result.error === 'email') form.email.setAttribute('aria-invalid', 'true');
        say(words[result.error] || 'It didn’t go through. Try again in a minute; what you wrote is still here.', true);
      }, function () {
        clearTimeout(slow);
        button.disabled = false;
        say('Couldn’t reach moyur.saswatasg.com. Check the connection and try again; what you wrote is still here.', true);
      });
    });
  }
})();

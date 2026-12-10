// moyur.saswatasg.com. The peacock's train on the first screen is drawn
// here, feather by feather; the demos play once when they come into view and
// then wait for a press; code can be copied; the feedback form sends in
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

  function rand(seed) {
    return function () {
      seed |= 0; seed = seed + 0x6D2B79F5 | 0;
      var t = Math.imul(seed ^ seed >>> 15, 1 | seed);
      t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
      return ((t ^ t >>> 14) >>> 0) / 4294967296;
    };
  }
  // One feather, drawn barb by barb: a thin bowed shaft, loose wisps low
  // on it, and near the tip a vane that closes round the eye. Every barb
  // fades out at its end, so the feather has no outline to look cut.
  function feather(h, dpr) {
    var w = h * 0.5, c = document.createElement('canvas');
    c.width = Math.ceil(w * dpr); c.height = Math.ceil(h * dpr);
    var d = c.getContext('2d'); d.scale(dpr, dpr); d.lineCap = 'round';
    var cx = w / 2, ey = h * 0.21, rx = w * 0.145, ry = rx * 1.32, r = rand(11);
    var top = ey - ry * 0.35, foot = h - 6, vane = ey + ry * 3;
    function ease(a, b, x) { var t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); }
    function blend(a, b, t) { return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t]; }
    var INDIGO = [27, 24, 116, 0.96], SHEEN = [58, 64, 176, 0.96], TEAL = [18, 150, 186, 0.94], AQUA = [34, 204, 216, 0.94],
        BRONZE = [178, 108, 40, 0.92], GOLD = [218, 164, 66, 0.9], LIME = [180, 196, 88, 0.84],
        GREEN = [44, 152, 98, 0.62], DEEP = [24, 108, 84, 0.42], TIP = [128, 142, 78, 0.2];
    function colour(x, y, t) {
      var dx = (x - cx) / rx, dy = (y - ey) / (y < ey ? ry * 0.94 : ry * 1.08), far = Math.sqrt(dx * dx + dy * dy);
      var px = dx / 0.46, py = (dy - 0.1) / 0.43;
      var pupil = Math.sqrt(px * px + py * py) + (dy > 0.28 ? Math.max(0, 0.5 - Math.abs(dx) * 3) * (dy - 0.28) * 1.4 : 0);
      var out = blend(DEEP, TIP, ease(0.35, 1, t));
      out = blend(GREEN, out, ease(1.12, 1.7, far));
      out = blend(LIME, out, ease(1.0, 1.12, far));
      out = blend(blend(BRONZE, GOLD, ease(0.62, 0.96, far)), out, ease(0.94, 1.02, far));
      out = blend(blend(TEAL, AQUA, ease(0.2, 0.6, far)), out, ease(0.58, 0.66, far));
      out = blend(blend(INDIGO, SHEEN, ease(0.5, -0.6, dy + dx * 0.4)), out, ease(0.94, 1.04, pupil));
      return out;
    }
    function shaft(y) { var s = (foot - y) / (foot - top); return cx + w * 0.045 * Math.sin(Math.PI * s) * (1 - s) * 2; }
    // The shaft, thinner and fainter as it climbs.
    for (var q = 0; q < 60; q++) {
      var ya = foot - (foot - top) * q / 60, yb = foot - (foot - top) * (q + 1) / 60;
      d.strokeStyle = 'rgba(232,222,186,' + (0.62 - 0.4 * q / 60) + ')'; d.lineWidth = 1.7 - q / 60;
      d.beginPath(); d.moveTo(shaft(ya), ya); d.lineTo(shaft(yb), yb); d.stroke();
    }
    var count = 760;
    for (var i = 0; i < count; i++) {
      var s = i / (count - 1), y0 = foot - s * (foot - top), inVane = y0 < vane;
      var k = inVane ? 1 - (y0 - top) / (vane - top) : 0, low = inVane ? 1 : (foot - y0) / (foot - vane);
      for (var side = -1; side <= 1; side += 2) {
        var chance = r(), size = r(), lean = r(), curl = r();
        if (inVane ? chance < 0.04 : chance > 0.05 + 0.5 * low * low * low) continue;
        var stray = inVane && size > 0.96;
        var len = inVane
          ? w * (0.3 + 0.17 * Math.sin(Math.PI * Math.min(1, k * 1.05))) * (1 - 0.34 * Math.pow(k, 3)) * (0.84 + 0.22 * size) * (stray ? 1.2 : 1)
          : w * (0.15 + 0.2 * low + 0.14 * size);
        var ang = inVane ? 1.04 - 0.98 * Math.pow(k, 1.6) * (0.55 + 0.45 * lean) + (lean - 0.5) * 0.08 : 0.72 + (lean - 0.5) * 0.34;
        var bend = inVane ? 0.34 + 0.26 * curl : -(0.2 + 0.5 * curl);
        var x0 = shaft(y0), yy = y0, strength = inVane ? (stray ? 0.5 : 0.9) : 0.3 + 0.4 * low;
        d.lineWidth = inVane ? 1.05 : 0.7;
        for (var j = 1; j <= 20; j++) {
          var t = j / 20, a = ang - bend * t * (inVane ? 1 : t);
          var x = shaft(y0) + side * Math.sin(a) * len * t, y = y0 - Math.cos(a) * len * t;
          var col = colour((x0 + x) / 2, (yy + y) / 2, t), fade = 1 - 0.94 * ease(0.6, 1, t);
          d.strokeStyle = 'rgba(' + (col[0] | 0) + ',' + (col[1] | 0) + ',' + (col[2] | 0) + ',' + (col[3] * strength * fade).toFixed(3) + ')';
          d.beginPath(); d.moveTo(x0, yy); d.lineTo(x, y); d.stroke();
          x0 = x; yy = y;
        }
      }
    }
    return { canvas: c, w: w, h: h };
  }

  // ——— The train. One feather is drawn once, barb by barb, into a picture
  // of its own; the train is that picture placed thirty-odd times round a
  // point below the screen. It opens when the page does, leans a little
  // toward the pointer, and folds as the page is scrolled and Moyur's window
  // comes up. Nothing is drawn unless something changed.
  var hero = document.querySelector('.hero');
  if (hero && hero.querySelector('canvas').getContext) (function () {
    var pin = hero.querySelector('.pin'), cv = hero.querySelector('canvas'), g = cv.getContext('2d');
    var shot = hero.querySelector('.window');
    var words = hero.querySelector('.copy');
    var W = 0, H = 0, dpr = 1, sprite = null, feathers = [], pinned = true;
    var began = 0, lean = 0, leaning = 0, p = 0, running = false;

    function size() {
      pinned = !still && window.getComputedStyle(pin).position === 'sticky';
      dpr = Math.min(2, window.devicePixelRatio || 1);
      W = cv.clientWidth; H = cv.clientHeight;
      cv.width = Math.round(W * dpr); cv.height = Math.round(cv.clientHeight * dpr);
      sprite = feather(Math.max(420, Math.min(900, (pinned ? H : 560) * 0.92)), dpr);
      feathers = [];
      (W < 720 ? [[9, 1], [8, 0.8]] : [[13, 1], [12, 0.8], [9, 0.6]]).forEach(function (row, at) {
        for (var i = 0; i < row[0]; i++) {
          var u = i / (row[0] - 1) * 2 - 1;
          feathers.push({ a: u * (1.3 - at * 0.1), len: row[1] * (1 - 0.06 * u * u), row: at, u: u, wait: Math.abs(u) * 0.5 + at * 0.18 });
        }
      });
      feathers.sort(function (a, b) { return b.row - a.row || Math.abs(b.u) - Math.abs(a.u); });
    }
    function draw(t) {
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, W, cv.clientHeight);
      var fold = Math.max(0, 1 - p / 0.7);
      fold = 1 - Math.pow(1 - fold, 2);
      if (fold <= 0) return;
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
      feathers.forEach(function (f) {
        var k = Math.min(1, Math.max(0, (t - 0.2 - f.wait) / 1.9));
        k = (1 - Math.pow(1 - k, 4)) * fold;
        if (k <= 0) return;
        var scale = f.len * R / sprite.h * (0.55 + 0.45 * k);
        g.save();
        g.translate(px, py);
        g.rotate(f.a * k + lean * 0.05 * (1 - Math.abs(f.u) * 0.4));
        g.scale(scale, scale);
        g.globalAlpha = k * [1, 0.2, 0.1][f.row];
        g.drawImage(sprite.canvas, -sprite.w / 2, -sprite.h, sprite.w, sprite.h);
        g.restore();
      });
      // The page's own dark over the middle, so the words can be read.
      if (!pinned) return;
      var shade = g.createRadialGradient(px, py, R * 0.2, px, py, R * 0.86);
      shade.addColorStop(0, 'rgba(5,13,11,.96)'); shade.addColorStop(0.66, 'rgba(5,13,11,.74)');
      shade.addColorStop(0.8, 'rgba(5,13,11,0)'); shade.addColorStop(1, 'rgba(5,13,11,0)');
      g.globalAlpha = 1; g.fillStyle = shade; g.fillRect(0, 0, W, cv.clientHeight);
      // …and a second, soft and wide, right behind them.
      var wx = W / 2, wy = words.offsetTop + words.offsetHeight * 0.46, wr = Math.min(W * 0.46, 560);
      g.save(); g.translate(wx, wy); g.scale(1, 0.5);
      var hush = g.createRadialGradient(0, 0, 0, 0, 0, wr);
      hush.addColorStop(0, 'rgba(5,13,11,.86)'); hush.addColorStop(0.55, 'rgba(5,13,11,.7)'); hush.addColorStop(1, 'rgba(5,13,11,0)');
      g.fillStyle = hush; g.fillRect(-wr, -wr, wr * 2, wr * 2); g.restore();
    }
    function frame(now) {
      running = false;
      if (!began) began = now;
      var t = still ? 60 : (now - began) / 1000;
      lean += (leaning - lean) * 0.06;
      draw(t);
      if (t < 3.6 || Math.abs(leaning - lean) > 0.002) ask();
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

  // ——— The same page, as sent and in Moyur: it wipes across once when it
  // comes into view, and its two buttons show either after that.
  document.querySelectorAll('.compare').forEach(function (box) {
    var buttons = box.querySelectorAll('.seg button'), pressed = false;
    function show(which) {
      box.setAttribute('data-show', which);
      buttons.forEach(function (b) { b.setAttribute('aria-pressed', String(b.getAttribute('data-show') === which)); });
    }
    buttons.forEach(function (b) {
      b.addEventListener('click', function () { pressed = true; show(b.getAttribute('data-show')); });
    });
    once(box.querySelector('.wipe'), function () {
      window.setTimeout(function () { if (!pressed) show('moyur'); }, still ? 0 : 900);
    }, 0.6);
  });

  // ——— An agent's session, a line at a time, up to the press that waits.
  // Allow and Don't answer it as Moyur's own card would.
  document.querySelectorAll('.session').forEach(function (box) {
    var lines = box.querySelectorAll('pre .l'), zoom = box.querySelector('.zoom');
    var notes = box.querySelectorAll('[data-said] [data-for]'), live = box.querySelector('[data-live]');
    var answers = box.querySelectorAll('[data-answer]'), again = box.querySelector('[data-again]');
    var waits = [0, 500, 700, 300, 200, 200, 700, 800], timers = [];
    // What is said under the session, and the line each answer adds, lie
    // in places kept for them: an answer never changes the page's length.
    function say(which) {
      notes.forEach(function (n) {
        var on = n.getAttribute('data-for') === which;
        n.classList.toggle('on', on);
        if (on && which !== 'first') live.textContent = n.textContent;
      });
    }
    function play() {
      timers.forEach(window.clearTimeout); timers = [];
      zoom.classList.remove('in');
      say('first');
      answers.forEach(function (b) { b.disabled = true; });
      again.classList.add('off'); again.disabled = true;
      var at = 0, n = 0;
      lines.forEach(function (line) {
        line.classList.remove('on');
        if (line.hasAttribute('data-if')) return;
        at += still ? 0 : (waits[n] || 300); n++;
        var last = line.classList.contains('wait');
        timers.push(window.setTimeout(function () {
          line.classList.add('on');
          if (last) { zoom.classList.add('in'); answers.forEach(function (b) { b.disabled = false; }); }
        }, at));
      });
    }
    answers.forEach(function (b) {
      b.addEventListener('click', function () {
        var which = b.getAttribute('data-answer');
        lines.forEach(function (line) {
          if (line.getAttribute('data-if') === which) line.classList.add('on');
        });
        say(which);
        answers.forEach(function (x) { x.disabled = true; });
        again.classList.remove('off'); again.disabled = false;
        zoom.classList.remove('in');
      });
    });
    again.addEventListener('click', play);
    answers.forEach(function (b) { b.disabled = true; });
    again.classList.add('off'); again.disabled = true;
    once(box, play, 0.35);
  });

  // ——— The window in each theme. It runs through a few by itself the first
  // time it's seen, and stops for good at a press.
  // ——— A picker: one or two rows of buttons, and the picture their
  // choices add up to. The pictures' addresses come in a block of JSON
  // beside it, keyed by the chosen values joined with a dash, and each is
  // fetched when it is first asked for. Seen for the first time, a picker
  // runs through a few choices by itself, unless something was pressed.
  document.querySelectorAll('[data-picker]').forEach(function (box) {
    var groups = Array.prototype.map.call(box.querySelectorAll('[data-group]'), function (g) { return g.querySelectorAll('button[data-value]'); });
    var data = box.querySelector('script[type="application/json"]'), pictures = {};
    try { pictures = JSON.parse(data.textContent); } catch (e) { return; }
    var layers = box.querySelectorAll('.stack img'), front = 0, turn = 0, pressed = false;
    var notes = box.querySelectorAll('[data-said] [data-for]'), live = box.querySelector('[data-live]'), extras = box.querySelectorAll('[data-go]'), room = box.closest('section');
    function chosen(g) {
      for (var i = 0; i < g.length; i++) if (g[i].getAttribute('aria-pressed') === 'true') return g[i];
      return g[0];
    }
    function show() {
      var picked = groups.map(chosen);
      var url = pictures[picked.map(function (b) { return b.getAttribute('data-value'); }).join('-')];
      var alt = picked.slice().reverse().map(function (b) { return b.getAttribute('data-alt') || ''; }).filter(Boolean).join(', ') + '.';
      picked.forEach(function (b) {
        if (b.getAttribute('data-says') && live && live.textContent !== b.getAttribute('data-says')) live.textContent = b.getAttribute('data-says');
        if (b.getAttribute('data-tint') && room) room.style.setProperty('--tint', b.getAttribute('data-tint'));
      });
      // Every note lies in the same place; only the chosen one shows.
      notes.forEach(function (n) {
        n.classList.toggle('on', picked.some(function (b) { return b.getAttribute('data-value') === n.getAttribute('data-for'); }));
      });
      if (!url) return;
      var mine = ++turn, old = layers[front], next = layers[1 - front];
      function swap() {
        if (mine !== turn) return;
        next.alt = alt; old.alt = '';
        old.classList.add('was'); old.classList.remove('on'); next.classList.remove('was'); next.classList.add('on');
        window.setTimeout(function () { old.classList.remove('was'); }, 520);
        front = 1 - front;
      }
      if (old.getAttribute('src') === url) { old.alt = alt; return; }
      if (next.getAttribute('src') === url && next.complete) { swap(); return; }
      next.onload = swap;
      next.src = url;
    }
    function pick(g, value) {
      g.forEach(function (b) { b.setAttribute('aria-pressed', String(b.getAttribute('data-value') === value)); });
      show();
    }
    groups.forEach(function (g) {
      g.forEach(function (b) {
        b.addEventListener('click', function () { pressed = true; pick(g, b.getAttribute('data-value')); });
      });
    });
    extras.forEach(function (x) {
      x.addEventListener('click', function () { pressed = true; pick(groups[0], x.getAttribute('data-go')); });
    });
    var tour = (box.getAttribute('data-tour') || '').split(' ').filter(Boolean);
    if (tour.length) once(box.querySelector('.stack'), function () {
      if (still) return;
      tour.forEach(function (value, n) {
        window.setTimeout(function () { if (!pressed) pick(groups[0], value); }, 1400 + n * 2200);
      });
    }, 0.6);
  });

  // ——— The short tour, and the wheel. One stage: Moyur's window, the
  // buttons that lay out its tabs, and the tabs themselves. The tour plays
  // by pressing those same buttons, then shows a few more pictures; press
  // a button yourself and it stops and the window is yours, until Resume
  // (or play) hands it back. It can be paused, a scene chosen, and the
  // captions read aloud in the visitor's own system voice.
  document.querySelectorAll('[data-film]').forEach(function (box) {
    var data;
    try { data = JSON.parse(box.querySelector('script[data-scenes]').textContent); } catch (e) { return; }
    var stack = box.querySelector('.stack'), lives = stack.querySelectorAll('img[data-live]'), frames = {};
    stack.querySelectorAll('img[data-frame]').forEach(function (f) { frames[f.getAttribute('data-frame')] = f; });
    var hows = box.querySelectorAll('[data-hows] button'), sites = box.querySelectorAll('[data-sites] button');
    var chapters = box.querySelectorAll('.chapters button'), captions = box.querySelectorAll('[data-captions] [data-key]');
    var play = box.querySelector('[data-play]'), voice = box.querySelector('[data-voice]'), resume = box.querySelector('[data-resume]');
    var wheel = box.querySelectorAll('[data-wheel] [data-for]'), live = box.querySelector('[data-live]');
    var LENGTH = 6000, scene = 0, at = 0, last = 0, step = -1, state = 'idle', driving = false;
    var shown = stack.querySelector('img.on'), turn = 0, how = 'side', site = 'wiki';
    var wants = !still, held = false, speaking = false, spokeAt = 0;
    var can = 'speechSynthesis' in window && 'SpeechSynthesisUtterance' in window;

    function reveal(next) {
      if (next === shown) return;
      var old = shown;
      old.classList.add('was'); old.classList.remove('on'); next.classList.remove('was'); next.classList.add('on');
      window.setTimeout(function () { old.classList.remove('was'); }, 520);
      shown = next;
    }
    function named(list, value) {
      for (var i = 0; i < list.length; i++) if (list[i].getAttribute('data-value') === value) return list[i];
      return null;
    }
    function pressed(list, value, tap) {
      list.forEach(function (b) {
        var on = b.getAttribute('data-value') === value;
        if (on && tap && b.getAttribute('aria-pressed') !== 'true') { b.classList.remove('tap'); void b.offsetWidth; b.classList.add('tap'); }
        b.setAttribute('aria-pressed', String(on));
      });
    }
    // The window, its tabs laid out one way and one tab in front. The two
    // layers take turns, each picture fetched when it is first asked for.
    function windowed(h, s, tap) {
      how = h; site = s;
      pressed(hows, h, tap); pressed(sites, s, tap);
      var url = data.pictures[h + '-' + s], mine = ++turn;
      if (!url) return;
      var alt = [named(sites, s), named(hows, h)].map(function (b) { return b ? b.getAttribute('data-alt') : ''; }).filter(Boolean).join(', ') + '.';
      if (shown.hasAttribute('data-live') && shown.getAttribute('src') === url) { shown.alt = alt; return; }
      var next = shown === lives[0] ? lives[1] : lives[0];
      function swap() { if (mine === turn) { next.alt = alt; reveal(next); } }
      if (next.getAttribute('src') === url && next.complete) { swap(); return; }
      next.onload = swap;
      next.src = url;
    }
    // One of the tour's other pictures. Each is the window with its column.
    function framed(name) {
      ++turn; how = 'side';
      pressed(hows, 'side'); pressed(sites, '');
      if (frames[name]) reveal(frames[name]);
    }
    // The captions lie in one place, so a longer one never moves the page.
    function note(key) {
      captions.forEach(function (c) {
        var on = c.getAttribute('data-key') === key;
        c.classList.toggle('on', on);
        if (on && live && live.textContent !== c.textContent) live.textContent = c.textContent;
      });
    }
    function status() {
      var key = driving ? 'driving' : state;
      wheel.forEach(function (w) { w.classList.toggle('on', w.getAttribute('data-for') === key); });
      resume.classList.toggle('off', !driving); resume.disabled = !driving;
      if (driving) box.setAttribute('data-driving', ''); else box.removeAttribute('data-driving');
    }
    function set(next) {
      state = next;
      box.setAttribute('data-state', next);
      play.setAttribute('aria-label', next === 'playing' ? 'Pause the tour' : next === 'ended' ? 'Play the tour again' : 'Play the tour');
      status();
    }
    function paint() {
      var steps = data.scenes[scene], n = Math.max(0, Math.min(steps.length - 1, Math.floor(at / LENGTH * steps.length)));
      if (n !== step) {
        step = n;
        if (steps[n][0] === 'live') windowed(steps[n][1], steps[n][2], state === 'playing'); else framed(steps[n][1]);
      }
      chapters.forEach(function (c, i) {
        c.style.setProperty('--t', i < scene ? 1 : i === scene ? Math.min(1, at / LENGTH).toFixed(3) : 0);
      });
    }
    function caption() {
      chapters.forEach(function (c, i) { if (i === scene) c.setAttribute('aria-current', 'true'); else c.removeAttribute('aria-current'); });
      note('scene-' + scene);
    }
    function words() { return chapters[scene].getAttribute('data-title') + '. ' + chapters[scene].getAttribute('data-line'); }
    function aloud() { return can && voice.getAttribute('aria-pressed') === 'true'; }
    function say() {
      if (!can) return;
      window.speechSynthesis.cancel();
      speaking = false;
      if (!aloud()) return;
      var spoken = new window.SpeechSynthesisUtterance(words());
      spoken.lang = 'en';
      spoken.onend = spoken.onerror = function () { speaking = false; };
      speaking = true; spokeAt = Date.now();
      window.speechSynthesis.speak(spoken);
    }
    function go(n) { scene = n; at = 0; step = -1; caption(); paint(); if (state === 'playing') say(); }
    function tick(now) {
      if (state !== 'playing') return;
      at = Math.min(LENGTH, at + Math.max(0, Math.min(100, now - last))); last = now;
      // Read aloud, a scene waits at its end for its sentence.
      if (speaking && Date.now() - spokeAt > 20000) speaking = false;
      if (at >= LENGTH && !speaking) {
        if (scene < chapters.length - 1) go(scene + 1);
        else { paint(); set('ended'); return; }
      }
      paint();
      window.requestAnimationFrame(tick);
    }
    function start() {
      if (state === 'playing') return;
      // Handed back, the tour takes its scene from the top.
      if (driving) { driving = false; at = 0; step = -1; caption(); }
      if (state === 'ended') { scene = 0; at = 0; step = -1; caption(); }
      var resumed = state === 'paused' && can && window.speechSynthesis.paused;
      set('playing');
      held = false;
      if (resumed) window.speechSynthesis.resume(); else if (at === 0) say();
      last = window.performance.now();
      window.requestAnimationFrame(tick);
    }
    function pause() {
      if (state !== 'playing') return;
      set('paused');
      if (can) window.speechSynthesis.pause();
    }
    // A press of your own: the tour stops where it is and the window is yours.
    function drive(h, s) {
      wants = false; held = false;
      if (state === 'playing') pause();
      if (can) { window.speechSynthesis.cancel(); speaking = false; }
      driving = true;
      status();
      windowed(h, s);
      note('how-' + h);
    }
    hows.forEach(function (b) { b.addEventListener('click', function () { drive(b.getAttribute('data-value'), site); }); });
    sites.forEach(function (b) { b.addEventListener('click', function () { drive(how, b.getAttribute('data-value')); }); });
    resume.addEventListener('click', function () { wants = true; start(); });
    play.addEventListener('click', function () {
      if (state === 'playing') { wants = false; pause(); } else { wants = true; start(); }
    });
    chapters.forEach(function (c, i) {
      c.addEventListener('click', function () {
        wants = true; driving = false;
        if (state === 'ended') set('paused');
        go(i);
        if (state !== 'playing') { at = 0; start(); }
      });
    });
    if (can) {
      voice.hidden = false;
      voice.addEventListener('click', function () {
        var on = voice.getAttribute('aria-pressed') !== 'true';
        voice.setAttribute('aria-pressed', String(on));
        if (on && state === 'playing') say();
        if (!on) { window.speechSynthesis.cancel(); speaking = false; }
      });
      window.addEventListener('pagehide', function () { window.speechSynthesis.cancel(); });
    }
    // In view it plays; out of view, or with the tab in the background, it waits.
    if ('IntersectionObserver' in window) new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting && wants && (state === 'idle' || held)) start();
        else if (!e.isIntersecting && state === 'playing') { pause(); held = true; }
      });
    }, { threshold: 0.5 }).observe(box.querySelector('.screen'));
    document.addEventListener('visibilitychange', function () {
      if (document.hidden && state === 'playing') { pause(); held = true; }
    });
    caption(); paint(); status();
  });

  // Numbers count up to themselves the first time they're seen.
  document.querySelectorAll('[data-count]').forEach(function (b) {
    var to = parseFloat(b.getAttribute('data-count'));
    if (still || !to) return;
    b.textContent = '0';
    once(b, function () {
      var from = null;
      function tick(now) {
        if (from === null) from = now;
        var t = Math.min(1, (now - from) / 1100), k = 1 - Math.pow(1 - t, 4);
        b.textContent = String(Math.round(to * k));
        if (t < 1) window.requestAnimationFrame(tick);
      }
      window.requestAnimationFrame(tick);
    }, 0.6);
  });

  // The feature cards pass by in two rows. Each row's cards are laid out
  // twice so the row can come round; Pause holds them, and so does the
  // pointer or the keyboard being among them.
  document.querySelectorAll('[data-rails]').forEach(function (rails) {
    var hold = document.querySelector('[data-hold]');
    if (still) { if (hold) hold.hidden = true; return; }
    rails.querySelectorAll('.track').forEach(function (track) {
      Array.prototype.slice.call(track.children).forEach(function (card) {
        var twin = card.cloneNode(true);
        twin.setAttribute('aria-hidden', 'true');
        track.appendChild(twin);
      });
    });
    rails.classList.add('run');
    if (hold) hold.addEventListener('click', function () {
      var held = rails.classList.toggle('held');
      hold.setAttribute('aria-pressed', String(held));
      hold.textContent = held ? 'Play' : 'Pause';
    });
  });

  // ——— The feather again, down the page. One is laid beside a heading
  // here and there, drawn once when it comes near and moving a little as
  // the page is scrolled; and at the foot of the page the train opens once
  // more, over the way out.
  var plumes = [];
  document.querySelectorAll('canvas[data-plume]').forEach(function (cv) {
    if (!cv.getContext) return;
    cv.style.setProperty('--turn', (parseFloat(cv.getAttribute('data-plume')) || 0) + 'deg');
    plumes.push(cv);
    once(cv, function () {
      var h = cv.clientHeight, dpr = Math.min(2, window.devicePixelRatio || 1);
      if (!h) return;
      var one = feather(h, dpr);
      cv.width = one.canvas.width; cv.height = one.canvas.height;
      cv.getContext('2d').drawImage(one.canvas, 0, 0);
      cv.classList.add('seen');
    });
  });
  if (plumes.length && !still) {
    var drifting = false;
    var drift = function () {
      drifting = false;
      plumes.forEach(function (cv) {
        var box = cv.parentNode.getBoundingClientRect();
        if (box.bottom < 0 || box.top > window.innerHeight) return;
        var k = (window.innerHeight - box.top) / (window.innerHeight + box.height) - 0.5;
        cv.style.setProperty('--drift', (k * -120).toFixed(1) + 'px');
        cv.style.setProperty('--sway', (k * 9).toFixed(2) + 'deg');
      });
    };
    window.addEventListener('scroll', function () {
      if (!drifting) { drifting = true; window.requestAnimationFrame(drift); }
    }, { passive: true });
    drift();
  }
  document.querySelectorAll('canvas[data-train]').forEach(function (cv) {
    if (!cv.getContext) return;
    var g = cv.getContext('2d'), W = 0, H = 0, dpr = 1, sprite = null, list = [], began = 0, opened = false;
    function size() {
      dpr = Math.min(2, window.devicePixelRatio || 1);
      W = cv.clientWidth; H = cv.clientHeight;
      cv.width = Math.round(W * dpr); cv.height = Math.round(H * dpr);
      sprite = feather(Math.max(360, Math.min(640, H * 1.5)), dpr);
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
    once(cv, function () {
      opened = true; size();
      if (still) draw(60); else window.requestAnimationFrame(frame);
    }, 0.25);
    var settled = 0;
    window.addEventListener('resize', function () {
      window.clearTimeout(settled);
      settled = window.setTimeout(function () { if (opened) { size(); draw(60); } }, 150);
    });
  });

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

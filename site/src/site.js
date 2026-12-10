// moyur.saswatasg.com. The peacock's train on the first screen is laid
// out here and drawn by train.js; one more falls beside the page as it is scrolled, and the
// window's story follows the scroll; the agent's session plays once when it
// comes into view and then waits for a press; code can be copied; the feedback form sends in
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

  // ——— The window's story. The window stays put while the page is
  // scrolled; the step at the reading line is the lit one, and the window
  // shows its picture and what it points at. Nothing here is pressed but
  // the chevron of the step whose tabs are hidden, which brings them back.
  document.querySelectorAll('[data-story]').forEach(function (box) {
    var data;
    try { data = JSON.parse(box.querySelector('script[type="application/json"]').textContent); } catch (e) { return; }
    var layers = box.querySelectorAll('.stack img'), front = 0, turn = 0;
    var steps = box.querySelectorAll('.steps li'), marks = box.querySelectorAll('.mark');
    var fold = box.querySelector('[data-fold]'), notes = fold.querySelectorAll('[data-for]'), live = box.querySelector('[data-live]');
    var foldAt = parseInt(fold.getAttribute('data-step'), 10), at = -1, back = false;
    var narrow = window.matchMedia('(max-width: 900px)');
    // Two layers take turns, so one picture fades into the next.
    function picture(p) {
      var mine = ++turn, old = layers[front], next = layers[1 - front];
      if (old.getAttribute('src').split('?')[0] === p.src.split('?')[0]) { old.alt = p.alt; return; }
      function swap() {
        if (mine !== turn) return;
        next.alt = p.alt; old.alt = '';
        old.classList.add('was'); old.classList.remove('on'); next.classList.remove('was'); next.classList.add('on');
        window.setTimeout(function () { old.classList.remove('was'); }, 520);
        front = 1 - front;
      }
      if (next.getAttribute('src') === p.src && next.complete) { swap(); return; }
      next.onload = swap;
      next.src = p.src;
    }
    function paint() {
      var folded = at === foldAt;
      picture(folded && back ? data.fold : data.steps[at]);
      steps.forEach(function (s, i) { s.classList.toggle('on', i === at); });
      marks.forEach(function (m) { m.classList.toggle('on', parseInt(m.getAttribute('data-step'), 10) === at); });
      fold.classList.toggle('on', folded); fold.disabled = !folded;
      fold.setAttribute('aria-pressed', String(back));
      notes.forEach(function (n) { n.classList.toggle('on', n.getAttribute('data-for') === (back ? 'shown' : 'hidden')); });
    }
    fold.addEventListener('click', function () {
      back = !back;
      paint();
      live.textContent = back ? 'The tabs are back, in a row across the top.' : 'The tabs are hidden, and the page has the whole window.';
    });
    var asked = false;
    function read() {
      asked = false;
      var line = window.innerHeight * (narrow.matches ? 0.64 : 0.5), best = 0, least = Infinity;
      steps.forEach(function (s, i) {
        var r = s.getBoundingClientRect(), gap = line < r.top ? r.top - line : line > r.bottom ? line - r.bottom : 0;
        if (gap < least) { least = gap; best = i; }
      });
      if (best !== at) { at = best; paint(); }
    }
    function ask() { if (!asked) { asked = true; window.requestAnimationFrame(read); } }
    window.addEventListener('scroll', ask, { passive: true });
    window.addEventListener('resize', ask);
    read();
    // The pictures to come are fetched as the story nears.
    once(box, function () {
      data.steps.concat([data.fold]).forEach(function (p) { var i = new window.Image(); i.src = p.src; });
    });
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

  // ——— The feather again, down the page. When the first screen lifts,
  // one feather is left behind: it falls beside the page the whole way,
  // rocking as the page is scrolled and crossing to the other side where
  // one section gives way to the next, and at the foot it comes down into
  // the train that opens there. It moves only when the page does.
  document.querySelectorAll('canvas[data-fall]').forEach(function (cv) {
    if (!cv.getContext || still) return;
    var marks = ['#tour', '#shield', '#agents', '#themes', '#features', '#source', '#questions'].map(function (id) { return document.querySelector(id); }).filter(Boolean);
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
  // Pay what you want. The page asks the site's own function for a checkout
  // at the chosen price; only then is Paddle's script fetched, and its
  // checkout opens over the page. When Paddle says it's paid, the thank-you
  // takes the form's place.
  var pay = document.querySelector('form[data-pay]');
  if (pay) (function () {
    var box = pay.parentNode, status = pay.querySelector('.status'), go = pay.querySelector('button');
    var own = pay.querySelector('input[name=own]'), ownPick = pay.querySelector('input[value=own]');
    var least = Number(own.min), most = Number(own.max), loaded = null;
    function say(words, bad) { status.textContent = words; status.classList.toggle('bad', !!bad); }
    own.addEventListener('focus', function () { ownPick.checked = true; });
    own.addEventListener('input', function () { ownPick.checked = true; own.removeAttribute('aria-invalid'); });
    function chosen() {
      var pick = pay.querySelector('input[name=pick]:checked');
      if (!pick) return NaN;
      return pick.value === 'own' ? Number(own.value) : Number(pick.value);
    }
    function paddle() {
      if (loaded) return loaded;
      loaded = new Promise(function (done, fail) {
        var s = document.createElement('script');
        s.src = 'https://cdn.paddle.com/paddle/v2/paddle.js';
        s.onload = function () { window.Paddle ? done(window.Paddle) : fail(); };
        s.onerror = function () { loaded = null; fail(); };
        document.head.appendChild(s);
      });
      return loaded;
    }
    var started = false;
    pay.addEventListener('submit', function (ev) {
      ev.preventDefault();
      var amount = chosen();
      if (!Number.isInteger(amount) || amount < least || amount > most) {
        if (ownPick.checked) own.setAttribute('aria-invalid', 'true');
        say('Pick an amount, or enter whole dollars from ' + least + ' to ' + most + '.', true);
        return;
      }
      go.disabled = true; say('Opening Paddle’s checkout…');
      fetch('/api/checkout', { method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify({ amount: amount }) })
        .then(function (r) { return r.json().catch(function () { return {}; }); })
        .then(function (a) {
          if (!a.ok) throw new Error(a.error || 'paddle');
          return paddle().then(function (P) {
            if (!started) {
              started = true;
              if (a.sandbox) P.Environment.set('sandbox');
              P.Initialize({
                token: a.token,
                checkout: { settings: { displayMode: 'overlay', theme: 'dark' } },
                eventCallback: function (e) {
                  if (e && e.name === 'checkout.completed') {
                    box.classList.add('done');
                    box.querySelector('.thanks').removeAttribute('aria-hidden');
                    pay.setAttribute('aria-hidden', 'true');
                    box.querySelector('.thanks').focus({ preventScroll: true });
                  }
                  if (e && e.name === 'checkout.closed') say('');
                }
              });
            }
            P.Checkout.open({ transactionId: a.transaction });
            say('');
          });
        })
        .catch(function (err) {
          var why = err && err.message;
          say(why === 'off' ? 'Paying isn’t open yet. Moyur is free to download meanwhile.'
            : why === 'busy' ? 'Too many tries just now. Wait a minute and try again.'
            : 'Paddle’s checkout didn’t open. Try again in a minute.', true);
        })
        .then(function () { go.disabled = false; });
    });
  })();
})();

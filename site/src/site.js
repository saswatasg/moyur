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

    function rand(seed) {
      return function () {
        seed |= 0; seed = seed + 0x6D2B79F5 | 0;
        var t = Math.imul(seed ^ seed >>> 15, 1 | seed);
        t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t;
        return ((t ^ t >>> 14) >>> 0) / 4294967296;
      };
    }
    function feather(h) {
      var w = h * 0.36, c = document.createElement('canvas');
      c.width = Math.ceil(w * dpr); c.height = Math.ceil(h * dpr);
      var d = c.getContext('2d'); d.scale(dpr, dpr); d.lineCap = 'round';
      var cx = w / 2, ey = h * 0.135, rx = w * 0.25, ry = rx * 1.22, r = rand(11);
      function colour(x, y, t) {
        var dx = (x - cx) / rx, dy = (y - ey) / ry, far = Math.sqrt(dx * dx + dy * dy);
        var px = dx / 0.44, py = (dy - 0.12) / 0.42;
        var pupil = Math.sqrt(px * px + py * py) + (dy > 0.3 ? Math.max(0, 0.5 - Math.abs(dx) * 3) * (dy - 0.3) : 0);
        if (pupil < 1) return [30, 34, 132, 0.95];
        if (far < 0.66) return [22, 186 + 30 * (1 - far), 214, 0.92];
        if (far < 0.96) return [190 + 20 * (far - 0.66), 124, 44, 0.9];
        if (far < 1.1) return [196, 196, 86, 0.8];
        return [28 + 70 * t, 140 - 20 * t, 104 - 30 * t, 0.2 + Math.max(0, 1 - t) * 0.45];
      }
      d.strokeStyle = 'rgba(226,214,170,.55)'; d.lineWidth = 1.2;
      d.beginPath(); d.moveTo(cx, h); d.lineTo(cx, ey + ry * 0.5); d.stroke();
      var tip = ey - ry * 1.55, count = 520;
      for (var i = 0; i < count; i++) {
        var s = i / (count - 1), y0 = h - s * (h - tip - 6) - 6, upper = s > 0.6;
        if (!upper && r() < 0.74) continue;
        for (var side = -1; side <= 1; side += 2) {
          var k = upper ? (s - 0.6) / 0.4 : 0;
          var len = upper ? w * (0.26 + 0.36 * Math.sin(Math.PI * Math.min(1, k * 1.08)) + 0.05 * r()) * (1 - 0.6 * Math.pow(k, 6)) : w * (0.2 + 0.3 * r());
          var ang = (upper ? 0.66 - 0.4 * k : 0.62) + (r() - 0.5) * 0.12, bend = 0.5 + 0.3 * r();
          var x0 = cx, yy = y0;
          for (var j = 1; j <= 22; j++) {
            var t = j / 22, a = ang - bend * t * 0.75;
            var x = cx + side * Math.sin(a) * len * t, y = y0 - Math.cos(a) * len * t * (0.92 + 0.3 * t);
            var col = colour((x0 + x) / 2, (yy + y) / 2, t);
            d.strokeStyle = 'rgba(' + (col[0] | 0) + ',' + (col[1] | 0) + ',' + (col[2] | 0) + ',' + col[3] * (upper ? 0.82 : 0.4) + ')';
            d.lineWidth = upper ? 0.95 : 0.7;
            d.beginPath(); d.moveTo(x0, yy); d.lineTo(x, y); d.stroke();
            x0 = x; yy = y;
          }
        }
      }
      return { canvas: c, w: w, h: h };
    }
    function size() {
      pinned = !still && window.getComputedStyle(pin).position === 'sticky';
      dpr = Math.min(2, window.devicePixelRatio || 1);
      W = cv.clientWidth; H = cv.clientHeight;
      cv.width = Math.round(W * dpr); cv.height = Math.round(cv.clientHeight * dpr);
      sprite = feather(Math.max(420, Math.min(900, (pinned ? H : 560) * 0.92)));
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
    var says = box.querySelector('[data-says]'), first = says.textContent;
    var answers = box.querySelectorAll('[data-answer]'), again = box.querySelector('[data-again]');
    var waits = [0, 500, 700, 300, 200, 200, 700, 800], timers = [];
    var words = {
      yes: 'Allowed, this once. The press goes through, and the next one that could pay asks again.',
      no: 'Refused. Nothing was pressed, and the agent is told you said no.'
    };
    function play() {
      timers.forEach(window.clearTimeout); timers = [];
      zoom.classList.remove('in');
      says.textContent = first;
      answers.forEach(function (b) { b.disabled = true; });
      again.hidden = true;
      var at = 0, n = 0;
      lines.forEach(function (line) {
        line.classList.remove('on');
        if (line.hasAttribute('data-if')) { line.hidden = true; return; }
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
          if (line.getAttribute('data-if') === which) { line.hidden = false; void line.offsetWidth; line.classList.add('on'); }
        });
        says.textContent = words[which];
        answers.forEach(function (x) { x.disabled = true; });
        again.hidden = false;
        zoom.classList.remove('in');
      });
    });
    again.addEventListener('click', play);
    answers.forEach(function (b) { b.disabled = true; });
    again.hidden = true;
    once(box, play, 0.35);
  });

  // ——— The window in each theme. It runs through a few by itself the first
  // time it's seen, and stops for good at a press.
  document.querySelectorAll('.themes').forEach(function (box) {
    var chips = box.querySelectorAll('.chips button'), pictures = box.querySelectorAll('.stack img'), pressed = false;
    function wear(id) {
      chips.forEach(function (c) { c.setAttribute('aria-pressed', String(c.getAttribute('data-theme') === id)); });
      // The new picture comes up over the old one, which leaves once it's covered.
      pictures.forEach(function (i) {
        var now = i.getAttribute('data-theme') === id;
        if (i.classList.contains('on') && !now) {
          i.classList.add('was');
          window.setTimeout(function () { i.classList.remove('was'); }, 520);
        }
        if (now) i.classList.remove('was');
        i.classList.toggle('on', now);
      });
    }
    chips.forEach(function (c) {
      c.addEventListener('click', function () { pressed = true; wear(c.getAttribute('data-theme')); });
    });
    once(box.querySelector('.stack'), function () {
      if (still) return;
      ['holi', 'karuna', 'ajrakh', 'chai', 'moyur'].forEach(function (id, n) {
        window.setTimeout(function () { if (!pressed) wear(id); }, 900 + n * 1100);
      });
    }, 0.6);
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
      });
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
    var siteField = form.querySelector('.site-field');
    var kinds = form.querySelectorAll('input[name=kind]');
    function showSite() {
      var kind = form.querySelector('input[name=kind]:checked');
      siteField.classList.toggle('on', !!kind && kind.value === 'site' || !!form.site.value);
    }
    var about = given.get('about');
    kinds.forEach(function (k) {
      if (k.value === about) k.checked = true;
      k.addEventListener('change', showSite);
    });
    if (given.get('site')) form.site.value = given.get('site').slice(0, 200);
    showSite();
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

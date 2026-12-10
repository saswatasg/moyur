// The peacock's feather, and the train on the first screen made of it.
// The page loads this as a script for the feathers it draws itself; for
// the first screen it runs it again as a worker, which draws the train on
// a canvas handed over to it, so the page stays free while it opens.
(function (scope) {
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
  // It is drawn a few hundred barbs at a time, between which the page is
  // free to answer, and handed to `done` when it is whole. The same size
  // is drawn only once.
  var drawn = {};
  function surface(w, h) {
    if (typeof document !== 'undefined') { var c = document.createElement('canvas'); c.width = w; c.height = h; return c; }
    return new OffscreenCanvas(w, h);
  }
  function feather(h, dpr, done) {
    var key = h + '@' + dpr;
    if (drawn[key] && drawn[key].whole) { done(drawn[key].whole); return; }
    if (drawn[key]) { drawn[key].waiting.push(done); return; }
    drawn[key] = { waiting: [done] };
    var w = h * 0.5, c = surface(Math.ceil(w * dpr), Math.ceil(h * dpr));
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
    var count = 760, i = 0;
    function some() {
    var until = scope.performance.now() + 12;
    for (; i < count && scope.performance.now() < until; i++) {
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
    if (i < count) { scope.setTimeout(some, 0); return; }
    var whole = drawn[key].whole = { canvas: c, w: w, h: h };
    drawn[key].waiting.forEach(function (f) { f(whole); });
    drawn[key].waiting = [];
    }
    some();
  }


  // The train, as the page has laid it out in `s`: each feather placed
  // round a point below the screen, then the page's own dark over the
  // middle so the words can be read.
  function paint(g, sprite, feathers, s) {
    g.setTransform(s.dpr, 0, 0, s.dpr, 0, 0);
    g.clearRect(0, 0, s.W, s.H);
    if (!sprite || s.fold <= 0) return;
    feathers.forEach(function (f) {
      var k = Math.min(1, Math.max(0, (s.t - 0.2 - f.wait) / 1.9));
      k = (1 - Math.pow(1 - k, 4)) * s.fold;
      if (k <= 0) return;
      var scale = f.len * s.R / sprite.h * (0.55 + 0.45 * k);
      g.save();
      g.translate(s.px, s.py);
      g.rotate(f.a * k + s.lean * 0.05 * (1 - Math.abs(f.u) * 0.4));
      g.scale(scale, scale);
      g.globalAlpha = k * [1, 0.2, 0.1][f.row];
      g.drawImage(sprite.canvas, -sprite.w / 2, -sprite.h, sprite.w, sprite.h);
      g.restore();
    });
    if (!s.pinned) return;
    var shade = g.createRadialGradient(s.px, s.py, s.R * 0.2, s.px, s.py, s.R * 0.86);
    shade.addColorStop(0, 'rgba(5,13,11,.96)'); shade.addColorStop(0.66, 'rgba(5,13,11,.74)');
    shade.addColorStop(0.8, 'rgba(5,13,11,0)'); shade.addColorStop(1, 'rgba(5,13,11,0)');
    g.globalAlpha = 1; g.fillStyle = shade; g.fillRect(0, 0, s.W, s.H);
    // …and a second, soft and wide, right behind them.
    g.save(); g.translate(s.wx, s.wy); g.scale(1, 0.5);
    var hush = g.createRadialGradient(0, 0, 0, 0, 0, s.wr);
    hush.addColorStop(0, 'rgba(5,13,11,.86)'); hush.addColorStop(0.55, 'rgba(5,13,11,.7)'); hush.addColorStop(1, 'rgba(5,13,11,0)');
    g.fillStyle = hush; g.fillRect(-s.wr, -s.wr, s.wr * 2, s.wr * 2); g.restore();
  }
  scope.MoyurTrain = { feather: feather, paint: paint };

  // As a worker: the canvas comes first, then its size, then a scene for
  // each frame; each is answered when it is drawn, so frames never queue.
  if (typeof document === 'undefined' && typeof scope.postMessage === 'function') {
    var g = null, cv = null, sprite = null, feathers = [], tall = 0;
    scope.onmessage = function (e) {
      var m = e.data;
      if (m.canvas) { cv = m.canvas; g = cv.getContext('2d'); return; }
      if (m.size) {
        cv.width = m.size.w; cv.height = m.size.h; feathers = m.size.feathers;
        var want = tall = m.size.tall;
        feather(want, m.size.dpr, function (one) {
          if (want !== tall) return;
          sprite = one; scope.postMessage({ ready: true });
        });
        return;
      }
      if (m.scene) { paint(g, sprite, feathers, m.scene); scope.postMessage({ drawn: true }); }
    };
  }
})(self);

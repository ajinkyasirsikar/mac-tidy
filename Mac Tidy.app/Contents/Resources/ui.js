// Mac Tidy — native window UI (JavaScript for Automation + Cocoa).
// Usage: osascript -l JavaScript ui.js <message|checklist|progress> '<json>'
ObjC.import('Cocoa');

var RESULT = -1, BOXES = [], ITEMS = [], TOTAL = null, PRIMARY = null, CFG = {}, IS_LIST = false;
// Windows are ordinary (not modal), so Mac Tidy goes behind other apps like any app.
var DONE = false, SERVER_MODE = false, SHOWN_ONCE = false, MODAL = false;

// Read tick state straight from the checkboxes (never from cached counts)
function ticked() {
  var out = [];
  for (var i = 0; i < BOXES.length; i++) {
    if (Number(BOXES[i].state) === 1 && !ITEMS[i].disabled) out.push(i);
  }
  return out;
}

function hr(k) {
  if (k >= 1048576) return (k / 1048576).toFixed(1) + ' GB';
  if (k >= 1024) return Math.round(k / 1024) + ' MB';
  return k + ' KB';
}

ObjC.registerSubclass({
  name: 'MacTidyTarget',
  methods: {
    'pressed:': { types: ['void', ['id']], implementation: function (s) {
      var tag = Number(s.tag);
      if (IS_LIST && tag === 1 && !CFG.allowEmpty && ticked().length === 0) {
        $.NSBeep(); if (TOTAL) TOTAL.stringValue = 'Tick at least one item first'; return;
      }
      RESULT = tag; DONE = true;
      if (MODAL) $.NSApplication.sharedApplication.stopModal; } },
    'toggled:': { types: ['void', ['id']], implementation: function (s) { refresh(); } },
    'quitApp:': { types: ['void', ['id']], implementation: function (s) { onQuit(); } },
    'selectAll:': { types: ['void', ['id']], implementation: function (s) {
      BOXES.forEach(function (b) { if (b.enabled) b.state = 1; }); refresh(); } },
    'selectNone:': { types: ['void', ['id']], implementation: function (s) {
      BOXES.forEach(function (b) { if (b.enabled) b.state = 0; }); refresh(); } }
  }
});
var TARGET = $.MacTidyTarget.alloc.init;

// Command-Q. Classic windows: close and report QUIT. The Mac Tidy app (server.js) replaces this.
var onQuit = function () { RESULT = -99; DONE = true; if (MODAL) $.NSApplication.sharedApplication.stopModal; };
function addQuitKey(view) {
  var q = $.NSButton.buttonWithTitleTargetAction('', TARGET, 'quitApp:');
  q.keyEquivalent = 'q'; q.keyEquivalentModifierMask = 1048576;   // Command
  q.transparent = true; q.bordered = false;
  q.frame = $.NSMakeRect(0, 0, 1, 1);
  view.addSubview(q);
}

function refresh() {
  var t = ticked(), n = t.length, k = 0, avail = 0;
  for (var i = 0; i < BOXES.length; i++) if (!ITEMS[i].disabled) avail++;
  t.forEach(function (j) { k += (ITEMS[j].kb || 0); });
  if (TOTAL) TOTAL.stringValue = n + ' of ' + avail + ' selected' + (k > 0 ? '  ·  ' + hr(k) : '');
  if (PRIMARY) {
    if (CFG.showSize) PRIMARY.title = k > 0 ? CFG.primary + ' ' + hr(k) : CFG.primary;
  }
}

function txt(s, size, o) {
  o = o || {};
  var l = o.wrap ? $.NSTextField.wrappingLabelWithString(s) : $.NSTextField.labelWithString(s);
  l.font = o.bold ? $.NSFont.boldSystemFontOfSize(size) : $.NSFont.systemFontOfSize(size);
  if (o.secondary) l.textColor = $.NSColor.secondaryLabelColor;
  if (o.accent) l.textColor = $.NSColor.controlAccentColor;
  if (o.align) l.alignment = o.align;          // 1 = right, 2 = center
  if (!o.wrap) l.lineBreakMode = 4;            // truncate tail
  return l;
}

function measure(s, size, w, bold) {
  if (!s) return 0;
  var l = txt(s, size, { wrap: true, bold: bold });
  l.preferredMaxLayoutWidth = w;
  return Math.ceil(l.fittingSize.height) + 2;
}

function makeWindow(W, H) {
  var mask = 1 | 32768;                        // titled | full-size content
  var win = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer($.NSMakeRect(0, 0, W, H), mask, 2, false);
  win.titlebarAppearsTransparent = true;
  win.titleVisibility = 1;
  win.movableByWindowBackground = true;
  win.title = 'Mac Tidy';
  var fx = $.NSVisualEffectView.alloc.initWithFrame($.NSMakeRect(0, 0, W, H));
  fx.material = 21; fx.blendingMode = 0; fx.state = 1;   // under-window, behind-window, active
  win.contentView = fx;
  addQuitKey(fx);
  win.center;
  return win;
}

// Header: icon + title + subtitle. Returns its height.
var ICON = 56, HX = 24 + 56 + 16;
function headerHeight(W) {
  var subH = measure(CFG.subtitle, 13, W - HX - 24);
  return Math.max(ICON, 26 + (subH ? 4 + subH : 0));
}
function placeHeader(v, W, top) {
  var hh = headerHeight(W), subH = measure(CFG.subtitle, 13, W - HX - 24);
  if (CFG.icon) {
    var img = $.NSImage.alloc.initWithContentsOfFile(CFG.icon);
    if (img && !img.isNil()) {
      var iv = $.NSImageView.imageViewWithImage(img);
      iv.imageScaling = 3;                     // proportionally up or down
      iv.frame = $.NSMakeRect(24, top - (hh + ICON) / 2, ICON, ICON);
      v.addSubview(iv);
    }
  }
  var block = 26 + (subH ? 4 + subH : 0), ty = top - (hh - block) / 2;
  var t = txt(CFG.title || 'Mac Tidy', 20, { bold: true });
  t.frame = $.NSMakeRect(HX, ty - 26, W - HX - 24, 26); v.addSubview(t);
  if (subH) {
    var s = txt(CFG.subtitle, 13, { wrap: true, secondary: true });
    s.preferredMaxLayoutWidth = W - HX - 24;
    s.frame = $.NSMakeRect(HX, ty - 30 - subH, W - HX - 24, subH); v.addSubview(s);
  }
  return hh;
}

// Buttons, right-aligned, left-to-right order. Returns the button objects.
function placeButtons(v, W, y, titles, primaryIdx, cancelIdx) {
  var x = W - 24, made = [];
  for (var i = titles.length - 1; i >= 0; i--) {
    var b = $.NSButton.buttonWithTitleTargetAction(titles[i], TARGET, 'pressed:');
    b.tag = i; b.bezelStyle = 1; b.controlSize = 3;
    b.sizeToFit;
    var bw = Math.max(b.frame.size.width + 14, 96), bh = b.frame.size.height;
    x -= bw; b.frame = $.NSMakeRect(x, y, bw, bh); x -= 10;
    if (i === primaryIdx) b.keyEquivalent = '\r';
    else if (i === cancelIdx) b.keyEquivalent = '\u001b';
    v.addSubview(b); made[i] = b;
  }
  return made;
}

// Show a window at normal level. Only take focus when Mac Tidy is already the app
// you're using (or it's the first window); otherwise wait behind and bounce the Dock icon.
function present(app, win) {
  try { win.level = 0; } catch (e) {}              // normal window level, never floating
  var quiet = false;
  try { quiet = SERVER_MODE && SHOWN_ONCE && !app.active; } catch (e) {}
  if (quiet) {
    try { win.orderBack(null); win.makeKeyWindow; app.requestUserAttention(10); }   // one Dock bounce
    catch (e) { quiet = false; }
  }
  if (!quiet) { app.activateIgnoringOtherApps(true); win.makeKeyAndOrderFront(null); }
  SHOWN_ONCE = true;
}
// Wait for a button. Preferred: an ordinary window (goes behind other apps). If that
// event loop can't run for any reason, fall back to the classic modal session.
function runModal(app, win) {
  DONE = false; MODAL = false;
  present(app, win);
  try {
    var mask = 4294967295;                         // all common event types; safe as a JS number
    while (!DONE) {
      var ev = app.nextEventMatchingMaskUntilDateInModeDequeue(mask, $.NSDate.dateWithTimeIntervalSinceNow(0.25), $.NSDefaultRunLoopMode, true);
      if (ev && !ev.isNil()) app.sendEvent(ev);
    }
  } catch (e) {
    if (!DONE) { MODAL = true; app.runModalForWindow(win); MODAL = false; }
  }
  win.orderOut(null);
}

// ---- Modes -----------------------------------------------------------------
function message(app) {
  var W = 520, pad = 24, top = 52;
  var headH = headerHeight(W);
  var bigH = CFG.big ? 42 : 0;
  var bodyH = measure(CFG.body, 13, W - 2 * pad);
  var H = top + headH + (bigH ? 18 + bigH : 0) + (bodyH ? 18 + bodyH : 0) + 26 + 34 + 22;
  var win = makeWindow(W, H), v = win.contentView, y = H - top;
  placeHeader(v, W, y); y -= headH;
  if (bigH) {
    y -= 18;
    var b = txt(CFG.big, 32, { bold: true, accent: true });
    b.frame = $.NSMakeRect(pad, y - bigH, W - 2 * pad, bigH); v.addSubview(b); y -= bigH;
  }
  if (bodyH) {
    y -= 18;
    var l = txt(CFG.body, 13, { wrap: true });
    l.preferredMaxLayoutWidth = W - 2 * pad;
    l.frame = $.NSMakeRect(pad, y - bodyH, W - 2 * pad, bodyH); v.addSubview(l);
  }
  if (CFG.badge) {
    var bg = txt(CFG.badge, 11, { bold: true, accent: true, align: 1 });
    bg.frame = $.NSMakeRect(W - 24 - 200, H - 34, 200, 16); v.addSubview(bg);
  }
  var titles = CFG.buttons && CFG.buttons.length ? CFG.buttons : ['OK'];
  var cancelIdx = titles.length > 1 ? 0 : -1;
  placeButtons(v, W, 22, titles, titles.length - 1, cancelIdx);
  runModal(app, win);
  if (Number(RESULT) === -99) return 'QUIT';
  return Number(RESULT) >= 0 ? titles[Number(RESULT)] : 'CANCEL';
}

function checklist(app) {
  IS_LIST = true;
  ITEMS = CFG.items || [];
  var W = 580, pad = 24, top = 52, rowH = 56;
  var n = ITEMS.length, vis = Math.min(Math.max(n, 1), 7), listH = vis * rowH + 2;
  var headH = headerHeight(W);
  var H = top + headH + 20 + listH + 12 + 24 + 22 + 34 + 22;
  var win = makeWindow(W, H), v = win.contentView, y = H - top;
  placeHeader(v, W, y); y -= headH + 20;

  var listY = y - listH;
  var card = $.NSBox.alloc.initWithFrame($.NSMakeRect(pad, listY, W - 2 * pad, listH));
  card.boxType = 4; card.titlePosition = 0; card.cornerRadius = 12; card.borderWidth = 1;
  card.borderColor = $.NSColor.separatorColor;
  card.fillColor = $.NSColor.controlBackgroundColor.colorWithAlphaComponent(0.6);
  v.addSubview(card);

  var docW = W - 2 * pad - 2, docH = Math.max(n * rowH, listH - 2);
  var scroll = $.NSScrollView.alloc.initWithFrame($.NSMakeRect(pad + 1, listY + 1, docW, listH - 2));
  scroll.drawsBackground = false;
  scroll.hasVerticalScroller = n > vis;
  scroll.autohidesScrollers = true;
  var doc = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, docW, docH));
  for (var i = 0; i < n; i++) {
    var it = ITEMS[i], ry = docH - (i + 1) * rowH, rightW = it.right ? 110 : 0;
    var cb = $.NSButton.checkboxWithTitleTargetAction(it.title, TARGET, 'toggled:');
    cb.font = $.NSFont.systemFontOfSize(14);
    cb.state = it.on && !it.disabled ? 1 : 0;
    if (it.disabled) cb.enabled = false;
    cb.frame = $.NSMakeRect(16, ry + 27, docW - 32 - rightW, 22);
    doc.addSubview(cb); BOXES.push(cb);
    if (it.detail) {
      var d = txt(it.detail, 11.5, { secondary: true });
      d.frame = $.NSMakeRect(38, ry + 9, docW - 38 - 16 - rightW, 16); doc.addSubview(d);
    }
    if (it.right) {
      var r = txt(it.right, 13, { bold: !it.disabled, secondary: !!it.disabled, align: 1 });
      r.frame = $.NSMakeRect(docW - 16 - 104, ry + 19, 104, 18); doc.addSubview(r);
    }
    if (i < n - 1) {
      var sep = $.NSBox.alloc.initWithFrame($.NSMakeRect(16, ry, docW - 32, 1));
      sep.boxType = 2; doc.addSubview(sep);
    }
  }
  if (n === 0) {
    var e = txt(CFG.empty || 'Nothing to show.', 13, { secondary: true, align: 2 });
    e.frame = $.NSMakeRect(0, docH / 2 - 10, docW, 20); doc.addSubview(e);
  }
  scroll.documentView = doc;
  v.addSubview(scroll);
  scroll.contentView.scrollToPoint($.NSMakePoint(0, docH - (listH - 2)));
  scroll.reflectScrolledClipView(scroll.contentView);

  // Footer: Select all / none + live total
  var fy = listY - 12 - 22;
  if (n > 1) {
    [['Select All', 'selectAll:'], ['Select None', 'selectNone:']].forEach(function (p, j) {
      var b = $.NSButton.buttonWithTitleTargetAction(p[0], TARGET, p[1]);
      b.bordered = false; b.font = $.NSFont.systemFontOfSize(12.5);
      b.contentTintColor = $.NSColor.controlAccentColor;
      b.sizeToFit;
      b.frame = $.NSMakeRect(pad + 4 + j * 96, fy, b.frame.size.width + 4, 22);
      v.addSubview(b);
    });
  }
  TOTAL = txt('', 12.5, { secondary: true, align: 1 });
  TOTAL.frame = $.NSMakeRect(W / 2, fy + 2, W / 2 - pad - 4, 18); v.addSubview(TOTAL);

  if (CFG.badge) {
    var bg2 = txt(CFG.badge, 11, { bold: true, accent: true, align: 1 });
    bg2.frame = $.NSMakeRect(W - 24 - 200, H - 34, 200, 16); v.addSubview(bg2);
  }
  var titles = [CFG.cancel || 'Cancel', CFG.primary || 'Continue'];
  var made = placeButtons(v, W, 22, titles, 1, 0);
  PRIMARY = made[1];
  refresh();
  runModal(app, win);
  if (Number(RESULT) === -99) return 'QUIT';
  if (Number(RESULT) !== 1) return 'CANCEL';
  return ticked().map(function (j) { return ITEMS[j].key; }).join('\n');
}

// Home screen: a list of tools as large clickable rows. Returns the row key.
function homeMenu(app) {
  ITEMS = CFG.items || [];
  var W = 560, pad = 24, top = 52, rowH = 64, gap = 8;
  var n = ITEMS.length, headH = headerHeight(W);
  var bigH = CFG.big ? 40 : 0;
  var H = top + headH + (bigH ? 14 + bigH : 0) + 18 + n * (rowH + gap) + 14 + 34 + 22;
  var win = makeWindow(W, H), v = win.contentView, y = H - top;
  placeHeader(v, W, y); y -= headH;
  if (bigH) {
    y -= 14;
    var b = txt(CFG.big, 28, { bold: true, accent: true });
    b.frame = $.NSMakeRect(pad, y - bigH, W - 2 * pad, bigH); v.addSubview(b); y -= bigH;
  }
  y -= 18;
  for (var i = 0; i < n; i++) {
    var it = ITEMS[i], ry = y - rowH;
    var card = $.NSBox.alloc.initWithFrame($.NSMakeRect(pad, ry, W - 2 * pad, rowH));
    card.boxType = 4; card.titlePosition = 0; card.cornerRadius = 12; card.borderWidth = 1;
    card.borderColor = it.primary ? $.NSColor.controlAccentColor : $.NSColor.separatorColor;
    card.fillColor = $.NSColor.controlBackgroundColor.colorWithAlphaComponent(it.primary ? 0.85 : 0.55);
    v.addSubview(card);
    if (it.icon) {
      var img = $.NSImage.imageWithSystemSymbolNameAccessibilityDescription(it.icon, it.title);
      if (img && !img.isNil()) {
        var iv = $.NSImageView.imageViewWithImage(img);
        iv.symbolConfiguration = $.NSImageSymbolConfiguration.configurationWithPointSizeWeight(20, 0);
        iv.contentTintColor = $.NSColor.controlAccentColor;
        iv.frame = $.NSMakeRect(pad + 16, ry + (rowH - 28) / 2, 28, 28); v.addSubview(iv);
      }
    }
    var tx = pad + 58, badgeW = it.badge ? 110 : 0;
    var t = txt(it.title, 14, { bold: true });
    t.frame = $.NSMakeRect(tx, ry + rowH / 2 + 1, W - tx - pad - 16 - badgeW, 19); v.addSubview(t);
    if (it.detail) {
      var d = txt(it.detail, 12, { secondary: true });
      d.frame = $.NSMakeRect(tx, ry + rowH / 2 - 19, W - tx - pad - 16 - badgeW, 17); v.addSubview(d);
    }
    if (it.badge) {
      var bd = txt(it.badge, 12, { bold: true, secondary: !it.badgeAccent, accent: !!it.badgeAccent, align: 1 });
      bd.frame = $.NSMakeRect(W - pad - 16 - 104, ry + (rowH - 17) / 2, 104, 17); v.addSubview(bd);
    }
    // Invisible button over the whole row so the entire card is clickable
    var hit = $.NSButton.buttonWithTitleTargetAction('', TARGET, 'pressed:');
    hit.transparent = true; hit.bordered = false; hit.tag = 100 + i;
    hit.accessibilityLabel = it.title + (it.detail ? '. ' + it.detail : '');
    hit.frame = $.NSMakeRect(pad, ry, W - 2 * pad, rowH);
    if (it.primary) hit.keyEquivalent = '\r';
    v.addSubview(hit);
    y = ry - gap;
  }
  if (CFG.footer) {
    var f = txt(CFG.footer, 11.5, { secondary: true });
    f.frame = $.NSMakeRect(pad, 28, W - 2 * pad - 120, 16); v.addSubview(f);
  }
  placeButtons(v, W, 22, [CFG.cancel || 'Quit'], -1, 0);
  runModal(app, win);
  if (Number(RESULT) === -99) return 'QUIT';
  return Number(RESULT) >= 100 ? ITEMS[Number(RESULT) - 100].key : 'CANCEL';
}

function progress(app) {
  onQuit = function () {
    if (CFG.ppid) {
      var t = $.NSTask.alloc.init; t.launchPath = '/bin/kill'; t.arguments = ['-TERM', String(CFG.ppid)]; t.launch; t.waitUntilExit;
    }
    $.NSApplication.sharedApplication.terminate(null);
  };
  var win = buildProgressWindow();
  win.level = 0;
  app.activateIgnoringOtherApps(true);
  win.makeKeyAndOrderFront(null);
  app.run;                                     // stays up until Mac Tidy closes it
  return '';
}

// Spinner window (no buttons); shared by classic mode and the Mac Tidy app
function buildProgressWindow() {
  var W = 440, H = 150;
  var win = makeWindow(W, H), v = win.contentView;
  var sp = $.NSProgressIndicator.alloc.initWithFrame($.NSMakeRect(28, H - 52 - 32, 32, 32));
  sp.style = 1; sp.indeterminate = true; sp.startAnimation(null);
  v.addSubview(sp);
  var t = txt(CFG.title || 'Working…', 17, { bold: true });
  t.frame = $.NSMakeRect(76, H - 52 - 24, W - 100, 24); v.addSubview(t);
  var bh = measure(CFG.body, 12.5, W - 100);
  if (bh) {
    var s = txt(CFG.body, 12.5, { wrap: true, secondary: true });
    s.preferredMaxLayoutWidth = W - 100;
    s.frame = $.NSMakeRect(76, H - 52 - 30 - bh, W - 100, bh); v.addSubview(s);
  }
  return win;
}

function run(argv) {
  var raw = argv[1] || '{}';
  if (raw.charAt(0) === '@') {                 // data passed in a file (no size limit)
    raw = $.NSString.stringWithContentsOfFileEncodingError(raw.slice(1), 4, null).js;
  }
  CFG = JSON.parse(raw);
  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1);                  // accessory: no extra Dock icon
  try { app.finishLaunching; } catch (e) {}
  if (argv[0] === 'progress') return progress(app);
  if (argv[0] === 'checklist') return checklist(app);
  if (argv[0] === 'menu') return homeMenu(app);
  return message(app);
}

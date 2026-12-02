// Mac Tidy — menu bar monitor (lightweight version).
// Run: osascript -l JavaScript menubar.js "/Applications/Mac Tidy.app"
//
// Memory notes: the numbers come from one long-running helper (stats.sh) that
// writes a tiny text file every 5 s. This script only reads that file and
// updates the menu text when something actually changed, so no new processes
// or pipes are created while it runs. As a safety net it restarts itself if
// its own memory ever grows past MEM_CAP_MB (launchd starts it again).
ObjC.import('Cocoa');
ObjC.import('stdlib');

var MEM_CAP_MB = 120;
var APP_PATH = '', ITEM = null, MENU = null, ROWS = {}, LAST = {}, STATS_FILE = '';

function launch(args) {                          // fire-and-forget, only on clicks
  var t = $.NSTask.alloc.init;
  t.launchPath = args[0]; t.arguments = args.slice(1);
  t.standardOutput = $.NSFileHandle.fileHandleWithNullDevice;
  t.standardError = $.NSFileHandle.fileHandleWithNullDevice;
  t.launch;
}
function gb(bytes) { return (bytes / 1073741824).toFixed(1) + ' GB'; }
function setTitle(key, obj, text) {              // touch AppKit only when text changes
  if (LAST[key] === text) return;
  LAST[key] = text; obj.title = text;
}

function readStats() {
  var s = { top: [] };
  var str = $.NSString.stringWithContentsOfFileEncodingError(STATS_FILE, 4, null);
  if (!str || str.isNil()) return null;
  str.js.split('\n').forEach(function (l) {
    var i = l.indexOf('='); if (i < 0) return;
    var k = l.slice(0, i), v = l.slice(i + 1);
    if (k === 'top') s.top.push(v.split('\t')); else s[k] = v;
  });
  return s;
}

ObjC.registerSubclass({
  name: 'MacTidyMonitor',
  methods: {
    'tick:': { types: ['void', ['id']], implementation: function (t) { update(); } },
    'openTidy:': { types: ['void', ['id']], implementation: function (s) { launch(['/usr/bin/open', APP_PATH]); } },
    'quickClean:': { types: ['void', ['id']], implementation: function (s) {
      // Opens Mac Tidy straight to the Scan & Clean list, so you see and tick what goes
      launch(['/usr/bin/open', APP_PATH, '--args', '--clean']);
    } },
    'activity:': { types: ['void', ['id']], implementation: function (s) {
      launch(['/usr/bin/open', '-b', 'com.apple.ActivityMonitor']); } },
    'quitMonitor:': { types: ['void', ['id']], implementation: function (s) {
      $.NSApplication.sharedApplication.terminate(null); } }      // exit 0: stays off until next login
  }
});
var T = $.MacTidyMonitor.alloc.init;

function addInfo(key) {
  var it = $.NSMenuItem.alloc.initWithTitleActionKeyEquivalent('…', null, '');
  it.enabled = false; MENU.addItem(it); ROWS[key] = it; return it;
}
function addAction(title, sel, key) {
  var it = $.NSMenuItem.alloc.initWithTitleActionKeyEquivalent(title, sel, key || '');
  it.target = T; MENU.addItem(it); return it;
}

function update() {
  var s = readStats();
  if (!s) { setTitle('bar', ITEM.button, ' …'); return; }
  var cpu = parseInt(s.cpu || '0', 10);
  var used = parseFloat(s.memused || '0'), total = parseFloat(s.memtotal || '1');
  var memPct = Math.round(used / total * 100);
  var free = parseInt(s.memfree || '50', 10);
  var pressure = free >= 50 ? 'normal' : (free >= 20 ? 'elevated' : 'high');
  var warn = (free < 20 || cpu >= 90) ? ' ⚠︎' : '';
  var selfMb = Math.round(parseInt(s.selfkb || '0', 10) / 1024);

  setTitle('bar', ITEM.button, ' ' + cpu + '% · ' + memPct + '%' + warn);
  setTitle('cpu', ROWS.cpu, 'CPU: ' + cpu + '% across ' + (s.cores || '?') + ' cores');
  setTitle('mem', ROWS.mem, 'Memory: ' + gb(used) + ' of ' + gb(total) + ' used · pressure ' + pressure);
  setTitle('disk', ROWS.disk, 'Disk: ' + gb(parseFloat(s.diskfree || 0)) + ' free of ' + gb(parseFloat(s.disktotal || 0)));
  for (var i = 0; i < 3; i++) {
    var t = s.top[i];
    setTitle('top' + i, ROWS['top' + i], t ? ('   ' + t[0] + ' — ' + Math.round(parseFloat(t[1])) + '% CPU') : ' ');
  }
  setTitle('self', ROWS.self, 'This monitor is using ' + selfMb + ' MB');

  if (selfMb > MEM_CAP_MB) $.exit(75);            // launchd restarts it fresh
}

function run(argv) {
  APP_PATH = argv[0] || '/Applications/Mac Tidy.app';
  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1);                       // menu bar only, no Dock icon

  // Start the one helper that gathers numbers
  STATS_FILE = $.NSTemporaryDirectory().js + 'mactidy-monitor-' + $.NSProcessInfo.processInfo.processIdentifier + '.txt';
  launch(['/bin/bash', APP_PATH + '/Contents/Resources/stats.sh', STATS_FILE]);

  ITEM = $.NSStatusBar.systemStatusBar.statusItemWithLength(-1);
  var img = $.NSImage.imageWithSystemSymbolNameAccessibilityDescription('gauge.with.dots.needle.50percent', 'Mac Tidy');
  if (!img || img.isNil()) img = $.NSImage.imageWithSystemSymbolNameAccessibilityDescription('gauge', 'Mac Tidy');
  if (img && !img.isNil()) { img.template = true; ITEM.button.image = img; ITEM.button.imagePosition = 2; }
  ITEM.button.font = $.NSFont.monospacedDigitSystemFontOfSizeWeight(12, 0);
  ITEM.button.toolTip = 'Mac Tidy — CPU · Memory';

  MENU = $.NSMenu.alloc.init;
  MENU.autoenablesItems = false;
  var head = $.NSMenuItem.alloc.initWithTitleActionKeyEquivalent('Mac Tidy Monitor', null, '');
  head.enabled = false; MENU.addItem(head);
  MENU.addItem($.NSMenuItem.separatorItem);
  addInfo('cpu'); addInfo('mem'); addInfo('disk');
  MENU.addItem($.NSMenuItem.separatorItem);
  var th = $.NSMenuItem.alloc.initWithTitleActionKeyEquivalent('Busiest right now:', null, '');
  th.enabled = false; MENU.addItem(th);
  addInfo('top0'); addInfo('top1'); addInfo('top2');
  MENU.addItem($.NSMenuItem.separatorItem);
  addAction('Scan & Clean…', 'quickClean:');
  addAction('Open Mac Tidy…', 'openTidy:', 'o');
  addAction('Open Activity Monitor', 'activity:');
  MENU.addItem($.NSMenuItem.separatorItem);
  addInfo('self');
  addAction('Quit Monitor', 'quitMonitor:', 'q');
  ITEM.menu = MENU;

  update();
  $.NSTimer.scheduledTimerWithTimeIntervalTargetSelectorUserInfoRepeats(5, T, 'tick:', null, true);
  app.run;
}

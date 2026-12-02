
// ---- Mac Tidy window app ------------------------------------------------------------
// Appended to ui.js and compiled on the user's Mac with:
//   osacompile -l JavaScript -s -o MacTidyUI.app ui.js+server.js
// It is a real, stay-open app named "Mac Tidy", so the menu bar shows "Mac Tidy",
// the Dock shows its icon, and Command-Q works. tidy.sh sends it one request at a
// time through files in ~/Library/Application Support/MacTidy/ui:
//   req  = "<id>\n<mode>\n<json>"   ->   resp = "<id>\n<result>"
// Command-Q (menu, Dock or the window shortcut) quits at once and tells tidy.sh
// to stop, so it can remove the access it was given and exit.
ObjC.import('stdlib');

var UIDIR = $.NSHomeDirectory().js + '/Library/Application Support/MacTidy/ui';
var FM = $.NSFileManager.defaultManager;
var PROG = null, BUSY = false, QUITTING = false, POLLS = 0;

function rd(p) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(p, 4, null);
  return (s && !s.isNil()) ? s.js : null;
}
function wr(p, text) { $(text).writeToFileAtomicallyEncodingError(p, true, 4, null); }
function runTask(path, args) {
  var t = $.NSTask.alloc.init;
  t.launchPath = path; t.arguments = args;
  t.standardOutput = $.NSFileHandle.fileHandleWithNullDevice;
  t.standardError = $.NSFileHandle.fileHandleWithNullDevice;
  t.launch; t.waitUntilExit;
  return t.terminationStatus;
}
function bashPid() { var s = rd(UIDIR + '/bash.pid'); return s ? parseInt(s, 10) : 0; }
function bashAlive() { var p = bashPid(); return p > 0 && runTask('/bin/kill', ['-0', String(p)]) === 0; }
function closeProgress() { if (PROG) { PROG.orderOut(null); PROG = null; } }

onQuit = function () {
  if (QUITTING) return;
  QUITTING = true;
  closeProgress();
  wr(UIDIR + '/quit', 'quit');
  var p = bashPid();
  if (p > 0) runTask('/bin/kill', ['-TERM', String(p)]);
  $.exit(0);
};

function handle(text) {
  var a = text.indexOf('\n'), b = text.indexOf('\n', a + 1);
  if (a < 0 || b < 0) return;
  var id = text.slice(0, a), mode = text.slice(a + 1, b), json = text.slice(b + 1);
  var out = 'OK', app = $.NSApplication.sharedApplication;
  try {
    CFG = JSON.parse(json || '{}');
    RESULT = -1; BOXES = []; ITEMS = []; TOTAL = null; PRIMARY = null; IS_LIST = false;
    if (mode === 'progress') {
      closeProgress();
      PROG = buildProgressWindow();
      present(app, PROG);
    } else if (mode === 'endprogress') {
      closeProgress();
    } else if (mode === 'shutdown') {
      wr(UIDIR + '/resp', id + '\nOK');
      $.exit(0);
    } else {
      closeProgress();
      if (mode === 'checklist') out = checklist(app);
      else if (mode === 'menu') out = homeMenu(app);
      else out = message(app);
    }
  } catch (e) {
    out = 'ERROR ' + e;
  }
  wr(UIDIR + '/resp', id + '\n' + out);
}

ObjC.registerSubclass({
  name: 'MacTidyServer',
  methods: {
    'poll:': { types: ['void', ['id']], implementation: function (t) {
      if (BUSY || QUITTING) return;
      var req = UIDIR + '/req';
      if (FM.fileExistsAtPath(req)) {
        var text = rd(req);
        FM.removeItemAtPathError(req, null);
        if (text) { BUSY = true; handle(text); BUSY = false; }
      } else if (++POLLS % 20 === 0 && !bashAlive()) {
        $.exit(0);                               // Mac Tidy stopped: don't linger
      }
    } }
  }
});

function run() {
  var app = $.NSApplication.sharedApplication;
  // Opened on its own (e.g. from Spotlight)? Hand over to the real Mac Tidy and leave.
  if (!bashAlive()) {
    var main = (rd(UIDIR + '/main_app') || '/Applications/Mac Tidy.app').trim();
    runTask('/usr/bin/open', [main]);
    $.exit(0);
  }
  SERVER_MODE = true;
  var S = $.MacTidyServer.alloc.init;
  $.NSTimer.scheduledTimerWithTimeIntervalTargetSelectorUserInfoRepeats(0.15, S, 'poll:', null, true);
  wr(UIDIR + '/ready', String($.NSProcessInfo.processInfo.processIdentifier));
}

// The app menu's "Quit Mac Tidy" (Command-Q) and the Dock's Quit land here
function quit() { onQuit(); return true; }

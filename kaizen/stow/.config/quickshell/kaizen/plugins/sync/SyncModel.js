.pragma library

// An auto folder's backup older than this, or a run going this long, is stale.
var STALE_MS = 60 * 60 * 1000;

var ICONS = {
  ok: "\u{F14F6}",
  running: "\u{F12D6}",
  stale: "\u{F0EBF}",
  failed: "\u{F1615}",
  loggedOut: "\u{F1615}",
};

var DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

function pad(value) {
  return (value < 10 ? "0" : "") + value;
}

// As every panel shows a time: "14:01" on now's day, "Wed 13:02" before it.
function stamp(at, now) {
  var time = pad(at.getHours()) + ":" + pad(at.getMinutes());
  return at.toDateString() === now.toDateString()
    ? time
    : DAYS[at.getDay()] + " " + time;
}

// The config's folders that folder-sync accepts a name of.
function folders(config) {
  var list = config && Array.isArray(config.folders) ? config.folders : [];
  return list.filter(function (folder) {
    return (
      !!folder &&
      typeof folder.name === "string" &&
      /^[a-z0-9][a-z0-9-]*$/.test(folder.name) &&
      typeof folder.remote === "string"
    );
  });
}

// The remote a login renews: "drive:" of "drive:notes".
function loginRemote(remote) {
  return remote.slice(0, remote.indexOf(":") + 1);
}

// A folder's <name>.json, or null when it is not an object with a state.
function parse(text) {
  try {
    var status = JSON.parse(text);
    return status && typeof status.state === "string" ? status : null;
  } catch (error) {
    return null;
  }
}

function older(iso, now) {
  return !iso || now - new Date(iso) > STALE_MS;
}

// The errors a new login fixes; rclone's names `rclone config reconnect`.
var LOGIN = /config reconnect|invalid_grant|token expired/;

// Whether the last run failed because the remote's login no longer works.
function loggedOut(status) {
  return !!status && status.state === "failed" && LOGIN.test(status.error || "");
}

// The indicator for folder, a config entry, with status at now:
// { kind, role, icon, label }. A failure outranks a stale backup; a run that
// went stale shows as stale. Only an auto folder's backup goes stale: a manual
// one waits for the user.
function view(status, now, folder) {
  var last = status && status.lastSuccess;
  var since = last ? "last backup " + stamp(new Date(last), now) : "no backup yet";
  if (!status && folder.auto === true) return show("stale", "wood", "No backup yet");
  if (!status) return show("ok", "off", "No backup yet");
  if (loggedOut(status))
    return show("loggedOut", "rose", "Logged out of " + loginRemote(folder.remote) + "; " + since);
  if (status.state === "failed")
    return show(
      "failed",
      "rose",
      "Failed " + stamp(new Date(status.finished || status.started), now) + "; " + since,
    );
  if (status.state === "running" && !older(status.started, now))
    return show("running", "fg", "Backing up…");
  if (status.state === "running")
    return show(
      "stale",
      "wood",
      "Backing up since " + stamp(new Date(status.started), now) + "; " + since,
    );
  if (folder.auto === true && older(last, now)) return show("stale", "wood", capitalize(since));
  return show("ok", "off", "Backed up " + stamp(new Date(last), now));
}

// Worst first, for the bar's one indicator.
var RANK = ["loggedOut", "failed", "stale", "running", "ok"];

// The index of the worst of views, or -1 when there is none.
function worst(views) {
  var found = -1;
  views.forEach(function (view, index) {
    if (found < 0 || RANK.indexOf(view.kind) < RANK.indexOf(views[found].kind))
      found = index;
  });
  return found;
}

function show(kind, role, label) {
  return { kind: kind, role: role, icon: ICONS[kind], label: label };
}

function capitalize(text) {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

// The failed run's last error line, or "" when there is none.
function error(status) {
  if (!status || status.state !== "failed" || !status.error) return "";
  var lines = status.error.trim().split("\n");
  return lines[lines.length - 1].replace(/^\S+ \S+ (ERROR|CRITICAL|NOTICE) *: /, "");
}

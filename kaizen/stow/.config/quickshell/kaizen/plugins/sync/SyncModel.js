.pragma library

// An auto folder's backup older than this, or a run going this long, is stale.
var STALE_MS = 60 * 60 * 1000;

// A syncthing folder whose peers were last seen longer ago than this is stale.
var PEER_STALE_MS = 24 * 60 * 60 * 1000;

var ICONS = {
  ok: "\u{F14F6}",
  running: "\u{F12D6}",
  stale: "\u{F0EBF}",
  failed: "\u{F1615}",
  loggedOut: "\u{F1615}",
  down: "\u{F04E8}",
  conflicts: "\u{F0E55}",
  waiting: "\u{F0EBF}",
  paused: "\u{F03E4}",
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

// The config's folders that folder-sync accepts a name of: a syncthing folder,
// or one with a remote.
function folders(config) {
  var list = config && Array.isArray(config.folders) ? config.folders : [];
  return list.filter(function (folder) {
    return (
      !!folder &&
      typeof folder.name === "string" &&
      /^[a-z0-9][a-z0-9-]*$/.test(folder.name) &&
      (folder.mode === "syncthing" || typeof folder.remote === "string")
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

// folder-sync -status's lines by folder name; a line that is no status is
// skipped.
function parseStatuses(text) {
  var statuses = {};
  text.split("\n").forEach(function (line) {
    var status = parse(line);
    if (status && typeof status.name === "string") statuses[status.name] = status;
  });
  return statuses;
}

// The statuses of names when folder-sync -status fails with stderr: down, with
// its last line.
function pollFailed(names, stderr) {
  var lines = stderr.trim().split("\n");
  var error = lines[lines.length - 1].replace(/^<\d>folder-sync: /, "");
  var statuses = {};
  names.forEach(function (name) {
    statuses[name] = { name: name, state: "down", error: error };
  });
  return statuses;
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
  if (folder.mode === "syncthing") return syncthingView(status, now);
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

// The indicator for a syncthing folder with status, a line of folder-sync
// -status, at now. Its peers are away when none is connected: stale once the
// last seen of them is older than PEER_STALE_MS, else waiting, whatever this
// device still needs. Progress is the lower of this device's and each
// connected peer's.
function syncthingView(status, now) {
  if (!status) return show("waiting", "off", "No status yet");
  if (status.state === "down") return show("down", "rose", "Syncthing unreachable");
  if (status.state === "paused") return show("paused", "off", "Paused in Syncthing");
  if (status.state === "error" || (status.pullErrors || []).length > 0)
    return show("failed", "rose", "Sync failed");
  var conflicts = status.conflicts || [];
  if (conflicts.length === 1) return show("conflicts", "wood", "1 conflict copy");
  if (conflicts.length > 1) return show("conflicts", "wood", conflicts.length + " conflict copies");
  var peers = status.peers || [];
  var connected = peers.filter(function (peer) {
    return peer.connected;
  });
  var away = peers.length > 0 && connected.length === 0;
  var names = peers
    .map(function (peer) {
      return peer.name;
    })
    .join(", ");
  var seen = lastSeen(peers);
  if (away && !seen) return show("stale", "wood", names + " never seen");
  if (away && now - seen > PEER_STALE_MS)
    return show("stale", "wood", names + " last seen " + stamp(seen, now));
  var progress = connected.reduce(
    function (lowest, peer) {
      return Math.min(lowest, peer.completion);
    },
    status.globalBytes > 0 ? 100 * (1 - status.needBytes / status.globalBytes) : 100,
  );
  if (/^scan/.test(status.state)) return show("running", "fg", "Scanning…");
  if (away)
    return show("waiting", "off", "Waiting for " + names + ", last seen " + stamp(seen, now));
  // Deletes and renames move no bytes, so progress stays at 100.
  if (status.state !== "idle" && progress >= 100) return show("running", "fg", "Syncing…");
  if (progress < 100)
    return show("running", "fg", "Syncing " + Math.max(0, Math.floor(progress)) + "%");
  return show("ok", "off", "Up to date");
}

// The latest time any of peers was seen, or null when none ever was: Syncthing
// reports the epoch for a device never seen.
function lastSeen(peers) {
  var latest = null;
  peers.forEach(function (peer) {
    var seen = new Date(peer.lastSeen);
    if (seen.getTime() > 0 && (!latest || seen > latest)) latest = seen;
  });
  return latest;
}

// Worst first, for the bar's one indicator.
var RANK = ["loggedOut", "down", "failed", "conflicts", "stale", "running", "waiting", "paused", "ok"];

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

// A syncthing folder's errors, each on one line: the folder's or the API's,
// then the files that failed to sync.
function syncthingErrors(status) {
  if (!status) return [];
  return (status.error ? [status.error] : []).concat(status.pullErrors || []);
}

// The failed run's last error line, or "" when there is none.
function error(status) {
  if (!status || status.state !== "failed" || !status.error) return "";
  var lines = status.error.trim().split("\n");
  return lines[lines.length - 1].replace(/^\S+ \S+ (ERROR|CRITICAL|NOTICE) *: /, "");
}

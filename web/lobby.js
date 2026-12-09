const get = (id) => document.getElementById(id);
const entry = get("entry"),
  room = get("room"),
  code = get("code"),
  tag = get("tag");
let socket,
  seat,
  roster,
  arena,
  inRound = false;
let startQueued = false;
let pending = [],
  pendingFrame = null,
  engineReady = false;

function send(message) {
  if (socket?.readyState !== WebSocket.OPEN) return false;
  socket.send(JSON.stringify(message));
  return true;
}

function reset(message = "") {
  const old = socket;
  startQueued = false;
  socket = null;
  if (old) old.close();
  get("download").textContent = "";
  get("retry").hidden = true;
  arena?.remove();
  arena = null;
  seat = roster = pendingFrame = null;
  pending = [];
  engineReady = inRound = false;
  document.body.classList.remove("playing");
  get("start").disabled = false;
  entry.hidden = false;
  room.hidden = true;
  for (const button of entry.querySelectorAll("button"))
    button.disabled = false;
  get("notice").textContent = message;
}

function showArena() {
  if (!inRound || !engineReady || document.body.classList.contains("playing"))
    return;
  document.body.classList.add("playing");
  arena.contentWindow.focus();
  arena.contentDocument?.getElementById("canvas")?.focus();
}

function renderRoster() {
  if (!roster || !seat) return;
  const ready = new Set(roster.ready ?? []);
  let humans = 0;
  for (const [side, name] of ["teal", "orange"].entries()) {
    const list = get(name);
    list.replaceChildren();
    for (let i = side * 10; i < side * 10 + 10; i++) {
      const [controller, playerTag] = roster.slots[i];
      if (controller !== 1) continue;
      humans++;
      const li = document.createElement("li");
      li.textContent = playerTag || "PLAYER-" + String(i + 1).padStart(2, "0");
      const role = document.createElement("em");
      const labels = [];
      if (i + 1 === roster.admin) labels.push("admin");
      if (i + 1 === seat.id) labels.push("you");
      labels.push(ready.has(i + 1) ? "ready" : "loading");
      role.textContent = " · " + labels.join(" · ");
      li.append(role);
      li.classList.toggle("ready", ready.has(i + 1));
      list.append(li);
    }
    get(name + "Count").textContent =
      name.toUpperCase() + "   " + list.children.length + "/10";
  }
  const admin = roster.admin === seat.id;
  if (!admin || inRound) startQueued = false;
  const waiting = humans - ready.size;
  const start = get("start");
  start.hidden = !admin || inRound;
  start.textContent = startQueued ? "Cancel scheduled start" : "Start match";
  get("readiness").textContent =
    inRound && !engineReady
      ? "Match in progress. Loading your arena…"
      : startQueued && waiting
        ? `Starting when the remaining ${waiting} player${waiting === 1 ? "" : "s"} finish loading.`
        : `${ready.size} of ${humans} players loaded. ${admin ? "Start when your group is ready." : "Waiting for the admin to start."}`;
  if (startQueued && waiting === 0 && admin && !inRound) {
    startQueued = false;
    send({ type: "start" });
    start.disabled = true;
    get("readiness").textContent = "Starting match…";
  }
}

window.fireteamBridge = {
  ready() {
    engineReady = true;
    get("download").textContent = "";
    get("retry").hidden = true;
    send({ type: "ready" });
    showArena();
  },
  drain() {
    if (!pending.length && !pendingFrame) return "";
    const messages = pending.map((message) => JSON.stringify(message));
    pending = [];
    if (pendingFrame) messages.push(pendingFrame);
    pendingFrame = null;
    return "[" + messages.join(",") + "]";
  },
  send(raw) {
    if (socket?.readyState !== WebSocket.OPEN) return false;
    socket.send(raw);
    return true;
  },
  leave() {
    setTimeout(() => reset(), 0);
  },
};

// Both profiles run the original Godot game.
function arenaPage() {
  const quality = get("graphics").value;
  if (quality === "full") return "/index.html";
  if (quality === "auto") {
    try {
      const probe = document.createElement("canvas").getContext("webgl2", {
        failIfMajorPerformanceCaveat: true,
      });
      if (probe) {
        const info = probe.getExtension("WEBGL_debug_renderer_info");
        const gpu = info ? probe.getParameter(info.UNMASKED_RENDERER_WEBGL) : "";
        probe.getExtension("WEBGL_lose_context")?.loseContext();
        if (/apple (gpu|m[1-9])|geforce|radeon (rx|pro)/i.test(gpu) &&
            (navigator.hardwareConcurrency ?? 8) >= 6) return "/index.html";
      }
    } catch {}
  }
  return "/index.html?graphics=laptop";
}

function receive(raw) {
  const msg = JSON.parse(raw);
  if (msg.type === "seat") {
    seat = msg;
    get("inviteCode").textContent = msg.code;
    get("notice").textContent = "";
    entry.hidden = true;
    room.hidden = false;
    arena = document.createElement("iframe");
    arena.title = "Strike Yard arena";
    arena.allow = "autoplay; fullscreen; clipboard-write";
    arena.src = arenaPage();
    arena.addEventListener("load", () => {
      const status = arena?.contentDocument?.getElementById("status-notice");
      if (!status) return;
      const progress = arena.contentDocument.getElementById("status-progress");
      const report = () => {
        if (engineReady) return;
        get("download").textContent =
          progress?.hasAttribute("value") && progress.max > 0
            ? "Arena download · " +
              Math.min(100, Math.round((100 * progress.value) / progress.max)) +
              "%"
            : "Loading arena…";
        get("retry").hidden = !status.textContent.trim();
        if (status.textContent.trim() && !engineReady) {
          const failure = status.textContent.trim();
          get("notice").textContent = /WebGL/i.test(failure)
            ? "The original 3D arena needs WebGL 2. Open the game in Chrome or Edge with graphics acceleration enabled."
            : failure;
        }
      };
      new MutationObserver(report).observe(status, {
        childList: true,
        subtree: true,
      });
      if (progress)
        new MutationObserver(report).observe(progress, { attributes: true });
      report();
    });
    document.body.prepend(arena);
  }
  if (msg.type === "roster") {
    roster = msg;
    renderRoster();
  }
  if (msg.type === "notice") get("notice").textContent = msg.message;
  if (msg.type === "frame") {
    pendingFrame = raw;
    if (!inRound && msg.phase !== 0) {
      inRound = true;
      renderRoster();
      showArena();
    }
  } else if (
    msg.type === "seat" ||
    msg.type === "roster" ||
    msg.type === "notice"
  ) {
    if (msg.type === "roster")
      pending = pending.filter((m) => m.type !== "roster");
    pending.push(msg);
  }
}

try {
  tag.value = localStorage.getItem("strike-tag") || "";
  const quality = localStorage.getItem("strike-graphics");
  if (["auto", "laptop", "full"].includes(quality)) get("graphics").value = quality;
  const saved = localStorage.getItem("strike-team");
  if (["0", "1", "2"].includes(saved)) entry.elements.team.value = saved;
} catch {}
code.value = (
  new URLSearchParams(location.search).get("lobby") || ""
).toUpperCase();
entry.addEventListener("submit", (e) => {
  e.preventDefault();
  if (socket) return;
  const type = e.submitter?.value || "join";
  const playerTag = tag.value.trim().toUpperCase();
  const roomCode = code.value.trim().toUpperCase();
  if (!/^[A-Z0-9_-]{0,10}$/.test(playerTag)) {
    get("notice").textContent =
      "Use letters, numbers, dashes or underscores for your tag.";
    return;
  }
  if (type === "join" && !/^[A-HJ-NP-Z2-9]{6}$/.test(roomCode)) {
    get("notice").textContent = "Enter the six-character lobby code.";
    return;
  }
  const team = Number(entry.elements.team.value);
  try {
    localStorage.setItem("strike-tag", playerTag);
    localStorage.setItem("strike-team", String(team));
    localStorage.setItem("strike-graphics", get("graphics").value);
  } catch {}
  for (const button of entry.querySelectorAll("button")) button.disabled = true;
  get("notice").textContent = "Connecting…";
  const ws = new WebSocket(
    (location.protocol === "https:" ? "wss://" : "ws://") +
      location.host +
      "/game",
  );
  socket = ws;
  ws.onopen = () => send({ type, team, tag: playerTag, code: roomCode });
  ws.onmessage = (event) => {
    if (socket === ws) receive(event.data);
  };
  ws.onclose = (event) => {
    if (socket === ws)
      reset(event.reason || "Connection closed. Please rejoin the lobby.");
  };
});
code.addEventListener("keydown", (e) => {
  if (e.key === "Enter") {
    e.preventDefault();
    entry.requestSubmit(entry.querySelector('[value="join"]'));
  }
});
get("start").onclick = () => {
  startQueued = !startQueued;
  renderRoster();
};
get("leave").onclick = () => reset();
get("copy").onclick = async () => {
  const link = new URL("/", seat.origin || location.origin);
  link.searchParams.set("lobby", seat.code);
  try {
    await navigator.clipboard.writeText(link.href);
    get("notice").textContent = "Invite copied.";
  } catch {
    get("notice").textContent = link.href;
  }
};

get("retry").onclick = () => {
  if (arena && !engineReady) arena.contentWindow.location.reload();
};

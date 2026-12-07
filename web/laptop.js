import {
  yardMesh,
  actorMesh,
  rifleMesh,
  makeRenderer,
} from "./laptop-renderer.js";

const el = (id) => document.getElementById(id);
const canvas = el("canvas"),
  bridge = parent.fireteamBridge;
const keys = new Set(),
  buttons = new Set(),
  actions = new Set();
const controls = new Set(
  "KeyW KeyA KeyS KeyD ArrowLeft ArrowRight ArrowUp ArrowDown KeyF KeyR KeyG KeyC Space ShiftLeft ShiftRight ControlLeft ControlRight Tab".split(
    " ",
  ),
);
let seat = 0,
  roster,
  frame,
  previous,
  received = 0,
  interval = 50,
  sequence = 0,
  paused = false,
  playing = false;
let yaw = 0,
  pitch = 0,
  lastShot = -1000,
  hitUntil = 0,
  fps = 0,
  frameTime = 16,
  quality = 1;
let renderer,
  lastPaint = 0,
  lastHud = 0;
let mapBase;
const sounds = Object.fromEntries(
  ["rifle", "reload", "hit"].map((k) => [k, new Audio("/sound/" + k + ".wav")]),
);
function sound(name) {
  const audio = sounds[name];
  audio.currentTime = 0;
  audio.play().catch(() => {});
}
function wrap(angle) {
  return Math.atan2(Math.sin(angle), Math.cos(angle));
}
function look(x, y) {
  yaw = wrap(yaw + x);
  pitch = Math.min(1.5, Math.max(-1.5, pitch + y));
}
function aiming() {
  return buttons.has(2);
}
function sendInput() {
  if (!playing) return;
  const live = !paused && frame.players[seat - 1][5] > 0;
  let x = Number(keys.has("KeyD")) - Number(keys.has("KeyA")),
    z = Number(keys.has("KeyW")) - Number(keys.has("KeyS"));
  const norm = Math.max(1, Math.hypot(x, z)) * (aiming() ? 1 / 0.62 : 1);
  const fire = buttons.has(0) || keys.has("KeyF"),
    crouch =
      keys.has("KeyC") || keys.has("ControlLeft") || keys.has("ControlRight");
  const sprint =
    (keys.has("ShiftLeft") || keys.has("ShiftRight")) &&
    z > 0 &&
    !aiming() &&
    !fire &&
    !crouch;
  const input = [
    live ? x / norm : 0,
    live ? z / norm : 0,
    yaw,
    pitch,
    live && fire,
    live && actions.has("KeyR"),
    live && actions.has("KeyG"),
    live && crouch,
    live && actions.has("Space"),
    live && sprint,
  ];
  bridge.send(JSON.stringify({ type: "input", seq: ++sequence, input }));
  actions.clear();
}
function clearInput() {
  keys.clear();
  buttons.clear();
  actions.clear();
  el("roster").hidden = true;
}
function pause() {
  if (!playing || paused) return;
  paused = true;
  clearInput();
  sendInput();
  document.exitPointerLock?.();
  el("title").textContent = "Match menu";
  el("menu").hidden = false;
  el("resume").hidden = false;
  el("rematch").hidden = true;
}
function resume() {
  if (!playing) return;
  paused = false;
  el("menu").hidden = true;
  canvas.focus();
}
function lock() {
  try {
    if (!document.pointerLockElement)
      canvas.requestPointerLock?.()?.catch(() => {});
  } catch {}
}
el("resume").onclick = () => {
  resume();
  lock();
};
el("leave").onclick = () => bridge.leave();
el("rematch").onclick = () => bridge.send(JSON.stringify({ type: "rematch" }));
document.addEventListener("keydown", (e) => {
  if (e.code === "Escape") {
    if (!paused) pause();
    return;
  }
  if (!playing || paused || !controls.has(e.code)) return;
  e.preventDefault();
  if (e.repeat || keys.has(e.code)) return;
  keys.add(e.code);
  if (["KeyR", "KeyG", "Space"].includes(e.code)) actions.add(e.code);
  if (e.code === "Tab") el("roster").hidden = false;
  sendInput();
});
document.addEventListener("keyup", (e) => {
  if (!keys.delete(e.code)) return;
  e.preventDefault();
  if (e.code === "Tab") el("roster").hidden = true;
  sendInput();
});
canvas.addEventListener("mousedown", (e) => {
  if (!playing || paused) return;
  e.preventDefault();
  canvas.focus();
  buttons.add(e.button);
  sendInput();
  lock();
});
window.addEventListener("mouseup", (e) => {
  if (buttons.delete(e.button)) sendInput();
});
canvas.addEventListener("contextmenu", (e) => e.preventDefault());
canvas.addEventListener("mousemove", (e) => {
  if (
    playing &&
    !paused &&
    (document.pointerLockElement === canvas || buttons.size)
  ) {
    const speed = aiming() ? 0.0013 : 0.002;
    look(e.movementX * speed, -e.movementY * speed);
  }
});
window.addEventListener("blur", pause);
document.addEventListener("visibilitychange", () => {
  if (document.hidden) pause();
});
let hadLock = false;
document.addEventListener("pointerlockchange", () => {
  if (hadLock && !document.pointerLockElement) pause();
  hadLock = !!document.pointerLockElement;
});
function receive(m, now) {
  if (m.type === "seat") {
    seat = m.id;
    return;
  }
  if (m.type === "roster") {
    roster = m;
    return;
  }
  if (m.type !== "frame" || !seat) return;
  const old = frame?.players[seat - 1],
    me = m.players[seat - 1];
  previous = frame;
  frame = m;
  interval = Math.min(120, Math.max(25, now - received));
  received = now;
  if (m.phase === 1 && !playing) {
    playing = true;
    previous = null;
    clearInput();
    yaw = seat <= 10 ? Math.PI / 2 : -Math.PI / 2;
    pitch = 0;
    resume();
  } else if (m.phase === 2) {
    if (playing) {
      clearInput();
      document.exitPointerLock?.();
    }
    playing = false;
    el("menu").hidden = false;
    el("resume").hidden = true;
    el("rematch").hidden = roster?.admin !== seat;
    el("title").textContent = ["Draw", "Teal wins", "Orange wins"][m.winner];
  }
  if (old && playing) {
    if (me[9] > old[9]) {
      lastShot = now;
      sound("rifle");
    }
    if (me[10] > old[10]) {
      hitUntil = now + 250;
      sound("hit");
    }
    if (me[8] & 2 && !(old[8] & 2)) sound("reload");
  }
}
function tick() {
  const now = performance.now(),
    batch = bridge.drain();
  if (batch) for (const m of JSON.parse(batch)) receive(m, now);
  if (playing && !paused) sendInput();
}
function buildMap(shapes) {
  const base = document.createElement("canvas");
  base.width = 208;
  base.height = 136;
  const ctx = base.getContext("2d");
  ctx.fillStyle = "#19282b";
  ctx.fillRect(0, 0, 208, 136);
  for (const [kind, color, x, y, z, ax, , az, , , , cx, , cz] of shapes) {
    if (
      kind ||
      y < 25 ||
      y > 500 ||
      Math.hypot(ax, az) < 120 ||
      Math.hypot(cx, cz) < 60
    )
      continue;
    ctx.setTransform(
      ax / 50,
      az / 50,
      cx / 50,
      cz / 50,
      104 + x / 50,
      68 + z / 50,
    );
    ctx.fillStyle = "#" + color;
    ctx.fillRect(-0.5, -0.5, 1, 1);
  }
  return base;
}
function drawMap() {
  const ctx = el("map").getContext("2d");
  ctx.drawImage(mapBase, 0, 0);
  frame.players.forEach((p, i) => {
    if (i < 10 !== seat <= 10 || p[5] <= 0) return;
    ctx.save();
    ctx.translate(104 + p[0] / 50, 68 + p[2] / 50);
    ctx.rotate(i + 1 === seat ? yaw : p[3] / 1000);
    ctx.fillStyle =
      i + 1 === seat ? "#ffe391" : seat <= 10 ? "#68d8cb" : "#ffae6a";
    ctx.beginPath();
    ctx.moveTo(0, -4);
    ctx.lineTo(3, 3);
    ctx.lineTo(-3, 3);
    ctx.closePath();
    ctx.fill();
    ctx.restore();
  });
}
function hud(me, now) {
  drawMap();
  el("score").textContent =
    "TEAL  " + frame.scores[0] + "   /   " + frame.scores[1] + "  ORANGE";
  el("vitals").textContent =
    "HP " +
    me[5] +
    "   ·   Shield " +
    me[6] +
    "   ·   " +
    (me[8] & 2 ? "Reloading" : me[7] + " / 30");
  el("crosshair").hidden = !playing || paused || me[5] <= 0;
  el("feedback").textContent =
    me[5] <= 0 && playing
      ? "Respawn in " + Math.ceil(me[11] / 10) + "s"
      : now < hitUntil
        ? "Hit"
        : "";
  el("hint").textContent = document.pointerLockElement
    ? ""
    : "WASD move · Arrows aim · F fire · Click for mouse look";
  if (!el("roster").hidden && roster) {
    el("roster").textContent =
      roster.slots
        .map(
          ([controller, tag], i) =>
            (i === 0 ? "TEAL\n" : i === 10 ? "\nORANGE\n" : "") +
            (tag || (controller === 1 ? "PLAYER " : "BOT ") + (i + 1)) +
            (i + 1 === seat ? " (you)" : ""),
        )
        .join(" · ")
        .replace(" · \nORANGE", "\n\nORANGE") +
      "\n\n" +
      Math.round(fps) +
      " FPS";
  }
}
function paint(now) {
  requestAnimationFrame(paint);
  if (!frame || !seat || document.hidden) return;
  const dt = lastPaint ? Math.min(now - lastPaint, 150) : 16;
  lastPaint = now;
  frameTime += 0.06 * (dt - frameTime);
  fps = 1000 / frameTime;
  if (!paused && playing) {
    const speed = ((aiming() ? 1 : 1.9) * dt) / 1000;
    look(
      speed * (Number(keys.has("ArrowRight")) - Number(keys.has("ArrowLeft"))),
      speed * (Number(keys.has("ArrowUp")) - Number(keys.has("ArrowDown"))),
    );
  }
  if (now - lastHud > 120) {
    hud(frame.players[seat - 1], now);
    lastHud = now;
    if (frameTime > 40) quality = Math.max(0.55, quality - 0.06);
    else if (frameTime < 20) quality = Math.min(1, quality + 0.015);
  }
  const height = Math.min(
    innerHeight,
    Math.round((renderer.maxHeight * quality) / 8) * 8,
  );
  const width = Math.max(
    1,
    Math.round((height * innerWidth) / Math.max(1, innerHeight)),
  );
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width;
    canvas.height = height;
  }
  const me = frame.players[seat - 1],
    old = previous?.players[seat - 1] || me;
  const blend = Math.min(1, (now - received) / interval);
  const t =
    old[5] > 0 && me[5] > 0 && Math.hypot(old[0] - me[0], old[2] - me[2]) < 700
      ? blend
      : 1;
  const eye = [0, 1, 2].map((i) => (old[i] + (me[i] - old[i]) * t) / 100);
  eye[1] += me[8] & 1 ? 0.92 : 1.63;
  const actors = actorMesh(frame, previous, seat, blend, now * 0.012);
  const gun =
    playing && me[5] > 0
      ? rifleMesh(
          eye,
          yaw,
          pitch,
          aiming(),
          Math.max(0, 1 - (now - lastShot) / 120),
        )
      : null;
  renderer.draw(
    eye,
    yaw,
    pitch,
    ((aiming() ? 49 : 77) * Math.PI) / 180,
    actors,
    gun,
  );
}
async function start() {
  try {
    const res = await fetch("/laptop-yard.json");
    if (!res.ok) throw Error("Arena download failed");
    const shapes = await res.json();
    mapBase = buildMap(shapes);
    renderer = makeRenderer(canvas, yardMesh(shapes));
    bridge.ready();
    setInterval(tick, 1000 / 30);
    requestAnimationFrame(paint);
  } catch (error) {
    bridge.loadFailed("Laptop arena could not start. " + error.message);
  }
}
start();

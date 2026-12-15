"use strict";
const $ = (id) => document.getElementById(id);
let ready = false, starting = false, wokenAt = 0;
let listedAt = 0, listing = false;
// "nixos" or "windows", from the last listing; null until then.
let os = null, powering = false, poweredAt = 0;
const stopping = new Set();
const OS_NAMES = { nixos: "NixOS", windows: "Windows" };

function show() {
  const waking = !ready && Date.now() - wokenAt < 120000;
  $("pc").textContent = ready ? (os ? `${OS_NAMES[os]} で起動しています` : "起動しています")
    : waking ? "起動を待っています…" : "応答がありません";
  $("wake").hidden = ready;
  $("wake").disabled = waking;
  $("start").disabled = !ready || starting;
  $("running").hidden = !ready;
  $("power").hidden = !ready;
  $("switch").hidden = !os;
  if (os) $("switch").textContent = `${OS_NAMES[os === "nixos" ? "windows" : "nixos"]} で再起動`;
  $("switch").disabled = $("poweroff").disabled = powering;
}

async function power(action, question, done) {
  if (!confirm(`${question}起動中の Remote Control はすべて終了します。`)) return;
  powering = true;
  show();
  try {
    await post("/power", { action });
    $("msg").textContent = done;
    $("open").hidden = true;
    // The PC still answers for a few seconds: take no notice of it until it
    // has gone, and wait for it to come back after a reboot.
    ready = false;
    os = null;
    poweredAt = Date.now();
    wokenAt = action === "switch-os" ? poweredAt : 0;
  } catch (e) {
    $("msg").textContent = e.message;
  }
  powering = false;
  show();
}

async function post(path, body) {
  const r = await fetch(path, { method: "POST", body: JSON.stringify(body) });
  const reply = await r.json();
  if (!r.ok) throw new Error(reply.error);
  return reply;
}

function describe({ busy, idle, stops_in }) {
  const sessions = [busy && `作業中 ${busy}`, idle && `待機中 ${idle}`].filter(Boolean).join("、") || "セッションなし";
  return stops_in === null ? sessions : `${sessions}（使わなければ約 ${Math.ceil(stops_in / 60)} 分後に終了）`;
}

function showList(running) {
  $("note").textContent = running.length ? "" : "ありません";
  $("list").replaceChildren(...running.map((service) => {
    const item = document.createElement("li"), text = document.createElement("div");
    const use = document.createElement("small"), button = document.createElement("button");
    use.textContent = describe(service);
    text.append(service.name, use);
    button.textContent = stopping.has(service.name) ? "終了中…" : "終了";
    button.disabled = stopping.has(service.name);
    button.setAttribute("aria-label", `${service.name} を終了`);
    button.onclick = () => stop(service, button);
    item.append(text, button);
    return item;
  }));
}

async function refresh() {
  if (listing) return;
  listing = true;
  try {
    const r = await fetch("/list");
    const reply = await r.json();
    if (!r.ok) throw new Error(reply.error);
    os = reply.os;
    showList(reply.running);
  } catch (e) {
    os = null;
    $("list").replaceChildren();
    $("note").textContent = `一覧を取得できません: ${e.message}`;
  }
  listedAt = Date.now();
  listing = false;
  show();
}

async function stop({ name, busy }, button) {
  const warning = busy ? `作業中のセッションが ${busy} つあります。` : "";
  if (!confirm(`${warning}${name} の Remote Control を終了しますか？`)) return;
  stopping.add(name);
  button.disabled = true;
  button.textContent = "終了中…";
  try {
    await post("/stop", { dir: name });
    $("msg").textContent = `${name} を終了しました。`;
    $("open").hidden = true;
  } catch (e) {
    $("msg").textContent = e.message;
  }
  stopping.delete(name);
  refresh();
}

async function poll() {
  if (!document.hidden) {
    try {
      ready = (await (await fetch("/status")).json()).ready && Date.now() - poweredAt > 30000;
      show();
      // Each listing is an SSH login, so ask less often than for the status.
      if (ready && Date.now() - listedAt > 15000) refresh();
    } catch {
      ready = false;
      show();
      $("pc").textContent = "Pi に接続できません";
    }
  }
  setTimeout(poll, 3000);
}

$("wake").onclick = async () => {
  $("msg").textContent = "";
  try {
    await post("/wake", {});
    wokenAt = Date.now();
    show();
  } catch (e) {
    $("msg").textContent = e.message;
  }
};

$("switch").onclick = () => {
  const other = OS_NAMES[os === "nixos" ? "windows" : "nixos"];
  power("switch-os", `${other} で再起動しますか？`, `${other} で再起動しています…`);
};

$("poweroff").onclick = () => power("poweroff", "PC の電源を切りますか？", "電源を切りました。");

$("form").onsubmit = async (event) => {
  event.preventDefault();
  const code = $("code").value;
  $("code").value = "";
  $("open").hidden = true;
  $("msg").textContent = "起動しています…";
  starting = true;
  show();
  try {
    const { url } = await post("/start", { dir: $("dir").value, code });
    $("open").href = url;
    $("open").hidden = false;
    $("msg").textContent = "起動しました。2 時間使わないと自動で終了します。";
  } catch (e) {
    $("msg").textContent = e.message;
  }
  starting = false;
  show();
  refresh();
};

poll();

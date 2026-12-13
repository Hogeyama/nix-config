"use strict";
const $ = (id) => document.getElementById(id);
let ready = false, starting = false, wokenAt = 0;
let listedAt = 0, listing = false;
const stopping = new Set();

function show() {
  const waking = !ready && Date.now() - wokenAt < 120000;
  $("pc").textContent = ready ? "起動しています" : waking ? "起動を待っています…" : "応答がありません";
  $("wake").hidden = ready;
  $("wake").disabled = waking;
  $("start").disabled = !ready || starting;
  $("running").hidden = !ready;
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
    showList(reply.running);
  } catch (e) {
    $("list").replaceChildren();
    $("note").textContent = `一覧を取得できません: ${e.message}`;
  }
  listedAt = Date.now();
  listing = false;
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
      ready = (await (await fetch("/status")).json()).ready;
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

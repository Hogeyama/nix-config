"use strict";
const $ = (id) => document.getElementById(id);
let ready = false, starting = false, wokenAt = 0;

function show() {
  const waking = !ready && Date.now() - wokenAt < 120000;
  $("pc").textContent = ready ? "起動しています" : waking ? "起動を待っています…" : "応答がありません";
  $("wake").hidden = ready;
  $("wake").disabled = waking;
  $("start").disabled = !ready || starting;
}

async function post(path, body) {
  const r = await fetch(path, { method: "POST", body: JSON.stringify(body) });
  const reply = await r.json();
  if (!r.ok) throw new Error(reply.error);
  return reply;
}

async function poll() {
  if (!document.hidden) {
    try {
      ready = (await (await fetch("/status")).json()).ready;
      show();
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
};

poll();

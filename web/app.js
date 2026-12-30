const el = id => document.getElementById(id);
let token, base, pendingKey;
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
const error = e => { el("message").textContent = e.message; };

async function api(path, options = {}) {
  const headers = new Headers(options.headers);
  if (token) headers.set("Authorization", "Bearer " + token);
  const res = await fetch(base + path, { ...options, headers, signal: AbortSignal.timeout(8000) });
  if (!res.ok) throw new Error("HTTP " + res.status + (res.status === 409 ? " · No free credits" : " · Request failed"));
  return res.json();
}

function node(tag, text) {
  const item = document.createElement(tag);
  item.textContent = text;
  return item;
}

function cards(id, values) {
  el(id).replaceChildren(...Object.entries(values).map(([key, value]) => {
    const card = node("article", key);
    card.append(node("b", value));
    return card;
  }));
}

async function credits() {
  const me = await api("/me");
  cards("credits", {Available: me.available, Held: 3 - me.available - me.charged, Charged: me.charged});
}

async function dashboard() {
  try {
    const m = await api("/ops");
    el("message").textContent = "";
    el("clock").textContent = "LIVE / " + new Date().toISOString() + " / 3 S REFRESH";
    cards("metrics", {"Requests / s":m.rps,"Server errors":m.error+"%","p95 response":m.p95+" ms",
      "Worker":m.worker,"Queued":m.queued,"Running":m.running,"Completed":m.done,"Failed":m.failed+"%"});
    el("codes").replaceChildren(...Object.entries(m.codes).map(([code, count]) => {
      const row = node("div", code);
      const bar = document.createElement("progress");
      bar.max = m.requests;
      bar.value = count;
      row.append(bar, String(count));
      return row;
    }));
    el("alerts").replaceChildren(...m.alerts.map(text => {
      const line = node("div", "FIRING · " + text);
      line.className = "alarm";
      return line;
    }));
    if (!m.alerts.length) el("alerts").textContent = "No active alerts";
  } catch (e) {
    el("clock").textContent = "STALE / CHECK CONNECTION";
    error(e);
  }
  setTimeout(dashboard, 3000);
}

el("exit").onclick = () => location.reload();
el("login").onsubmit = async event => {
  event.preventDefault();
  try {
    const config = await (await fetch("/assets/config.json")).json();
    if (config.base !== "/api") throw new Error("Unsafe API configuration");
    base = config.base;
    const name = el("name").value;
    const result = await api("/login", {method:"POST",headers:{"Content-Type":"application/json"},
      body:JSON.stringify({name,password:el("password").value})});
    token = result.token;
    el("password").value = "";
    el("message").textContent = "";
    el("login").hidden = true;
    el("exit").hidden = false;
    el(name === "ops" ? "ops" : "studio").hidden = false;
    if (name === "ops") dashboard();
    else await credits();
  } catch (e) { error(e); }
};

el("generate").onclick = async () => {
  const button = el("generate");
  button.disabled = true;
  el("message").textContent = "";
  pendingKey ||= crypto.randomUUID();
  try {
    const {id} = await api("/generate",{method:"POST",headers:{"Idempotency-Key":pendingKey}});
    await credits();
    while (true) {
      const job = await api("/jobs/" + id);
      el("job").textContent = id + " · " + job.state + " · attempt " + job.attempt;
      if (["done","failed"].includes(job.state)) break;
      await wait(2000);
    }
    pendingKey = null;
    await credits();
  } catch (e) { error(e); }
  finally {
    button.disabled = false;
    button.textContent = pendingKey ? "Retry same request" : "Generate video";
  }
};

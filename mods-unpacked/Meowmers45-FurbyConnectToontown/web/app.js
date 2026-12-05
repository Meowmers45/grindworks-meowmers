/* Furby x Grindworks control panel. No framework, no build step. */
const $ = (id) => document.getElementById(id);
let appState = null;
let eventsSig = "";
let activitySig = "";
let reactionSig = "";
let slosSig = "";
let furbyListSig = "";
let toastTimer = null;

const PERSONALITIES = [
  { index: 0, name: "Base", emoji: "🌀" },
  { index: 1, name: "DJ", emoji: "🎧" },
  { index: 2, name: "Princess", emoji: "👑" },
  { index: 3, name: "Ninja", emoji: "🥷" },
  { index: 4, name: "Pirate", emoji: "🏴‍☠️" },
  { index: 5, name: "Cat", emoji: "🐱" },
  { index: 6, name: "Popstar", emoji: "⭐" },
];

function esc(value) {
  return String(value == null ? "" : value).replace(/[&<>"]/g, (c) => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;"}[c]));
}

function fmtTime(seconds) {
  if (!seconds) return "";
  return new Date(seconds * 1000).toLocaleTimeString();
}

async function api(path, options = {}) {
  const request = { ...options, headers: { "Content-Type": "application/json", ...(options.headers || {}) } };
  const response = await fetch(path, request);
  let data = null;
  try { data = await response.json(); } catch (_error) { data = null; }
  if (!response.ok) {
    throw new Error((data && data.detail) || `Request failed (HTTP ${response.status})`);
  }
  return data;
}

function toast(message, isError = false) {
  const el = $("toast");
  el.textContent = message;
  el.classList.toggle("error", isError);
  el.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove("show"), 3200);
}

async function run(button, task) {
  const label = button ? button.textContent : "";
  if (button) { button.disabled = true; button.textContent = "…"; }
  try {
    await task();
  } catch (error) {
    toast(error.message, true);
  } finally {
    if (button) { button.disabled = false; button.textContent = label; }
    refresh();
  }
}

function setChip(id, text, on) {
  const chip = $(id);
  chip.lastChild.textContent = " " + text;
  chip.classList.toggle("on", Boolean(on));
}

function setValue(id, value) {
  const el = $(id);
  if (!el || document.activeElement === el) return;
  if (el.type === "checkbox") el.checked = Boolean(value);
  else el.value = value == null ? "" : value;
}

function renderFurby(furby, app) {
  $("chip-backend").textContent = app.backend === "demo" ? "simulated Furby" : `backend: ${app.backend}`;
  $("chip-furby").classList.toggle("on", Boolean(furby.connected));
  $("chip-furby").innerHTML = `<i class="dot"></i> ${furby.connected ? esc(furby.name) : "furby offline"}`;
  $("furby-address").textContent = furby.address || "not connected";
  setValue("address", furby.address || "");
  $("furby-error").textContent = furby.error || "";
  $("furby-meta").innerHTML = [
    `state: ${esc(furby.state)}`,
    furby.firmware ? `firmware: ${esc(furby.firmware)}` : "",
    furby.swapofwa && furby.swapofwa.found ? `SWAPOFWA.DLC: slot ${furby.swapofwa.slot}${furby.swapofwa.active ? " (active)" : " (inactive)"}` : "",
  ].filter(Boolean).join("<br>");
  const sig = JSON.stringify({ reading: furby.dlc_reading, slots: furby.slots });
  if (sig === slosSig) return;
  slosSig = sig;
  const container = $("dlc");
  if (furby.dlc_reading) { container.innerHTML = `<p class="hint">Reading DLC slots…</p>`; return; }
  if (!furby.slots || !furby.slots.length) { container.innerHTML = `<p class="hint">No DLC slots reported yet.</p>`; return; }
  container.innerHTML = furby.slots.map((slot) => `
    <div class="dlc-row ${slot.active ? "active" : ""}">
      <span class="slot">#${slot.slot}</span>
      <span>${esc(slot.name)} <span class="hint">${slot.checksum}</span></span>
      <span class="tag">${slot.active ? "active" : ""}${slot.swapofwa && !slot.active ? "SWAPOFWA" : ""}</span>
      <button class="small" data-slot="${slot.slot}" ${slot.active ? "disabled" : ""}>Activate</button>
    </div>`).join("");
  container.querySelectorAll("button[data-slot]").forEach((button) => {
    button.addEventListener("click", () => run(button, async () => {
      const address = appState && appState.furby ? appState.furby.address : "";
      await api("/api/dlc/activate", { method: "POST", body: JSON.stringify({ slot: Number(button.dataset.slot), address }) });
      toast("Slot activated");
    }));
  });
}

function renderFurbyList(furbies, primaryAddress) {
  const container = $("furby-list");
  const rows = (furbies || []).slice().sort((a, b) => Number(a.order != null ? a.order : 999) - Number(b.order != null ? b.order : 999));
  const visible = rows.filter((f) => f.connected || f.state === "connecting" || Boolean(f.error));
  const signature = JSON.stringify(visible.map((f) => [f.address, f.name, f.state, f.connected, f.dlc_reading, f.error, f.swapofwa ? f.swapofwa.found : false, f.slots ? f.slots.length : 0, f.personality && f.personality.applied ? f.personality.applied.index : null]));
  if (signature === furbyListSig) return;
  furbyListSig = signature;
  if (visible.length <= 1) {
    container.innerHTML = "";
    return;
  }
  const connectedCount = rows.filter((f) => f.connected).length;
  container.innerHTML = '<div class="furby-list-title">Connected Furbies (' + connectedCount + ')</div>' + visible.map((f) => {
    const badge = f.connected
      ? (f.dlc_reading ? "reading DLC" : (f.swapofwa && f.swapofwa.found ? "SWAPOFWA" : "no DLC"))
      : (f.state === "connecting" ? "connecting" : "offline");
    return '<div class="furby-item ' + (f.address === primaryAddress ? "primary" : "") + '">' +
      '<span class="order">' + (Number(f.order) >= 0 ? Number(f.order) + 1 : "–") + '</span>' +
      '<span><span class="who">' + esc(f.name) + '</span><br><span class="addr">' + esc(f.address) + '</span></span>' +
      '<span class="badge ' + (f.connected ? "" : "off") + '">' + esc(badge) + '</span>' +
      '<button class="small" data-disconnect="' + esc(f.address) + '">Disconnect</button>' +
      '</div>';
  }).join("");
  container.querySelectorAll("button[data-disconnect]").forEach((button) => {
    button.addEventListener("click", () => run(button, async () => {
      await api("/api/disconnect", { method: "POST", body: JSON.stringify({ address: button.dataset.disconnect }) });
      toast("Furby disconnected");
    }));
  });
}

function renderGame(game) {
  $("chip-game").classList.toggle("on", Boolean(game.linked));
  $("chip-game").innerHTML = `<i class="dot"></i> ${game.linked ? "game linked" : "waiting for a run"}`;
  $("game-toon").textContent = game.linked ? game.name : "—";
  $("game-species").textContent = game.linked ? game.species : "—";
  $("game-beans").textContent = game.linked ? Number(game.jellybeans || 0).toLocaleString() : "—";
  $("game-players").textContent = game.linked
    ? `${game.players} Toon${game.players === 1 ? "" : "s"}${game.session_active ? " (multiplayer)" : ""}`
    : "—";
  $("game-battle").textContent = game.linked ? (game.in_battle ? "in a Cog battle" : "exploring") : "—";
  $("game-floor").textContent = game.floor || (game.linked ? "between floors" : "waiting");
  const current = Number(game.laff_current) || 0;
  const max = Number(game.laff_max) || 0;
  $("laff-text").textContent = `${current} / ${max || "?"}`;
  $("laff-fill").style.width = max > 0 ? `${Math.max(0, Math.min(100, (current / max) * 100))}%` : "0%";
  const controller = appState.controller || {};
  $("controller-meta").innerHTML = controller.enabled
    ? `Antenna controller: ${controller.active ? "active" : "idle"}${controller.direction && controller.direction !== "neutral" ? ` (${esc(controller.direction)})` : ""}${controller.error ? `<br><span style="color:var(--warn)">${esc(controller.error)}</span>` : ""}`
    : "Antenna controller off.";
}

function renderPersonality(personality) {
  const shown = personality.preview || personality.applied;
  const source = Number(personality.source) || 0;
  if (shown) {
    $("p-emoji").textContent = shown.emoji || "?";
    $("p-name").textContent = shown.name || "Personality";
    $("p-blurb").textContent = shown.blurb || (personality.enabled ? `Following jellybeans (${source.toLocaleString()}).` : "Preview of the personality for your current jellybean count.");
  } else {
    $("p-emoji").textContent = "?";
    $("p-name").textContent = "No personality";
    $("p-blurb").textContent = "Start a run or connect a Furby with SWAPOFWA.DLC installed.";
  }
  $("personality-hint").textContent = personality.available
    ? (personality.enabled ? `following jellybeans (${source.toLocaleString()})` : "manual")
    : "SWAPOFWA.DLC not found";
  setValue("p-follow", personality.enabled);
  setValue("p-mapping", personality.mapping);
  setValue("p-cycle", personality.cycle_size);
  if ($("p-buttons").childElementCount !== PERSONALITIES.length) {
    $("p-buttons").innerHTML = PERSONALITIES.map((item) =>
      `<button data-index="${item.index}">${item.emoji} ${item.name}</button>`).join("");
    $("p-buttons").querySelectorAll("button[data-index]").forEach((button) => {
      button.addEventListener("click", () => run(button, async () => {
        const address = appState && appState.furby ? appState.furby.address : "";
        await api("/api/personality/test", { method: "POST", body: JSON.stringify({ index: Number(button.dataset.index), address }) });
        toast("Personality sent");
      }));
    });
  }
  $("p-buttons").querySelectorAll("button[data-index]").forEach((button) => {
    button.disabled = !personality.available;
  });
}

function renderSettings(settings) {
  setValue("s-cooldown", settings.reaction_cooldown);
  setValue("s-threshold", settings.population_threshold);
  setValue("s-players", settings.react_to_population);
  setValue("s-battles", settings.react_to_battles);
  setValue("s-controller", settings.furby_controller);
  setValue("s-paused", settings.paused);
  setValue("s-demo", settings.demo_furby);
}

function renderReactions(reactions, personality) {
  const sig = JSON.stringify({ selected: reactions.selected, available: personality.available });
  if (sig === reactionSig) return;
  reactionSig = sig;
  $("reactions").innerHTML = reactions.events.map((event) => {
    const selected = (reactions.selected && reactions.selected[event.key]) || event.default;
    const options = event.choices.map((choice) => {
      const value = JSON.stringify(choice.action);
      const isSelected = JSON.stringify(choice.action) === JSON.stringify(selected);
      return `<option value="${value}" ${isSelected ? "selected" : ""}>${esc(choice.label)} (${choice.action.join("/")})</option>`;
    }).join("");
    return `
      <div class="reaction">
        <div><div class="label">${esc(event.label)}</div><div class="desc">${esc(event.description)}</div></div>
        <select data-key="${esc(event.key)}">${options}</select>
        <button class="small" data-test="${esc(event.key)}">Test</button>
      </div>`;
  }).join("");
  $("reactions").querySelectorAll("select[data-key]").forEach((select) => {
    select.addEventListener("change", async () => {
      try {
        await api("/api/settings", { method: "POST", body: JSON.stringify({ reaction_actions: { [select.dataset.key]: JSON.parse(select.value) } }) });
      } catch (error) { toast(error.message, true); }
      refresh();
    });
  });
  $("reactions").querySelectorAll("button[data-test]").forEach((button) => {
    button.addEventListener("click", () => run(button, async () => {
      await api("/api/reactions/test", { method: "POST", body: JSON.stringify({ event: button.dataset.test }) });
      toast("Reaction sent");
    }));
  });
}

function renderActivity(activity, events) {
  const sig = JSON.stringify([activity.length ? activity[activity.length - 1].id : 0, activity.length, events.map((e) => `${e.kind}|${e.message}`)]);
  if (sig === activitySig) return;
  activitySig = sig;
  $("activity").innerHTML = activity.slice(-40).reverse().map((entry) => `
    <li><span class="level ${esc(entry.level)}">${esc(entry.level)}</span>
    <span>${esc(entry.message)}</span><span class="time">${fmtTime(entry.at)}</span></li>`).join("");
  const eventsSigNext = JSON.stringify(events.map((e) => `${e.kind}|${e.message}`));
  if (eventsSigNext !== eventsSig) {
    eventsSig = eventsSigNext;
    $("events").innerHTML = events.slice().reverse().map((event) => `
      <li><span>${esc(event.kind.replace(/_/g, " "))}</span><span class="hint">${esc(event.message)}</span>
      <span class="time">${fmtTime(event.at)}</span></li>`).join("");
  }
}

function render(s) {
  appState = s;
  renderFurby(s.furby, s.app);
  renderFurbyList(s.furbies || [], s.furby ? s.furby.address : "");
  renderGame(s.game || {});
  renderPersonality(s.personality);
  renderSettings(s.settings);
  renderReactions(s.reactions, s.personality);
  renderActivity(s.activity || [], s.events || []);
  $("config-path").textContent = `settings: ${s.app.config_path}`;
  $("version").textContent = `bridge v${s.app.version}`;
}

async function refresh() {
  try {
    render(await api("/api/state"));
  } catch (error) {
    console.error(error);
  }
}

function patch(patch, message) {
  api("/api/settings", { method: "POST", body: JSON.stringify(patch) })
    .then(() => { if (message) toast(message); refresh(); })
    .catch((error) => toast(error.message, true));
}

function wire() {
  $("btn-scan").addEventListener("click", (event) => run(event.currentTarget, async () => {
    const data = await api("/api/scan", { method: "POST", body: JSON.stringify({ show_all: false }) });
    renderDevices(data.devices || []);
    toast(`Found ${data.devices.length} device(s)`);
  }));
  $("btn-connect").addEventListener("click", (event) => run(event.currentTarget, async () => {
    await api("/api/connect", { method: "POST", body: JSON.stringify({ address: $("address").value.trim() || null }) });
    toast("Connecting…");
  }));
  $("btn-disconnect").addEventListener("click", (event) => run(event.currentTarget, async () => {
    await api("/api/disconnect", { method: "POST", body: JSON.stringify({}) });
    toast("All Furbies disconnected");
  }));
  $("btn-refresh-dlc").addEventListener("click", (event) => run(event.currentTarget, async () => {
    const address = appState && appState.furby ? appState.furby.address : "";
    await api("/api/dlc/refresh", { method: "POST", body: JSON.stringify({ address }) });
    toast("DLC refreshed");
  }));
  $("p-follow").addEventListener("change", () => patch({ personality_follow: $("p-follow").checked }));
  $("p-mapping").addEventListener("change", () => patch({ personality_mapping: $("p-mapping").value }));
  $("p-cycle").addEventListener("change", () => patch({ personality_cycle_size: Number($("p-cycle").value) || 1 }));
  $("s-cooldown").addEventListener("change", () => patch({ reaction_cooldown: Number($("s-cooldown").value) || 0 }));
  $("s-threshold").addEventListener("change", () => patch({ population_threshold: Number($("s-threshold").value) || 1 }));
  $("s-players").addEventListener("change", () => patch({ react_to_population: $("s-players").checked }));
  $("s-battles").addEventListener("change", () => patch({ react_to_battles: $("s-battles").checked }));
  $("s-controller").addEventListener("change", () => patch({ furby_controller: $("s-controller").checked }));
  $("s-paused").addEventListener("change", () => patch({ paused: $("s-paused").checked }));
  $("s-demo").addEventListener("change", () => patch({ demo_furby: $("s-demo").checked }, "Backend changed"));
  $("btn-save").addEventListener("click", () => patch({
    reaction_cooldown: Number($("s-cooldown").value) || 0,
    population_threshold: Number($("s-threshold").value) || 1,
    react_to_population: $("s-players").checked,
    react_to_battles: $("s-battles").checked,
    furby_controller: $("s-controller").checked,
    paused: $("s-paused").checked,
  }, "Settings saved"));
  $("btn-reset-reactions").addEventListener("click", (event) => run(event.currentTarget, async () => {
    await api("/api/reactions/reset", { method: "POST" });
    reactionSig = "";
    toast("Reaction defaults restored");
  }));
  $("btn-clear").addEventListener("click", (event) => run(event.currentTarget, async () => {
    await api("/api/activity/clear", { method: "POST" });
    activitySig = "";
  }));
  startStream();
  setInterval(refresh, 5000);
}

function renderDevices(devices) {
  const container = $("device-list");
  if (!devices.length) { container.innerHTML = `<p class="hint">No Furby found. Wake it and scan again.</p>`; return; }
  container.innerHTML = devices.map((device) => `
    <div class="device">
      <div><div class="name">${esc(device.name)}</div><div class="addr">${esc(device.address)}</div></div>
      <button class="small primary" data-address="${esc(device.address)}" data-name="${esc(device.name)}">Connect</button>
    </div>`).join("");
  container.querySelectorAll("button[data-address]").forEach((button) => {
    button.addEventListener("click", () => run(button, async () => {
      $("address").value = button.dataset.address;
      await api("/api/connect", { method: "POST", body: JSON.stringify({ address: button.dataset.address, name: button.dataset.name }) });
      toast("Connecting…");
    }));
  });
}

function startStream() {
  const source = new EventSource("/api/events");
  source.addEventListener("state", (event) => {
    try { render(JSON.parse(event.data)); } catch (error) { console.error(error); }
  });
  source.onerror = () => {
    $("chip-backend").textContent = "backend: reconnecting…";
  };
}

document.addEventListener("DOMContentLoaded", () => {
  wire();
  refresh();
});

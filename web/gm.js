const byId = id => document.getElementById(id);
const loginEl = byId("gmLogin");
const dashboardEl = byId("gmDashboard");
const form = byId("gmForm");
const orgInput = byId("gmOrg");
const businessInput = byId("gmBusiness");
const audienceInput = byId("gmAudience");
const errorEl = byId("gmError");
const identityEl = byId("gmIdentity");
const connectionEl = byId("gmConnection");
const playerList = byId("playerList");
const playerEmpty = byId("playerEmpty");
const playerSummary = byId("playerSummary");
const joinQr = byId("joinQr");
const joinUrlText = byId("joinUrlText");
const joinUrlInput = byId("joinUrlInput");
const joinHint = byId("joinHint");
const joinAddressSelect = byId("joinAddressSelect");
const joinAddressLabel = byId("joinAddressLabel");
const startBtn = byId("startBtn");
const startHint = byId("startHint");

const ONLINE = location.protocol === "https:";
const PROJECTION = location.pathname.endsWith("/projection");
const PLAYERS_REFRESH_MS = 2000;
let gmOrg = "";
let gmBusiness = "";
let gmAudience = "";
let signedIn = false;
let stopped = false;
let accepted = false;
let ws = null;
let heartbeat = null;
let reconnectTimer = null;
let reconnectAttempts = 0;
let gameState = "waiting";
let canStart = false;
let lastPlayers = null;
let startAskedAt = 0;
let joinUrlEdited = false;

function cellName(id) {
  return "ABCDE"[(id - 1) % 5] + (Math.floor((id - 1) / 5) + 1);
}

function load(store, key) { try { return store.getItem(key) || ""; } catch (e) { return ""; } }
function save(store, key, value) { try { store.setItem(key, value); } catch (e) {} }
function forget(store, key) { try { store.removeItem(key); } catch (e) {} }

let gmToken = load(sessionStorage, "cm.gm.token");
if (!gmToken) {
  gmToken = Array.from(crypto.getRandomValues(new Uint32Array(4)), n => n.toString(16)).join("");
  save(sessionStorage, "cm.gm.token", gmToken);
}

// Online, the coordinator opens this page with the login token and the identity of the game after the #.
const fromCoordinator = new URLSearchParams(location.hash.slice(1));
let loginToken = fromCoordinator.get("token") || load(sessionStorage, "cm.gm.login");
if (fromCoordinator.get("token")) {
  save(sessionStorage, "cm.gm.login", loginToken);
  save(sessionStorage, "cm.gm.org", fromCoordinator.get("org") || "");
  save(sessionStorage, "cm.gm.business", fromCoordinator.get("business") || "");
  save(sessionStorage, "cm.gm.audience", fromCoordinator.get("audience") || "");
  history.replaceState(null, "", location.pathname + location.search);
}

function showDashboard() {
  signedIn = true;
  stopped = false;
  identityEl.textContent = [gmOrg, gmBusiness, gmAudience].filter(Boolean).join(" \u00b7 ");
  loginEl.classList.add("hidden");
  dashboardEl.classList.remove("hidden");
  document.title = PROJECTION ? "Planet C" : "Game Master - " + gmOrg;
  renderPlayers([]);
  updateStartButton([]);
  if (!joinUrlEdited) showJoinUrl(guessJoinUrl(null, null));
  connect();
}

function showLogin(message) {
  signedIn = false;
  disconnect();
  dashboardEl.classList.add("hidden");
  loginEl.classList.remove("hidden");
  document.title = "Game Master";
  errorEl.textContent = message || "";
  orgInput.focus();
}

function roleSelect(player, roles) {
  const select = document.createElement("select");
  select.className = "player-role-select";
  select.add(new Option("Choose a role...", ""));
  roles.forEach(r => {
    const option = new Option(r.name + " (" + r.assigned + "/" + r.capacity + ")", r.name);
    option.disabled = r.name !== "Ranger" && r.assigned >= r.capacity && player.role !== r.name;
    select.add(option);
  });
  select.value = player.role;
  select.addEventListener("change", () => {
    send({ type: "gmAssignRole", player: player.name, role: select.value });
    select.blur();
  });
  return select;
}

function renderPlayers(players, roles = [], phase = "lobby") {
  if (playerList.contains(document.activeElement)) return;
  playerList.innerHTML = "";
  players.forEach(p => {
    const li = document.createElement("li");

    const dot = document.createElement("span");
    dot.className = "player-dot" + (p.connected ? " connected" : "");

    const name = document.createElement("span");
    name.className = "player-name";
    name.textContent = p.name;

    li.appendChild(dot);
    li.appendChild(name);

    if (phase === "lobby" && roles.length > 0) {
      li.appendChild(roleSelect(p, roles));
    } else if (p.role) {
      const role = document.createElement("span");
      role.className = "player-role";
      role.textContent = p.role;
      li.appendChild(role);
    }

    playerList.appendChild(li);
  });

  const online = players.filter(p => p.connected).length;
  playerList.classList.toggle("hidden", players.length === 0);
  playerEmpty.classList.toggle("hidden", players.length > 0);
  playerSummary.textContent = players.length === 0
    ? ""
    : players.length + (players.length === 1 ? " player" : " players") + " joined, " + online + " online";
}

function isLoopback(host) {
  return host === "localhost" || host === "::1" || host === "[::1]" || /^127\./.test(host);
}

function buildJoinUrl(address, port) {
  return "http://" + address + (port ? ":" + port : "") + "/";
}

function guessJoinUrl(addresses, port) {
  if (ONLINE) return new URL("./", location.href).href;
  port = port || location.port;
  if (addresses && addresses.length > 0) {
    const address = addresses.includes(location.hostname) ? location.hostname : addresses[0];
    return buildJoinUrl(address, port);
  }
  return location.protocol + "//" + location.host + "/";
}

let shownAddresses = "";
function showAddressChoices(addresses, port) {
  const key = JSON.stringify([addresses, port]);
  if (key === shownAddresses) return;
  shownAddresses = key;
  joinAddressSelect.innerHTML = "";
  (addresses || []).forEach(address => {
    const option = document.createElement("option");
    option.value = buildJoinUrl(address, port || location.port);
    option.textContent = address;
    joinAddressSelect.appendChild(option);
  });
  const several = (addresses || []).length > 1;
  joinAddressSelect.classList.toggle("hidden", !several);
  joinAddressLabel.classList.toggle("hidden", !several);
  joinAddressSelect.value = joinUrlText.textContent;
}

joinAddressSelect.addEventListener("change", () => {
  joinUrlEdited = true;
  showJoinUrl(joinAddressSelect.value);
});

function showJoinUrl(url) {
  CormasJoin.show(joinQr, joinUrlText, url);
  CormasJoin.show(byId("qrOverlayCode"), byId("qrOverlayUrl"), url);
  if (document.activeElement !== joinUrlInput) joinUrlInput.value = url;
  let host = "";
  try { host = new URL(url).hostname; } catch (e) {}
  const local = isLoopback(host);
  joinHint.className = local ? "warning" : "";
  joinHint.textContent = local
    ? "No network address found on this laptop. Connect it to the Wi-Fi of the players, or type its address here."
    : "Players scan the code or type the address, then enter their name and click Join." + (ONLINE ? "" : " Their device must be on the same network.");
}

joinUrlInput.addEventListener("input", () => {
  const url = joinUrlInput.value.trim();
  if (!url) return;
  joinUrlEdited = true;
  showJoinUrl(url);
});

function updateStartButton(players) {
  if (players) {
    lastPlayers = players;
    canStart = players.length > 0 && players.every(p => p.role);
  }
  const ready = accepted && ws && ws.readyState === WebSocket.OPEN;
  startBtn.disabled = !(canStart && ready && gameState === "waiting");
  startBtn.textContent =
    gameState === "started" ? "Game started" :
    gameState === "starting" ? "Starting..." : "Start the game";
  let hint = "";
  let warning = false;
  if (gameState === "started") hint = "The game is running.";
  else if (gameState === "starting") hint = "";
  else if (!lastPlayers || lastPlayers.length === 0) hint = "Waiting for players to join.";
  else if (!canStart) { hint = "Every player needs a role before the game can start. Choose a role for each player in the list on the right."; warning = true; }
  else hint = "All players have a role. You can start the game.";
  startHint.textContent = hint;
  startHint.className = warning ? "warning" : "";
}

function markGameRunning() {
  if (gameState === "started") return;
  gameState = "started";
  updateStartButton();
}

startBtn.addEventListener("click", () => {
  if (startBtn.disabled) return;
  if (!confirm("Start the game now? Players cannot join after the game has started.")) return;
  gameState = "starting";
  updateStartButton();
  startAskedAt = Date.now();
  send({ type: "gmStart" });
});

const tabs = { game: byId("tabGame"), results: byId("tabResults"), charts: byId("tabCharts") };
const panels = { game: byId("panelGame"), results: byId("panelResults"), charts: byId("panelCharts") };
let currentTab = "game";

function selectTab(name) {
  currentTab = name;
  if (!PROJECTION) send({ type: "gmShowTab", tab: name });
  Object.keys(tabs).forEach(key => {
    tabs[key].setAttribute("aria-selected", String(key === name));
    panels[key].classList.toggle("hidden", key !== name);
  });
  setTabAlert(name, false);
}

function setTabAlert(name, on) {
  let dot = tabs[name].querySelector(".dot");
  if (on && currentTab !== name && !dot) {
    dot = document.createElement("span");
    dot.className = "dot";
    tabs[name].appendChild(dot);
  } else if (!on && dot) dot.remove();
}

tabs.game.addEventListener("click", () => selectTab("game"));
tabs.results.addEventListener("click", () => selectTab("results"));
tabs.charts.addEventListener("click", () => selectTab("charts"));

const chartData = { families: [], rounds: 0, ranger: [], previous: [], session: 1 };
let gmCharts = null;
const shareChartsBtn = byId("shareChartsBtn");
const shareChartsHint = byId("shareChartsHint");

function updateCharts(m) {
  if (m.families) chartData.families = m.families;
  if (m.rounds != null) chartData.rounds = m.rounds;
  if (m.ranger) chartData.ranger = m.ranger;
  if (m.previous) chartData.previous = m.previous;
  if (m.session) chartData.session = m.session;
  const ready = (chartData.families.length > 0 && chartData.rounds > 0) || chartData.previous.length > 0;
  byId("chartsEmpty").classList.toggle("hidden", ready);
  byId("chartsWrap").classList.toggle("hidden", !ready);
  if (ready && window.PlanetCharts) {
    if (!gmCharts) gmCharts = PlanetCharts.mount(byId("gmCharts"));
    gmCharts.update(chartData);
  }
}

shareChartsBtn.addEventListener("click", () => {
  send({ type: "gmShowCharts" });
  shareChartsHint.textContent = "Charts sent to the players (after round " + chartData.rounds + ").";
});

const resultsEmpty = byId("resultsEmpty");
const resultsWrap = byId("resultsWrap");
const resultsTable = byId("resultsTable");

function renderResults(families, rounds) {
  const played = Math.max(rounds || 0, ...families.map(f => (f.gains || []).length));
  if (!families.length || played === 0) {
    resultsEmpty.classList.remove("hidden");
    resultsWrap.classList.add("hidden");
    return;
  }
  resultsEmpty.classList.add("hidden");
  resultsWrap.classList.remove("hidden");
  const sorted = families.slice().sort((a, b) => b.total - a.total || a.name.localeCompare(b.name));
  const best = sorted[0].total;

  resultsTable.innerHTML = "";
  const head = resultsTable.createTHead().insertRow();
  ["#", "Family"].concat(Array.from({ length: played }, (_, i) => "Round " + (i + 1)), ["Total", "Stock"])
    .forEach(label => {
      const th = document.createElement("th");
      th.textContent = label;
      head.appendChild(th);
    });
  const body = resultsTable.createTBody();
  sorted.forEach((family, index) => {
    const row = body.insertRow();
    if (family.total === best && best > 0) row.className = "leader";
    const cells = [index + 1, family.name]
      .concat(Array.from({ length: played }, (_, i) => (family.gains || [])[i] ?? "-"), [family.total, family.stock]);
    cells.forEach((value, i) => {
      const td = row.insertCell();
      td.textContent = value;
      if (i >= cells.length - 2) td.className = "total";
    });
    (family.harvesters || []).forEach(h => {
      const member = body.insertRow();
      member.className = "member";
      ["", h.name]
        .concat(Array.from({ length: played }, (_, i) => (h.gains || [])[i] ?? "-"), [h.total, ""])
        .forEach(value => { member.insertCell().textContent = value; });
    });
  });
}


const roundPanel = byId("roundPanel");
const headerRound = byId("headerRound");
const roundTitle = byId("roundTitle");
const roundPhase = byId("roundPhase");
const roundSetup = byId("roundSetup");
const turnFieldText = byId("turnFieldText");
const turnInput = byId("turnSeconds");
const proceedBtn = byId("proceedBtn");
const finishBtn = byId("finishBtn");
const nextSessionBtn = byId("nextSessionBtn");
const movesBtn = byId("movesBtn");
const movesPanel = byId("movesPanel");
const movesList = byId("movesList");

const FINISH_FROM_ROUND = 5;
const TURNS = {
  ranger: { label: "Park manager turn", defaultSeconds: 10, min: 5, max: 600, key: "cm.gm.rangerSeconds" },
  households: { label: "Households turn", defaultSeconds: 120, min: 10, max: 3600, key: "cm.gm.householdSeconds" }
};
const game = { phase: "lobby", round: 1, maxRounds: null, over: false, waiting: false,
               startedAt: 0, durationMs: 0, session: 1 };
let autoSwitched = false;
let shownTurn = null;

function nextTurn() {
  if (game.phase === "rangerDone") return "households";
  return game.round === 1 ? "households" : "ranger";
}

function formatTime(ms) {
  const total = Math.max(0, Math.ceil(ms / 1000));
  return Math.floor(total / 60) + ":" + String(total % 60).padStart(2, "0");
}

function setPhaseText(text, time) {
  roundPhase.textContent = text;
  if (time) {
    const t = document.createElement("span");
    t.className = "time";
    t.textContent = " " + time;
    roundPhase.appendChild(t);
  }
}

function roundLabel(n) {
  return "Session " + game.session + " - Round " + n;
}

function prepareTurnField(turn) {
  if (turn === shownTurn) return;
  shownTurn = turn;
  const t = TURNS[turn];
  turnFieldText.textContent = t.label + " (seconds)";
  turnInput.min = t.min;
  turnInput.max = t.max;
  turnInput.value = load(localStorage, t.key) || t.defaultSeconds;
}

function renderRound() {
  renderRoundPanel();
  headerRound.textContent = game.phase === "lobby" ? "" : roundTitle.textContent;
}

function renderRoundPanel() {
  const started = game.phase !== "lobby";
  byId("lobbyCenter").classList.toggle("hidden", started);
  byId("startCard").classList.toggle("hidden", started);
  byId("toolsCard").classList.toggle("hidden", !started);
  roundPanel.classList.toggle("hidden", !started);
  if (!started) return;
  if (!autoSwitched) { autoSwitched = true; selectTab("game"); }

  const running = game.phase === "rangerTurn" || game.phase === "householdsTurn";
  roundSetup.classList.toggle("hidden", running);
  proceedBtn.disabled = game.waiting || !accepted;
  finishBtn.disabled = game.waiting || !accepted;
  nextSessionBtn.disabled = game.waiting || !accepted;
  nextSessionBtn.classList.add("hidden");

  const reviewing = game.phase === "householdsDone";
  const showBiomassNext = game.phase === "ready" && game.round > 1;
  byId("turnField").classList.toggle("hidden", reviewing || showBiomassNext);
  movesBtn.classList.toggle("hidden", !reviewing);
  if (!reviewing) { movesPanel.classList.add("hidden"); movesBtn.textContent = "Modify harvesters"; }

  if (running) {
    const label = game.phase === "rangerTurn" ? "Park manager turn" : "Households turn";
    roundTitle.textContent = roundLabel(game.round);
    if (!game.startedAt) return setPhaseText(label + " in progress.");
    const left = game.durationMs - (Date.now() - game.startedAt);
    if (left > 0) setPhaseText(label + ":", formatTime(left) + " left");
    else setPhaseText(game.phase === "rangerTurn" ? "Park manager turn: time is up." : "Households turn: time is up.");
    return;
  }

  const turn = nextTurn();
  prepareTurnField(turn);
  const next = game.round;

  if (game.phase === "rangerDone") {
    roundTitle.textContent = roundLabel(next);
    setPhaseText("The park manager has played. Next: the households turn.");
    proceedBtn.textContent = game.waiting ? "Starting..." : "Start the households turn";
    finishBtn.classList.add("hidden");
  } else if (game.phase === "householdsDone") {
    roundTitle.textContent = roundLabel(next);
    setPhaseText("The households have played. Next: the harvest.");
    proceedBtn.textContent = game.waiting ? "Resolving..." : "Resolve round " + next;
    finishBtn.classList.add("hidden");
  } else if (game.phase === "newBiomass") {
    roundTitle.textContent = roundLabel(next);
    setPhaseText("Next: the park manager turn.");
    proceedBtn.textContent = game.waiting ? "Starting..." : "Start the park manager turn";
    finishBtn.classList.add("hidden");
  } else if (game.phase === "regenerated") {
    roundTitle.textContent = "Round " + (next - 1) + ": biomass regeneration";
    setPhaseText("The biomass has regenerated. Next: round " + next + ", park manager turn.");
    proceedBtn.textContent = game.waiting ? "Starting..." : "Start round " + next + ": park manager turn";
    finishBtn.classList.toggle("hidden", next - 1 < FINISH_FROM_ROUND);
  } else if (game.phase === "ready") {
    roundTitle.textContent = next === 1 ? "Ready to play" : "Round " + (next - 1) + " is over";
    setPhaseText(next === 1
      ? "Round 1 starts with the households turn."
      : "Harvest and newborn birds of round " + (next - 1) + ". Next: the biomass regeneration.");
    proceedBtn.textContent = game.waiting ? "Working..."
      : (next === 1 ? "Start round 1: households turn" : "Show the biomass regeneration");
    finishBtn.classList.add("hidden");
  } else {
    roundTitle.textContent = game.over
      ? "Session " + game.session + " is over after " + (next - 1) + (next - 1 === 1 ? " round" : " rounds")
      : "All planned rounds are played (" + (next - 1) + ")";
    setPhaseText(game.over
      ? "Final results are on the players' screens."
      : "All planned rounds have been played.");
    proceedBtn.textContent = game.waiting ? "Starting..." : "Play an extra round (round " + next + "): park manager turn";
    finishBtn.classList.toggle("hidden", game.over || next - 1 < FINISH_FROM_ROUND);
    nextSessionBtn.classList.toggle("hidden", !game.over || game.session !== 1);
  }
}

setInterval(() => {
  if (game.phase === "rangerTurn" || game.phase === "householdsTurn") renderRound();
}, 500);

proceedBtn.addEventListener("click", () => {
  if (proceedBtn.disabled) return;
  const t = TURNS[nextTurn()];
  const value = Math.round(Number(turnInput.value));
  const seconds = Number.isFinite(value) ? Math.min(t.max, Math.max(t.min, value)) : t.defaultSeconds;
  turnInput.value = seconds;
  save(localStorage, t.key, String(seconds));
  game.waiting = true;
  renderRound();
  send({ type: "gmProceed", seconds });
});

finishBtn.addEventListener("click", () => {
  if (finishBtn.disabled) return;
  if (!confirm("Finish the session now? Players will see their results.")) return;
  game.waiting = true;
  renderRound();
  send({ type: "gmFinish" });
});

nextSessionBtn.addEventListener("click", () => {
  if (nextSessionBtn.disabled) return;
  if (!confirm("Start session 2? The board and the scores start again; players keep their roles.")) return;
  game.waiting = true;
  renderRound();
  send({ type: "gmNextSession" });
});

const gamePanel = byId("gamePanel");
const gmGrid = byId("gmGrid");
const gameStatus = byId("gameStatus");
const birdsBtn = byId("birdsBtn");
const BIOMASS_COLORS = ["#f6f6f6", "#c8e6c9", "#81c784", "#388e3c"];
const cellEls = [];
let showBirds = false;
let lastBirds = null;
function colorForHousehold(name) {
  return "#000000";
}

function ensureGrid(count) {
  if (cellEls.length === count) return;
  gmGrid.innerHTML = "";
  cellEls.length = 0;
  for (let i = 0; i < count; i++) {
    const cell = document.createElement("div");
    cell.className = "cell";
    cell.title = cellName(i + 1);
    gmGrid.appendChild(cell);
    cellEls.push(cell);
  }
  gamePanel.classList.remove("hidden");
}

function applyBiomass(values) {
  ensureGrid(values.length);
  values.forEach((v, i) => {
    const level = Math.max(0, Math.min(3, Math.round(v)));
    cellEls[i].style.background = BIOMASS_COLORS[level];
  });
}

function applyProtection(values) {
  ensureGrid(values.length);
  values.forEach((isProtected, i) => cellEls[i].classList.toggle("protected-shared", !!isProtected));
}

function applyHarvesters(values) {
  ensureGrid(values.length);
  values.forEach((entries, i) => {
    const cell = cellEls[i];
    let container = cell.querySelector(".harvester-dots");
    if (!entries || entries.length === 0) { if (container) container.remove(); return; }
    if (!container) {
      container = document.createElement("div");
      container.className = "harvester-dots";
      cell.appendChild(container);
    }
    container.innerHTML = "";
    entries.forEach(entry => {
      for (let i = 0; i < entry.count; i++) {
        const dot = document.createElement("span");
        dot.className = "harvester-small-dot";
        dot.style.background = colorForHousehold(entry.household);
        dot.title = entry.household || "Harvester";
        container.appendChild(dot);
      }
    });
  });
}

function applyBirds(values) {
  if (values) lastBirds = values;
  if (!lastBirds) return;
  ensureGrid(lastBirds.length);
  lastBirds.forEach((entry, i) => {
    const cell = cellEls[i];
    const adults = showBirds && entry ? entry.adults : 0;
    const newborns = showBirds && entry ? entry.newborns : 0;
    let adultIcon = cell.querySelector(".bird-icon-plain");
    if (adults > 0 && !adultIcon) {
      adultIcon = document.createElement("span");
      adultIcon.className = "bird-icon-plain";
      cell.appendChild(adultIcon);
    } else if (adults === 0 && adultIcon) adultIcon.remove();
    if (adultIcon) adultIcon.title = adults + " adult bird(s)";
    let box = cell.querySelector(".newborns");
    if (newborns > 0) {
      if (!box) {
        box = document.createElement("div");
        box.className = "newborns";
        cell.appendChild(box);
      }
      box.innerHTML = "";
      for (let k = 0; k < newborns; k++) {
        const chick = document.createElement("span");
        chick.className = "poussin";
        box.appendChild(chick);
      }
      box.title = newborns + " newborn bird(s)";
    } else if (box) box.remove();
  });
}

birdsBtn.addEventListener("click", () => {
  showBirds = !showBirds;
  birdsBtn.setAttribute("aria-pressed", String(showBirds));
  applyBirds();
  send({ type: "gmShowBirds", show: showBirds });
});

function showQrOverlay(show) {
  byId("qrOverlay").classList.toggle("hidden", !show);
}

byId("qrBtn").addEventListener("click", () => {
  showQrOverlay(true);
  send({ type: "gmShowQr", show: true });
});

function closeQrOverlay() {
  showQrOverlay(false);
  send({ type: "gmShowQr", show: false });
}

byId("qrCloseBtn").addEventListener("click", closeQrOverlay);
byId("qrCloseX").addEventListener("click", closeQrOverlay);
byId("qrOverlay").addEventListener("click", e => { if (e.target === byId("qrOverlay")) closeQrOverlay(); });

document.addEventListener("keydown", e => {
  if (e.key === "Escape" && !byId("qrOverlay").classList.contains("hidden")) closeQrOverlay();
});

movesBtn.addEventListener("click", () => {
  const open = !movesPanel.classList.toggle("hidden");
  movesBtn.textContent = open ? "Close" : "Modify harvesters";
});

function renderMoves(households) {
  movesList.innerHTML = "";
  const cellCount = cellEls.length || 20;
  households.forEach(h => {
    const row = document.createElement("div");
    row.className = "move-row";
    const label = document.createElement("span");
    label.className = "move-name";
    const swatch = document.createElement("i");
    swatch.style.background = colorForHousehold(h.name || "");
    label.appendChild(swatch);
    label.appendChild(document.createTextNode(h.name || ("Family " + h.index)));
    row.appendChild(label);
    const selects = (h.cells || []).map((cellId, k) => {
      const select = document.createElement("select");
      const none = document.createElement("option");
      none.value = "";
      none.textContent = "H" + (k + 1) + ": not placed";
      select.appendChild(none);
      for (let c = 1; c <= cellCount; c++) {
        const option = document.createElement("option");
        option.value = String(c);
        option.textContent = "H" + (k + 1) + ": cell " + cellName(c);
        select.appendChild(option);
      }
        select.value = cellId === 0 ? "" : String(cellId);
      row.appendChild(select);
      return select;
    });
    const save = document.createElement("button");
    save.type = "button";
    save.textContent = "Save";
    save.addEventListener("click", () => {
      send({ type: "gmMove", household: h.index,
            harvesterCells: selects.map(s => Number(s.value)) });
    });
    row.appendChild(save);
    movesList.appendChild(row);
  });
}

const gmAlert = byId("gmAlert");
function showAlert(text) {
  gmAlert.textContent = text;
  gmAlert.classList.remove("hidden");
}
function hideAlert() {
  gmAlert.classList.add("hidden");
}

function setConnection(state, text) {
  connectionEl.className = state;
  connectionEl.textContent = text;
}

function parseServerMessage(raw) {
  let m = JSON.parse(raw);
  if (typeof m === "string") m = JSON.parse(m);
  return m;
}

function send(message) {
  if (ws && ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(message));
}

function makeTable(headers, rows) {
  const table = document.createElement("table");
  const head = table.createTHead().insertRow();
  headers.forEach(text => { head.appendChild(document.createElement("th")).textContent = text; });
  const body = table.createTBody();
  rows.forEach(values => {
    const row = body.insertRow();
    values.forEach(value => { row.insertCell().textContent = value; });
  });
  return table;
}

function heading(text) {
  const h3 = document.createElement("h3");
  h3.textContent = text;
  return h3;
}

const handlers = {
  gmAccepted(m) {
    accepted = true;
    game.waiting = false;
    reconnectAttempts = 0;
    setConnection("online", "Connected");
    const url = guessJoinUrl(m.addresses, m.port);
    if (!joinUrlEdited) showJoinUrl(url);
    if (!ONLINE) showAddressChoices(m.addresses, m.port);
    send({ type: "gmPlayers" });
    send({ type: "gmGrid" });
    if (!PROJECTION) send({ type: "gmShowTab", tab: currentTab });
    clearInterval(heartbeat);
    heartbeat = setInterval(() => send({ type: "gmPlayers" }), PLAYERS_REFRESH_MS);
    renderRound();
  },
  gmReplaced() {
    stopped = true;
    accepted = false;
    setConnection("replaced", "Opened in another window. Reload to take over.");
    updateStartButton();
  },
  gmPlayers(m) {
    if (m.phase === "lobby" && game.phase !== "lobby") return location.reload();
    renderPlayers(m.players || [], m.roles || [], m.phase);
    updateStartButton(m.players || []);

    const running = p => p === "rangerTurn" || p === "householdsTurn";

    if (m.phase === "lobby" && startAskedAt && Date.now() - startAskedAt > 6000) {
      startAskedAt = 0;
      gameState = "waiting";
      updateStartButton(m.players || []);
      showAlert("Cormas did not start the game. Look in Pharo for a debugger window or an error in the Transcript. You can also click Start Game in the Cormas window: this page will follow.");
    }
    if (m.phase && m.phase !== "lobby") startAskedAt = 0;
    if (m.session && m.session !== game.session) { game.session = m.session; renderRound(); }
    if (m.phase && !(m.phase === game.phase && running(m.phase))) {
      if (m.phase !== game.phase) game.startedAt = 0;
      game.phase = m.phase;
      if (m.round != null) game.round = m.round;
      if (m.maxRounds != null) game.maxRounds = m.maxRounds;
      if (m.phase !== "lobby") markGameRunning();
      renderRound();
    }
    // A page that connects during a turn missed its start: take the time left from the game
    if (running(m.phase) && m.secondsLeft != null) {
      const left = m.secondsLeft * 1000;
      const shown = game.startedAt ? game.durationMs - (Date.now() - game.startedAt) : -Infinity;
      if (Math.abs(shown - left) > 2000) {
        Object.assign(game, { startedAt: Date.now(), durationMs: left });
        renderRound();
      }
    }
  },
  gmStart(m) {
    if (m.result === "started") {
      hideAlert();
      markGameRunning();
      selectTab("game");
      return send({ type: "gmPlayers" });
    }
    gameState = "waiting";
    updateStartButton();
    if (m.result === "alreadyStarted") {
      showAlert("This game has already started.");
    } else {
      startHint.textContent = "The game could not start: every player needs a role. Choose a role for each player in the list on the right.";
      startHint.className = "warning";
    }
  },
  gmAssignRole(m) {
    if (m.result !== "ok") showAlert("The role could not be changed: " + m.result);
    send({ type: "gmPlayers" });
  },
  gameStarted() { markGameRunning(); },
  round(m) {
    Object.assign(game, { phase: m.round === 1 ? "ready" : "newBiomass", round: m.round, over: false, startedAt: 0 });
    if (m.round > 1) game.waiting = false;
    if (m.maxRounds != null) game.maxRounds = m.maxRounds;
    gameStatus.textContent = roundLabel(m.round);
    markGameRunning();
    renderRound();
  },
  turn(m) {
    Object.assign(game, { phase: m.turn === "ranger" ? "rangerTurn" : "householdsTurn", round: m.round,
                          waiting: false, over: false, startedAt: Date.now(), durationMs: (m.seconds || 0) * 1000 });
    gameStatus.textContent = roundLabel(m.round) + (m.turn === "ranger" ? " - park manager turn" : " - households turn");
    markGameRunning();
    renderRound();
  },
  turnEnded(m) {
    const households = m.turn === "households";
    if (game.phase !== (households ? "householdsTurn" : "rangerTurn")) return;
    Object.assign(game, { phase: households ? "householdsDone" : "rangerDone", round: m.round, waiting: false, startedAt: 0 });
    gameStatus.textContent = roundLabel(m.round) + (households ? " - households have played" : " - waiting for the households turn");
    renderRound();
  },
  roundEnded(m) {
    if (m.maxRounds != null) game.maxRounds = m.maxRounds;
    Object.assign(game, { round: m.round + 1, waiting: false, startedAt: 0 });
    game.phase = "ready";
    gameStatus.textContent = "Round " + m.round + " is over";
    renderRound();
  },
  results(m) {
    renderResults(m.families || [], m.rounds);
    updateCharts(m);
    setTabAlert("results", true);
  },
  gameOver(m) {
    Object.assign(game, { phase: "ended", over: true, waiting: false });
    if (m.session) game.session = m.session;
    if (m.rounds != null) { game.round = m.rounds + 1; game.maxRounds = m.rounds; }
    gameStatus.textContent = "Session " + game.session + " is over";
    renderRound();
    if (m.families) renderResults(m.families, m.rounds);
    updateCharts(m);
    byId("rangerResults").replaceChildren(heading("Ranger results"),
      makeTable(["Round", "Protected zones", "Newborn birds"],
        (m.ranger || []).map(r => [r.round, r.protected.map(cellName).join(", ") || "-", r.newborns])));
    selectTab("results");
  },
  regenerated(m) {
    if (m.maxRounds != null) game.maxRounds = m.maxRounds;
    Object.assign(game, { phase: m.round >= game.maxRounds ? "ended" : "regenerated", round: m.round + 1, waiting: false, startedAt: 0 });
    gameStatus.textContent = "Round " + m.round + ": biomass regeneration";
    renderRound();
  },
  gmProceed(m) {
    if (m.result === "ok") return;
    game.waiting = false;
    renderRound();
    setPhaseText(String(m.result || "").startsWith("Error")
      ? "This step could not be completed. Try again, or correct the moves first. " + m.result
      : "A turn is already running, or the game has not started.");
  },
  gmFinish(m) {
    if (m.result === "ok") return;
    game.waiting = false;
    renderRound();
    setPhaseText("The session can only be finished between rounds, after at least one round.");
  },
  gmNextSession(m) {
    if (m.result === "ok") return;
    game.waiting = false;
    renderRound();
    showAlert("Session 2 could not start: " + m.result);
  },
  sessionStarted(m) {
    Object.assign(game, { phase: "ready", round: 1, over: false, waiting: false, startedAt: 0,
                          session: m.session, maxRounds: m.maxRounds });
    updateCharts({ families: [], rounds: 0, ranger: [] });
    shareChartsHint.textContent = "Players see only the results table until you send the charts.";
    renderResults([], 0);
    byId("rangerResults").replaceChildren();
    gameStatus.textContent = "Session " + game.session;
    selectTab("game");
    renderRound();
  },
  biomass(m) { applyBiomass(m.values); markGameRunning(); },
  protection(m) { applyProtection(m.values); },
  harvesters(m) { applyHarvesters(m.values); },
  birds(m) { applyBirds(m.values); },
  showBirds(m) {
    showBirds = m.show;
    birdsBtn.setAttribute("aria-pressed", String(showBirds));
      applyBirds();
  },
  showQr(m) { showQrOverlay(m.show); },
  showTab(m) { if (PROJECTION && tabs[m.tab]) selectTab(m.tab); },
  gmMoves(m) { renderMoves(m.households || []); },
  gmMove(m) {
    if (m.result !== "ok") showAlert("Harvesters can only be changed after the households turn, before the round is resolved.");
  },
  replaced() { handlers.gmReplaced(); },
  rejected() {
    stopped = true;
    if (loginToken) return setConnection("offline", "Your login has expired. Log in again on the Planet C home page, then open the game from there.");
    if (PROJECTION) return setConnection("offline", "The projection is already open in another browser.");
    showLogin("A game master is already connected on another device or tab. Ask them to sign out or close their page, then click Continue again.");
  }
};

function connect() {
  if (!signedIn || stopped) return;
  clearTimeout(reconnectTimer);
  accepted = false;
  setConnection("connecting", "Connecting...");

  const socket = new WebSocket(new URL("ws", location.href).href.replace(/^http/, "ws"));
  ws = socket;

  socket.addEventListener("open", () => {

    socket.send(JSON.stringify({ type: "bonjour", name: "[GM]", token: gmToken, gameMaster: true, loginToken }));
    socket.send(JSON.stringify({ type: "gmLogin" }));
  });

  socket.addEventListener("message", (ev) => {
    let m;
    try { m = parseServerMessage(ev.data); } catch (e) { return; }
    const handler = m && handlers[m.type];
    if (handler) handler(m);
  });

  socket.addEventListener("close", () => {
    if (socket !== ws) return;
    clearInterval(heartbeat);
    ws = null;
    accepted = false;
    updateStartButton();
    renderRound();
    if (!signedIn || stopped) return;
    if (gameState === "starting") gameState = "waiting";
    setConnection("offline", "Disconnected, retrying...");
    reconnectAttempts++;
    reconnectTimer = setTimeout(connect, Math.min(2000 * reconnectAttempts, 10000));
  });
}

function disconnect() {
  clearTimeout(reconnectTimer);
  clearInterval(heartbeat);
  const socket = ws;
  ws = null;
  accepted = false;
  if (socket) socket.close();
}

form.addEventListener("submit", (e) => {
  e.preventDefault();
  gmOrg = orgInput.value.trim();
  gmBusiness = businessInput.value;
  gmAudience = audienceInput.value;
  if (gmOrg.length < 3) {
    errorEl.textContent = "The organization name must have at least 3 letters.";
    return orgInput.focus();
  }
  if (!gmBusiness) {
    errorEl.textContent = "Please choose the type of business.";
    return businessInput.focus();
  }
  if (!gmAudience) {
    errorEl.textContent = "Please choose public or professional.";
    return audienceInput.focus();
  }
  errorEl.textContent = "";
  save(sessionStorage, "cm.gm.org", gmOrg);
  save(sessionStorage, "cm.gm.business", gmBusiness);
  save(sessionStorage, "cm.gm.audience", gmAudience);
  showDashboard();
});

byId("gmSignOut").addEventListener("click", () => {
  forget(sessionStorage, "cm.gm.org");
  forget(sessionStorage, "cm.gm.business");
  forget(sessionStorage, "cm.gm.audience");
  form.reset();
  showLogin();
});

orgInput.value = load(sessionStorage, "cm.gm.org");
businessInput.value = load(sessionStorage, "cm.gm.business");
audienceInput.value = load(sessionStorage, "cm.gm.audience");
if (PROJECTION) {
  document.body.classList.add("projection");
  showDashboard();
} else if (orgInput.value && businessInput.value && audienceInput.value) {
  gmOrg = orgInput.value;
  gmBusiness = businessInput.value;
  gmAudience = audienceInput.value;
  showDashboard();
} else {
  showLogin();
}
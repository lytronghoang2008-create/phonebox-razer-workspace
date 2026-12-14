// PhoneBox Workspace Bridge — Manifest V3 Service Worker
// Maintains a resilient loopback WebSocket to the local PhoneBox Agent (/ws/browser-extension),
// streaming live windows, Tab Groups, and tabs, and executing browser control commands.

const STORAGE_KEY = 'pbWsConfig';
const KEEPALIVE_ALARM = 'pb-ws-keepalive';
const DEFAULT_CONFIG = { host: '127.0.0.1', port: 8765 };
const BACKOFF_MS = [1000, 2000, 4000, 8000, 15000];
const HEARTBEAT_MS = 20000;
const DEBOUNCE_MS = 60;
const MAX_FAVICON_LEN = 32768;

let socket = null;
let status = 'disconnected'; // 'disconnected' | 'connecting' | 'connected'
let reconnectAttempt = 0;
let reconnectTimer = null;
let heartbeatTimer = null;
let syncTimer = null;
let lastError = '';
let lastSyncedAt = 0;
let lastCounts = { windows: 0, groups: 0, tabs: 0 };
let currentConfig = { ...DEFAULT_CONFIG };
let browserName = 'chrome';

async function detectBrowserName() {
  try {
    if (navigator.brave && typeof navigator.brave.isBrave === 'function') {
      if (await navigator.brave.isBrave()) return 'brave';
    }
  } catch { /* ignore */ }
  try {
    const brands = navigator.userAgentData && Array.isArray(navigator.userAgentData.brands)
      ? navigator.userAgentData.brands.map((b) => String(b.brand || '').toLowerCase()).join(' ')
      : '';
    const ua = `${brands} ${String(navigator.userAgent || '').toLowerCase()}`;
    if (ua.includes('edg/') || ua.includes('edge')) return 'msedge';
    if (ua.includes('brave')) return 'brave';
    if (ua.includes('opr/') || ua.includes('opera')) return 'opera';
    if (ua.includes('vivaldi')) return 'vivaldi';
    if (ua.includes('arc')) return 'arc';
  } catch { /* ignore */ }
  return 'chrome';
}

function normalizeHost(raw) {
  const s = String(raw || '').trim().toLowerCase();
  if (s === 'localhost' || s === '127.0.0.1' || s === '[::1]') return s;
  return DEFAULT_CONFIG.host;
}

function normalizePort(raw) {
  const n = Number(raw);
  if (Number.isInteger(n) && n >= 1024 && n <= 65535) return n;
  return DEFAULT_CONFIG.port;
}

async function loadConfig() {
  try {
    const stored = await chrome.storage.local.get(STORAGE_KEY);
    const cfg = stored && stored[STORAGE_KEY];
    if (cfg && typeof cfg === 'object') {
      currentConfig = {
        host: normalizeHost(cfg.host),
        port: normalizePort(cfg.port),
      };
      return currentConfig;
    }
  } catch { /* ignore */ }
  currentConfig = { ...DEFAULT_CONFIG };
  return currentConfig;
}

async function saveConfig(next) {
  currentConfig = {
    host: normalizeHost(next && next.host),
    port: normalizePort(next && next.port),
  };
  await chrome.storage.local.set({ [STORAGE_KEY]: currentConfig });
  return currentConfig;
}

function wsUrl() {
  return `ws://${currentConfig.host}:${currentConfig.port}/ws/browser-extension`;
}

function updateBadge() {
  try {
    if (status === 'connected') {
      chrome.action.setBadgeText({ text: 'ON' });
      chrome.action.setBadgeBackgroundColor({ color: '#44D62C' });
      if (chrome.action.setBadgeTextColor) chrome.action.setBadgeTextColor({ color: '#09090B' });
    } else if (status === 'connecting') {
      chrome.action.setBadgeText({ text: '..' });
      chrome.action.setBadgeBackgroundColor({ color: '#D97706' });
      if (chrome.action.setBadgeTextColor) chrome.action.setBadgeTextColor({ color: '#09090B' });
    } else {
      chrome.action.setBadgeText({ text: 'OFF' });
      chrome.action.setBadgeBackgroundColor({ color: '#3F3F46' });
      if (chrome.action.setBadgeTextColor) chrome.action.setBadgeTextColor({ color: '#E4E4E7' });
    }
  } catch { /* ignore */ }
}

function sendJson(obj) {
  if (!socket || socket.readyState !== WebSocket.OPEN) return false;
  try {
    socket.send(JSON.stringify(obj));
    return true;
  } catch {
    return false;
  }
}

function clearTimers() {
  if (reconnectTimer) { clearTimeout(reconnectTimer); reconnectTimer = null; }
  if (heartbeatTimer) { clearInterval(heartbeatTimer); heartbeatTimer = null; }
}

function startHeartbeat() {
  if (heartbeatTimer) clearInterval(heartbeatTimer);
  // Periodic WebSocket activity keeps MV3 service worker alive while connected (Chrome 116+).
  heartbeatTimer = setInterval(() => {
    if (!socket || socket.readyState !== WebSocket.OPEN) {
      ensureConnected();
      return;
    }
    sendJson({ type: 'ping' });
  }, HEARTBEAT_MS);
}

function scheduleReconnect() {
  if (reconnectTimer) return;
  const delay = BACKOFF_MS[Math.min(reconnectAttempt, BACKOFF_MS.length - 1)];
  reconnectAttempt++;
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    connect();
  }, delay);
}

function disconnectSocket() {
  clearTimers();
  if (socket) {
    const old = socket;
    socket = null;
    old.onopen = old.onmessage = old.onerror = old.onclose = null;
    try { old.close(1000, 'Reconnecting'); } catch { /* ignore */ }
  }
  status = 'disconnected';
  updateBadge();
}

async function connect(force = false) {
  if (force) {
    reconnectAttempt = 0;
    disconnectSocket();
  }
  if (socket && (socket.readyState === WebSocket.OPEN || socket.readyState === WebSocket.CONNECTING)) {
    return;
  }

  await loadConfig();
  browserName = await detectBrowserName();

  status = 'connecting';
  updateBadge();

  let ws;
  try {
    ws = new WebSocket(wsUrl());
  } catch (err) {
    status = 'disconnected';
    lastError = String((err && err.message) || err || 'WebSocket init failed');
    updateBadge();
    scheduleReconnect();
    return;
  }

  socket = ws;

  ws.onopen = () => {
    if (socket !== ws) return;
    status = 'connected';
    reconnectAttempt = 0;
    lastError = '';
    updateBadge();
    startHeartbeat();

    const manifest = chrome.runtime.getManifest();
    sendJson({
      type: 'extension:hello',
      browserName,
      extensionVersion: manifest.version || '1.0.0',
    });
    pushBrowserState();
  };

  ws.onmessage = (event) => {
    if (socket !== ws) return;
    let msg;
    try { msg = JSON.parse(String(event.data || '')); }
    catch { return; }
    if (!msg || typeof msg.type !== 'string') return;
    handleBackendCommand(msg);
  };

  ws.onerror = () => {
    if (socket !== ws) return;
    lastError = `Cannot reach PhoneBox Agent at ${wsUrl()}`;
  };

  ws.onclose = () => {
    if (socket !== ws) return;
    socket = null;
    if (heartbeatTimer) { clearInterval(heartbeatTimer); heartbeatTimer = null; }
    status = 'disconnected';
    updateBadge();
    scheduleReconnect();
  };
}

function ensureConnected() {
  if (!socket || (socket.readyState !== WebSocket.OPEN && socket.readyState !== WebSocket.CONNECTING)) {
    connect(false);
  }
}

function scheduleStateSync() {
  if (syncTimer) clearTimeout(syncTimer);
  syncTimer = setTimeout(() => {
    syncTimer = null;
    pushBrowserState();
  }, DEBOUNCE_MS);
}

function safeFavicon(url) {
  if (!url || typeof url !== 'string') return null;
  if (url.length > MAX_FAVICON_LEN) return null;
  if (url.startsWith('http://') || url.startsWith('https://') || url.startsWith('data:image/')) {
    return url;
  }
  return null;
}

async function collectBrowserState() {
  const rawWindows = await chrome.windows.getAll({ populate: false });
  const normalWindows = rawWindows.filter((w) => w && w.type === 'normal' && typeof w.id === 'number');
  const allowedWindowIds = new Set(normalWindows.map((w) => w.id));

  const rawTabs = await chrome.tabs.query({});
  const filteredTabs = rawTabs
    .filter((t) => t && typeof t.id === 'number' && allowedWindowIds.has(t.windowId))
    .sort((a, b) => (a.windowId - b.windowId) || (a.index - b.index));

  const tabCountByWin = new Map();
  for (const t of filteredTabs) {
    tabCountByWin.set(t.windowId, (tabCountByWin.get(t.windowId) || 0) + 1);
  }

  let rawGroups = [];
  if (chrome.tabGroups && typeof chrome.tabGroups.query === 'function') {
    try {
      rawGroups = await chrome.tabGroups.query({});
    } catch {
      rawGroups = [];
    }
  }

  const groups = rawGroups
    .filter((g) => g && typeof g.id === 'number' && allowedWindowIds.has(g.windowId))
    .map((g) => ({
      id: g.id,
      windowId: g.windowId,
      title: String(g.title || ''),
      color: String(g.color || 'grey'),
      collapsed: Boolean(g.collapsed),
    }));

  const focusedWindow = normalWindows.find((w) => w.focused) || normalWindows[0] || null;
  const windows = normalWindows.map((w) => ({
    windowId: w.id,
    focused: Boolean(w.focused),
    state: String(w.state || 'normal'),
    incognito: Boolean(w.incognito),
    tabCount: tabCountByWin.get(w.id) || 0,
  }));

  const tabs = filteredTabs.map((t) => ({
    tabId: t.id,
    windowId: t.windowId,
    title: String(t.title || t.url || 'New Tab'),
    url: String(t.url || ''),
    favIconUrl: safeFavicon(t.favIconUrl),
    active: Boolean(t.active),
    groupId: typeof t.groupId === 'number' ? t.groupId : -1,
    index: typeof t.index === 'number' ? t.index : 0,
    pinned: Boolean(t.pinned),
    audible: Boolean(t.audible),
  }));

  lastCounts = { windows: windows.length, groups: groups.length, tabs: tabs.length };
  const manifest = chrome.runtime.getManifest();
  return {
    type: 'browser:state',
    browserName,
    extensionVersion: manifest.version || '1.0.0',
    focusedWindowId: focusedWindow ? focusedWindow.id : null,
    windows,
    groups,
    tabs,
  };
}

async function pushBrowserState() {
  try {
    const snapshot = await collectBrowserState();
    if (sendJson(snapshot)) {
      lastSyncedAt = Date.now();
    }
  } catch (err) {
    lastError = String((err && err.message) || err || 'Failed to read browser tabs');
  }
}

async function resolveTargetWindowId(requestedWindowId) {
  if (typeof requestedWindowId === 'number' && requestedWindowId > 0) {
    try {
      const win = await chrome.windows.get(requestedWindowId);
      if (win && typeof win.id === 'number') return win.id;
    } catch { /* fall through */ }
  }
  try {
    const last = await chrome.windows.getLastFocused({ windowTypes: ['normal'] });
    if (last && typeof last.id === 'number') return last.id;
  } catch { /* fall through */ }
  const all = await chrome.windows.getAll({ windowTypes: ['normal'] });
  return all.length ? all[0].id : null;
}

async function resolveTargetTabId(requestedTabId, requestedWindowId) {
  if (typeof requestedTabId === 'number' && requestedTabId > 0) {
    return requestedTabId;
  }
  const winId = await resolveTargetWindowId(requestedWindowId);
  if (winId != null) {
    const active = await chrome.tabs.query({ windowId: winId, active: true });
    if (active.length && typeof active[0].id === 'number') return active[0].id;
  }
  const fallback = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  return fallback.length && typeof fallback[0].id === 'number' ? fallback[0].id : null;
}

async function focusWindowSafe(windowId) {
  if (typeof windowId !== 'number' || windowId <= 0) return;
  try {
    const win = await chrome.windows.get(windowId);
    const updateInfo = { focused: true };
    if (win && win.state === 'minimized') updateInfo.state = 'normal';
    await chrome.windows.update(windowId, updateInfo);
  } catch { /* ignore */ }
}

function sendAck(requestId, ok, error) {
  if (!requestId) return;
  sendJson({
    type: 'browser:ack',
    requestId: String(requestId),
    ok: Boolean(ok),
    error: error ? String(error) : null,
  });
}

async function handleBackendCommand(msg) {
  const reqId = msg && msg.requestId ? msg.requestId : null;
  try {
    switch (msg.type) {
      case 'pong':
      case 'extension:welcome':
        return;

      case 'browser:requestState':
        await pushBrowserState();
        sendAck(reqId, true);
        return;

      case 'browser:switchTab': {
        const tabId = Number(msg.tabId);
        if (!Number.isInteger(tabId) || tabId <= 0) {
          sendAck(reqId, false, 'Invalid tabId');
          return;
        }
        let targetWinId = typeof msg.windowId === 'number' ? msg.windowId : null;
        if (targetWinId == null) {
          try {
            const tab = await chrome.tabs.get(tabId);
            if (tab) targetWinId = tab.windowId;
          } catch { /* ignore */ }
        }
        await chrome.tabs.update(tabId, { active: true });
        if (targetWinId != null) await focusWindowSafe(targetWinId);
        sendAck(reqId, true);
        scheduleStateSync();
        return;
      }

      case 'browser:newTab': {
        const winId = await resolveTargetWindowId(msg.windowId);
        if (winId != null) {
          await focusWindowSafe(winId);
          await chrome.tabs.create({ windowId: winId, active: true });
        } else {
          await chrome.windows.create({ focused: true });
        }
        sendAck(reqId, true);
        scheduleStateSync();
        return;
      }

      case 'browser:back': {
        const tabId = await resolveTargetTabId(msg.tabId, msg.windowId);
        if (tabId == null) { sendAck(reqId, false, 'No active tab'); return; }
        await chrome.tabs.goBack(tabId);
        sendAck(reqId, true);
        scheduleStateSync();
        return;
      }

      case 'browser:forward': {
        const tabId = await resolveTargetTabId(msg.tabId, msg.windowId);
        if (tabId == null) { sendAck(reqId, false, 'No active tab'); return; }
        await chrome.tabs.goForward(tabId);
        sendAck(reqId, true);
        scheduleStateSync();
        return;
      }

      case 'browser:reload': {
        const tabId = await resolveTargetTabId(msg.tabId, msg.windowId);
        if (tabId == null) { sendAck(reqId, false, 'No active tab'); return; }
        await chrome.tabs.reload(tabId);
        sendAck(reqId, true);
        scheduleStateSync();
        return;
      }
    }
  } catch (err) {
    lastError = String((err && err.message) || err || 'Command error');
    sendAck(reqId, false, lastError);
  }
}

// Keep-alive alarm ensures Chrome wakes the MV3 worker if it was suspended while backend was down.
function ensureKeepaliveAlarm() {
  try {
    chrome.alarms.create(KEEPALIVE_ALARM, { periodInMinutes: 0.5 });
  } catch { /* ignore */ }
}

chrome.alarms.onAlarm.addListener((alarm) => {
  if (alarm && alarm.name === KEEPALIVE_ALARM) {
    ensureConnected();
    if (status === 'connected') sendJson({ type: 'ping' });
  }
});

// Subscribe to all tab, window, and tab-group lifecycle events.
chrome.tabs.onCreated.addListener(scheduleStateSync);
chrome.tabs.onUpdated.addListener((_tabId, changeInfo) => {
  if (
    changeInfo.title !== undefined ||
    changeInfo.url !== undefined ||
    changeInfo.favIconUrl !== undefined ||
    changeInfo.status === 'complete' ||
    changeInfo.pinned !== undefined ||
    changeInfo.audible !== undefined ||
    changeInfo.groupId !== undefined
  ) {
    scheduleStateSync();
  }
});
chrome.tabs.onRemoved.addListener(scheduleStateSync);
chrome.tabs.onActivated.addListener(scheduleStateSync);
chrome.tabs.onMoved.addListener(scheduleStateSync);
chrome.tabs.onAttached.addListener(scheduleStateSync);
chrome.tabs.onDetached.addListener(scheduleStateSync);

chrome.windows.onFocusChanged.addListener(scheduleStateSync);
chrome.windows.onCreated.addListener(scheduleStateSync);
chrome.windows.onRemoved.addListener(scheduleStateSync);

if (chrome.tabGroups) {
  chrome.tabGroups.onCreated.addListener(scheduleStateSync);
  chrome.tabGroups.onUpdated.addListener(scheduleStateSync);
  chrome.tabGroups.onRemoved.addListener(scheduleStateSync);
}

// Popup bridge
chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (!msg || typeof msg.type !== 'string') return false;
  (async () => {
    if (msg.type === 'popup:getStatus') {
      await loadConfig();
      try { await collectBrowserState(); } catch { /* ignore */ }
      sendResponse({
        status,
        browserName,
        config: currentConfig,
        wsUrl: wsUrl(),
        counts: lastCounts,
        lastSyncedAt,
        lastError,
      });
      return;
    }
    if (msg.type === 'popup:saveConfig') {
      const cfg = await saveConfig(msg.config);
      await connect(true);
      sendResponse({ ok: true, config: cfg, status, wsUrl: wsUrl() });
      return;
    }
    if (msg.type === 'popup:reconnect') {
      await connect(true);
      sendResponse({ ok: true, status, wsUrl: wsUrl() });
      return;
    }
    if (msg.type === 'popup:syncNow') {
      if (status !== 'connected') await connect(false);
      await pushBrowserState();
      sendResponse({ ok: true, status, counts: lastCounts });
      return;
    }
    sendResponse({ ok: false });
  })();
  return true;
});

chrome.runtime.onInstalled.addListener(() => {
  ensureKeepaliveAlarm();
  connect(true);
});

chrome.runtime.onStartup.addListener(() => {
  ensureKeepaliveAlarm();
  connect(true);
});

ensureKeepaliveAlarm();
connect(false);

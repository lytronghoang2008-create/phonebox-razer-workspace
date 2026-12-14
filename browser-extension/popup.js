const statusDot = document.getElementById('statusDot');
const statusText = document.getElementById('statusText');
const browserBadge = document.getElementById('browserBadge');
const winCount = document.getElementById('winCount');
const groupCount = document.getElementById('groupCount');
const tabCount = document.getElementById('tabCount');
const hostInput = document.getElementById('hostInput');
const portInput = document.getElementById('portInput');
const endpointText = document.getElementById('endpointText');
const errText = document.getElementById('errText');
const cfgForm = document.getElementById('cfgForm');
const syncBtn = document.getElementById('syncBtn');

function render(state) {
  if (!state) return;
  statusDot.className = 'dot ' + (state.status || 'disconnected');
  if (state.status === 'connected') {
    statusText.textContent = 'Connected to local PhoneBox Agent';
  } else if (state.status === 'connecting') {
    statusText.textContent = 'Connecting to PhoneBox Agent…';
  } else {
    statusText.textContent = 'Waiting for PhoneBox Agent';
  }

  browserBadge.textContent = String(state.browserName || 'chrome').toUpperCase();
  if (state.counts) {
    winCount.textContent = String(state.counts.windows || 0);
    groupCount.textContent = String(state.counts.groups || 0);
    tabCount.textContent = String(state.counts.tabs || 0);
  }
  if (state.config) {
    if (document.activeElement !== hostInput) hostInput.value = state.config.host || '127.0.0.1';
    if (document.activeElement !== portInput) portInput.value = String(state.config.port || 8765);
  }
  endpointText.textContent = state.wsUrl || `ws://${hostInput.value}:${portInput.value}/ws/browser-extension`;
  if (state.lastError && state.status !== 'connected') {
    errText.textContent = state.lastError;
    errText.hidden = false;
  } else {
    errText.hidden = true;
  }
}

function refresh() {
  chrome.runtime.sendMessage({ type: 'popup:getStatus' }, (res) => {
    if (chrome.runtime.lastError) return;
    render(res);
  });
}

cfgForm.addEventListener('submit', (e) => {
  e.preventDefault();
  chrome.runtime.sendMessage(
    {
      type: 'popup:saveConfig',
      config: { host: hostInput.value.trim(), port: Number(portInput.value) },
    },
    () => setTimeout(refresh, 250)
  );
});

syncBtn.addEventListener('click', () => {
  chrome.runtime.sendMessage({ type: 'popup:syncNow' }, () => setTimeout(refresh, 200));
});

refresh();
setInterval(refresh, 1500);

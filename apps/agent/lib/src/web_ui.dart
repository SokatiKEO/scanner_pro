/// Self-contained, zero-CDN dark-themed single-page Web UI served over `127.0.0.1`.
const String kAgentWebUiHtml = r'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<link rel="icon" type="image/png" sizes="192x192" href="/logo.png?v=3">
<link rel="shortcut icon" type="image/png" href="/favicon.ico?v=3">
<link rel="apple-touch-icon" href="/logo.png?v=3">
<title>Scanner Pro for PC</title>
<style>
  :root {
    --bg: #ffffff;
    --surface: #ffffff;
    --surface-2: #f8fafc;
    --border: #e2e8f0;
    --text: #0f172a;
    --muted: #64748b;
    --accent: #0284c7;
    --accent-2: #0ea5e9;
    --ok: #16a34a;
    --warn: #d97706;
    --danger: #dc2626;
    --radius: 12px;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
    background: var(--bg);
    color: var(--text);
    line-height: 1.5;
  }
  .wrap { max-width: 960px; margin: 0 auto; padding: 20px 18px 48px; }
  header {
    display: flex; align-items: center; justify-content: space-between;
    gap: 12px; flex-wrap: wrap; margin-bottom: 18px;
  }
  .brand { display: flex; align-items: center; gap: 10px; }
  .logo {
    width: 46px; height: 46px; border-radius: 11px;
    background: #ffffff; border: 1px solid var(--border);
    box-shadow: 0 2px 8px rgba(15, 23, 42, 0.08);
    display: grid; place-items: center; overflow: hidden; flex-shrink: 0; padding: 2px;
  }
  .logo img { width: 100%; height: 100%; object-fit: contain; display: block; }
  .qr-box {
    position: relative;
    background: #fff; border: 1px solid var(--border);
    border-radius: 14px; padding: 12px;
    width: 100%; max-width: 244px; margin: 0 auto 12px;
  }
  .qr-box img.qr-img { display: block; width: 100%; height: auto; }
  .qr-center-badge {
    position: absolute; top: 50%; left: 50%; transform: translate(-50%, -50%);
    width: 46px; height: 46px; border-radius: 10px;
    background: #ffffff; border: 3px solid #ffffff;
    box-shadow: 0 2px 8px rgba(15, 23, 42, 0.18);
    overflow: hidden; pointer-events: none;
  }
  .qr-center-badge img { width: 100%; height: 100%; object-fit: contain; display: block; }
  .ic { width: 15px; height: 15px; vertical-align: -2px; flex-shrink: 0; }
  nav button { display: inline-flex; align-items: center; gap: 7px; }
  .btn { display: inline-flex; align-items: center; gap: 6px; }
  h1 { margin: 0; font-size: 18px; font-weight: 700; }
  .sub { font-size: 12px; color: var(--muted); }
  .header-right { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  .pill {
    display: inline-flex; align-items: center; gap: 6px;
    padding: 5px 10px; border-radius: 999px; font-size: 12px; font-weight: 600;
    background: var(--surface-2); border: 1px solid var(--border);
  }
  .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--ok); }
  .dot.paused { background: var(--warn); }
  .dot.off { background: var(--danger); }
  .banner {
    display: none; align-items: center; justify-content: space-between; gap: 12px;
    padding: 12px 14px; border-radius: var(--radius); margin-bottom: 14px;
    background: rgba(245, 158, 11, 0.12); border: 1px solid rgba(245, 158, 11, 0.35);
    font-size: 13px;
  }
  .banner.show { display: flex; flex-wrap: wrap; }
  .banner.err {
    background: rgba(239, 68, 68, 0.12); border-color: rgba(239, 68, 68, 0.35);
  }
  nav {
    display: flex; gap: 6px; border-bottom: 1px solid var(--border);
    margin-bottom: 18px; overflow-x: auto;
  }
  nav button {
    background: none; border: none; color: var(--muted);
    padding: 10px 14px; font-size: 14px; font-weight: 600;
    cursor: pointer; border-bottom: 2px solid transparent; white-space: nowrap;
  }
  nav button:hover { color: var(--text); }
  nav button.active { color: var(--accent); border-bottom-color: var(--accent); }
  .panel { display: none; }
  .panel.active { display: block; }
  .grid { display: grid; grid-template-columns: 300px 1fr; gap: 16px; }
  @media (max-width: 720px) { .grid { grid-template-columns: 1fr; } }
  .card {
    background: var(--surface); border: 1px solid var(--border);
    border-radius: var(--radius); padding: 16px; margin-bottom: 14px;
    box-shadow: 0 1px 3px rgba(15, 23, 42, 0.05);
  }
  .card h2 { margin: 0 0 10px; font-size: 15px; font-weight: 700; display: flex; align-items: center; gap: 8px; }
  .pin-box {
    font-family: ui-monospace, SFMono-Regular, Consolas, monospace;
    font-size: 26px; font-weight: 800; letter-spacing: 6px;
    text-align: center; padding: 10px; border-radius: 10px;
    background: var(--surface-2); border: 1px solid var(--border);
    margin: 8px 0 10px;
  }
  .mono { font-family: ui-monospace, SFMono-Regular, Consolas, monospace; }
  .row { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
  .btn {
    background: var(--surface-2); color: var(--text);
    border: 1px solid var(--border); border-radius: 8px;
    padding: 7px 12px; font-size: 13px; font-weight: 600; cursor: pointer;
  }
  .btn:hover { border-color: var(--accent); }
  .btn.primary { background: var(--accent-2); border-color: var(--accent-2); color: #fff; }
  .btn.primary:hover { filter: brightness(1.08); }
  .btn.danger { background: #fef2f2; border-color: #fecaca; color: #b91c1c; }
  .btn:disabled { opacity: 0.5; cursor: not-allowed; }
  input[type="text"], select {
    background: var(--surface-2); color: var(--text);
    border: 1px solid var(--border); border-radius: 8px;
    padding: 8px 10px; font-size: 13px;
  }
  input[type="text"]:focus, select:focus { outline: 2px solid var(--accent-2); border-color: transparent; }
  .steps { padding-left: 18px; margin: 8px 0 12px; color: var(--muted); font-size: 13px; }
  .steps li { margin-bottom: 6px; }
  .steps strong { color: var(--text); }
  table { width: 100%; border-collapse: collapse; font-size: 13px; }
  th, td { text-align: left; padding: 9px 10px; border-bottom: 1px solid var(--border); }
  th { color: var(--muted); font-weight: 600; font-size: 12px; text-transform: uppercase; letter-spacing: 0.04em; }
  .tag {
    display: inline-block; padding: 2px 8px; border-radius: 999px; font-size: 11px; font-weight: 600;
    background: var(--surface-2); color: var(--muted);
  }
  .tag.ok { background: #dcfce7; color: #15803d; }
  .tag.warn { background: #fef3c7; color: #b45309; }
  .tag.err { background: #fee2e2; color: #b91c1c; }
  .setting-row {
    display: flex; align-items: center; justify-content: space-between; gap: 14px;
    padding: 12px 0; border-bottom: 1px solid var(--border);
  }
  .setting-row:last-child { border-bottom: none; }
  .setting-title { font-size: 14px; font-weight: 600; }
  .setting-desc { font-size: 12px; color: var(--muted); }
  .switch { position: relative; width: 42px; height: 24px; flex-shrink: 0; }
  .switch input { opacity: 0; width: 0; height: 0; }
  .slider {
    position: absolute; inset: 0; background: #cbd5e1; border: 1px solid #cbd5e1;
    border-radius: 999px; cursor: pointer; transition: 0.15s;
  }
  .slider:before {
    content: ""; position: absolute; width: 16px; height: 16px; left: 3px; top: 3px;
    background: #fff; border-radius: 50%; transition: 0.15s;
  }
  .switch input:checked + .slider { background: var(--accent-2); border-color: var(--accent-2); }
  .switch input:checked + .slider:before { transform: translateX(18px); }
  .kpi-row { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; margin-bottom: 14px; }
  @media (max-width: 640px) { .kpi-row { grid-template-columns: repeat(2, 1fr); } }
  .kpi { background: var(--surface-2); border: 1px solid var(--border); border-radius: 10px; padding: 10px 12px; }
  .kpi-label { font-size: 11px; color: var(--muted); text-transform: uppercase; }
  .kpi-val { font-size: 20px; font-weight: 800; margin-top: 2px; }
  .empty { text-align: center; padding: 28px 12px; color: var(--muted); font-size: 13px; }
  .toast {
    position: fixed; bottom: 18px; right: 18px;
    background: #0f172a; border: 1px solid var(--accent-2); color: #fff;
    padding: 10px 14px; border-radius: 10px; font-size: 13px; font-weight: 600;
    box-shadow: 0 8px 24px rgba(15, 23, 42, 0.18);
    opacity: 0; transform: translateY(8px); transition: 0.2s; pointer-events: none;
  }
  .toast.show { opacity: 1; transform: translateY(0); }
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div class="brand">
      <div class="logo"><img src="/logo.png?v=3" alt="Scanner Pro"></div>
      <div>
        <h1 id="appTitle">Scanner Pro for PC</h1>
        <div class="sub" id="appSub">Ultra-lightweight encrypted LAN keyboard wedge</div>
      </div>
    </div>
    <div class="header-right">
      <span class="pill"><span class="dot" id="statusDot"></span><span id="statusText">Starting…</span></span>
      <span class="pill" id="quotaPill" style="cursor:pointer;" onclick="selectTab('pro')">50 free left</span>
      <span class="pill" id="typedPill">0 typed</span>
      <button class="btn" id="pauseQuickBtn" onclick="togglePause()">Pause</button>
    </div>
  </header>

  <div class="banner" id="wifiBanner">
    <div><strong>Windows Wi-Fi is set to Public.</strong> Windows Firewall may block your phone from reaching this PC on LAN.</div>
    <button class="btn primary" onclick="makePrivate()">Make it Private</button>
  </div>

  <div class="banner err" id="offlineBanner">
    <div><strong>Agent disconnected.</strong> The local Scanner Pro background agent stopped running.</div>
  </div>

  <nav>
    <button class="active" data-tab="pair" onclick="selectTab('pair')">
      <svg class="ic" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3h-3zM18 18h3v3h-3zM14 20h2"/></svg>
      Pair a phone
    </button>
    <button data-tab="log" onclick="selectTab('log')">
      <svg class="ic" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/></svg>
      Scan log <span id="logBadge"></span>
    </button>
    <button data-tab="phones" onclick="selectTab('phones')">
      <svg class="ic" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="6" y="2" width="12" height="20" rx="2"/><path d="M12 18h.01"/></svg>
      Phones <span id="phonesBadge"></span>
    </button>
    <button data-tab="inventory" onclick="selectTab('inventory')">
      <svg class="ic" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16z"/><path d="M3.27 6.96 12 12.01l8.73-5.05M12 22.08V12"/></svg>
      Inventory
    </button>
    <button data-tab="pro" onclick="selectTab('pro')">
      <svg class="ic" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2"/></svg>
      Pro
    </button>
    <button data-tab="settings" onclick="selectTab('settings')">
      <svg class="ic" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>
      Settings
    </button>
  </nav>

  <!-- PAIR TAB -->
  <section class="panel active" id="tab-pair">
    <div class="grid">
      <div class="card" style="text-align:center;">
        <h2 style="justify-content:center;">Scan QR to Pair</h2>
        <div class="qr-box">
          <img class="qr-img" id="qrImg" alt="Pairing QR code">
          <div class="qr-center-badge"><img src="/logo.png?v=3" alt=""></div>
        </div>
        <div class="sub">Or enter 6-digit PIN manually</div>
        <div class="pin-box" id="pinText">------</div>
        <div class="row" style="justify-content:center;">
          <button class="btn" onclick="rotateCode()">Rotate QR &amp; PIN</button>
        </div>
      </div>

      <div>
        <div class="card">
          <h2>Connect your phone (same Wi-Fi)</h2>
          <div class="row" style="margin-bottom:10px;">
            <div>
              <span class="sub">LAN Address:</span>
              <strong class="mono" id="lanAddress">...</strong>
            </div>
            <div class="row">
              <select id="ipSelect" onchange="changeIp(this.value)"></select>
              <button class="btn" onclick="refreshIps()">Refresh IPs</button>
            </div>
          </div>
          <ol class="steps">
            <li>Open <strong>Scanner Pro</strong> on Android or iOS on the same Wi-Fi network.</li>
            <li>Go to the <strong>Pair</strong> tab and either <strong>Scan QR Code</strong> or tap your PC name (<strong id="pcNameInline">PC</strong>) from LAN discovery and enter the 6-digit PIN.</li>
            <li>Click into any field on your computer (Excel, Odoo, Google Sheets, POS, browser) and scan — text types automatically.</li>
          </ol>
          <div class="sub">All scans are encrypted end-to-end on local Wi-Fi (SHA-256 CTR + HMAC-SHA256). No cloud relay is used.</div>
        </div>

        <div class="card">
          <h2>Quick Wedge Test &amp; Sandbox</h2>
          <div class="row" style="margin-bottom:10px;">
            <input type="text" id="sandboxInput" placeholder="Click here and scan with your phone to test..." style="flex:1;min-width:200px;">
            <button class="btn primary" id="testWedgeBtn" onclick="runTestWedge()">Test Wedge (3s)</button>
          </div>
          <div class="sub">Clicking <strong>Test Wedge (3s)</strong> gives you 3 seconds to click into Notepad, Excel, or the box above, then injects a sample barcode via native Win32 <code>SendInput</code>.</div>
        </div>
      </div>
    </div>
  </section>

  <!-- SCAN LOG TAB -->
  <section class="panel" id="tab-log">
    <div class="card">
      <div class="row" style="margin-bottom:12px;">
        <input type="text" id="logSearch" placeholder="Filter by barcode, phone, or target window..." oninput="renderLog()" style="flex:1;min-width:200px;">
        <div class="row">
          <button class="btn" onclick="downloadFile('/local/log.csv')">Export CSV</button>
          <button class="btn danger" onclick="clearLog()">Clear</button>
        </div>
      </div>
      <div style="overflow-x:auto;">
        <table>
          <thead>
            <tr><th>Time</th><th>Code</th><th>Typed</th><th>Phone</th><th>Into</th><th>Status</th></tr>
          </thead>
          <tbody id="logBody"></tbody>
        </table>
      </div>
    </div>
  </section>

  <!-- PHONES TAB -->
  <section class="panel" id="tab-phones">
    <div class="card">
      <h2>Paired &amp; Connected Phones</h2>
      <div style="overflow-x:auto;">
        <table>
          <thead>
            <tr><th>Phone</th><th>Platform</th><th>IP</th><th>Last Used</th><th>Scans</th><th>Status</th><th>Action</th></tr>
          </thead>
          <tbody id="phonesBody"></tbody>
        </table>
      </div>
    </div>
  </section>

  <!-- INVENTORY TAB -->
  <section class="panel" id="tab-inventory">
    <div class="card">
      <div class="row" style="margin-bottom:12px;">
        <div class="row">
          <select id="listSelect" onchange="selectInventoryList(this.value)"></select>
        </div>
        <div class="row">
          <input type="file" id="csvFileInput" accept=".csv,text/csv" style="display:none" onchange="handleCsvUpload(this)">
          <button class="btn" onclick="document.getElementById('csvFileInput').click()">Import Expected CSV</button>
          <button class="btn" onclick="exportInventory('csv')">Export CSV</button>
          <button class="btn primary" onclick="exportInventory('xlsx')">Export .xlsx</button>
        </div>
      </div>
      <div class="kpi-row">
        <div class="kpi"><div class="kpi-label">Counted</div><div class="kpi-val" id="kpiCounted">0</div></div>
        <div class="kpi"><div class="kpi-label">Expected</div><div class="kpi-val" id="kpiExpected">0</div></div>
        <div class="kpi"><div class="kpi-label">Variance</div><div class="kpi-val" id="kpiVariance">0</div></div>
        <div class="kpi"><div class="kpi-label">Short / Over</div><div class="kpi-val" id="kpiShortOver">0 / 0</div></div>
      </div>
      <div style="overflow-x:auto;">
        <table>
          <thead>
            <tr><th>Barcode</th><th>Product / SKU</th><th>Counted</th><th>Expected</th><th>Variance</th><th>Devices</th></tr>
          </thead>
          <tbody id="invBody"></tbody>
        </table>
      </div>
    </div>
  </section>

  <!-- PRO TAB -->
  <section class="panel" id="tab-pro">
    <div class="card">
      <div class="row" style="margin-bottom:12px;">
        <div>
          <h2 style="margin-bottom:4px;" id="proHeading">Scanner Pro Status</h2>
          <div class="sub" id="proSub">Unlock Pro on your Scanner Pro mobile app — pairing automatically unlocks this PC over Wi-Fi.</div>
        </div>
        <span class="tag" id="proStatusBadge">Free</span>
      </div>
      <div class="kpi-row" style="grid-template-columns:repeat(2,1fr);">
        <div class="kpi">
          <div class="kpi-label">Free Tier</div>
          <div style="font-size:13px;margin-top:6px;color:var(--muted);">
            • 50 scans / day on PC &amp; Mobile<br>
            • Single-scan barcode typing<br>
            • Local scan log
          </div>
        </div>
        <div class="kpi" style="border-color:var(--accent-2);background:#f0f9ff;">
          <div class="kpi-label" style="color:var(--accent);">Scanner Pro</div>
          <div style="font-size:13px;margin-top:6px;color:var(--text);">
            • <strong>Unlimited</strong> scans on PC, Mobile &amp; Keyboard<br>
            • <strong>100% Ad-Free</strong> on mobile<br>
            • Batch scanning, Prefix/Suffix, GS1 &amp; <code>.xlsx</code> export<br>
            • Auto-unlocks up to 5 PCs when your Pro phone pairs
          </div>
        </div>
      </div>
      <div class="sub">To upgrade: open <strong>Scanner Pro</strong> on your phone → tap <strong>Tools → Upgrade to Scanner Pro</strong>. Your PC unlocks automatically the moment your phone connects.</div>
    </div>
  </section>

  <!-- SETTINGS TAB -->
  <section class="panel" id="tab-settings">
    <div class="card">
      <h2>General &amp; Keyboard Wedge</h2>
      <div class="setting-row">
        <div>
          <div class="setting-title">PC name shown on phones</div>
          <div class="setting-desc">Displayed in mobile LAN discovery and pairing QR.</div>
        </div>
        <div class="row">
          <input type="text" id="pcNameInput" maxlength="40" style="width:180px;">
          <button class="btn" onclick="savePcName()">Save</button>
        </div>
      </div>
      <div class="setting-row">
        <div>
          <div class="setting-title">Pause typing</div>
          <div class="setting-desc">Keep phones paired and log scans without injecting keystrokes.</div>
        </div>
        <label class="switch"><input type="checkbox" id="setPaused" onchange="saveSetting('paused', this.checked)"><span class="slider"></span></label>
      </div>
      <div class="setting-row">
        <div>
          <div class="setting-title">Sound on scan (Beep)</div>
          <div class="setting-desc">Play a short scanner beep on this PC whenever a barcode is received.</div>
        </div>
        <label class="switch"><input type="checkbox" id="setBeep" onchange="saveSetting('beepOnScan', this.checked)"><span class="slider"></span></label>
      </div>
      <div class="setting-row">
        <div>
          <div class="setting-title">Type slower (15 ms/char)</div>
          <div class="setting-desc">Enable if web apps, Citrix, or Remote Desktop (RDP) drop fast keystrokes.</div>
        </div>
        <label class="switch"><input type="checkbox" id="setSlow" onchange="saveSetting('keyDelayMs', this.checked ? 15 : 0)"><span class="slider"></span></label>
      </div>
      <div class="setting-row">
        <div>
          <div class="setting-title">Post-scan keystroke override</div>
          <div class="setting-desc">Override the Enter / Tab key sent after each barcode.</div>
        </div>
        <select id="setPostAction" onchange="saveSetting('postActionOverride', this.value)">
          <option value="usePhone">Follow Phone Setting</option>
          <option value="none">Force None</option>
          <option value="enter">Force Enter</option>
          <option value="tab">Force Tab</option>
          <option value="tabThenEnter">Force Tab + Enter</option>
        </select>
      </div>
      <div class="setting-row">
        <div>
          <div class="setting-title">LAN auto-discovery beacon</div>
          <div class="setting-desc">Broadcast UDP presence on local Wi-Fi so phones find this PC automatically.</div>
        </div>
        <label class="switch"><input type="checkbox" id="setDiscovery" onchange="saveSetting('discoveryEnabled', this.checked)"><span class="slider"></span></label>
      </div>
      <div class="setting-row">
        <div>
          <div class="setting-title">Record incoming scans to active inventory list</div>
          <div class="setting-desc">Automatically increment counted quantity on every received scan.</div>
        </div>
        <label class="switch"><input type="checkbox" id="setRecordList" onchange="saveSetting('recordToActiveList', this.checked)"><span class="slider"></span></label>
      </div>
      <div class="setting-row" id="winStartupRow">
        <div>
          <div class="setting-title">Start with Windows</div>
          <div class="setting-desc">Launch quietly in the background when you sign in to Windows.</div>
        </div>
        <label class="switch"><input type="checkbox" id="setStartup" onchange="saveSetting('startWithWindows', this.checked)"><span class="slider"></span></label>
      </div>
    </div>

    <div class="card">
      <div class="row">
        <div>
          <h2 style="margin-bottom:4px;">Background Agent Control</h2>
          <div class="sub">Closing this browser tab keeps Scan-to-PC running. Use Quit Agent to stop the background server completely.</div>
        </div>
        <button class="btn danger" onclick="quitAgent()">Quit Agent</button>
      </div>
      <details style="margin-top:12px;">
        <summary class="sub" style="cursor:pointer;">Recent agent activity log</summary>
        <pre id="activityLog" class="mono" style="font-size:11px;color:var(--muted);white-space:pre-wrap;margin-top:8px;"></pre>
      </details>
    </div>
  </section>
</div>
<div class="toast" id="toast"></div>

<script>
const hashParams = new URLSearchParams(location.hash.replace(/^#/, ''));
const TOKEN = hashParams.get('k') || '';
let STATE = null;
let lastQrKey = '';

function toast(msg) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.classList.add('show');
  clearTimeout(window._t);
  window._t = setTimeout(() => el.classList.remove('show'), 2400);
}

function esc(s) {
  return String(s ?? '').replace(/[&<>"']/g, c => ({
    '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'
  }[c]));
}

function fmtTime(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  return isNaN(d) ? '—' : d.toLocaleTimeString([], {hour:'2-digit', minute:'2-digit', second:'2-digit'});
}

function selectTab(name) {
  document.querySelectorAll('nav button').forEach(b => b.classList.toggle('active', b.dataset.tab === name));
  document.querySelectorAll('.panel').forEach(p => p.classList.toggle('active', p.id === 'tab-' + name));
  const p = new URLSearchParams(location.hash.replace(/^#/, ''));
  p.set('tab', name);
  history.replaceState(null, '', '#' + p.toString());
}

async function api(path, method = 'GET', body = null) {
  const opts = { method, headers: { 'X-SP-Local': TOKEN } };
  if (body !== null) {
    opts.headers['Content-Type'] = 'application/json';
    opts.body = JSON.stringify(body);
  }
  const res = await fetch(path, opts);
  if (!res.ok) throw new Error('HTTP ' + res.status);
  return res.json();
}

function downloadFile(path) {
  const sep = path.includes('?') ? '&' : '?';
  window.location.href = path + sep + 'k=' + encodeURIComponent(TOKEN);
}

async function loadState() {
  try {
    STATE = await api('/local/state');
    document.getElementById('offlineBanner').classList.remove('show');
    renderAll();
  } catch (e) {
    document.getElementById('offlineBanner').classList.add('show');
    document.getElementById('statusDot').className = 'dot off';
    document.getElementById('statusText').textContent = 'Offline';
  }
}

function renderAll() {
  if (!STATE) return;
  const s = STATE.settings;
  const isMac = STATE.os === 'macos';
  document.title = isMac ? 'Scanner Pro for Mac' : 'Scanner Pro for PC';
  document.getElementById('appTitle').textContent = document.title;
  document.getElementById('appSub').textContent =
    `v${STATE.version} · Encrypted LAN wedge on port ${STATE.wsPort}`;

  const dot = document.getElementById('statusDot');
  const st = document.getElementById('statusText');
  if (!STATE.serverRunning) {
    dot.className = 'dot off'; st.textContent = 'LAN Stopped';
  } else if (s.paused) {
    dot.className = 'dot paused'; st.textContent = 'Typing Paused';
  } else if (STATE.connectedCount > 0) {
    dot.className = 'dot'; st.textContent = `Connected (${STATE.connectedCount})`;
  } else {
    dot.className = 'dot'; st.textContent = 'Ready on LAN';
  }

  document.getElementById('typedPill').textContent = `${STATE.sessionTypedCount} typed`;
  document.getElementById('pauseQuickBtn').textContent = s.paused ? 'Resume' : 'Pause';

  const ent = STATE.entitlement || { isPro: false, remainingToday: 50, dailyLimit: 50, usedToday: 0 };
  const qp = document.getElementById('quotaPill');
  const pb = document.getElementById('proStatusBadge');
  if (ent.isPro) {
    qp.textContent = '★ Pro · Unlimited';
    qp.style.borderColor = '#0ea5e9';
    qp.style.color = '#0284c7';
    pb.textContent = 'Pro Active';
    pb.className = 'tag ok';
    document.getElementById('proHeading').textContent = 'Scanner Pro Active on This PC';
  } else {
    qp.textContent = `${ent.remainingToday} of ${ent.dailyLimit} free left`;
    qp.style.borderColor = '';
    qp.style.color = '';
    pb.textContent = `Free (${ent.usedToday}/${ent.dailyLimit} used today)`;
    pb.className = ent.remainingToday === 0 ? 'tag err' : 'tag warn';
    document.getElementById('proHeading').textContent = 'Upgrade to Scanner Pro';
  }

  document.getElementById('wifiBanner').classList.toggle('show', STATE.networkCategory === 'Public');
  document.getElementById('lanAddress').textContent = `${STATE.selectedIp}:${STATE.wsPort}`;
  document.getElementById('pinText').textContent = STATE.pin;
  document.getElementById('pcNameInline').textContent = s.deviceName;

  const ipSel = document.getElementById('ipSelect');
  if (ipSel.dataset.sig !== STATE.availableIps.join(',') + '|' + STATE.selectedIp) {
    ipSel.dataset.sig = STATE.availableIps.join(',') + '|' + STATE.selectedIp;
    ipSel.innerHTML = STATE.availableIps.map(ip =>
      `<option value="${esc(ip)}" ${ip === STATE.selectedIp ? 'selected' : ''}>${esc(ip)}</option>`
    ).join('');
  }

  if (lastQrKey !== STATE.qrPayload) {
    lastQrKey = STATE.qrPayload;
    document.getElementById('qrImg').src = `/local/qr.svg?k=${encodeURIComponent(TOKEN)}&t=${Date.now()}`;
  }

  document.getElementById('logBadge').textContent = STATE.totalLogCount ? `(${STATE.totalLogCount})` : '';
  document.getElementById('phonesBadge').textContent = STATE.connectedCount ? `(${STATE.connectedCount})` : '';

  renderLog();
  renderPhones();
  renderInventory();

  const nameEl = document.getElementById('pcNameInput');
  if (document.activeElement !== nameEl) nameEl.value = s.deviceName;
  document.getElementById('setPaused').checked = !!s.paused;
  document.getElementById('setBeep').checked = s.beepOnScan !== false;
  document.getElementById('setSlow').checked = (s.keyDelayMs || 0) >= 10;
  document.getElementById('setPostAction').value = s.postActionOverride || 'usePhone';
  document.getElementById('setDiscovery').checked = !!s.discoveryEnabled;
  document.getElementById('setRecordList').checked = !!s.recordToActiveList;
  document.getElementById('setStartup').checked = !!s.startWithWindows;
  document.getElementById('winStartupRow').style.display = STATE.os === 'windows' ? 'flex' : 'none';
  document.getElementById('activityLog').textContent = (STATE.activityLogs || []).join('\n');
}

function renderLog() {
  if (!STATE) return;
  const q = (document.getElementById('logSearch').value || '').trim().toLowerCase();
  const rows = (STATE.log || []).filter(r =>
    !q ||
    (r.rawValue || '').toLowerCase().includes(q) ||
    (r.formattedValue || '').toLowerCase().includes(q) ||
    (r.deviceName || '').toLowerCase().includes(q) ||
    (r.intoWindow || '').toLowerCase().includes(q)
  );
  const body = document.getElementById('logBody');
  if (!rows.length) {
    body.innerHTML = '<tr><td colspan="6" class="empty">No scans yet. Pair a phone or click Test Wedge.</td></tr>';
    return;
  }
  body.innerHTML = rows.map(r => {
    const cls = r.status === 'typed' || r.status === 'test' ? 'ok' : (r.status === 'paused' ? 'warn' : 'err');
    return `<tr>
      <td class="mono">${esc(fmtTime(r.timestamp))}</td>
      <td class="mono"><strong>${esc(r.rawValue)}</strong></td>
      <td class="mono">${esc(r.formattedValue)}</td>
      <td>${esc(r.deviceName || '—')}</td>
      <td>${esc(r.intoWindow || '—')}</td>
      <td><span class="tag ${cls}">${esc(r.status)}</span></td>
    </tr>`;
  }).join('');
}

function renderPhones() {
  if (!STATE) return;
  const body = document.getElementById('phonesBody');
  const phones = STATE.phones || [];
  if (!phones.length) {
    body.innerHTML = '<tr><td colspan="7" class="empty">No phones paired yet. Scan the QR code from Scanner Pro mobile.</td></tr>';
    return;
  }
  body.innerHTML = phones.map(p => `<tr>
    <td><strong>${esc(p.deviceName)}</strong></td>
    <td>${esc(p.platform)}</td>
    <td class="mono">${esc(p.lastAddress || '—')}</td>
    <td>${esc(fmtTime(p.lastUsedAt))}</td>
    <td>${esc(p.totalScans)}</td>
    <td><span class="tag ${p.online ? 'ok' : ''}">${p.online ? 'Online' : 'Offline'}</span></td>
    <td><button class="btn danger" onclick='removePhone(${JSON.stringify(p.activeClientId || "")}, ${JSON.stringify(p.key)})'>${p.online ? 'Disconnect' : 'Remove'}</button></td>
  </tr>`).join('');
}

function renderInventory() {
  if (!STATE) return;
  const lists = STATE.lists || [];
  const sel = document.getElementById('listSelect');
  const sig = lists.map(l => l.id + ':' + l.name).join('|') + '=>' + STATE.activeListId;
  if (sel.dataset.sig !== sig) {
    sel.dataset.sig = sig;
    sel.innerHTML = lists.map(l =>
      `<option value="${esc(l.id)}" ${l.id === STATE.activeListId ? 'selected' : ''}>${esc(l.name)} (${l.itemCount})</option>`
    ).join('');
  }
  const active = lists.find(l => l.id === STATE.activeListId) || lists[0];
  if (!active) return;
  document.getElementById('kpiCounted').textContent = active.totalCounted;
  document.getElementById('kpiExpected').textContent = active.totalExpected;
  document.getElementById('kpiVariance').textContent = (active.totalVariance > 0 ? '+' : '') + active.totalVariance;
  document.getElementById('kpiShortOver').textContent = `${active.shortCount} / ${active.overCount}`;

  const body = document.getElementById('invBody');
  const items = active.items || [];
  if (!items.length) {
    body.innerHTML = '<tr><td colspan="6" class="empty">No inventory items yet. Sync a count list from mobile, import an Expected CSV, or enable "Record incoming scans to active inventory list".</td></tr>';
    return;
  }
  body.innerHTML = items.map(it => {
    const variance = it.hasExpected ? (it.countedQty - it.expectedQty) : null;
    const vText = variance === null ? '—' : ((variance > 0 ? '+' : '') + variance);
    const vCls = variance === null ? '' : (variance === 0 ? 'ok' : (variance < 0 ? 'err' : 'warn'));
    return `<tr>
      <td class="mono"><strong>${esc(it.barcode)}</strong></td>
      <td>${esc(it.productName || it.sku || '—')}</td>
      <td><strong>${esc(it.countedQty)}</strong></td>
      <td>${it.hasExpected ? esc(it.expectedQty) : '—'}</td>
      <td><span class="tag ${vCls}">${esc(vText)}</span></td>
      <td>${esc((it.devices || []).join(', ') || '—')}</td>
    </tr>`;
  }).join('');
}

async function saveSetting(key, val) {
  try {
    STATE = await api('/local/settings', 'POST', { [key]: val });
    renderAll();
    toast('Saved');
  } catch (_) { toast('Failed to save'); }
}

function togglePause() {
  if (!STATE) return;
  saveSetting('paused', !STATE.settings.paused);
}

function savePcName() {
  const val = document.getElementById('pcNameInput').value.trim();
  if (!val) return;
  saveSetting('deviceName', val);
}

function changeIp(ip) { saveSetting('selectedIp', ip); }
function selectInventoryList(id) { saveSetting('activeListId', id); }

async function refreshIps() {
  STATE = await api('/local/refresh-ips', 'POST', {});
  renderAll();
  toast('Refreshed network interfaces');
}

async function rotateCode() {
  STATE = await api('/local/rotate-code', 'POST', {});
  renderAll();
  toast('Rotated QR key & 6-digit PIN');
}

async function removePhone(activeClientId, key) {
  STATE = await api('/local/remove-phone', 'POST', { activeClientId, key });
  renderAll();
  toast('Phone removed');
}

async function clearLog() {
  await api('/local/clear-log', 'POST', {});
  await loadState();
  toast('Scan log cleared');
}

async function runTestWedge() {
  const btn = document.getElementById('testWedgeBtn');
  btn.disabled = true;
  await api('/local/test-wedge', 'POST', { sample: '012345678905', countdownSeconds: 3 });
  let left = 3;
  btn.textContent = `Typing in ${left}s…`;
  const iv = setInterval(() => {
    left--;
    if (left <= 0) {
      clearInterval(iv);
      btn.disabled = false;
      btn.textContent = 'Test Wedge (3s)';
      loadState();
    } else {
      btn.textContent = `Typing in ${left}s…`;
    }
  }, 1000);
}

function exportInventory(fmt) {
  const id = STATE && STATE.activeListId ? STATE.activeListId : '';
  downloadFile(`/local/inventory.${fmt}?listId=${encodeURIComponent(id)}`);
}

async function handleCsvUpload(input) {
  const file = input.files && input.files[0];
  if (!file) return;
  const csv = await file.text();
  const res = await api('/local/import-expected-csv', 'POST', {
    csv,
    listId: STATE ? STATE.activeListId : null
  });
  STATE = res.state;
  renderAll();
  toast(`Imported ${res.imported} expected SKUs`);
  input.value = '';
}

async function makePrivate() {
  toast('Approve the Windows UAC prompt…');
  const res = await api('/local/make-private', 'POST', {});
  STATE = res.state;
  renderAll();
}

async function quitAgent() {
  if (!confirm('Stop the Scanner Pro background agent?')) return;
  await api('/local/quit', 'POST', {});
  toast('Agent stopped');
}

const initialTab = hashParams.get('tab');
if (initialTab && document.getElementById('tab-' + initialTab)) {
  selectTab(initialTab);
}
loadState();
setInterval(loadState, 1500);
</script>
</body>
</html>
''';

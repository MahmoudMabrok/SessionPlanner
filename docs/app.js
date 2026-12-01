'use strict';

(function () {
  // ── Time parsing & formatting (matches scripts/hello-scheduler.sh) ─────────
  function parseTime(input) {
    const raw = input.trim().toLowerCase();
    let h = null;
    let m = 0;

    let match = raw.match(/^(\d{1,2}):(\d{2})$/);
    if (match) {
      h = parseInt(match[1], 10);
      m = parseInt(match[2], 10);
    } else if ((match = raw.match(/^(\d{1,2}):(\d{2})(am|pm)$/))) {
      const h12 = parseInt(match[1], 10);
      m = parseInt(match[2], 10);
      const ap = match[3];
      if (h12 < 1 || h12 > 12 || m > 59) return null;
      h = ap === 'am' ? (h12 === 12 ? 0 : h12) : (h12 === 12 ? 12 : h12 + 12);
    } else if ((match = raw.match(/^(\d{1,2})(am|pm)$/))) {
      const h12 = parseInt(match[1], 10);
      const ap = match[2];
      if (h12 < 1 || h12 > 12) return null;
      h = ap === 'am' ? (h12 === 12 ? 0 : h12) : (h12 === 12 ? 12 : h12 + 12);
      m = 0;
    } else {
      return null;
    }

    if (h < 0 || h > 23 || m < 0 || m > 59) return null;
    return { hour: h, min: m, totalMin: h * 60 + m, raw };
  }

  function prettyTime(totalMin) {
    const norm = ((totalMin % 1440) + 1440) % 1440;
    const h = Math.floor(norm / 60);
    const m = norm % 60;
    let ph, suffix;
    if (h === 0) { ph = 12; suffix = 'am'; }
    else if (h < 12) { ph = h; suffix = 'am'; }
    else if (h === 12) { ph = 12; suffix = 'pm'; }
    else { ph = h - 12; suffix = 'pm'; }
    return `${ph}:${String(m).padStart(2, '0')} ${suffix}`;
  }

  function compactArg(totalMin) {
    const norm = ((totalMin % 1440) + 1440) % 1440;
    const h = Math.floor(norm / 60);
    const m = norm % 60;
    let ph, suffix;
    if (h === 0) { ph = 12; suffix = 'am'; }
    else if (h < 12) { ph = h; suffix = 'am'; }
    else if (h === 12) { ph = 12; suffix = 'pm'; }
    else { ph = h - 12; suffix = 'pm'; }
    return m === 0 ? `${ph}${suffix}` : `${ph}:${String(m).padStart(2, '0')}${suffix}`;
  }

  // ── Toast & clipboard ──────────────────────────────────────────────────────
  const toastEl = document.getElementById('toast');
  let toastTimer = null;

  function showToast(msg) {
    toastEl.textContent = msg;
    toastEl.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      toastEl.hidden = true;
    }, 1800);
  }

  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(() => showToast('Copied to clipboard'));
    } else {
      const ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      document.body.removeChild(ta);
      showToast('Copied to clipboard');
    }
  }

  document.querySelectorAll('.copy-btn[data-copy]').forEach(btn => {
    btn.addEventListener('click', () => copyText(btn.getAttribute('data-copy')));
  });

  // ── Install Tabs ───────────────────────────────────────────────────────────
  const tabBtns = document.querySelectorAll('.tab-btn');
  const tabPanels = document.querySelectorAll('.tab-panel');

  tabBtns.forEach(btn => {
    btn.addEventListener('click', () => {
      const target = btn.getAttribute('data-tab');
      tabBtns.forEach(b => {
        const active = b === btn;
        b.classList.toggle('active', active);
        b.setAttribute('aria-selected', String(active));
      });
      tabPanels.forEach(p => {
        const active = p.id === `tab-${target}`;
        p.classList.toggle('active', active);
        p.hidden = !active;
      });
    });
  });

  // ── Interactive Calculator ─────────────────────────────────────────────────
  let targets = [parseTime('9am'), parseTime('2pm')];
  let offsetHours = 4;

  const pillsEl = document.getElementById('time-pills');
  const errorEl = document.getElementById('time-error');
  const inputEl = document.getElementById('time-input');
  const offsetSlider = document.getElementById('offset-slider');
  const offsetValue = document.getElementById('offset-value');
  const dayBar = document.getElementById('day-bar');
  const tbody = document.getElementById('schedule-tbody');
  const cliOut = document.getElementById('cli-output');
  const pluginOut = document.getElementById('plugin-output');
  const copyCliBtn = document.getElementById('copy-cli-btn');
  const copyPluginBtn = document.getElementById('copy-plugin-btn');
  const presetBtns = document.querySelectorAll('.preset-btn');

  function render() {
    offsetValue.textContent = `${offsetHours}h`;

    // Render target pills
    pillsEl.innerHTML = '';
    targets.forEach((t, idx) => {
      const pill = document.createElement('span');
      pill.className = 'time-pill';
      pill.innerHTML = `${prettyTime(t.totalMin)} <button type="button" aria-label="Remove ${prettyTime(t.totalMin)}">&times;</button>`;
      pill.querySelector('button').addEventListener('click', () => {
        if (targets.length === 1) {
          showError('Keep at least one target time.');
          return;
        }
        targets.splice(idx, 1);
        clearPresets();
        render();
      });
      pillsEl.appendChild(pill);
    });

    // Render 24h bar & table
    dayBar.innerHTML = '';
    tbody.innerHTML = '';

    targets.forEach(t => {
      const schedMin = (t.totalMin - offsetHours * 60 + 1440) % 1440;
      const resetMin = (schedMin + 5 * 60) % 1440;
      const schedH = Math.floor(schedMin / 60);
      const schedM = schedMin % 60;

      // Table row
      const tr = document.createElement('tr');
      tr.innerHTML = `
        <td><strong>${prettyTime(t.totalMin)}</strong></td>
        <td><code>${prettyTime(schedMin)}</code></td>
        <td style="color: var(--emerald); font-family: var(--font-mono);">${prettyTime(resetMin)}</td>
        <td><code>${schedM} ${schedH} * * *</code></td>
      `;
      tbody.appendChild(tr);

      // Visual span (handles midnight wrap)
      const startPct = (schedMin / 1440) * 100;
      const endPct = (t.totalMin / 1440) * 100;
      if (startPct < endPct) {
        addSpan(startPct, endPct - startPct);
      } else {
        addSpan(startPct, 100 - startPct);
        addSpan(0, endPct);
      }

      addMarker(startPct, 'marker-cron', `Cron pre-opens at ${prettyTime(schedMin)}`);
      addMarker(endPct, 'marker-target', `Work starts at ${prettyTime(t.totalMin)}`);
      addMarker((resetMin / 1440) * 100, 'marker-reset', `Window resets at ${prettyTime(resetMin)}`);
    });

    // Commands
    const args = targets.map(t => compactArg(t.totalMin)).join(' ');
    const offsetFlag = offsetHours === 4 ? '' : ` --offset ${offsetHours}h`;
    const cliCmd = `npx session-planner hello ${args}${offsetFlag}`;
    const pluginCmd = `/session-planner:hello ${args}${offsetFlag}`;

    cliOut.textContent = cliCmd;
    pluginOut.textContent = pluginCmd;
  }

  function addSpan(leftPct, widthPct) {
    const el = document.createElement('div');
    el.className = 'day-span';
    el.style.left = `${leftPct}%`;
    el.style.width = `${Math.max(widthPct, 0.8)}%`;
    dayBar.appendChild(el);
  }

  function addMarker(leftPct, cls, title) {
    const el = document.createElement('div');
    el.className = `day-marker ${cls}`;
    el.style.left = `${leftPct}%`;
    el.title = title;
    dayBar.appendChild(el);
  }

  function showError(msg) {
    errorEl.textContent = msg;
    errorEl.hidden = false;
  }

  function hideError() {
    errorEl.hidden = true;
  }

  function clearPresets() {
    presetBtns.forEach(b => b.classList.remove('active'));
  }

  document.getElementById('add-time-form').addEventListener('submit', e => {
    e.preventDefault();
    hideError();
    const val = inputEl.value.trim();
    if (!val) return;
    const parsed = parseTime(val);
    if (!parsed) {
      showError("Unrecognised time format. Try: 1am, 2:30pm, or 14:00");
      return;
    }
    if (targets.some(t => t.totalMin === parsed.totalMin)) {
      showError(`${prettyTime(parsed.totalMin)} is already in your schedule.`);
      return;
    }
    targets.push(parsed);
    targets.sort((a, b) => a.totalMin - b.totalMin);
    inputEl.value = '';
    clearPresets();
    render();
  });

  offsetSlider.addEventListener('input', () => {
    offsetHours = parseInt(offsetSlider.value, 10);
    clearPresets();
    render();
  });

  presetBtns.forEach(btn => {
    btn.addEventListener('click', () => {
      hideError();
      const times = btn.getAttribute('data-preset').split(',').map(parseTime).filter(Boolean);
      const off = parseInt(btn.getAttribute('data-offset'), 10);
      targets = times;
      offsetHours = off;
      offsetSlider.value = String(off);
      presetBtns.forEach(b => b.classList.toggle('active', b === btn));
      render();
    });
  });

  copyCliBtn.addEventListener('click', () => copyText(cliOut.textContent));
  copyPluginBtn.addEventListener('click', () => copyText(pluginOut.textContent));

  render();
})();

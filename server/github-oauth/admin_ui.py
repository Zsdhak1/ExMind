#!/usr/bin/env python3
"""Self-contained HTML renderers for the ExMind /admin console.

Zero external assets or CDN links; strict CSP compatible. All dynamic server
data is HTML-escaped, and client-side rendering constructs DOM nodes safely
without innerHTML interpolation.
"""

from __future__ import annotations

import html

_BASE_CSS = """
:root {
  --bg: #f6f7f9;
  --surface: #ffffff;
  --surface-2: #f1f3f6;
  --border: #e1e5eb;
  --border-strong: #cdd4de;
  --text: #111827;
  --muted: #5b6677;
  --accent: #2563eb;
  --accent-hover: #1d4ed8;
  --accent-soft: rgba(37, 99, 235, 0.09);
  --ok: #059669;
  --ok-soft: rgba(5, 150, 105, 0.11);
  --warn: #b45309;
  --warn-soft: rgba(217, 119, 6, 0.12);
  --danger: #dc2626;
  --danger-soft: rgba(220, 38, 38, 0.1);
  --mono: ui-monospace, SFMono-Regular, "Cascadia Mono", Consolas, Menlo, monospace;
  --sans: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", "Hiragino Sans GB", sans-serif;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #0c0f14;
    --surface: #131720;
    --surface-2: #191f2c;
    --border: #242c3b;
    --border-strong: #323d52;
    --text: #f1f5f9;
    --muted: #94a3b8;
    --accent: #3b82f6;
    --accent-hover: #2563eb;
    --accent-soft: rgba(59, 130, 246, 0.14);
    --ok: #10b981;
    --ok-soft: rgba(16, 185, 129, 0.14);
    --warn: #f59e0b;
    --warn-soft: rgba(245, 158, 11, 0.14);
    --danger: #ef4444;
    --danger-soft: rgba(239, 68, 68, 0.14);
  }
}
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; }
body {
  font-family: var(--sans);
  background: var(--bg);
  color: var(--text);
  font-size: 13.5px;
  line-height: 1.5;
  -webkit-font-smoothing: antialiased;
}
.mono { font-family: var(--mono); }
.num { font-variant-numeric: tabular-nums; }
.btn {
  display: inline-flex; align-items: center; justify-content: center; gap: 6px;
  height: 32px; padding: 0 12px; border-radius: 6px;
  border: 1px solid var(--border-strong); background: var(--surface);
  color: var(--text); font-family: inherit; font-size: 13px; font-weight: 500;
  text-decoration: none; cursor: pointer; white-space: nowrap;
}
.btn:hover { background: var(--surface-2); }
.btn.primary {
  background: var(--accent); border-color: var(--accent); color: #ffffff;
}
.btn.primary:hover { background: var(--accent-hover); border-color: var(--accent-hover); }
.btn.danger { color: var(--danger); border-color: var(--border-strong); }
.btn.danger:hover { background: var(--danger-soft); border-color: var(--danger); }
.btn.ok { color: var(--ok); }
.btn.ok:hover { background: var(--ok-soft); border-color: var(--ok); }
.btn.sm { height: 26px; padding: 0 10px; font-size: 12px; }
.badge {
  display: inline-flex; align-items: center; gap: 4px;
  padding: 2px 8px; border-radius: 4px; font-size: 11.5px; font-weight: 600;
  line-height: 1.4; border: 1px solid transparent; white-space: nowrap;
}
.badge.ok { background: var(--ok-soft); color: var(--ok); }
.badge.warn { background: var(--warn-soft); color: var(--warn); }
.badge.danger { background: var(--danger-soft); color: var(--danger); }
.badge.neutral { background: var(--surface-2); color: var(--muted); border-color: var(--border); }
.badge.accent { background: var(--accent-soft); color: var(--accent); }
"""

_LOGIN_CSS = (
    _BASE_CSS
    + """
body {
  min-height: 100vh; display: flex; align-items: center; justify-content: center;
  padding: 24px;
}
.login-card {
  width: 100%; max-width: 392px; padding: 28px 24px;
  background: var(--surface); border: 1px solid var(--border); border-radius: 10px;
}
.brand {
  display: flex; align-items: center; gap: 8px; margin-bottom: 6px;
}
.brand-dot {
  width: 10px; height: 10px; border-radius: 3px; background: var(--accent);
}
h1 { margin: 0; font-size: 18px; font-weight: 650; letter-spacing: -0.01em; }
.subtitle { margin: 4px 0 20px; font-size: 13px; color: var(--muted); }
.alert {
  margin-bottom: 16px; padding: 10px 12px; border-radius: 6px;
  background: var(--danger-soft); border: 1px solid var(--danger);
  color: var(--danger); font-size: 12.5px;
}
.btn.full { width: 100%; height: 38px; font-size: 13.5px; }
.gh-hint {
  margin: 8px 0 0; font-size: 12px; color: var(--muted); text-align: center;
}
.divider {
  display: flex; align-items: center; gap: 10px;
  margin: 18px 0; color: var(--muted); font-size: 12px;
}
.divider::before, .divider::after {
  content: ""; flex: 1; height: 1px; background: var(--border);
}
form { display: flex; flex-direction: column; gap: 10px; }
label { font-size: 12px; font-weight: 500; color: var(--muted); }
input[type="password"] {
  width: 100%; height: 36px; padding: 0 10px; border-radius: 6px;
  border: 1px solid var(--border-strong); background: var(--bg);
  color: var(--text); font-family: inherit; font-size: 13.5px; outline: none;
}
input[type="password"]:focus {
  border-color: var(--accent); box-shadow: 0 0 0 2px var(--accent-soft);
}
.empty-note {
  padding: 12px; border-radius: 6px; background: var(--surface-2);
  color: var(--muted); font-size: 12.5px;
}
"""
)

_DASHBOARD_CSS = (
    _BASE_CSS
    + """
.shell { max-width: 1320px; margin: 0 auto; padding: 16px 24px 40px; }
.topbar {
  display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between;
  gap: 12px; padding-bottom: 16px; border-bottom: 1px solid var(--border); margin-bottom: 20px;
}
.title-group { display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }
.brand-mark { width: 10px; height: 10px; border-radius: 3px; background: var(--accent); }
.topbar h1 { margin: 0; font-size: 17px; font-weight: 650; letter-spacing: -0.01em; }
.controls { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.segmented {
  display: inline-flex; padding: 2px; border-radius: 6px;
  background: var(--surface-2); border: 1px solid var(--border);
}
.seg-btn {
  height: 26px; padding: 0 10px; border: none; border-radius: 4px;
  background: transparent; color: var(--muted); font-family: inherit;
  font-size: 12.5px; font-weight: 500; cursor: pointer;
}
.seg-btn.active {
  background: var(--surface); color: var(--text);
  box-shadow: 0 1px 2px rgba(0, 0, 0, 0.08);
}
.kpi-grid {
  display: grid; grid-template-columns: repeat(5, minmax(0, 1fr));
  gap: 12px; margin-bottom: 20px;
}
@media (max-width: 1120px) { .kpi-grid { grid-template-columns: repeat(3, minmax(0, 1fr)); } }
@media (max-width: 720px) { .kpi-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
@media (max-width: 480px) { .kpi-grid { grid-template-columns: minmax(0, 1fr); } }
.card {
  background: var(--surface); border: 1px solid var(--border); border-radius: 8px;
  padding: 16px;
}
.kpi-label { font-size: 12px; font-weight: 500; color: var(--muted); margin-bottom: 8px; }
.kpi-value {
  font-size: 24px; font-weight: 650; letter-spacing: -0.02em; line-height: 1.2;
  font-variant-numeric: tabular-nums; margin-bottom: 8px;
}
.kpi-meta {
  font-size: 12px; color: var(--muted); display: flex; flex-direction: column; gap: 3px;
}
.kpi-row { display: flex; align-items: center; justify-content: space-between; gap: 6px; }
.two-col {
  display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1.2fr);
  gap: 16px; margin-bottom: 20px;
}
@media (max-width: 960px) { .two-col { grid-template-columns: minmax(0, 1fr); } }
.section-head {
  display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between;
  gap: 8px; margin-bottom: 12px;
}
.section-head h2 { margin: 0; font-size: 14px; font-weight: 650; }
.section-sub { font-size: 12px; color: var(--muted); }
.bar-list { display: flex; flex-direction: column; gap: 8px; margin-bottom: 12px; }
.bar-item { display: grid; grid-template-columns: 150px minmax(0, 1fr) 72px; gap: 8px; align-items: center; font-size: 12px; }
.bar-label { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.bar-track { height: 8px; border-radius: 4px; background: var(--surface-2); overflow: hidden; }
.bar-fill { height: 100%; border-radius: 4px; background: var(--accent); }
.bar-num { text-align: right; color: var(--muted); font-variant-numeric: tabular-nums; }
.chart-wrap { width: 100%; overflow-x: auto; }
.chart-svg { width: 100%; height: 220px; display: block; }
.legend { display: flex; align-items: center; gap: 14px; font-size: 12px; color: var(--muted); }
.legend-dot { width: 8px; height: 8px; border-radius: 2px; display: inline-block; margin-right: 4px; }
.filters {
  display: flex; flex-wrap: wrap; align-items: center; gap: 8px; margin-bottom: 12px;
}
select, input[type="text"] {
  height: 32px; padding: 0 10px; border-radius: 6px;
  border: 1px solid var(--border-strong); background: var(--bg);
  color: var(--text); font-family: inherit; font-size: 12.5px; outline: none;
}
select:focus, input[type="text"]:focus {
  border-color: var(--accent); box-shadow: 0 0 0 2px var(--accent-soft);
}
.table-wrap { width: 100%; overflow-x: auto; }
table { width: 100%; border-collapse: collapse; font-size: 12.5px; }
th, td {
  padding: 8px 10px; text-align: left; border-bottom: 1px solid var(--border);
  vertical-align: top;
}
th {
  font-size: 11.5px; font-weight: 600; color: var(--muted);
  background: var(--surface-2); white-space: nowrap;
}
tr.clickable { cursor: pointer; }
tr.clickable:hover td { background: var(--surface-2); }
.msg-cell { max-width: 380px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.detail-row td { background: var(--surface-2); padding: 14px 16px; }
.detail-actions { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; margin-bottom: 12px; }
.stack-pre {
  margin: 0 0 12px; padding: 12px; border-radius: 6px;
  background: var(--surface); border: 1px solid var(--border);
  font-family: var(--mono); font-size: 11.5px; line-height: 1.45;
  overflow-x: auto; max-height: 280px; white-space: pre-wrap; word-break: break-word;
}
.events-list { display: flex; flex-direction: column; gap: 6px; }
.event-item {
  padding: 8px 10px; border-radius: 6px; background: var(--surface);
  border: 1px solid var(--border); font-size: 12px;
}
.empty { padding: 20px; text-align: center; color: var(--muted); font-size: 12.5px; }
.pager {
  display: flex; align-items: center; justify-content: flex-end;
  gap: 8px; margin-top: 12px; font-size: 12px; color: var(--muted);
}
.toast {
  position: fixed; right: 20px; bottom: 20px; z-index: 50;
  padding: 8px 14px; border-radius: 6px;
  background: var(--text); color: var(--surface); font-size: 12.5px;
  opacity: 0; pointer-events: none; transition: opacity 0.15s ease;
}
.toast.show { opacity: 1; }
"""
)

_DASHBOARD_JS = r"""
(function() {
  var csrfMeta = document.querySelector('meta[name="admin-csrf"]');
  var csrfToken = csrfMeta ? csrfMeta.getAttribute('content') || '' : '';
  var currentDays = 7;
  var errOffset = 0;
  var errLimit = 30;
  var expandedFp = null;

  function el(tag, attrs, children) {
    var node = document.createElement(tag);
    if (attrs) {
      Object.keys(attrs).forEach(function(k) {
        if (k === 'className') node.className = attrs[k];
        else if (k === 'textContent') node.textContent = attrs[k];
        else if (k === 'onClick') node.addEventListener('click', attrs[k]);
        else node.setAttribute(k, attrs[k]);
      });
    }
    if (children) {
      children.forEach(function(ch) {
        if (ch !== null && ch !== undefined) {
          node.appendChild(typeof ch === 'string' ? document.createTextNode(ch) : ch);
        }
      });
    }
    return node;
  }

  function svgEl(tag, attrs) {
    var node = document.createElementNS('http://www.w3.org/2000/svg', tag);
    if (attrs) {
      Object.keys(attrs).forEach(function(k) { node.setAttribute(k, String(attrs[k])); });
    }
    return node;
  }

  function clear(node) {
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  var toastTimer = null;
  function showToast(msg) {
    var t = document.getElementById('toast');
    if (!t) return;
    t.textContent = msg;
    t.className = 'toast show';
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(function() { t.className = 'toast'; }, 2200);
  }

  function fmtBytes(n) {
    var v = Number(n || 0);
    if (v < 1024) return v + ' B';
    if (v < 1048576) return (v / 1024).toFixed(1) + ' KB';
    if (v < 1073741824) return (v / 1048576).toFixed(1) + ' MB';
    return (v / 1073741824).toFixed(2) + ' GB';
  }

  function fmtDuration(sec) {
    var s = Math.max(0, Math.floor(Number(sec || 0)));
    var d = Math.floor(s / 86400);
    var h = Math.floor((s % 86400) / 3600);
    var m = Math.floor((s % 3600) / 60);
    if (d > 0) return d + ' 天 ' + h + ' 小时';
    if (h > 0) return h + ' 小时 ' + m + ' 分';
    return m + ' 分 ' + (s % 60) + ' 秒';
  }

  function fmtTime(epoch) {
    if (!epoch) return '-';
    var d = new Date(Number(epoch) * 1000);
    var pad = function(n) { return n < 10 ? '0' + n : '' + n; };
    return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) +
      ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  function statusLabel(st) {
    if (st === 'resolved') return '已修复';
    if (st === 'ignored') return '已忽略';
    return '未处理';
  }

  function statusClass(st) {
    if (st === 'resolved') return 'badge ok';
    if (st === 'ignored') return 'badge neutral';
    return 'badge danger';
  }

  function apiFetch(url, opts) {
    var options = opts || {};
    options.headers = options.headers || {};
    options.credentials = 'same-origin';
    if (options.method === 'POST') {
      options.headers['X-Admin-Csrf'] = csrfToken;
    }
    return fetch(url, options).then(function(resp) {
      if (resp.status === 401) {
        window.location.href = '/admin/login';
        throw new Error('unauthorized');
      }
      return resp.json().then(function(data) {
        if (!resp.ok) throw new Error(data.message || data.error || ('HTTP ' + resp.status));
        return data;
      });
    });
  }

  function renderKpis(data) {
    document.getElementById('kpi-dau').textContent = String(data.dau || 0);
    document.getElementById('kpi-wau-mau').textContent =
      'WAU ' + (data.wau || 0) + ' · MAU ' + (data.mau || 0);
    document.getElementById('kpi-total-dev').textContent =
      '总设备 ' + (data.totalDevices || 0);

    var latestVer = data.latestVersion || '-';
    var latestPct = Number(data.latestVersionPct || 0).toFixed(1) + '%';
    document.getElementById('kpi-latest-pct').textContent = latestPct;
    document.getElementById('kpi-latest-ver').textContent = '版本 ' + latestVer;
    document.getElementById('kpi-range-active').textContent =
      '范围活跃 ' + (data.activeDevicesInRange || 0) + ' 台';

    document.getElementById('kpi-err-today').textContent = String(data.todayErrors || 0);
    document.getElementById('kpi-err-devs').textContent =
      '影响设备 ' + (data.todayErrorDevices || 0);
    document.getElementById('kpi-err-open').textContent =
      '未处理组 ' + (data.openErrorGroups || 0);

    var oa = data.oauthStats || {};
    document.getElementById('kpi-oauth-v2').textContent = String(oa.v2_7d || 0);
    document.getElementById('kpi-oauth-v1').textContent =
      '近 7 天 v1: ' + (oa.v1_7d || 0) + ' · Web: ' + (oa.web_7d || 0);
    var v1Badge = document.getElementById('kpi-oauth-badge');
    if ((oa.v1_7d || 0) > 0) {
      v1Badge.className = 'badge warn';
      v1Badge.textContent = '仍有 v1 调用';
    } else {
      v1Badge.className = 'badge ok';
      v1Badge.textContent = data.allowLegacyNativeOAuth ? '可关闭 v1' : 'v1 已关闭';
    }

    document.getElementById('kpi-uptime').textContent = fmtDuration(data.uptimeSeconds);
    document.getElementById('kpi-storage').textContent =
      '分享 ' + (data.shareCount || 0) + '/' + fmtBytes(data.shareBytes) +
      ' · 文件 ' + (data.shareFileCount || 0) + '/' + fmtBytes(data.shareFileBytes);
    document.getElementById('kpi-db-cache').textContent =
      'DB ' + fmtBytes(data.telemetryDbBytes) +
      ' · Release 缓存: ' + (data.releaseCacheWarm ? '热' : '冷');
  }

  function renderVersions(items) {
    var bars = document.getElementById('version-bars');
    var tbody = document.getElementById('version-tbody');
    clear(bars);
    clear(tbody);
    if (!items || !items.length) {
      bars.appendChild(el('div', { className: 'empty', textContent: '暂无活跃设备数据' }));
      return;
    }
    var top = items.slice(0, 8);
    top.forEach(function(it) {
      var pct = Math.max(0, Math.min(100, Number(it.sharePct || 0)));
      var fill = el('div', { className: 'bar-fill' });
      fill.style.width = pct + '%';
      bars.appendChild(el('div', { className: 'bar-item' }, [
        el('div', { className: 'bar-label mono', textContent: it.version + ' · ' + it.platform }),
        el('div', { className: 'bar-track' }, [fill]),
        el('div', { className: 'bar-num', textContent: pct.toFixed(1) + '% (' + it.count + ')' })
      ]));
    });
    items.forEach(function(it) {
      tbody.appendChild(el('tr', null, [
        el('td', { className: 'mono', textContent: it.version }),
        el('td', { textContent: it.platform }),
        el('td', { className: 'num', textContent: String(it.count) }),
        el('td', { className: 'num', textContent: Number(it.sharePct || 0).toFixed(1) + '%' })
      ]));
    });
  }

  function renderTrendChart(points) {
    var svg = document.getElementById('trend-svg');
    clear(svg);
    if (!points || !points.length) return;
    var W = 640, H = 220;
    var padL = 36, padR = 36, padT = 16, padB = 28;
    var innerW = W - padL - padR;
    var innerH = H - padT - padB;
    var maxAct = Math.max(1, Math.max.apply(null, points.map(function(p) { return p.activeDevices || 0; })));
    var maxErr = Math.max(1, Math.max.apply(null, points.map(function(p) { return p.errors || 0; })));

    for (var g = 0; g <= 4; g++) {
      var gy = padT + (innerH * g / 4);
      svg.appendChild(svgEl('line', {
        x1: padL, y1: gy, x2: W - padR, y2: gy,
        stroke: 'currentColor', 'stroke-opacity': '0.1', 'stroke-width': 1
      }));
      var actLabel = svgEl('text', {
        x: padL - 6, y: gy + 4, 'text-anchor': 'end',
        fill: 'currentColor', 'fill-opacity': '0.55', 'font-size': 10
      });
      actLabel.textContent = String(Math.round(maxAct * (1 - g / 4)));
      svg.appendChild(actLabel);

      var errLabel = svgEl('text', {
        x: W - padR + 6, y: gy + 4, 'text-anchor': 'start',
        fill: '#dc2626', 'fill-opacity': '0.75', 'font-size': 10
      });
      errLabel.textContent = String(Math.round(maxErr * (1 - g / 4)));
      svg.appendChild(errLabel);
    }

    var stepX = innerW / points.length;
    var barW = Math.max(6, Math.min(22, stepX * 0.56));
    var errCoords = [];

    points.forEach(function(p, idx) {
      var cx = padL + idx * stepX + stepX / 2;
      var actVal = Number(p.activeDevices || 0);
      var barH = (actVal / maxAct) * innerH;
      var rect = svgEl('rect', {
        x: cx - barW / 2, y: padT + innerH - barH,
        width: barW, height: Math.max(barH, actVal > 0 ? 2 : 0),
        rx: 2, fill: '#2563eb', 'fill-opacity': '0.78'
      });
      var tip = svgEl('title');
      tip.textContent = p.day + ' | 活跃: ' + actVal + ' | 报错: ' + (p.errors || 0) +
        ' | v2/v1: ' + (p.oauthV2 || 0) + '/' + (p.oauthV1 || 0);
      rect.appendChild(tip);
      svg.appendChild(rect);

      var errVal = Number(p.errors || 0);
      var ey = padT + innerH - (errVal / maxErr) * innerH;
      errCoords.push(cx.toFixed(1) + ',' + ey.toFixed(1));

      if (idx === 0 || idx === points.length - 1 || idx % 3 === 0) {
        var dl = svgEl('text', {
          x: cx, y: H - 8, 'text-anchor': 'middle',
          fill: 'currentColor', 'fill-opacity': '0.6', 'font-size': 10
        });
        dl.textContent = (p.day || '').slice(5);
        svg.appendChild(dl);
      }
    });

    svg.appendChild(svgEl('polyline', {
      fill: 'none', stroke: '#dc2626', 'stroke-width': 2,
      'stroke-linejoin': 'round', 'stroke-linecap': 'round',
      points: errCoords.join(' ')
    }));

    points.forEach(function(p, idx) {
      var cx = padL + idx * stepX + stepX / 2;
      var errVal = Number(p.errors || 0);
      var ey = padT + innerH - (errVal / maxErr) * innerH;
      var dot = svgEl('circle', {
        cx: cx, cy: ey, r: errVal > 0 ? 3 : 1.5, fill: '#dc2626'
      });
      var tip = svgEl('title');
      tip.textContent = p.day + ' 报错数: ' + errVal;
      dot.appendChild(tip);
      svg.appendChild(dot);
    });
  }

  function loadOverview() {
    return apiFetch('/admin/api/overview?days=' + encodeURIComponent(String(currentDays)))
      .then(function(data) {
        renderKpis(data);
        renderVersions(data.versionBreakdown || []);
        renderTrendChart(data.trend14d || []);
      })
      .catch(function(err) {
        if (err.message !== 'unauthorized') showToast('加载概览失败: ' + err.message);
      });
  }

  function updateGroupStatus(fp, newStatus) {
    return apiFetch('/admin/api/errors/' + encodeURIComponent(fp) + '/status', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status: newStatus })
    }).then(function() {
      showToast('已更新状态为「' + statusLabel(newStatus) + '」');
      loadOverview();
      loadErrors();
    }).catch(function(err) {
      if (err.message !== 'unauthorized') showToast('更新失败: ' + err.message);
    });
  }

  function buildDetailCell(detail) {
    var td = el('td', { colspan: '7' });
    var actions = el('div', { className: 'detail-actions' }, [
      el('span', { className: 'mono', textContent: 'FP: ' + detail.fingerprint }),
      el('button', {
        className: 'btn sm',
        textContent: '复制堆栈',
        onClick: function(ev) {
          ev.stopPropagation();
          var text = (detail.errorType || '') + ': ' + (detail.message || '') + '\n' + (detail.sampleStack || '');
          if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(text).then(function() { showToast('已复制堆栈'); });
          } else {
            showToast('当前浏览器不支持自动复制');
          }
        }
      }),
      detail.status !== 'resolved' ? el('button', {
        className: 'btn sm ok',
        textContent: '标记已修复',
        onClick: function(ev) { ev.stopPropagation(); updateGroupStatus(detail.fingerprint, 'resolved'); }
      }) : null,
      detail.status !== 'ignored' ? el('button', {
        className: 'btn sm',
        textContent: '忽略',
        onClick: function(ev) { ev.stopPropagation(); updateGroupStatus(detail.fingerprint, 'ignored'); }
      }) : null,
      detail.status !== 'open' ? el('button', {
        className: 'btn sm danger',
        textContent: '重新打开',
        onClick: function(ev) { ev.stopPropagation(); updateGroupStatus(detail.fingerprint, 'open'); }
      }) : null
    ]);
    td.appendChild(actions);
    td.appendChild(el('pre', {
      className: 'stack-pre',
      textContent: detail.sampleStack || detail.message || '(无堆栈信息)'
    }));

    var events = detail.events || [];
    if (events.length) {
      var list = el('div', { className: 'events-list' });
      events.forEach(function(ev) {
        list.appendChild(el('div', { className: 'event-item' }, [
          el('div', {
            className: 'mono',
            textContent: fmtTime(ev.createdAt) + ' · ' + ev.version + ' · ' + ev.platform +
              (ev.osVersion ? ' (' + ev.osVersion + ')' : '') + ' · ' + ev.installIdShort
          }),
          el('div', { textContent: ev.message || '' })
        ]));
      });
      td.appendChild(list);
    }
    return td;
  }

  function removeDetailRows(tbody) {
    Array.prototype.forEach.call(tbody.querySelectorAll('tr.detail-row'), function(row) {
      if (row.parentNode) row.parentNode.removeChild(row);
    });
  }

  function openDetailRow(tbody, tr, fp) {
    removeDetailRows(tbody);
    var detailTr = el('tr', { className: 'detail-row' }, [
      el('td', { colspan: '7', textContent: '正在加载详情...' })
    ]);
    tbody.insertBefore(detailTr, tr.nextSibling);
    apiFetch('/admin/api/errors/' + encodeURIComponent(fp))
      .then(function(detail) {
        if (expandedFp !== fp || !detailTr.parentNode) return;
        clear(detailTr);
        detailTr.appendChild(buildDetailCell(detail));
      })
      .catch(function(err) {
        if (expandedFp !== fp || !detailTr.parentNode) return;
        if (err.message !== 'unauthorized') {
          clear(detailTr);
          detailTr.appendChild(el('td', { colspan: '7', textContent: '加载失败: ' + err.message }));
        }
      });
  }

  function loadErrors() {
    var st = document.getElementById('flt-status').value;
    var ver = document.getElementById('flt-version').value.trim();
    var plat = document.getElementById('flt-platform').value;
    var q = document.getElementById('flt-q').value.trim();
    var params = ['limit=' + errLimit, 'offset=' + errOffset];
    if (st) params.push('status=' + encodeURIComponent(st));
    if (ver) params.push('version=' + encodeURIComponent(ver));
    if (plat) params.push('platform=' + encodeURIComponent(plat));
    if (q) params.push('q=' + encodeURIComponent(q));

    return apiFetch('/admin/api/errors?' + params.join('&'))
      .then(function(data) {
        var tbody = document.getElementById('errors-tbody');
        clear(tbody);
        var items = data.items || [];
        var total = Number(data.total || 0);
        document.getElementById('errors-total').textContent = '共 ' + total + ' 组';
        if (!items.length) {
          var emptyTr = el('tr', null, [
            el('td', { colspan: '7', className: 'empty', textContent: '没有匹配的报错记录' })
          ]);
          tbody.appendChild(emptyTr);
        } else {
          items.forEach(function(it) {
            var tr = el('tr', {
              className: 'clickable',
              onClick: function() {
                if (expandedFp === it.fingerprint) {
                  expandedFp = null;
                  removeDetailRows(tbody);
                  return;
                }
                expandedFp = it.fingerprint;
                openDetailRow(tbody, tr, it.fingerprint);
              }
            }, [
              el('td', null, [el('span', { className: statusClass(it.status), textContent: statusLabel(it.status) })]),
              el('td', { className: 'mono', textContent: it.source || '-' }),
              el('td', { className: 'mono', textContent: it.errorType || '-' }),
              el('td', { className: 'msg-cell', textContent: it.message || '-', title: it.message || '' }),
              el('td', { className: 'mono', textContent: (it.lastVersion || '-') + ' / ' + (it.lastPlatform || '-') }),
              el('td', { className: 'num', textContent: it.occurrenceCount + ' / ' + it.affectedDevices }),
              el('td', { className: 'num mono', textContent: fmtTime(it.lastSeenAt) })
            ]);
            tbody.appendChild(tr);

            if (expandedFp === it.fingerprint) {
              openDetailRow(tbody, tr, it.fingerprint);
            }
          });
        }

        document.getElementById('pager-info').textContent =
          total === 0 ? '0 / 0' : (errOffset + 1) + '-' + Math.min(errOffset + items.length, total) + ' / ' + total;
        document.getElementById('btn-prev').disabled = errOffset <= 0;
        document.getElementById('btn-next').disabled = (errOffset + errLimit) >= total;
      })
      .catch(function(err) {
        if (err.message !== 'unauthorized') showToast('加载报错列表失败: ' + err.message);
      });
  }

  Array.prototype.forEach.call(document.querySelectorAll('.seg-btn'), function(btn) {
    btn.addEventListener('click', function() {
      currentDays = Number(btn.getAttribute('data-days') || '7');
      Array.prototype.forEach.call(document.querySelectorAll('.seg-btn'), function(b) {
        b.className = b === btn ? 'seg-btn active' : 'seg-btn';
      });
      loadOverview();
    });
  });

  document.getElementById('btn-refresh').addEventListener('click', function() {
    loadOverview();
    loadErrors();
  });

  document.getElementById('btn-logout').addEventListener('click', function() {
    apiFetch('/admin/logout', { method: 'POST' })
      .then(function() { window.location.href = '/admin/login'; })
      .catch(function() { window.location.href = '/admin/login'; });
  });

  document.getElementById('btn-filter').addEventListener('click', function() {
    errOffset = 0;
    expandedFp = null;
    loadErrors();
  });

  document.getElementById('flt-status').addEventListener('change', function() {
    errOffset = 0;
    expandedFp = null;
    loadErrors();
  });

  document.getElementById('flt-platform').addEventListener('change', function() {
    errOffset = 0;
    expandedFp = null;
    loadErrors();
  });

  document.getElementById('flt-q').addEventListener('keydown', function(ev) {
    if (ev.key === 'Enter') {
      errOffset = 0;
      expandedFp = null;
      loadErrors();
    }
  });

  document.getElementById('btn-prev').addEventListener('click', function() {
    errOffset = Math.max(0, errOffset - errLimit);
    loadErrors();
  });

  document.getElementById('btn-next').addEventListener('click', function() {
    errOffset += errLimit;
    loadErrors();
  });

  loadOverview();
  loadErrors();
})();
"""


def render_admin_login_html(
    *,
    github_enabled: bool,
    password_enabled: bool,
    csrf_token: str,
    error_message: str = "",
    admin_github_hint: str = "",
) -> bytes:
    """Render the self-contained /admin/login HTML page."""
    alert_html = ""
    if error_message:
        alert_html = (
            f'<div class="alert" role="alert">{html.escape(error_message)}</div>'
        )

    gh_html = ""
    if github_enabled:
        hint = (
            f'<p class="gh-hint">{html.escape(admin_github_hint)}</p>'
            if admin_github_hint
            else ""
        )
        gh_html = (
            '<a class="btn primary full" href="/admin/auth/github/start">'
            "使用 GitHub 账号登录</a>"
            f"{hint}"
        )

    divider_html = '<div class="divider">或</div>' if (github_enabled and password_enabled) else ""

    pw_html = ""
    if password_enabled:
        escaped_csrf = html.escape(csrf_token, quote=True)
        pw_html = (
            '<form method="post" action="/admin/login" autocomplete="off">'
            f'<input type="hidden" name="csrf_token" value="{escaped_csrf}">'
            '<label for="admin_password">管理员口令</label>'
            '<input id="admin_password" name="password" type="password" '
            'autocomplete="current-password" required>'
            '<button type="submit" class="btn full">使用管理员口令登录</button>'
            "</form>"
        )

    empty_html = ""
    if not github_enabled and not password_enabled:
        empty_html = (
            '<div class="empty-note">'
            "控制台登录尚未启用。请在服务端配置 GitHub OAuth 白名单"
            "（ADMIN_GITHUB_LOGINS）或 ADMIN_PASSWORD_HASH / ADMIN_TOKEN。"
            "</div>"
        )

    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>登录 - ExMind 控制台</title>
<style>{_LOGIN_CSS}</style>
</head>
<body>
  <main class="login-card">
    <div class="brand">
      <span class="brand-dot" aria-hidden="true"></span>
      <h1>ExMind 控制台</h1>
    </div>
    <p class="subtitle">运行遥测、版本分布与报错聚合管理</p>
    {alert_html}
    {gh_html}
    {divider_html}
    {pw_html}
    {empty_html}
  </main>
</body>
</html>"""
    return page.encode("utf-8")


def render_admin_dashboard_html(
    *,
    admin_sub: str,
    auth_method: str,
    csrf_token: str,
) -> bytes:
    """Render the self-contained /admin dashboard HTML page."""
    escaped_sub = html.escape(admin_sub)
    escaped_method = html.escape(auth_method)
    escaped_csrf = html.escape(csrf_token, quote=True)

    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="admin-csrf" content="{escaped_csrf}">
<title>ExMind 控制台</title>
<style>{_DASHBOARD_CSS}</style>
</head>
<body>
  <div class="shell">
    <header class="topbar">
      <div class="title-group">
        <span class="brand-mark" aria-hidden="true"></span>
        <h1>ExMind 控制台</h1>
        <span class="badge accent mono">{escaped_sub} · {escaped_method}</span>
      </div>
      <div class="controls">
        <div class="segmented" role="group" aria-label="时间范围">
          <button type="button" class="seg-btn active" data-days="7">7 天</button>
          <button type="button" class="seg-btn" data-days="30">30 天</button>
          <button type="button" class="seg-btn" data-days="0">全部</button>
        </div>
        <button type="button" id="btn-refresh" class="btn">刷新</button>
        <button type="button" id="btn-logout" class="btn danger">退出登录</button>
      </div>
    </header>

    <section class="kpi-grid" aria-label="核心指标">
      <div class="card">
        <div class="kpi-label">活跃设备</div>
        <div id="kpi-dau" class="kpi-value">-</div>
        <div class="kpi-meta">
          <span id="kpi-wau-mau" class="num">WAU - · MAU -</span>
          <span id="kpi-total-dev" class="num">总设备 -</span>
        </div>
      </div>
      <div class="card">
        <div class="kpi-label">最新版本覆盖率</div>
        <div id="kpi-latest-pct" class="kpi-value">-</div>
        <div class="kpi-meta">
          <span id="kpi-latest-ver" class="mono">版本 -</span>
          <span id="kpi-range-active" class="num">范围活跃 - 台</span>
        </div>
      </div>
      <div class="card">
        <div class="kpi-label">报错监控</div>
        <div id="kpi-err-today" class="kpi-value">-</div>
        <div class="kpi-meta">
          <span id="kpi-err-devs" class="num">影响设备 -</span>
          <span id="kpi-err-open" class="num">未处理组 -</span>
        </div>
      </div>
      <div class="card">
        <div class="kpi-label">OAuth 登录</div>
        <div class="kpi-row">
          <span id="kpi-oauth-v2" class="kpi-value" style="margin-bottom:0">-</span>
          <span id="kpi-oauth-badge" class="badge neutral">检测中</span>
        </div>
        <div class="kpi-meta" style="margin-top:8px">
          <span id="kpi-oauth-v1" class="num">近 7 天 v1: - · Web: -</span>
          <span>v2 发起次数（近 7 天）</span>
        </div>
      </div>
      <div class="card">
        <div class="kpi-label">服务端运行状态</div>
        <div id="kpi-uptime" class="kpi-value" style="font-size:20px">-</div>
        <div class="kpi-meta">
          <span id="kpi-storage" class="num">分享 - · 文件 -</span>
          <span id="kpi-db-cache" class="num">DB - · Release 缓存: -</span>
        </div>
      </div>
    </section>

    <section class="two-col">
      <div class="card">
        <div class="section-head">
          <h2>版本分布</h2>
          <span class="section-sub">版本号 × 平台占比（按每设备最新记录去重）</span>
        </div>
        <div id="version-bars" class="bar-list"></div>
        <div class="table-wrap">
          <table>
            <thead>
              <tr><th>版本</th><th>平台</th><th>设备数</th><th>占比</th></tr>
            </thead>
            <tbody id="version-tbody"></tbody>
          </table>
        </div>
      </div>

      <div class="card">
        <div class="section-head">
          <h2>14 天趋势</h2>
          <div class="legend">
            <span><i class="legend-dot" style="background:#2563eb"></i>活跃设备</span>
            <span><i class="legend-dot" style="background:#dc2626"></i>报错数</span>
          </div>
        </div>
        <div class="chart-wrap">
          <svg id="trend-svg" class="chart-svg" viewBox="0 0 640 220" preserveAspectRatio="xMidYMid meet"></svg>
        </div>
      </div>
    </section>

    <section class="card">
      <div class="section-head">
        <h2>报错日志聚合中心</h2>
        <span id="errors-total" class="section-sub num">共 - 组</span>
      </div>
      <div class="filters">
        <select id="flt-status" aria-label="状态筛选">
          <option value="">全部状态</option>
          <option value="open">未处理</option>
          <option value="resolved">已修复</option>
          <option value="ignored">已忽略</option>
        </select>
        <input type="text" id="flt-version" placeholder="版本筛选（如 1.0.1-beta.12）" aria-label="版本筛选">
        <select id="flt-platform" aria-label="平台筛选">
          <option value="">全部平台</option>
          <option value="windows">windows</option>
          <option value="android">android</option>
          <option value="web">web</option>
          <option value="macos">macos</option>
          <option value="linux">linux</option>
          <option value="ios">ios</option>
          <option value="unknown">unknown</option>
        </select>
        <input type="text" id="flt-q" placeholder="搜索类型 / 消息 / 来源 / 指纹" style="min-width:220px" aria-label="关键词搜索">
        <button type="button" id="btn-filter" class="btn primary">查询</button>
      </div>
      <div class="table-wrap">
        <table>
          <thead>
            <tr>
              <th>状态</th>
              <th>来源</th>
              <th>错误类型</th>
              <th>消息</th>
              <th>最近版本 / 平台</th>
              <th>次数 / 设备</th>
              <th>最近发生</th>
            </tr>
          </thead>
          <tbody id="errors-tbody"></tbody>
        </table>
      </div>
      <div class="pager">
        <span id="pager-info" class="num">0 / 0</span>
        <button type="button" id="btn-prev" class="btn sm">上一页</button>
        <button type="button" id="btn-next" class="btn sm">下一页</button>
      </div>
    </section>
  </div>
  <div id="toast" class="toast" role="status" aria-live="polite"></div>
  <script>{_DASHBOARD_JS}</script>
</body>
</html>"""
    return page.encode("utf-8")

const String appStylesCss = '''
* {
  box-sizing: border-box;
  margin: 0;
  padding: 0;
}

body {
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
  line-height: 1.5;
}

.app-shell {
  display: flex;
  min-height: 100vh;
}

.theme-dark {
  --bg-main: #0f1117;
  --bg-sidebar: #161922;
  --bg-card: #1c202b;
  --bg-hover: #242938;
  --border: #2c3242;
  --text-primary: #e6eaf2;
  --text-muted: #8b95a8;
  --accent: #4f8cff;
  --running: #f59e0b;
  --complete: #22c55e;
  --error: #ef4444;
}

.theme-light {
  --bg-main: #f4f6f9;
  --bg-sidebar: #ffffff;
  --bg-card: #ffffff;
  --bg-hover: #eef2f7;
  --border: #d8dee8;
  --text-primary: #1a202c;
  --text-muted: #64748b;
  --accent: #2563eb;
  --running: #d97706;
  --complete: #16a34a;
  --error: #dc2626;
}

.app-shell {
  background: var(--bg-main);
  color: var(--text-primary);
}

.sidebar {
  width: 280px;
  flex-shrink: 0;
  background: var(--bg-sidebar);
  border-right: 1px solid var(--border);
  padding: 16px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.sidebar-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding-bottom: 10px;
  border-bottom: 1px solid var(--border);
}

.sidebar-header h1 {
  font-size: 1.1rem;
  font-weight: 700;
}

.conn-badge {
  font-size: 0.72rem;
  padding: 2px 8px;
  border-radius: 999px;
  font-weight: 600;
}

.conn-badge.connected {
  background: rgba(34, 197, 94, 0.16);
  color: var(--complete);
}

.conn-badge.disconnected {
  background: rgba(245, 158, 11, 0.16);
  color: var(--running);
}

.sidebar-actions {
  display: flex;
  gap: 8px;
}

.action-btn {
  flex: 1;
  padding: 8px 10px;
  border-radius: 6px;
  border: 1px solid var(--border);
  background: var(--bg-card);
  color: var(--text-primary);
  font-size: 0.82rem;
  font-weight: 600;
  cursor: pointer;
}

.action-btn:hover {
  background: var(--bg-hover);
  border-color: var(--accent);
}

.sidebar-section-label {
  font-size: 0.72rem;
  text-transform: uppercase;
  letter-spacing: 0.06em;
  color: var(--text-muted);
  margin-top: 6px;
}

.package-nav-list {
  display: flex;
  flex-direction: column;
  gap: 4px;
  overflow-y: auto;
}

.nav-item {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 8px 10px;
  border-radius: 6px;
  border: 1px solid transparent;
  background: transparent;
  color: var(--text-primary);
  font-size: 0.9rem;
  text-align: left;
  cursor: pointer;
}

.nav-item:hover {
  background: var(--bg-hover);
}

.nav-item.active {
  background: var(--bg-hover);
  border-color: var(--accent);
  font-weight: 600;
}

.pkg-nav-name {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.status-dot {
  width: 9px;
  height: 9px;
  border-radius: 50%;
  flex-shrink: 0;
  margin-left: 8px;
}

.status-dot.status-running { background: var(--running); }
.status-dot.status-complete { background: var(--complete); }
.status-dot.status-error { background: var(--error); }

.content-pane {
  flex: 1;
  padding: 24px 28px;
  display: flex;
  flex-direction: column;
  gap: 18px;
  min-width: 0;
}

.content-header {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  padding-bottom: 14px;
  border-bottom: 1px solid var(--border);
}

.content-header h2 {
  font-size: 1.35rem;
  font-weight: 700;
}

.subtitle {
  font-size: 0.82rem;
  color: var(--text-muted);
  margin-top: 2px;
}

.header-meta {
  display: flex;
  align-items: center;
  gap: 12px;
}

.last-change, .timestamp {
  font-size: 0.84rem;
  color: var(--text-muted);
  font-variant-numeric: tabular-nums;
}

.soft-quit-banner {
  font-size: 0.82rem;
  font-weight: 600;
  color: var(--running);
}

.summary-list {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.summary-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 12px 16px;
  background: var(--bg-card);
  border: 1px solid var(--border);
  border-radius: 8px;
  cursor: pointer;
}

.summary-row:hover {
  border-color: var(--accent);
}

.summary-left {
  display: flex;
  align-items: baseline;
  gap: 12px;
}

.pkg-title {
  font-weight: 600;
  font-size: 0.96rem;
}

.pkg-path {
  font-size: 0.82rem;
  color: var(--text-muted);
}

.summary-right {
  display: flex;
  align-items: center;
  gap: 14px;
}

.timer {
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
  font-size: 0.88rem;
  color: var(--text-muted);
  font-variant-numeric: tabular-nums;
}

.status-pill {
  font-size: 0.78rem;
  font-weight: 700;
  padding: 3px 10px;
  border-radius: 999px;
  text-transform: uppercase;
  letter-spacing: 0.04em;
}

.status-pill.status-running {
  background: rgba(245, 158, 11, 0.16);
  color: var(--running);
}

.status-pill.status-complete {
  background: rgba(34, 197, 94, 0.16);
  color: var(--complete);
}

.status-pill.status-error {
  background: rgba(239, 68, 68, 0.16);
  color: var(--error);
}

.detail-view {
  display: flex;
  flex-direction: column;
  gap: 14px;
  flex: 1;
}

.detail-meta-bar {
  display: flex;
  align-items: center;
  gap: 14px;
}

.output-card {
  flex: 1;
  display: flex;
  flex-direction: column;
  background: var(--bg-card);
  border: 1px solid var(--border);
  border-radius: 8px;
  overflow: hidden;
}

.output-card-header {
  padding: 10px 14px;
  font-size: 0.82rem;
  font-weight: 600;
  color: var(--text-muted);
  border-bottom: 1px solid var(--border);
}

.output-pre {
  padding: 14px;
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
  font-size: 0.84rem;
  line-height: 1.45;
  white-space: pre-wrap;
  word-break: break-word;
  overflow-y: auto;
  flex: 1;
}
''';

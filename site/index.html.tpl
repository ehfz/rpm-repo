<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>ehfz/rpm-repo — Fedora RPM Repository</title>
  <style>
    :root {
      color-scheme: light dark;
      --bg: #0f172a;
      --panel: #1e293b;
      --border: #334155;
      --text: #f1f5f9;
      --muted: #94a3b8;
      --accent: #38bdf8;
      --code-bg: #0b1120;
    }
    @media (prefers-color-scheme: light) {
      :root {
        --bg: #f8fafc;
        --panel: #ffffff;
        --border: #e2e8f0;
        --text: #0f172a;
        --muted: #475569;
        --accent: #0284c7;
        --code-bg: #f1f5f9;
      }
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: system-ui, -apple-system, Segoe UI, Roboto, Ubuntu, Cantarell, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.6;
    }
    main {
      max-width: 960px;
      margin: 0 auto;
      padding: 2.5rem 1.25rem 4rem;
    }
    header {
      border-bottom: 1px solid var(--border);
      padding-bottom: 1.25rem;
      margin-bottom: 2rem;
    }
    h1 { margin: 0 0 0.35rem; font-size: 1.9rem; }
    h2 { margin-top: 2rem; font-size: 1.25rem; }
    p.subtitle { margin: 0; color: var(--muted); }
    a { color: var(--accent); text-decoration: none; }
    a:hover { text-decoration: underline; }
    .card {
      background: var(--panel);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 1.25rem 1.5rem;
      margin-bottom: 1.5rem;
    }
    pre {
      background: var(--code-bg);
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 1rem;
      overflow-x: auto;
      margin: 0.75rem 0;
    }
    code {
      font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
      font-size: 0.9rem;
    }
    .meta {
      display: flex;
      flex-wrap: wrap;
      gap: 1rem 2rem;
      font-size: 0.9rem;
      color: var(--muted);
    }
    table {
      width: 100%;
      border-collapse: collapse;
      font-size: 0.92rem;
    }
    th, td {
      text-align: left;
      padding: 0.65rem 0.75rem;
      border-bottom: 1px solid var(--border);
    }
    th { color: var(--muted); font-weight: 600; }
    footer {
      margin-top: 2.5rem;
      padding-top: 1.25rem;
      border-top: 1px solid var(--border);
      color: var(--muted);
      font-size: 0.88rem;
    }
  </style>
</head>
<body>
  <main>
    <header>
      <h1>ehfz / rpm-repo</h1>
      <p class="subtitle">
        Fedora 45 (<code>fc45</code>) DNF RPM Repository maintained by
        <strong>Safwan Ehfaz Saad (Knoah)</strong>
      </p>
    </header>

    <section class="card">
      <h2 style="margin-top:0">Quick Setup on Fedora 45 (DNF5)</h2>
      <p>Add the repository and install the <strong>Goose programming language</strong> (<code>goose-lang</code>):</p>
      <pre><code>sudo dnf config-manager addrepo --from-repofile={{BASE_URL}}/{{REPO_ID}}.repo
sudo dnf install goose-lang goose-lang-doc</code></pre>
      <p style="margin-bottom:0.4rem">Or install the <code>.repo</code> file directly with <code>curl</code> (works on both DNF4 and DNF5):</p>
      <pre><code>sudo curl -fsSL {{BASE_URL}}/{{REPO_ID}}.repo -o /etc/yum.repos.d/{{REPO_ID}}.repo
sudo dnf install goose-lang</code></pre>
      <div class="meta">
        <span>Repo config: <a href="{{REPO_ID}}.repo"><code>{{REPO_ID}}.repo</code></a></span>
        <span>Signing: <code>{{GPG_STATUS}}</code></span>
        <span>Last indexed: <code>{{UPDATED_UTC}}</code></span>
      </div>
    </section>

    <section class="card">
      <h2 style="margin-top:0">Indexed RPM Packages</h2>
      <div style="overflow-x:auto">
        <table>
          <thead>
            <tr>
              <th>Dist</th>
              <th>Repo</th>
              <th>Package</th>
              <th>Size</th>
              <th>SHA-256</th>
            </tr>
          </thead>
          <tbody>
            {{PACKAGE_ROWS}}
          </tbody>
        </table>
      </div>
    </section>

    <footer>
      Maintainer: Safwan Ehfaz Saad (Knoah) &lt;<code>noreply@anrix.org</code>&gt; ·
      Source &amp; Releases: <a href="https://github.com/ehfz/rpm-repo">github.com/ehfz/rpm-repo</a>
    </footer>
  </main>
</body>
</html>

// Cloudflare Worker: nimmt Fehlerberichte der Regal-App entgegen und legt sie als GitHub-Issue an.
// Das GitHub-Token liegt nur hier (als Secret), nie in der App.
//
// Variablen (Settings › Variables):
//   GITHUB_TOKEN   (Secret)  fein abgestuftes Token: Repository „regal-bugreports“, Rechte Issues + Contents (Read and write)
//   REPO           z. B. moestaverne77/regal-bugreport   (am besten ein PRIVATES Repository)
//   OWNER          z. B. moestaverne77   (wird im Issue erwähnt, damit GitHub dir sicher eine Mail schickt)
//   APP_KEY        beliebiger Text; derselbe Wert steht in project.yml (RegalBugReportKey); bremst nur Zufallsaufrufe
//   NTFY_TOPIC     (optional) Thema bei ntfy.sh: dann kommt zusätzlich eine Push-Nachricht aufs iPhone
const MAX_BODY = 20000, MAX_IMAGE = 3_000_000;

export default {
  async fetch(request, env) {
    const repo = env.REPO || "moestaverne77/regal-bugreport", owner = env.OWNER ?? "moestaverne77";
    if (request.method !== "POST") return new Response("Regal Bugreport", { status: 200 });
    if (env.APP_KEY && request.headers.get("X-Regal-Key") !== env.APP_KEY) return new Response("forbidden", { status: 403 });

    let data;
    try { data = await request.json(); } catch { return new Response("bad request", { status: 400 }); }
    const title = String(data.title || "Fehlerbericht").slice(0, 120);
    let body = String(data.body || "").slice(0, MAX_BODY);
    const gh = (path, init = {}) => fetch(`https://api.github.com/repos/${repo}${path}`, {
      ...init,
      headers: {
        Authorization: `Bearer ${env.GITHUB_TOKEN}`, Accept: "application/vnd.github+json",
        "User-Agent": "regal-bugreport", "Content-Type": "application/json", ...(init.headers || {}),
      },
    });

    if (data.screenshot && String(data.screenshot).length < MAX_IMAGE * 1.4) {
      const name = `screenshots/${Date.now()}-${crypto.randomUUID().slice(0, 8)}.jpg`;
      const put = await gh(`/contents/${name}`, { method: "PUT", body: JSON.stringify({ message: "Screenshot", content: data.screenshot }) });
      if (put.ok) body += `\n\n![Fenster](https://github.com/${repo}/blob/main/${name}?raw=true)`;
    }
    if (owner) body += `\n\ncc @${owner}`;

    const res = await gh("/issues", { method: "POST", body: JSON.stringify({ title, body, labels: ["bugreport"] }) });
    if (!res.ok) {
      const detail = (await res.text()).slice(0, 300);
      return new Response(`GitHub ${res.status}: ${detail}`, { status: 502 });
    }
    const issue = await res.json();

    if (env.NTFY_TOPIC) {
      await fetch(`https://ntfy.sh/${env.NTFY_TOPIC}`, {
        method: "POST", body: title, headers: { Title: "Regal: neuer Fehlerbericht", Click: issue.html_url, Tags: "bug" },
      }).catch(() => {});
    }
    return new Response(JSON.stringify({ number: issue.number }), { headers: { "Content-Type": "application/json" } });
  },
};

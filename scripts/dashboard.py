#!/usr/bin/env python3
"""Relay live dashboard: who is working, on what, changing which files.

Private by design: nothing is hosted. Each person runs this on their own computer.
While it runs, it publishes a small status note (task, branch, changed file NAMES and
line counts, never file contents) to refs/relay/live/<login> in the project's own
GitHub repo, so only people who can access the repo can read it.
"""
import argparse, json, os, re, signal, subprocess, sys, threading, time, webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PREFIX = "refs/relay/live/"
BEAT = 20          # seconds between my status updates
ONLINE = 75        # a note older than this means offline
EDITING = 300      # a file touched within this means "editing"
state = {"people": [], "tasks": [], "prs": [], "error": "", "updated": 0}


def run(*cmd, stdin=None):
    p = subprocess.run(cmd, input=stdin, capture_output=True, text=True, timeout=60)
    if p.returncode:
        raise RuntimeError(f"{' '.join(cmd[:3])}: {p.stderr.strip()[:200]}")
    return p.stdout


def git(*a, **k):
    return run("git", "-c", "core.quotePath=false", *a, **k)


def my_status(login, base):
    branch = git("branch", "--show-current").strip()
    try:
        since = git("merge-base", "HEAD", f"origin/{base}").strip()
    except RuntimeError:
        since = "HEAD"
    files = {}
    for line in git("diff", "--numstat", "--no-renames", since).splitlines():
        add, rem, path = line.split("\t", 2)
        files[path] = [int(add) if add.isdigit() else 0, int(rem) if rem.isdigit() else 0]
    for path in git("ls-files", "--others", "--exclude-standard").splitlines():
        files.setdefault(path, [0, 0])
    touched = max((os.path.getmtime(p) for p in files if os.path.exists(p)), default=0)
    task = re.match(r"relay/(\d+)-", branch)
    return {"login": login, "branch": branch, "task": int(task.group(1)) if task else None,
            "files": [[p, a, r] for p, (a, r) in sorted(files.items())][:100],
            "touched": int(touched), "seen": int(time.time())}


def publish(note):
    tree = git("mktree", stdin="").strip()
    commit = git("-c", "user.name=relay", "-c", "user.email=relay@localhost",
                 "commit-tree", tree, "-m", json.dumps(note)).strip()
    git("push", "--quiet", "--force", "--no-verify", "origin", f"{commit}:{PREFIX}{note['login']}")


def read_people():
    git("fetch", "--quiet", "--prune", "origin", f"+{PREFIX}*:{PREFIX}*")
    people, now = [], time.time()
    for ref in git("for-each-ref", "--format=%(refname)", PREFIX).splitlines():
        try:  # notes come from other people: take only the expected fields and types
            n = json.loads(git("log", "-1", "--format=%B", ref))
            seen, touched = int(n["seen"]), int(n["touched"])
            p = {"login": ref[len(PREFIX):], "branch": str(n["branch"]),
                 "task": int(n["task"]) if n["task"] else None, "seen": seen, "touched": touched,
                 "files": [[str(f), int(a), int(r)] for f, a, r in n["files"][:100]]}
        except (ValueError, KeyError, TypeError, RuntimeError):
            continue
        p["state"] = "offline" if now - seen > ONLINE else "editing" if now - touched < EDITING else "online"
        people.append(p)
    return sorted(people, key=lambda p: (p["state"] == "offline", p["login"]))


def gh_json(*a):
    return json.loads(run("gh", *a) or "[]")


def loop(login, base):
    n = 0
    while True:
        errors = []
        def attempt(fn):
            try:
                fn()
            except Exception as e:  # keep the dashboard alive when the network drops
                errors.append(str(e))
        attempt(lambda: publish(my_status(login, base)))
        attempt(lambda: state.update(people=read_people()))
        if n % 2 == 0 or state["error"]:
            attempt(lambda: state.update(tasks=gh_json(
                "issue", "list", "--label", "relay", "--state", "all", "--limit", "100",
                "--json", "number,title,state,assignees,labels,url")))
            attempt(lambda: state.update(prs=gh_json(
                "pr", "list", "--json", "number,title,author,reviewDecision,url")))
        state.update(error="; ".join(errors), updated=int(time.time()))
        n += 1
        time.sleep(BEAT)


PAGE = r"""<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Relay</title><style>
:root{color-scheme:light dark;--line:#8884;--dim:#888}
body{font:14px/1.5 system-ui,sans-serif;max-width:900px;margin:auto;padding:20px}
h1{font-size:20px;margin:0}h2{font-size:15px;margin:24px 0 8px}.dim{color:var(--dim)}
.card{border:1px solid var(--line);border-radius:8px;padding:10px 14px;margin:8px 0;overflow-wrap:anywhere}
.editing{color:#1a9c4b}.online{color:#c98a00}.offline{color:var(--dim)}
.warn{border-color:#d9480f;color:#d9480f}a{color:inherit}summary{cursor:pointer}
</style><h1>Relay: <span id="repo"></span></h1><div class="dim" id="when">Loading…</div><div id="out"></div>
<script>
const el=(tag,text,cls)=>{const e=document.createElement(tag);if(text!=null)e.textContent=text;if(cls)e.className=cls;return e};
const ago=t=>{if(!t)return"never";const s=Math.max(0,Date.now()/1000-t);return s<60?"just now":s<3600?Math.floor(s/60)+" min ago":s<86400?Math.floor(s/3600)+" h ago":Math.floor(s/86400)+" d ago"};
const link=(url,text)=>{const a=el("a",text);if(/^https:\/\//.test(url)){a.href=url;a.target="_blank";a.rel="noreferrer"}return a};
const open=new Set();
async function draw(){
  let d;try{d=await(await fetch("data")).json()}catch{document.getElementById("when").textContent="Dashboard stopped.";return}
  document.getElementById("repo").textContent=d.repo;
  document.getElementById("when").textContent=d.updated?"Updated "+ago(d.updated):"Loading…";
  const out=document.createDocumentFragment(),title=Object.fromEntries(d.tasks.map(t=>[t.number,t.title]));
  const card=(cls)=>{const c=el("div",null,"card "+(cls||""));out.append(c);return c};
  const head=t=>out.append(el("h2",t));
  if(d.error)card("warn").textContent="Problem: "+d.error;
  const who={};d.people.filter(p=>p.state!="offline").forEach(p=>p.files.forEach(f=>(who[f[0]]??=[]).push(p.login)));
  Object.entries(who).filter(([,w])=>w.length>1).forEach(([f,w])=>card("warn").textContent="Overlap: "+w.join(" and ")+" are both changing "+f);
  head("People");
  if(!d.people.length)card("dim").textContent="Nobody has checked in yet.";
  d.people.forEach(p=>{const c=card();
    c.append(el("strong",p.login+" "),el("span","● "+p.state,p.state));
    c.append(el("div",(p.task?"Task #"+p.task+" "+(title[p.task]||""):"No task")+" · "+p.branch));
    c.append(el("div","Last seen "+ago(p.seen)+" · last file change "+(p.files.length?ago(p.touched):"none"),"dim"));
    if(p.files.length){const x=el("details");x.open=open.has(p.login);
      x.ontoggle=()=>x.open?open.add(p.login):open.delete(p.login);
      x.append(el("summary",p.files.length+" changed file(s)"));
      p.files.forEach(([f,a,r])=>x.append(el("div",f+"  +"+a+" −"+r)));c.append(x)}});
  const labels=t=>t.labels.map(l=>l.name);
  const groups=[["Needs someone to continue",t=>t.state=="OPEN"&&labels(t).includes("handoff")],
    ["In progress",t=>t.state=="OPEN"&&!labels(t).includes("handoff")&&t.assignees.length],
    ["To do",t=>t.state=="OPEN"&&!labels(t).includes("handoff")&&!t.assignees.length],
    ["Done",t=>t.state=="CLOSED"]];
  groups.forEach(([name,match])=>{const list=d.tasks.filter(match);head(name+" ("+list.length+")");
    list.slice(0,15).forEach(t=>{const c=card();c.append(link(t.url,"#"+t.number+" "+t.title));
      const a=t.assignees.map(x=>x.login).join(", ");if(a)c.append(el("span"," · "+a,"dim"))})});
  head("Waiting for review ("+d.prs.length+")");
  d.prs.forEach(p=>{const c=card();c.append(link(p.url,"PR #"+p.number+" "+p.title));
    c.append(el("span"," · "+p.author.login+" · "+(p.reviewDecision||"not reviewed"),"dim"))});
  document.getElementById("out").replaceChildren(out);
}
draw();setInterval(draw,5000);
</script>"""


def handler(port, repo):
    class H(BaseHTTPRequestHandler):
        def do_GET(self):
            # reject other host names, so a web page can't reach this via DNS tricks
            if self.headers.get("Host") not in (f"127.0.0.1:{port}", f"localhost:{port}"):
                return self.send_error(403)
            if self.path == "/":
                body, kind = PAGE.encode(), "text/html; charset=utf-8"
            elif self.path == "/data":
                body, kind = json.dumps({**state, "repo": repo}).encode(), "application/json"
            else:
                return self.send_error(404)
            self.send_response(200)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass
    return H


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=4747)
    ap.add_argument("--no-open", action="store_true")
    args = ap.parse_args()
    os.chdir(git("rev-parse", "--show-toplevel").strip())
    login = run("gh", "api", "user", "-q", ".login").strip()
    info = gh_json("repo", "view", "--json", "nameWithOwner,defaultBranchRef")
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler(args.port, info["nameWithOwner"]))
    threading.Thread(target=loop, args=(login, info["defaultBranchRef"]["name"]), daemon=True).start()
    url = f"http://127.0.0.1:{args.port}/"
    print(f"Relay dashboard: {url}\nYou show as online while this runs. Ctrl+C to stop.", flush=True)
    if not args.no_open:
        webbrowser.open(url)
    signal.signal(signal.SIGTERM, lambda *a: sys.exit(0))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

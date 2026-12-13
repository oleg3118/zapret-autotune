#!/usr/bin/env python3
"""canary.py - DPI-bypass health prober for zapret (used by the autotune autopilot).

Tests the REAL direct path (not via Tor/WARP proxy env), forces IPv4, and resolves
DNS via DoH with a persistent on-disk cache + builtin fallback IPs (many RU ISPs
poison/block plain 1.1.1.1 and some DoH endpoints, so a naive check gives false
"blocked"). YouTube is judged by majority of 3 tries on www.youtube.com.

Exit 0 = healthy, 1 = unhealthy. Prints human text or JSON (--json).
"""
import argparse, json, os, subprocess, sys, time

SELF = os.path.dirname(os.path.abspath(__file__))
CACHE_FILE = os.path.join(SELF, "dns_cache.json")
DOH = ["https://cloudflare-dns.com/dns-query",
       "https://dns.google/dns-query",
       "https://dns.quad9.net/dns-query"]
PROXY_VARS = ["ALL_PROXY","all_proxy","HTTPS_PROXY","https_proxy",
              "HTTP_PROXY","http_proxy","NO_PROXY","no_proxy"]

GROUPS = {
    "youtube": ["www.youtube.com","youtube.com","i.ytimg.com","yt3.ggpht.com",
                 "manifest.googlevideo.com"],
    "discord": ["discord.com","discord.gg","cdn.discordapp.com"],
    "telegram": ["web.telegram.org","core.telegram.org","telegram.org"],
    "general": ["www.google.com","cloudflare.com","example.com"],
    "social": ["www.instagram.com","x.com","www.facebook.com"],
}
GATE = "www.youtube.com"   # single hard signal that decides "YouTube works"

# Fallback IPs (stable Google/Cloudflare) used when DoH is blocked AND no cache entry.
# Update if you migrate region/ISP. Cache (dns_cache.json) takes priority over these.
BUILTIN = {
    "www.youtube.com": "142.251.152.4", "youtube.com": "64.233.164.190",
    "i.ytimg.com": "142.251.147.6", "yt3.ggpht.com": "142.251.151.13",
    "manifest.googlevideo.com": "172.217.19.238", "discord.com": "162.159.135.232",
    "discord.gg": "162.159.133.234", "cdn.discordapp.com": "162.159.130.233",
    "web.telegram.org": "149.154.167.99", "core.telegram.org": "149.154.167.99",
    "telegram.org": "149.154.167.99", "www.google.com": "142.251.156.119",
    "cloudflare.com": "104.16.132.229", "example.com": "104.20.23.154",
    "www.instagram.com": "157.240.205.174", "x.com": "104.244.42.129",
    "www.facebook.com": "157.240.205.35",
}

def clean_env():
    e = dict(os.environ)
    for k in PROXY_VARS: e.pop(k, None)
    return e
_ENV = clean_env()

try:
    _persist = json.load(open(CACHE_FILE))
except Exception:
    _persist = {}
_doh_down = False

def bad_ip(ip):
    try: o = [int(x) for x in ip.split(".")]
    except Exception: return True
    if len(o) != 4: return True
    if o[0] in (0,10,127,80): return True
    if o[0]==192 and o[1]==168: return True
    if o[0]==172 and 16<=o[1]<=31: return True
    return False

def doh_resolve(name, timeout=3, force=False):
    global _doh_down
    if not force and name in _persist and _persist[name]:   # cache-first (instant)
        return _persist[name]
    if _doh_down and not force:
        return BUILTIN.get(name, "")
    for base in DOH:
        try:
            p = subprocess.run(["curl","-s","--noproxy","*","--max-time",str(timeout),
                 "-H","accept: application/dns-json", f"{base}?name={name}&type=A"],
                capture_output=True, text=True, timeout=timeout+2, env=_ENV)
            d = json.loads(p.stdout or "{}")
            a = [x["data"] for x in d.get("Answer",[]) if x.get("type")==1 and not bad_ip(x["data"])]
            if a:
                _persist[name] = a[0]
                try: json.dump(_persist, open(CACHE_FILE,"w"))
                except Exception: pass
                return a[0]
        except Exception: pass
    if not force:
        _doh_down = True
    return BUILTIN.get(name, "") if not force else ""

def _once(domain, ip, timeout):
    fmt = "%{http_code} %{time_total} %{time_connect} %{remote_ip}"
    try:
        p = subprocess.run(["curl","-sS","-4","-o","/dev/null","--noproxy","*",
             "--resolve", f"{domain}:443:{ip}", "--connect-timeout","5","--max-time",str(timeout),
             "-w", fmt, f"https://{domain}/"], capture_output=True, text=True,
             timeout=timeout+6, env=_ENV)
        s = (p.stdout.strip().split()+["0"]*4)[:4]
        code=int(float(s[0])); return {"code":code,"ok":code>=200,
               "ms":int(float(s[1])*1000),"ip":s[3]}
    except Exception:
        return {"code":0,"ok":False,"ms":int(timeout*1000),"ip":ip}

def probe(domain, timeout, majority=False):
    ip = doh_resolve(domain)
    if not ip:
        return {"domain":domain,"code":-1,"ok":False,"dns_fail":True,"ms":0,"ip":""}
    tries = 3 if majority else 1
    need = 2 if majority else 1
    def run(ipp):
        res = [_once(domain, ipp, timeout) for _ in range(tries)]
        return res, sum(1 for r in res if r["ok"]) >= need
    res, ok = run(ip)
    # stale cached IP? re-resolve once via live DoH and retry (Google video IPs flap)
    if not ok and not _doh_down:
        ip2 = doh_resolve(domain, force=True)
        if ip2 and ip2 != ip:
            res2, ok2 = run(ip2)
            if ok2 or (not ok):
                res, ok = res2, ok2
    best = next((r for r in res if r["ok"]), res[0])
    out = dict(best); out["domain"]=domain; out["ok"]=ok
    return out

def score(results):
    judged = [r for r in results if not r.get("dns_fail")]
    tot = len(judged); ok = sum(1 for r in judged if r["ok"])
    lat = [r["ms"] for r in judged if r["ok"]]
    avg = sum(lat)//len(lat) if lat else 0
    gate = next((r for r in judged if r["domain"]==GATE), None)
    yt_ok = 1 if (gate and gate["ok"]) else 0
    need = max(1, (tot*3+4)//5)   # ceil(0.6)
    healthy = yt_ok==1 and ok>=need and avg<5000 and tot>0
    return {"total":tot,"ok":ok,"need":need,"avg_ms":avg,"yt_ok":yt_ok,
            "healthy":healthy}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--group", action="append", choices=list(GROUPS)+["all"])
    ap.add_argument("--domain", action="append")
    ap.add_argument("--timeout", type=int, default=8)
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    groups = a.group or ["youtube","discord","general"]
    if "all" in groups: groups = list(GROUPS)
    doms = []
    for g in groups: doms += GROUPS[g]
    if a.domain: doms += a.domain
    seen=set(); doms=[d for d in doms if not (d in seen or seen.add(d))]
    results = [probe(d, a.timeout, majority=(d==GATE)) for d in doms]
    sc = score(results)
    if a.json:
        print(json.dumps({"ts":int(time.time()),"groups":groups,"score":sc,"results":results}, ensure_ascii=False))
    else:
        for r in results:
            tag = "DNS " if r.get("dns_fail") else ("OK  " if r["ok"] else "FAIL")
            print(f"  {tag} {r['domain']:<40} code={r.get('code'):<4} {r.get('ms','?')}ms {r.get('ip','')}")
        print(f"  => {sc['ok']}/{sc['total']} ok (need {sc['need']}), YT(gate)={sc['yt_ok']}, avg {sc['avg_ms']}ms, healthy={sc['healthy']}")
    return 0 if sc["healthy"] else 1

if __name__ == "__main__":
    sys.exit(main())

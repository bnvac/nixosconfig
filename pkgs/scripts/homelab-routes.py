"""Send chosen services' own internet traffic through the VPN namespace, by the user they run as.

Root oneshot, safe to run again any time. Everything a service starts runs as the same user, so it
follows. How you reach the service doesn't change: rules come after Tailscale's, and addresses this
machine has a specific route for (itself, the home network) still go there directly. If the VPN link
is gone, the table holds only a blackhole, so a switched service is cut off rather than sent from home.
"""
import json, os, pwd, subprocess, sys

ROUTABLE = json.loads(os.environ["ROUTABLE_USERS"])   # service -> user; the only ones that may be switched
ROUTES_FILE = os.environ["ROUTES_FILE"]                # written by the chat runner: service -> vpn|home
VIA, DEV = os.environ.get("VPN_VIA", "10.200.200.2"), os.environ.get("VPN_DEV", "vpn-host")
FAMILIES = ("-4", "-6") if os.path.exists("/proc/net/if_inet6") else ("-4",)
TABLE, PREF_MAIN, PREF_VPN = "4200", "5390", "5391"    # Tailscale's own rules end at 5270


def ip(*args, check=True):
    p = subprocess.run(["ip", *args], capture_output=True, text=True)
    if check and p.returncode:
        sys.exit(f"ip {' '.join(args)}: {p.stderr.strip()}")
    return p.returncode == 0


def main():
    try:
        with open(ROUTES_FILE) as f:
            chosen = json.load(f)
        if not isinstance(chosen, dict):
            chosen = {}
    except FileNotFoundError:
        chosen = {}
    uids = []
    for service, user in ROUTABLE.items():
        if chosen.get(service) == "vpn":
            uids.append((service, pwd.getpwnam(user).pw_uid))

    # The table first: nobody is pointed at it before it can only reach the VPN or nowhere.
    ip("-4", "route", "replace", "blackhole", "default", "metric", "1000", "table", TABLE)
    if "-6" in FAMILIES:   # the VPN link is IPv4 only, so switched services get no IPv6 at all
        ip("-6", "route", "replace", "unreachable", "default", "metric", "1000", "table", TABLE)
    ip("-4", "route", "replace", "default", "via", VIA, "dev", DEV, "metric", "10", "table", TABLE, check=False)

    # Add the new rules before removing old ones, so a service that stays on the VPN never has a gap.
    keep = set()
    for family in FAMILIES:
        for _, uid in uids:
            span = f"{uid}-{uid}"
            for pref, rest in ((PREF_MAIN, ("lookup", "main", "suppress_prefixlength", "0")), (PREF_VPN, ("lookup", TABLE))):
                keep.add((family, pref, uid))
                if not any(r == (pref, uid) for r in rules(family)):
                    ip(family, "rule", "add", "pref", pref, "uidrange", span, *rest)
        for pref, uid in rules(family):
            if (family, pref, uid) not in keep:
                ip(family, "rule", "del", "pref", pref, "uidrange", f"{uid}-{uid}")
    print("through the VPN:", ", ".join(s for s, _ in uids) or "nothing switched")


def rules(family):
    out = subprocess.run(["ip", "-j", family, "rule", "show"], capture_output=True, text=True, check=True).stdout
    return [(str(r["priority"]), int(r["uid_start"])) for r in json.loads(out or "[]")
            if str(r.get("priority")) in (PREF_MAIN, PREF_VPN) and "uid_start" in r]


if __name__ == "__main__":
    main()

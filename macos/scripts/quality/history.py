#!/usr/bin/env python3
"""Hotspots, change coupling and bug-introducing commits, from git alone.

    scripts/quality/history.py [--since 2026-06-01] [--complexity lizard.csv] [--json out.json]

--complexity takes `lizard -l swift --csv Wortel` and adds each file's total
and worst cyclomatic complexity; the ranking is then revisions × total
complexity (the hotspot method), else revisions × lines.

Run from macos/. Prints the tables quality.md is built from.

Fix commits are found by words in the message (FIX_WORDS). Their changed
Swift lines are blamed in the commit before (SZZ): the commit that last
wrote a line a fix had to change is counted as one that introduced a bug.
Blank and comment-only lines are left out, and so are fixes that only add
lines, which SZZ cannot trace. A bug "reached people" when a release commit
(one that changed releases/BUILD) holds the commit that introduced it and
not the fix.
"""
import argparse, collections, json, os, re, subprocess, sys

FIX_WORDS = re.compile(
    r"\b(fix(es|ed)?|bug|crash(es|ed)?|hang(s)?|hung|leak(s|ed)?|regress\w*|broke(n)?|"
    r"no longer|deadlock|race|wrong|stale|lost|garbled|blank)\b", re.I)
SRC = re.compile(r"^macos/(Wortel|WortelKeeper|WortelCLI)/.*\.swift$")
BULK = 40  # commits touching more files than this are moves, not changes

def git(*a):
    return subprocess.run(["git", *a], capture_output=True, text=True, check=True).stdout

def commits(since):
    out = git("log", "--no-merges", f"--since={since}", "--format=%x01%H%x02%P%x02%aI%x02%s%x02%b", "--numstat", "--no-renames", "--", "macos/")
    res = []
    for chunk in out.split("\x01")[1:]:
        parts = chunk.split("\x02")
        sha, parents, date, subject = parts[0], parts[1].split(), parts[2], parts[3]
        rest = parts[4]
        # numstat lines are at the end of the body block
        files, body = {}, []
        for line in rest.splitlines():
            m = re.match(r"^(\d+|-)\t(\d+|-)\t(.+)$", line)
            if m:
                a = 0 if m[1] == "-" else int(m[1]); d = 0 if m[2] == "-" else int(m[2])
                files[m[3]] = a + d
            else:
                body.append(line)
        res.append(dict(sha=sha, parents=parents, date=date, subject=subject, body="\n".join(body), files=files))
    return res

def is_comment_or_blank(s):
    t = s.strip()
    return not t or t.startswith("//") or t.startswith("*") or t.startswith("/*")

def changed_old_lines(parent, sha, path):
    diff = git("diff", "-U0", "-w", "--no-renames", parent, sha, "--", path)
    ranges, cur, old = [], None, []
    for line in diff.splitlines():
        m = re.match(r"^@@ -(\d+)(?:,(\d+))? \+", line)
        if m:
            cur = int(m[1]); n = 1 if m[2] is None else int(m[2])
            continue
        if cur is not None and line.startswith("-") and not line.startswith("---"):
            if not is_comment_or_blank(line[1:]):
                old.append(cur)
            cur += 1
    return old

def blame(parent, path, lines):
    if not lines: return collections.Counter()
    args = ["blame", "-w", "--porcelain"]
    lines = sorted(set(lines)); start = prev = lines[0]
    for l in lines[1:] + [None]:
        if l is not None and l == prev + 1:
            prev = l; continue
        args += ["-L", f"{start},{prev}"]
        if l is not None: start = prev = l
    try:
        out = git(*args, parent, "--", path)
    except subprocess.CalledProcessError:
        return collections.Counter()
    shas = collections.Counter()
    for line in out.splitlines():
        m = re.match(r"^([0-9a-f]{40}) \d+ \d+", line)
        if m: shas[m[1]] += 1
    return shas

def exists(rev, path):
    return subprocess.run(["git", "cat-file", "-e", f"{rev}:{path}"], capture_output=True).returncode == 0

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", default="2026-06-01")
    ap.add_argument("--json")
    ap.add_argument("--top", type=int, default=15)
    ap.add_argument("--complexity")
    a = ap.parse_args()
    # Before moving to the repository root, so relative paths mean where
    # they were typed.
    a.complexity = a.complexity and os.path.abspath(a.complexity)
    a.json = a.json and os.path.abspath(a.json)
    os.chdir(subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip())

    cs = commits(a.since)
    by_sha = {c["sha"]: c for c in cs}
    releases = git("log", "--format=%H", "--", "macos/releases/BUILD").split()
    held = [set(git("rev-list", r).split()) for r in releases]  # what each release contained
    revs, churn = collections.Counter(), collections.Counter()
    pairs = collections.Counter()
    for c in cs:
        src = [f for f in c["files"] if SRC.match(f)]
        for f in src:
            revs[f] += 1; churn[f] += c["files"][f]
        if len(c["files"]) <= BULK:
            src = sorted(set(src))
            for i in range(len(src)):
                for j in range(i + 1, len(src)):
                    pairs[(src[i], src[j])] += 1

    fixes = [c for c in cs if FIX_WORDS.search(c["subject"] + "\n" + c["body"]) and any(SRC.match(f) for f in c["files"])]
    inducing = collections.defaultdict(set)   # file -> set of inducing shas
    escaped = collections.defaultdict(set)    # file -> set of (inducing, fix) that reached a release
    fix_files = collections.Counter()
    traced = untraced = 0
    links = []
    for f in fixes:
        if len(f["parents"]) != 1: continue
        parent = f["parents"][0]
        any_line = False
        for path in f["files"]:
            # A file the fix deleted is not a file it fixed: every line of it
            # would be blamed.
            if not SRC.match(path) or not exists(parent, path) or not exists(f["sha"], path):
                continue
            fix_files[path] += 1
            lines = changed_old_lines(parent, f["sha"], path)
            for ind, n in blame(parent, path, lines).items():
                any_line = True
                inducing[path].add(ind)
                reached = any(ind in h and f["sha"] not in h for h in held)
                if reached: escaped[path].add(ind)
                links.append(dict(fix=f["sha"][:8], introduced=ind[:8], file=path, lines=n, reached_release=reached))
        traced += any_line; untraced += not any_line

    loc = {}
    for f in revs:
        if os.path.exists(f):
            with open(f, errors="replace") as fh: loc[f] = sum(1 for _ in fh)
    live = [f for f in revs if f in loc and f.startswith("macos/Wortel/")]
    ccn, worst = collections.Counter(), collections.Counter()
    if a.complexity:
        import csv
        for r in csv.reader(open(a.complexity)):
            f = "macos/" + r[6]; ccn[f] += int(r[1]); worst[f] = max(worst[f], int(r[1]))
    weight = ccn if a.complexity else loc
    hot = sorted(live, key=lambda f: revs[f] * weight.get(f, 0), reverse=True)

    print(f"commits since {a.since} touching macos/: {len(cs)}; fix commits touching Swift: {len(fixes)} "
          f"(traced {traced}, only added lines {untraced}); releases: {len(releases)}\n")
    print("rank | file | revisions | lines changed | LOC | complexity (total/worst) | fixes touching | bug-introducing commits blamed | reached a release | introduced/revisions")
    for i, f in enumerate(hot[:a.top], 1):
        ind = len(inducing[f]); print(f"{i} | {f.removeprefix('macos/')} | {revs[f]} | {churn[f]} | {loc[f]} | {ccn[f]}/{worst[f]} | {fix_files[f]} | {ind} | {len(escaped[f])} | {ind/revs[f]:.2f}")
    print("\ncoupling (both files >= 10 revisions, shared >= 8):")
    print("file A | file B | shared commits | degree")
    rows = []
    for (x, y), n in pairs.items():
        if revs[x] >= 10 and revs[y] >= 10 and n >= 8 and x in loc and y in loc:
            rows.append((n / ((revs[x] + revs[y]) / 2), n, x, y))
    for deg, n, x, y in sorted(rows, reverse=True)[:20]:
        print(f"{x.removeprefix('macos/')} | {y.removeprefix('macos/')} | {n} | {deg:.0%}")
    tot_ind = set().union(*inducing.values()) if inducing else set()
    tot_esc = set().union(*escaped.values()) if escaped else set()
    print(f"\ndistinct bug-introducing commits: {len(tot_ind)} of {sum(1 for c in cs if any(SRC.match(f) for f in c['files']))} Swift-touching commits; reached a release: {len(tot_esc)}")
    if a.json:
        json.dump(dict(revs=revs, churn=churn, loc=loc, inducing={k: sorted(v) for k, v in inducing.items()},
                       escaped={k: sorted(v) for k, v in escaped.items()}, fix_files=fix_files, links=links,
                       fixes=[dict(sha=f["sha"][:8], subject=f["subject"]) for f in fixes]), open(a.json, "w"), indent=1)

if __name__ == "__main__":
    main()

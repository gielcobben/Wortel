#!/usr/bin/env python3
"""Check the orchestra in a running copy of the app: `wortel spawn`, relays,
quiet players, and the refusals.

`OrchestraTests` pins the rules (who may play, the start line, the relay's
words, when one may be typed). This does the half they cannot: whether a
player's finished turn really ends up typed into its conductor, once, at the
right moment, with no banner of its own. An experiment
(`docs/orchestra-plan.md`).

    ./scripts/verify-orchestra.py              # everything, about two minutes
    ./scripts/verify-orchestra.py --keep       # leave the copy open afterwards
    ./scripts/verify-orchestra.py path/to/Wortel.app

It runs a throwaway copy beside yours, as `verify-agent-status.py` does (the
`test-copy` skill has why each part): its own bundle id, data folder, keeper
and socket, telemetry off. The conductor is a stand-in `claude` that reports
its state and writes down every message typed into it; each player is the
same stand-in, started by `spawn` from the conductor's own command line, so
no real agent is ever started. The player's task names a steps file, which
says what that player reports and when.

Worktrees are made in `~/.wortel/worktrees/orch-verify-<pid>`, a scratch
repository's, and the briefs in the copy's own cache folder; both are removed
at the end.

Not checked here, because only a person's own keys can do it: relays held
behind a half-typed message, the brake (it is reset by the person's keys),
and the sheet when a conductor's row is closed. Nor a conductor put to sleep
and woken by a relay (`verify-agent-status.py --real` covers sleep itself).
"""
import json, os, re, shutil, signal, subprocess, sys, tempfile, time

MACOS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
KEEP = "--keep" in sys.argv
APP = next((a for a in ARGS if a.endswith(".app")), None)

HOME = os.path.expanduser("~")
BASE = f"{HOME}/.wvo-{os.getpid()}"              # short: the sockets live under it
COPY, DATA = BASE + "/WortelTest.app", BASE + "/data"
WORK = tempfile.mkdtemp(prefix="wortel-orch.", dir="/tmp")
REPO_NAME = f"orch-verify-{os.getpid()}"
REPO = f"{WORK}/{REPO_NAME}"
WORKTREES = f"{HOME}/.wortel/worktrees/{REPO_NAME}"
LOG = WORK + "/status.log"
W = COPY + "/Contents/Resources/bin/wortel"
ENV = dict(os.environ, WORTEL_DATA_DIR=DATA)
ENV.pop("WORTEL_SESSION_ID", None)
OPEN = ["open", "-g", "-n", "--env", "WORTEL_DATA_DIR=" + DATA, "--env", "DO_NOT_TRACK=1"]

AGENT = r'''"""A stand-in agent. Started with a steps file, it is a conductor; started
with a brief (as `wortel spawn` starts a player), it finds `steps:<path>` in
the brief, keeps the brief beside that file, and follows those steps."""
import base64, os, re, select, sys, termios, time, tty

name = sys.argv[1]
if len(sys.argv) > 2 and os.path.isfile(sys.argv[2]):
    path = sys.argv[2]
else:
    # A player: the brief is the last word, its flags the ones before it.
    brief = sys.argv[-1]
    found = re.search(r"steps:(\S+)", brief)
    if not found: raise SystemExit("no steps in the brief")
    path = found.group(1)
    open(path + ".brief", "w").write(brief)
    open(path + ".argv", "w").write(" ".join(sys.argv[2:-1]))
steps = [line.rstrip("\n") for line in open(path) if line.strip() and not line.startswith("#")]
out = sys.stdout
app = {"claude": "claude-code"}.get(name, name)

def emit(text):
    out.write(text); out.flush()

def report(body):
    emit("\x1b]7501;" + body + "\x1b\\")

def serve(log, seconds, busy):
    """Read what is typed for `seconds`: every message ended by a Return is
    written down, then answered with a turn of `busy` seconds."""
    fd = sys.stdin.fileno(); old = termios.tcgetattr(fd)
    tty.setraw(fd)
    try:
        got, end = b"", time.time() + seconds
        while time.time() < end:
            if not select.select([fd], [], [], 0.1)[0]: continue
            got += os.read(fd, 65536)
            pasting = got.count(b"\x1b[200~") > got.count(b"\x1b[201~")
            if not pasting and (got.endswith(b"\r") or got.endswith(b"\n")):
                text = got.replace(b"\x1b[200~", b"").replace(b"\x1b[201~", b"").decode(errors="replace").strip()
                got = b""
                with open(log, "a") as f:
                    f.write(f"=== {time.time():.2f}\n{text}\n")
                report(f"state=working:app={app}")
                time.sleep(busy)
                report(f"state=done:app={app}")
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)

try:
    for step in steps:
        verb, _, rest = step.partition(":")
        if verb == "tui":
            emit("\x1b[?2004h")
        elif verb in ("s", "hold"):
            time.sleep(float(rest))
        elif verb == "r":
            state, _, extra = rest.partition(":")
            report(f"state={state}:app={app}" + (":" + extra if extra else ""))
        elif verb == "commit":                    # commit:<subject>: a file of its own, committed
            import subprocess
            name_ = re.sub(r"[^a-z0-9]+", "-", rest.lower()) + ".txt"
            open(name_, "w").write(rest + "\n")
            subprocess.run(["git", "add", name_], capture_output=True)
            subprocess.run(["git", "-c", "user.name=verify", "-c", "user.email=verify@localhost", "commit", "-q",
                            "-m", rest], capture_output=True)
        elif verb == "loose":                     # loose:<file>: a file left uncommitted
            open(rest, "w").write("not committed\n")
        elif verb == "mark":                      # mark:<file>: the time, now
            open(rest, "w").write(f"{time.time():.2f}")
        elif verb == "serve":                     # serve:<log>:<seconds>:<busy seconds>
            log, seconds, busy = rest.split(":")
            serve(log, float(seconds), float(busy))
        else:
            raise SystemExit(f"unknown step: {step}")
finally:
    emit("\x1b[?2004l")
'''


def run(*args, session=None, stdin=None):
    env = dict(ENV, **({"WORTEL_SESSION_ID": session} if session else {}))
    return subprocess.run([W, *args], env=env, capture_output=True, text=True, input=stdin)

def wortel(*args, session=None):
    return run(*args, session=session).stdout.strip()

def app_pid():
    out = subprocess.run(["pgrep", "-f", COPY + "/Contents/MacOS/Wortel"], capture_output=True, text=True).stdout.split()
    return int(out[0]) if out else None

def listed():
    try: return {s["id"]: s for s in json.loads(wortel("list", "--json"))}
    except ValueError: return {}

def set_up():
    global APP
    if not APP:
        settings = subprocess.run(["xcodebuild", "-project", MACOS + "/Wortel.xcodeproj", "-scheme", "Wortel",
                                   "-configuration", "Debug", "-showBuildSettings"], capture_output=True, text=True).stdout
        found = re.search(r" BUILT_PRODUCTS_DIR = (.*)", settings)
        APP = found.group(1).strip() + "/Wortel.app" if found else ""
    if not os.path.isdir(APP): sys.exit(f"no app at {APP!r}: build it, or pass its path")
    for d in (DATA, REPO, WORK + "/bin", WORK + "/steps", WORK + "/out"): os.makedirs(d, exist_ok=True)
    open(WORK + "/agent.py", "w").write(AGENT)
    path = f"{WORK}/bin/claude"
    open(path, "w").write(f'#!/bin/sh\nexec python3 -I {WORK}/agent.py "$(basename "$0")" "$@"\n')
    os.chmod(path, 0o755)
    git = lambda *a: subprocess.run(["git", "-C", REPO, *a], capture_output=True, check=True)
    git("init", "-q", "-b", "main")
    open(REPO + "/README.md", "w").write("scratch\n")
    git("add", "README.md")
    git("-c", "user.name=verify", "-c", "user.email=verify@localhost", "commit", "-q", "-m", "start")
    subprocess.run(["cp", "-Rc", APP, COPY], check=True)
    subprocess.run(["/usr/libexec/PlistBuddy", "-c", "Set :CFBundleIdentifier com.gielcobben.Wortel.verify-orchestra",
                    COPY + "/Contents/Info.plist"], check=True)
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", COPY], capture_output=True, check=True)
    stream = subprocess.Popen(["/usr/bin/log", "stream", "--level", "debug", "--style", "compact", "--predicate",
                               f'processImagePath CONTAINS "{os.path.basename(BASE)}/" AND category == "agent-status"'],
                              stdout=open(LOG, "w"), stderr=subprocess.DEVNULL)
    time.sleep(1)
    subprocess.run(OPEN + [COPY])
    for _ in range(40):
        time.sleep(0.5)
        if app_pid() and wortel("list", "--json").startswith("["): break
    else:
        sys.exit("the copy did not come up (is the screen locked?)")
    return stream

def put_away(stream):
    stream.terminate()
    if KEEP:
        print(f"\nleft open: {COPY}\n  its log: {LOG}\n  worktrees: {WORKTREES}")
        return
    pid = app_pid()
    if pid: os.kill(pid, signal.SIGTERM)
    time.sleep(1)
    table = [l.split() for l in subprocess.run(["ps", "-axo", "pid=,ppid="], capture_output=True, text=True).stdout.splitlines()]
    keepers = subprocess.run(["pgrep", "-f", COPY + "/Contents/Resources/bin/wortel-keeper"], capture_output=True, text=True).stdout.split()
    doomed = set(keepers)
    for _ in range(8):
        doomed |= {pid for pid, parent in table if parent in doomed}
    for pid in doomed:
        try: os.kill(int(pid), signal.SIGKILL)
        except OSError: pass
    shutil.rmtree(BASE, ignore_errors=True)
    shutil.rmtree(WORKTREES, ignore_errors=True)
    # The copy's own cache, where its players' briefs were written.
    shutil.rmtree(f"{HOME}/Library/Caches/com.gielcobben.Wortel.verify-orchestra", ignore_errors=True)
    shutil.rmtree(WORK, ignore_errors=True)

def log_lines(*needles):
    return [l.split("agent-status] ", 1)[1].strip() for l in open(LOG, errors="replace")
            if "agent-status] " in l and all(n in l for n in needles)]

def raised(sid):
    """(kind, banner, routed) for each attention raised for a session: the
    line naming the signal (with `routed=`) comes just before the one that
    says what was raised."""
    out, routed = [], False
    for text in log_lines(sid, "attention"):
        m = re.search(r"attention raised kind=(\w+) banner=(\w+)", text)
        if m:
            out.append((m.group(1), m.group(2) == "true", routed))
            continue
        signal = re.search(r"routed=(\w+)", text)
        if signal: routed = signal.group(1) == "true"
    return out

def wait_for(condition, seconds):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if condition(): return True
        time.sleep(0.5)
    return bool(condition())

def steps(name, lines):
    # No spaces: the path is a word in the player's brief.
    path = f"{WORK}/steps/{re.sub(r'[^a-z0-9]+', '-', name)}.steps"
    open(path, "w").write("\n".join(lines) + "\n")
    return path

def messages(log):
    """The messages a conductor was given, as (time, text)."""
    if not os.path.exists(log): return []
    parts = open(log).read().split("=== ")[1:]
    return [(float(p.split("\n", 1)[0]), p.split("\n", 1)[1].strip()) for p in parts]

def conductor(name, busy=1.0, opening=(), flags=()):
    """A conductor at rest: reports idle, then writes down what it is given."""
    log = f"{WORK}/out/{name}.messages"
    path = steps(name, ["tui", "r:idle", *opening, f"serve:{log}:600:{busy}"])
    sid = wortel("new", "--cwd", REPO, "--name", "/" + name, "--", f"{WORK}/bin/claude", path,
                 *flags).splitlines()[-1]
    ok = wait_for(lambda: listed().get(sid, {}).get("agent") == "claude", 15)
    time.sleep(1.5)
    return sid, log, ok

def spawn(conductor_id, name, lines, *flags):
    path = steps(name, lines)
    result = run("spawn", f"Do the {name} part. steps:{path}", "--name", name, *flags, session=conductor_id)
    return result, path

RESULTS = []
def check(name, expect, ok, detail=""):
    RESULTS.append(ok)
    print(f"{'PASS' if ok else 'FAIL'}  {name}  [{expect}]", flush=True)
    if not ok and detail: print("      " + str(detail).replace("\n", "\n      "), flush=True)


def main():
    stream = set_up()
    try:
        # --- refusals
        plain = wortel("new", "--cwd", REPO, "--name", "/plain shell").splitlines()[-1]
        time.sleep(1)
        refused = run("spawn", "anything", session=plain)
        check("a shell with no agent can't conduct", "exit 1, says no agent is running",
              refused.returncode == 1 and "no agent is running" in refused.stderr, refused.stderr)

        # --- one player: a worktree, a relay, no banner
        c1, log1, up = conductor("conductor one")
        check("the stand-in conductor is seen as claude", "list names its agent", up, listed().get(c1))
        result, path = spawn(c1, "flaky test", ["tui", "r:idle", "r:working", "commit:Fix the flaky test",
                                                "loose:notes.txt", "s:3", "r:done", "hold:120"], "--json")
        player = {}
        try: player = json.loads(result.stdout)
        except ValueError: pass
        p1 = player.get("id", "")
        check("spawn starts a player and prints it as json", "player, startedBy, its own worktree",
              result.returncode == 0 and player.get("player") is True and player.get("startedBy") == c1
              and bool(player.get("worktree")) and player.get("worktree", "").startswith(WORKTREES),
              result.stderr + result.stdout)
        got = wait_for(lambda: len(messages(log1)) >= 1, 25)
        said = messages(log1)
        text = said[0][1] if said else ""
        check("a finished turn is typed into the conductor", "one message, from the players, naming the player",
              got and text.startswith("[From your players, through Wortel. Not from the person.]")
              and "“flaky test”" in text and p1[:8] in text and "finished." in text, text or "nothing typed")
        check("the relay says what the branch holds", "its commit by name, one file not committed",
              "Its branch: 1 commit on top of yours (\u201cFix the flaky test\u201d), 1 file changed, 1 insertion(+). "
              "1 file not committed." in text, text)
        brief = open(path + ".brief").read() if os.path.exists(path + ".brief") else ""
        check("the player was given the brief", "the fixed paragraph, then the task",
              brief.startswith("You are a player in an orchestra in Wortel.") and "Do the flaky test part." in brief,
              brief[:300])
        check("a player's finished turn has no banner", "turn-done raised routed, no banner",
              (("turnDone", False, True) in raised(p1)) and not any(b for _, b, _ in raised(p1)), raised(p1))
        time.sleep(4)
        check("one turn is one relay", "still one message after the conductor's own turn",
              len(messages(log1)) == 1, messages(log1))
        players = run("players", "--json", session=c1)
        try: names = [p["name"].rsplit("/", 1)[-1] for p in json.loads(players.stdout)]
        except ValueError: names = []
        check("players lists the conductor's own", "the one player", names == ["flaky test"], players.stdout)
        own = run("spawn", "deeper", session=p1)
        check("a player can't start players", "exit 1", own.returncode == 1 and "can't start players" in own.stderr,
              own.stderr)

        # --- held while the conductor works, then two players in one message
        c2, log2, _ = conductor("conductor two", opening=["r:working", f"mark:{WORK}/out/c2-busy", "s:10",
                                                          f"mark:{WORK}/out/c2-rest", "r:done"])
        spawn(c2, "part a", ["tui", "r:idle", "r:working", "s:2", "r:done", "hold:120"], "--here")
        spawn(c2, "part b", ["tui", "r:idle", "r:working", "s:2.5", "r:done", "hold:120"], "--here")
        got = wait_for(lambda: len(messages(log2)) >= 1, 30)
        said = messages(log2)
        rest_at = float(open(f"{WORK}/out/c2-rest").read()) if os.path.exists(f"{WORK}/out/c2-rest") else 1e18
        check("relays wait for the conductor's turn to end", "typed after it said done, not before",
              got and said[0][0] >= rest_at, f"typed at {said[0][0] if said else None}, at rest from {rest_at}")
        check("two players are one message", "both named in the first message",
              bool(said) and "“part a”" in said[0][1] and "“part b”" in said[0][1],
              said[0][1] if said else "")

        # --- a blocked player is the person's
        c3, log3, _ = conductor("conductor three")
        result, _ = spawn(c3, "asks", ["tui", "r:idle", "r:working", "s:2", "r:blocked:kind=permission", "hold:120"],
                          "--here")
        p3 = result.stdout.strip()
        wait_for(lambda: any(k == "needsInput" for k, _, _ in raised(p3)), 15)
        time.sleep(3)
        check("a blocked player raises a banner", "needs-input with a banner, nothing typed",
              ("needsInput", True, False) in raised(p3) and messages(log3) == [], (raised(p3), messages(log3)))

        # --- no agent in the conductor: the player speaks to the person
        c4, log4, _ = conductor("conductor four")
        result, _ = spawn(c4, "orphan", ["tui", "r:idle", "r:working", "s:8", "r:done", "hold:120"], "--here")
        p4 = result.stdout.strip()
        time.sleep(1)
        # The conductor's agent ends: a ^C to the stand-in's raw stdin does nothing, so it is killed.
        subprocess.run(["pkill", "-f", f"{WORK}/steps/conductor-four.steps"])
        wait_for(lambda: listed().get(c4, {}).get("agent") is None, 15)
        wait_for(lambda: any(k == "turnDone" for k, _, _ in raised(p4)), 20)
        time.sleep(4)
        check("with no agent in the conductor, a player is loud", "turn-done with a banner, nothing typed",
              any(k == "turnDone" and b for k, b, _ in raised(p4)) and messages(log4) == [], (raised(p4), messages(log4)))

        # --- eight at most
        c5, _, _ = conductor("conductor five")
        codes = [spawn(c5, f"many {i}", ["tui", "r:idle", "hold:120"], "--here")[0].returncode for i in range(8)]
        ninth = spawn(c5, "many 9", ["tui", "r:idle", "hold:120"], "--here")[0]
        check("eight players, then no more", "eight started, the ninth refused",
              codes == [0] * 8 and ninth.returncode == 1 and "8 open players" in ninth.stderr, (codes, ninth.stderr))

        # --- closing
        other = run("close", "--session", c4, session=c5)
        check("a conductor can't close what isn't its player", "exit 1",
              other.returncode == 1 and "isn't one of this session's players" in other.stderr, other.stderr)
        # One whose stand-in has exited: the stand-in is a Python process, which
        # Wortel takes for something still running and asks the person about
        # before closing (a real agent it would not).
        done, _ = spawn(c1, "short", ["tui", "r:idle", "s:1"], "--here")
        short = done.stdout.strip()
        time.sleep(3)
        wait_for(lambda: listed().get(short, {}).get("agent") is None, 15)
        closed = run("close", "--session", short, session=c1)
        gone = wait_for(lambda: short not in listed(), 10)
        check("a conductor closes its own player", "it is gone", closed.returncode == 0 and gone,
              closed.stderr + done.stderr)
        itself = run("close", session=c5)
        check("a conductor with players can't close itself", "exit 1, names its players",
              itself.returncode == 1 and "conducts" in itself.stderr, itself.stderr)

        # --- model and effort
        c6, _, _ = conductor("conductor six", flags=("--model", "opus", "--effort", "high"))
        shown = listed().get(c6, {})
        check("list says what a session runs", "model and effort from its command line",
              (shown.get("model"), shown.get("effort")) == ("opus", "high"), shown)
        _, inherit = spawn(c6, "inherits", ["tui", "r:idle", "hold:120"], "--here")
        _, chosen = spawn(c6, "chosen", ["tui", "r:idle", "hold:120"], "--here", "--model", "sonnet", "--effort", "low")
        wait_for(lambda: os.path.exists(inherit + ".argv") and os.path.exists(chosen + ".argv"), 15)
        read = lambda p: open(p + ".argv").read() if os.path.exists(p + ".argv") else None
        check("a player runs its conductor's model and effort", "started with --model opus --effort high",
              read(inherit) == "--model opus --effort high", read(inherit))
        check("asked for, another model and effort", "started with --model sonnet --effort low instead",
              read(chosen) == "--model sonnet --effort low", read(chosen))
        tuned = run("spawn", "x", "--agent", "opencode", "--model", "x", session=c6)
        check("an agent that takes no model is refused one", "exit 1, says why",
              tuned.returncode == 1 and "can't be started with a model" in tuned.stderr, tuned.stderr)
        effort = run("spawn", "x", "--effort", "extreme", session=c6)
        check("an effort the agent doesn't take is refused", "exit 1, lists the ones it takes",
              effort.returncode == 1 and "low, medium, high, xhigh, max" in effort.stderr, effort.stderr)

        # --- saved
        time.sleep(3)
        rows = json.load(open(DATA + "/sessions.json")) if os.path.exists(DATA + "/sessions.json") else []
        players_saved = [r for r in rows if r.get("player") is True and r.get("startedBy") == c1]
        check("who started whom is saved", "the first player saved as c1's",
              len(players_saved) == 1, [r.get("name") for r in rows if r.get("player")])

        # --- read --answer: the stand-in keeps no conversation file
        answer = run("read", p1, "--answer")
        check("read --answer says why it has nothing", "exit 1, with a reason",
              answer.returncode == 1 and "answer" in answer.stderr, answer.stderr)
    finally:
        put_away(stream)
    print(f"\n{sum(RESULTS)} of {len(RESULTS)} passed")
    sys.exit(0 if all(RESULTS) else 1)


if __name__ == "__main__":
    main()

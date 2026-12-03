#!/usr/bin/env python3
"""Show that each incident's test fails without the rule the incident left.

    scripts/quality/incident-rules.py [incident ...]

Run from macos/. For each incident: take its rule out of today's code (the
one edit below, which puts back what the code did before the fix), run only
its test, expect a failure, put the rule back. Then run them all once more
with every rule in place and expect them to pass.

It edits tracked sources while each test runs, so it refuses to start while
any of them has changes of its own (an agent's, in a shared checkout), and
puts each back on an error, Ctrl-C, SIGTERM or SIGHUP; only a SIGKILL leaves
one changed, which `git diff` shows. Best run in a worktree of its own.

Why not the commit before each fix: those commits predate the code the
tests call (`SavedAgent` was cut out of `SessionManager` on 2026-12-01, and
`SessionStore(url:)` came with it), so the tests cannot build there. Taking
the rule out of today's code is the same question asked where the test can
run: does this test notice the bug coming back?
"""
import signal, subprocess, sys

RULES = [
    ("2026-07-22", "the agent running at quit is saved",
     "Wortel/Sessions/SavedAgent.swift",
     "        if let running = now.running {",
     "        if false, let running = now.running {",
     "SavedAgentTests/testIncident20260722TheAgentRunningAtQuitIsSaved"),
    ("2026-09-29", "nothing is saved before the file is read",
     "Wortel/Sessions/SessionStore.swift",
     "        guard hasLoaded else {",
     "        guard hasLoaded || true else {",
     "SessionFileTests/testIncident20260929NothingIsSavedBeforeTheFileIsRead"),
    ("2026-10-07", "a crash's newer run does not take the saved conversation",
     "Wortel/Sessions/SavedAgent.swift",
     "said: said ?? entry.savedConversation(forRunOf: marker),",
     "said: said ?? entry.runningConversationID,",
     "SavedAgentTests/testIncident20261007ACrashesNewerRunDoesNotTakeTheSavedConversation"),
    ("2026-10-10", "an owed resume survives the next save",
     "Wortel/Sessions/SavedAgent.swift",
     "        if let owed = now.owed, owed.isOwed(at: date) {",
     "        if false, let owed = now.owed, owed.isOwed(at: date) {",
     "SavedAgentTests/testIncident20261010AnOwedResumeSurvivesTheNextSave"),
    ("2026-10-10", "an agent that ended with its shell is saved (logout)",
     "Wortel/Sessions/SavedAgent.swift",
     "        if let ended = now.ended, AgentConversation.endedWithItsShell(",
     "        if false, let ended = now.ended, AgentConversation.endedWithItsShell(",
     "SavedAgentTests/testIncident20261010AnAgentThatEndedWithItsShellIsSaved"),
    ("2026-11-20", "a conversation never written starts afresh",
     "Wortel/Sessions/AgentConversation.swift",
     "        if let said { return exists(said) ? .conversation(said) : .fresh }",
     "        if let said, exists(said) { return .conversation(said) }",
     "SavedAgentTests/testAConversationNeverWrittenStartsAfresh"),
    # Not an incident: found by the review of slice 1 before anyone hit it.
    ("2026-12-03", "an agent started elsewhere is resumed from its own folder",
     "Wortel/Sessions/SavedAgent.swift",
     "cwd: entry.runningCwd ?? entry.cwd, argv: entry.runningArgv,",
     "cwd: entry.cwd, argv: entry.runningArgv,",
     "SavedAgentTests/testAnAgentStartedElsewhereIsResumedFromItsOwnFolder"),
    ("2026-12-03", "a shell owed a resume starts in the agent's folder",
     "Wortel/Sessions/SavedAgent.swift",
     "        if let agentFolder, isFolder(agentFolder) { return agentFolder }",
     "        if false, let agentFolder, isFolder(agentFolder) { return agentFolder }",
     "SavedAgentTests/testAShellOwedAResumeStartsInTheAgentsFolder"),
]


def run(tests):
    args = ["xcodebuild", "-project", "Wortel.xcodeproj", "-scheme", "WortelTests", "test"]
    args += [f"-only-testing:WortelTests/{t}" for t in tests]
    out = subprocess.run(args, capture_output=True, text=True)
    return out.returncode, out.stdout + out.stderr


def main():
    wanted = set(sys.argv[1:])
    rules = [r for r in RULES if not wanted or r[0] in wanted]
    paths = sorted({r[2] for r in rules})
    if subprocess.run(["git", "diff", "--quiet", "HEAD", "--", *paths]).returncode != 0:
        print("✗ these have changes of their own; commit or move them first: " + ", ".join(paths))
        return 2
    # A hang-up or a kill request ends the run through `finally`, not past it.
    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, lambda number, _: sys.exit(128 + number))
    ok = True
    for incident, what, path, rule, without, test in rules:
        source = open(path).read()
        if source.count(rule) != 1:
            print(f"✗ {incident}: the rule is not in {path} exactly once"); ok = False; continue
        try:
            open(path, "w").write(source.replace(rule, without))
            code, log = run([test])
        finally:
            open(path, "w").write(source)
        failed = code != 0 and "error: -[" in log
        built = "** BUILD FAILED **" not in log and "error: " not in log.split("Test Suite")[0]
        if failed:
            print(f"✓ {incident} {what}: fails without its rule")
        else:
            ok = False
            print(f"✗ {incident} {what}: " + ("passed without its rule" if built else "did not build without its rule"))
    code, log = run([r[5] for r in rules])
    print(("✓" if code == 0 else "✗") + f" all {len(rules)} pass with every rule in place")
    return 0 if ok and code == 0 else 1


if __name__ == "__main__":
    sys.exit(main())

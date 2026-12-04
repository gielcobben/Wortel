# Orchestra plan

A plan, not a record of what the app does. Decided 2026-12-03 in question
rounds with the owner, after a survey of what other tools ship. It is an
experiment, on its own branch: two of its rules go against ones written
down before it (below). When a phase lands, its behaviour moves to
`architecture/` and `docs/decisions.md`, and its section here is deleted.
When all are done, so is this file.

## Status: parked (2026-12-04)

Built, tried by the owner, and parked on the branch `orchestrate-wortel-sessions`
until there is time to finish it. Nothing of it is on `main`.

**On the branch.** Phases 1 to 5 below, and the skill's first section from
phase 7. Added on the way: a relay says what the player's branch holds, from
git, beside what it said (its commits by name, the files and lines they
change, files left uncommitted); a player runs the model and effort its
conductor runs now, read from the agent's own files, or the ones
`spawn --model --effort` choose; `list` and `players` show them.

**Verified.** `./scripts/check.sh macos` clean; `scripts/verify-orchestra.py`
25 of 25 in a throwaway copy with stand-in agents; `verify-agent-status.py`
53 of 53 (before the model and effort work). The owner ran the practice flow
below with real Claude Code on 2026-12-04: "This all worked great."

**Decided after the try, not yet built.** The owner's verdict was not asked
for on two of these; they are the first questions when it is picked up.

1. **The name.** The owner doesn't like "players". Recommended: **helpers**,
   started with **`wortel delegate`**, listed with `wortel helpers`; the
   relay's first line becomes "[From your helpers, through Wortel. Not from
   the person.]"; the conductor needs no name of its own ("the session that
   started it"), and "orchestra" and "conductor" go with "players". Rejected:
   **subagents**, which is Claude Code's and Codex's word for the invisible
   helpers inside one conversation (a conductor has both kinds, and would
   mix them up), and **team**, Claude Code's agent teams. Also offered:
   offshoots (fits the root, needs explaining), delegates (clear, formal).
   Not yet chosen by the owner.
2. **The skill starts them too readily.** "Split up, done in parallel, or
   handed to other agents" lets Claude decide on its own that four sessions
   is the answer, each a full agent on the person's allowance. To be: only
   when the person asks for separate sessions in so many words, never on
   the agent's own initiative; the agent's own subagents for reading and
   research; ask the person before starting more than three. The app's
   limit of 8 stays as the hard stop.
3. **The sidebar (phase 6).** Players are plain rows next to the conductor.
   Whether the owner missed seeing them nested was not asked.

**Not verified.** A `/model` change in the conductor reaching a player, with
real agents (the stand-ins keep no conversation files). Whether Claude Code
records a long-context model as `opus[1m]` or without the suffix: without
it, a player of such a conductor starts with the standard context window.
OpenCode's model is not read (it keeps it in its database).

**Before it ships.** Rebase on `main`; the rename and the skill change; the
sidebar decision; `/code-review max` (it touches attention and saving) with
its findings fixed; a beta first. The website's command list and
`docs/decisions.md` (the rejected "nested child sessions" line) are updated
with it. While the owner runs `main` again, an older build saves
`sessions.json` without `startedBy`, `player` and `owedRelays`: an
orchestra open then is forgotten, its rows kept.

**The practice flow** the owner used: a scratch git repository with a small
Python word counter (`textstats.py`, a `sample.txt`) and a `TODO.md` of four
separate items: a word-count bug, case and punctuation in the top words, a
`--json` option, and tests with a README. In a Claude session there: "Read
TODO.md. Give each of the four items to its own player. The tests and README
piece is simple, so give it a smaller model at low effort. Tell me who you
started, then wait." Then: leave it alone and watch the relays arrive; type
half a sentence in the conductor and see relays wait; type to one player;
"Merge the finished branches into main, run the tests, and close the players
you merged"; close the conductor with one player open to see the question.

## What it is for

Talking to one session that gets the work done with others. You ask an agent
for something too big for one turn, and it starts **players**, each an agent
in a worktree of its own. Wortel carries the traffic: when a player's turn
ends, the conductor is told, without polling and without you passing it on.
You hear from the conductor, not from eight players.

It sits beside the other ways of working (a session, a folder of worktrees,
splits, mark-up) and changes none of them.

What the field does, and why Wortel's part is different: an agent vendor's
own teams (Claude Code's agent teams, Codex's subagents) keep the workers
inside one program, invisible to the terminal or drawn as tmux panes.
Wortel's players are sessions: you can watch any of them, type to it, take
it over, and they survive a quit like every session does. A Claude
conductor can run Codex players.

## Words

| Word | Means |
| --- | --- |
| Orchestra | A conductor and its open players. Not "team": Claude Code's own feature is called agent teams. Not a folder, which groups rows by name. |
| Conductor | The session that ran `wortel spawn`. The one the person talks to. ("Lead" is taken: the main item of a multiple selection.) |
| Player | A session a conductor started with `wortel spawn`. Any agent that reports. A worktree of its own. |
| Brief | The task a player is started with, and the fixed paragraph Wortel adds to it. |
| Relay | What Wortel tells a conductor about one of its players: its turn ended or failed. Not a report, which is a program speaking for itself. |

## Decisions

| Question | Answer |
| --- | --- |
| How an orchestra starts | By asking. Any session with a reporting agent becomes a conductor on its first `spawn`. No menu, no new kind of session. |
| Whose it is | The session row's, not the conversation's. `/clear` or a restarted agent keeps its players; each relay can be understood cold. |
| Depth | One level. A player cannot spawn. |
| Size | 8 open players per conductor. The 9th `spawn` is refused. |
| Who can play or conduct | Only agents that report their state (`ReportedStatus.knownReporters`). `spawn` refuses others at either end and says why. Scripts keep `wortel new`. |
| A player's branch | Forks from the conductor's `HEAD`, so it has the conductor's commits and merges back into them. Uncommitted files are not carried. |
| A player's agent | Started the way the conductor was (its launcher and carried flags), or `--agent <name>`. |
| The brief's fixed paragraph | You are a player in an orchestra. Commit on your own branch. Do not merge, push or close anything. End with what changed, how you checked it and what is open. A decision you need is asked in plain words, and then the turn ends. |
| A blocked player | Always comes to the person, as today: a permission, a sign-in, a question menu. An agent never approves another agent's command, and text typed into a menu can pick the wrong choice. Only finished and failed turns are relayed. A question in plain words is a finished turn, so the conductor answers those. |
| When a relay is typed | Only into a conductor that is at rest, awake, reporting, not asking, and in which the person has typed nothing since its last turn. Otherwise it waits and the row says so. After 10 minutes behind a draft the conductor raises a dot. |
| The person types to a player | The relay still goes out, marked "the person spoke to this player". The player stays a player. |
| The conductor's own banners | A turn a relay started ends quietly while players still work. A banner comes when the conductor asks something, when the person's own message is answered, or when the last player is done and the conductor has finished. |
| A brake | After 30 relays in a row with no key from the person in the conductor, delivery stops and the conductor raises a dot. |
| The conductor's agent has exited | While no agent runs in the conductor row, its players raise attention like ordinary sessions and waiting relays are dropped, never typed into a shell or a later agent. A new agent there gets new relays. A relaunch that resumes the same conversation is not this: relays wait for it. |
| Closing players | A conductor may close its own players, and only those (`wortel close --session`), through today's archive path: clean and merged goes to the Trash, uncommitted files are asked about. |
| Closing the conductor row | One question: Close All (archived by today's rules), Keep Players (they become ordinary sessions), Cancel. `wortel close` run by a conductor on itself is refused while it has open players. |
| A conductor and sleep | It stays awake while a player works or a relay waits. Otherwise it sleeps like any agent, and a relay wakes it first. A wake that fails sends that relay's player to the person. |
| Merging | The conductor's own job, with plain git. No merge verb. |
| `wortel new` | Stays as it is (it selects, it comes forward). It gains: it remembers who started the session, `--json`, and its worktree forms file the row beside the caller. |
| First try | After the quiet-players phase, before the sidebar phase. Players are ordinary rows under the conductor until then. |

## Rules it goes against

- **"Nested child sessions"**, rejected when the reach verbs were planned
  (`docs/decisions.md`, the command, 2026-11-03). No reason was written
  down. A player is a child session.
- **"A row is one line"** (`docs/decisions.md`, sidebar). The sidebar phase
  gives a folded conductor a second line.

## Phases

Phases 1 to 5, and the skill's first section from 7, are built (2026-12-03),
not yet tried by the owner. Added on the way: a relay carries what the
player's branch holds, from git, beside what it said; and a player runs the
model and effort its conductor runs now, or the ones `spawn --model
--effort` choose, which `list` and `players` show.
`scripts/verify-orchestra.py` checks them in a throwaway copy. How they behave is in the user's guide
(`wortel-command.md`, "The orchestra") and `agent-signals.md` ("Routed"); what
follows is the plan as it was, kept for the order and the reasons.

### 1. Who started whom

- `Session.startedBy` and `Session.isPlayer`, saved in `sessions.json`.
- `wortel new` records `startedBy` for every form. Its worktree forms
  (`--branch`, `--worktree`, `--pr`) file the row beside the caller, as the
  plain form does.
- `wortel new --json` prints the session as `list --json` does.
- `wortel list --json` gains `startedBy` and `player`.

### 2. `wortel spawn`, `wortel players`, closing a player

```
wortel spawn "<task>" [--name <name>] [--agent <name>] [--here] [--json]
wortel players [--json]
wortel close --session <player>
```

`spawn` selects nothing and brings nothing forward. The skill gets a first
"Orchestra" section with it.

### 3. The whole answer

`wortel read <session> --answer` prints the agent's last answer whole, from
its own conversation file, instead of its screen.

### 4. Relays

A player's finished or failed turn becomes a relay to its conductor, typed
when the rules above allow, all waiting relays in one message:

```
[From your players, through Wortel. Not from the person.]
"flaky test" (3F2A91C0) finished. Branch worktree/flaky-test.
<its answer, up to 4,000 characters>
Whole answer: wortel read 3F2A91C0 --answer
```

### 5. Quiet players, quiet conductor

A player's finished or failed turn sets its dot but posts no banner and no
sound, and is not in the Dock badge. Neither is a conductor turn a relay
started, while a player still works. Closing a conductor asks once.

**The owner tries it here.**

### 6. The sidebar (decided after the first try)

Players nested under their conductor, folded by default, with a summary line
("3 working, 1 done", "2 relays waiting") on the folded conductor.

### 7. Teaching it

The skill's "Orchestra" section, the user's guide, the architecture docs.

## Known limits

- Only Claude Code gets the skill, so in practice only Claude conducts unless
  told the commands. Any reporting agent can play: the brief is all a player
  needs.
- Eight agents at once use a subscription's allowance eight times as fast.
  Wortel shows no meter.
- An older build opened on the same data folder saves the session file
  without the new fields: the orchestra is forgotten and its players become
  ordinary rows. No work is lost.

## Left for later

One diff for the whole orchestra in the conductor's Changes view. A player's
terminal in a split beside the conductor. A shared task board. `wortel wait`
on several sessions, for a script that conducts. Showing an agent vendor's
own teams in these rows.

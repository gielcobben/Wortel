import Darwin
import Foundation

/// One process, as the kernel describes it in a single `sysctl` sweep.
///
/// `pgid` is the load-bearing field. A job — `bun dev:web`, `npm run dev`, an
/// agent — is not a subtree, it is a **process group**: an interactive shell
/// puts each job it starts into its own group, and so does every `zsh -c` an
/// agent spawns for its own shell tool. Measured on a real session, `zsh -c`
/// (15614) led `bun → bun → node → workerd` all at pgid 15614, while the agent
/// sat at 37616 and the session's own shell at 37499. That separation is what
/// makes `kill(-pgid, …)` a safe thing to offer: it provably cannot reach the
/// agent or the shell, because they are not in the group.
struct ProcessEntry: Equatable {
    let pid: pid_t
    let ppid: pid_t
    let pgid: pid_t
    let uid: uid_t
    /// `p_comm`, which the kernel truncates to `MAXCOMLEN`. Useless as a label
    /// (a real tree here read `2.1.267`, `bun`, `bun`, `node`, `node`,
    /// `workerd`) but fine for the name matching `AgentLiveness` does.
    let name: String
    let startedAt: Date
    /// Ending: a zombie, or a process the kernel is still tearing down. Still
    /// in the table, but it will never run anything again. A shell killed
    /// with output nobody drained sits like this for as long as its pty is
    /// held open, which is exactly the shell a lost keeper leaves behind.
    var isExiting = false
    /// The process group in the foreground of the process's controlling
    /// terminal (0 without one). A shell sitting at its prompt is the
    /// foreground itself; anything else that has the terminal (vim, a dev
    /// server, an agent) is a group of its own, which is how "is this shell
    /// free to be typed into" gets an answer no busy signal gives.
    var foregroundGroup: pid_t = 0
    /// Stopped by a signal: a job suspended with ^Z. It keeps its agent
    /// marker, and nothing it is asked to do will happen until `fg`.
    var isStopped = false
}

/// Everything this app asks the kernel about other processes, in one place.
///
/// All of it is `sysctl` and `libproc`: no `ps`, no `lsof`, no helper tool, and
/// no entitlement beyond being unsandboxed. A full table plus argv, footprint
/// and listening ports for a fourteen-process tree measured 2.8 ms, which is why
/// nothing here is cached and callers are free to ask again.
///
/// The split from `RunningJobs` is deliberate: this file is untestable by
/// construction (it asks the machine what is true), so it holds *only* the
/// syscalls. Every decision made from the answers lives next door, where it can
/// be fed a fixture.
enum ProcessTable {
    /// `p_comm` is truncated to `MAXCOMLEN`, so name comparisons must be too.
    static let maxCommandNameLength = 16

    /// Every process visible to this user, in one `sysctl`.
    ///
    /// Empty when the table can't be read, which callers must treat as "no
    /// claim" rather than "nothing is running" — the same fail-open rule
    /// `AgentLiveness` already applies to its own question.
    static func snapshot() -> [ProcessEntry] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        // The table can grow between sizing and reading; over-allocate a little
        // so a process spawned in that window doesn't truncate the result.
        let capacity = size / MemoryLayout<kinfo_proc>.stride + 16
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
        size = capacity * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &procs, &size, nil, 0) == 0 else { return [] }

        let count = size / MemoryLayout<kinfo_proc>.stride
        return procs.prefix(count).map { proc in
            var proc = proc
            let name = withUnsafeBytes(of: &proc.kp_proc.p_comm) { raw in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            let started = proc.kp_proc.p_un.__p_starttime
            return ProcessEntry(
                pid: proc.kp_proc.p_pid,
                ppid: proc.kp_eproc.e_ppid,
                pgid: proc.kp_eproc.e_pgid,
                uid: proc.kp_eproc.e_ucred.cr_uid,
                name: name,
                startedAt: Date(timeIntervalSince1970:
                    Double(started.tv_sec) + Double(started.tv_usec) / 1_000_000),
                isExiting: Int32(proc.kp_proc.p_stat) == SZOMB || proc.kp_proc.p_flag & P_WEXIT != 0,
                foregroundGroup: proc.kp_eproc.e_tpgid,
                isStopped: Int32(proc.kp_proc.p_stat) == SSTOP)
        }
    }

    /// The process's argument vector via `KERN_PROCARGS2`, executable path first.
    ///
    /// This is where a job's *meaning* lives — `p_comm` says `bun`, the argv says
    /// `bun dev:web` — so the label reader depends on it entirely.
    ///
    /// Empty when it can't be read (another user's process, or one that exited
    /// between the table and this call), which callers treat as "nothing known",
    /// never as an error. A caller that has to tell *those two apart* wants
    /// `argumentsIfReadable` instead.
    static func arguments(of pid: pid_t) -> [String] {
        argumentsIfReadable(of: pid) ?? []
    }

    /// The same read, but `nil` when the kernel would not answer, rather than
    /// an empty array that reads like a successful search for nothing.
    ///
    /// The distinction is not pedantic: this is a size probe followed by a
    /// read, and a live process can grow its argv between the two calls, so the
    /// second `sysctl` fails routinely for a process that is perfectly healthy.
    /// `AgentLiveness` searches these arguments for the agent's name and treats
    /// "no match" as proof the agent exited — so a failed read, flattened to
    /// `[]`, used to convict a running agent and delete its marker, which
    /// nothing rewrites until the shell reaches a prompt a long-lived agent
    /// never gives it back.
    ///
    /// This is most of the roster, not a corner: the cheap `p_comm` pass misses
    /// every script-based agent (pi, gemini and amp are `node`, aider is
    /// `python3`) **and Claude Code, which renames itself to its version**
    /// (`p_comm` reads `2.1.272`, measured). Only agents shipping a binary under
    /// their own name — codex, crush, goose, opencode, cursor-agent — never
    /// reach this read at all.
    static func argumentsIfReadable(of pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        // Layout: argc (Int32), the executable path, NUL padding, then argc
        // NUL-terminated arguments (followed by the environment, not wanted).
        let argc = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
        var strings: [String] = []
        var index = MemoryLayout<Int32>.size
        func readString() -> String? {
            guard index < size else { return nil }
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            let s = String(decoding: buffer[start..<index], as: UTF8.self)
            while index < size, buffer[index] == 0 { index += 1 } // NUL(s) after
            return s
        }
        // A buffer that arrived but doesn't parse is still "no answer", not an
        // answer of none — same reasoning as the failed reads above.
        guard let executable = readString() else { return nil }
        strings.append(executable)
        for _ in 0..<argc {
            guard let arg = readString() else { break }
            strings.append(arg)
        }
        return strings
    }

    /// The session a process was started in, from the `WORTEL_SESSION_ID` in
    /// the environment it was started with.
    ///
    /// The same `KERN_PROCARGS2` buffer as `argumentsIfReadable`: the
    /// environment follows the arguments. It is the environment at `exec`, so
    /// a process cannot move itself to another session by `setenv`, and a
    /// `nohup`, `setsid` or double fork keeps it. The kernel withholds it for
    /// Apple platform binaries (`sleep`, `/bin/zsh`), and returns it for the
    /// runtimes that actually serve ports: measured for a node server that
    /// had already been reparented to launchd.
    static func sessionTag(of pid: pid_t) -> UUID? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        return sessionTag(procArgs: Array(buffer.prefix(size)))
    }

    /// `sessionTag(of:)` on the buffer: the session variable among the
    /// environment strings (`environmentRanges`).
    static func sessionTag(procArgs buffer: [UInt8]) -> UUID? {
        let prefix = Array("\(WortelCommandParser.sessionVariable)=".utf8)
        for range in environmentRanges(procArgs: buffer) ?? [] {
            guard range.count > prefix.count,
                  buffer[range.lowerBound..<(range.lowerBound + prefix.count)].elementsEqual(prefix) else { continue }
            return UUID(uuidString: String(decoding: buffer[(range.lowerBound + prefix.count)..<range.upperBound], as: UTF8.self))
        }
        return nil
    }

    /// Where each environment string is in a `KERN_PROCARGS2` buffer: argc
    /// (Int32), the executable path, a run of NULs padding it, then argc
    /// arguments and the environment strings, each ended by one NUL, the
    /// environment by an empty string. Only the path's padding is a run:
    /// an empty argument is a single NUL and still counts, so skipping every
    /// run, as both readers did until 2026-12-14, took the first variable
    /// after one for an argument. Nil when the buffer doesn't parse.
    static func environmentRanges(procArgs buffer: [UInt8]) -> [Range<Int>]? {
        let size = buffer.count
        guard size > MemoryLayout<Int32>.size else { return nil }
        let argc = Int(buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        guard argc >= 0 else { return nil }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }   // the path
        while index < size, buffer[index] == 0 { index += 1 }   // its padding
        for _ in 0..<argc {
            guard index < size else { return nil }
            while index < size, buffer[index] != 0 { index += 1 }
            index += 1
        }
        var ranges: [Range<Int>] = []
        while index < size, buffer[index] != 0 {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            ranges.append(start..<index)
            index += 1
        }
        return ranges
    }

    /// The environment `pid` was started with, from the same
    /// `KERN_PROCARGS2` buffer as `sessionTag`: the strings after the
    /// arguments, each `NAME=value`. Nil when the kernel won't say (Apple's
    /// platform binaries, another user's process, one gone), never an empty
    /// answer for a failed read. For the voice call's mind, which takes the
    /// user's routing from the session's running agent
    /// (`VoiceMindEnvironment`).
    static func environment(of pid: pid_t) -> [String: String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        return environment(procArgs: Array(buffer.prefix(size)))
    }

    /// `environment(of:)` on the buffer (`environmentRanges`). A string
    /// without `=` (Apple's `ptr_munge` and the like after the environment)
    /// ends it; the first of a name twice wins.
    static func environment(procArgs buffer: [UInt8]) -> [String: String]? {
        guard let ranges = environmentRanges(procArgs: buffer) else { return nil }
        var environment: [String: String] = [:]
        for range in ranges {
            let entry = String(decoding: buffer[range], as: UTF8.self)
            guard let equals = entry.firstIndex(of: "="), equals != entry.startIndex else { break }
            let name = String(entry[..<equals])
            if environment[name] == nil { environment[name] = String(entry[entry.index(after: equals)...]) }
        }
        return environment
    }

    /// The process's terminal session id (`getsid`).
    ///
    /// A session is inherited through every fork and survives the leader's
    /// death; only `setsid` changes it. That makes it the one link a
    /// `nohup … &` or `( … & )` cannot shed, and unlike the environment the
    /// kernel answers for every process, Apple's platform binaries included.
    ///
    /// 0 when the process is gone.
    static func terminalSession(of pid: pid_t) -> pid_t {
        let sid = getsid(pid)
        return sid < 0 ? 0 : sid
    }

    /// Physical footprint in bytes: the number Activity Monitor calls "Memory",
    /// and the only one worth showing.
    ///
    /// **Not RSS.** On a machine with memory pressure the two diverge wildly
    /// because compressed and swapped pages leave the resident set: `ps` reported
    /// a real vite process here at 30 MB while its footprint was 572 MB, a 19x
    /// gap. Reporting RSS is precisely why "why is my memory gone" is invisible
    /// to every tool you would otherwise reach for.
    ///
    /// nil when the process is gone or belongs to someone else.
    static func footprint(of pid: pid_t) -> UInt64? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer -> Int32 in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

    /// TCP ports this process is listening on, unfiltered and in no order.
    ///
    /// Walks the process's open descriptors and asks each socket for its state,
    /// which is what `lsof -iTCP -sTCP:LISTEN` does and needs no more privilege
    /// than `lsof` does for your own processes.
    ///
    /// "Unfiltered" matters: a single dev server here held `:3000` alongside
    /// `:9231` and `:49748`, and only the first means anything to a person.
    /// Deciding which to show is `RunningJobs`' job, not this one's.
    static func listeningPorts(of pid: pid_t) -> [Int] {
        let sizeNeeded = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard sizeNeeded > 0 else { return [] }
        // Over-allocate for the same reason the table does: descriptors open
        // between the sizing call and the read.
        let capacity = Int(sizeNeeded) / MemoryLayout<proc_fdinfo>.stride + 8
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors,
                                Int32(capacity * MemoryLayout<proc_fdinfo>.stride))
        guard used > 0 else { return [] }

        var ports: [Int] = []
        for descriptor in descriptors.prefix(Int(used) / MemoryLayout<proc_fdinfo>.stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let read = proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info,
                                      Int32(MemoryLayout<socket_fdinfo>.size))
            guard read == Int32(MemoryLayout<socket_fdinfo>.size),
                  info.psi.soi_kind == SOCKINFO_TCP,
                  info.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            // `insi_lport` is in network byte order, and is only ever a uint16.
            let raw = info.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport
            let port = Int(UInt16(truncatingIfNeeded: raw).byteSwapped)
            if port > 0, !ports.contains(port) { ports.append(port) }
        }
        return ports
    }

    /// The paths of the files and folders `pid` has open, in no order: the
    /// same walk as `listeningPorts`, asking each vnode for its path instead.
    /// nil when the process has gone or can't be asked, which is not the
    /// same as having nothing open.
    ///
    /// For agents that say which conversation they are in only by holding
    /// it open: Grok its session's `events.jsonl`, Antigravity CLI its
    /// conversation's `brain` folder (`AgentConversation`).
    static func openFilePaths(of pid: pid_t) -> [String]? {
        let sizeNeeded = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard sizeNeeded > 0 else { return nil }
        let capacity = Int(sizeNeeded) / MemoryLayout<proc_fdinfo>.stride + 8
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors,
                                Int32(capacity * MemoryLayout<proc_fdinfo>.stride))
        guard used > 0 else { return nil }

        var paths: [String] = []
        for descriptor in descriptors.prefix(Int(used) / MemoryLayout<proc_fdinfo>.stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfowithpath()
            let read = proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO, &info,
                                      Int32(MemoryLayout<vnode_fdinfowithpath>.size))
            guard read == Int32(MemoryLayout<vnode_fdinfowithpath>.size) else { continue }
            let path = withUnsafeBytes(of: info.pvip.vip_path) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            if !path.isEmpty { paths.append(path) }
        }
        return paths
    }

    /// The file `pid` is running, with its links followed: Claude Code started
    /// as `~/.local/bin/claude` reads `~/.local/share/claude/versions/2.1.335`
    /// (`AgentVersion`). nil for a process that has gone or can't be asked.
    static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    /// The process's current working directory.
    ///
    /// This is the whole of orphan attribution. A dev server that outlived its
    /// session reparents to `launchd` and loses every link back to the terminal
    /// that started it — except this, which still reads
    /// `…/site/workers/images` four days later. It means no marker
    /// has to be written at spawn time, and so the shell integration (three
    /// copies, one of them untestable here) is left alone entirely.
    static func workingDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let read = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info,
                                Int32(MemoryLayout<proc_vnodepathinfo>.size))
        guard read == Int32(MemoryLayout<proc_vnodepathinfo>.size) else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
        return path.isEmpty ? nil : path
    }

    /// The shell of a keeper session, given the pid the keeper forked.
    ///
    /// That pid is **`/usr/bin/login`**, not the shell: `ShellSpawn` wraps
    /// every shell in it, as upstream does on macOS, and login stays the
    /// shell's parent for the session's whole life. Asked for its children it
    /// always answers with the shell, so a check for "anything running under
    /// it" was never false — which kept every idle orphan coming back as a
    /// session and a dead agent's resume from ever being retyped. Anything
    /// that isn't login is returned as is.
    static func shell(of root: pid_t, in table: [ProcessEntry]) -> pid_t {
        guard table.first(where: { $0.pid == root })?.name == "login",
              let child = table.first(where: { $0.ppid == root }) else { return root }
        return child.pid
    }

    /// The shell's own children, minus what its prompt keeps running: a shell
    /// with none of these is idle at a prompt. Pass the shell, not login; see
    /// `shell(of:in:)`.
    ///
    /// Not every child is work. powerlevel10k's `gitstatusd` lives for the
    /// shell's whole life, and async prompt frameworks fork copies of the
    /// shell itself; counted, an idle shell at a p10k prompt came back as
    /// "Recovered (gitstatusd)" on every launch, and the same count would
    /// stop a resume from ever being retyped.
    static func work(under shell: pid_t, in table: [ProcessEntry]) -> [ProcessEntry] {
        let shellName = table.first { $0.pid == shell }?.name
        return table.filter { $0.ppid == shell && !isPromptHelper($0, shellName: shellName) }
    }

    /// What an idle prompt keeps running: powerlevel10k's `gitstatusd`, and the
    /// copies of the shell itself that async prompt frameworks fork. The one
    /// definition, for every check of "is anything running in this shell".
    static func isPromptHelper(_ entry: ProcessEntry, shellName: String?) -> Bool {
        entry.name.hasPrefix("gitstatusd") || entry.name == shellName
    }

    /// Whether the agent launched from `shell` at `agentStarted` still has the
    /// terminal, so what is typed reaches it: not the shell at its prompt (it
    /// quit, or ^Z stopped it, which keeps its marker), nor another program
    /// started while it is stopped. `foreground` is the terminal's own answer
    /// (`PtyHost.foregroundProcessGroup`). What can't be read makes no claim
    /// against the marker: true.
    static func agentHasTerminal(shell: pid_t, agentStarted: Date?, foreground: pid_t?, in table: [ProcessEntry]) -> Bool {
        // Not a shell: `exec claude` put the agent in its place.
        guard let foreground, let shell = table.first(where: { $0.pid == shell }), isShell(shell.name) else { return true }
        guard foreground != shell.pgid else { return false }
        // The marker is written just before the launch, and its time is in
        // whole seconds: a job stopped since then is the agent.
        guard let agentStarted else { return true }
        return !table.contains {
            $0.ppid == shell.pid && $0.isStopped && $0.startedAt >= agentStarted.addingTimeInterval(-2)
        }
    }

    /// Whether a process is an interactive shell, by name. What login's child
    /// should be: after `exec claude` it is the agent instead, and typing a
    /// resume into that would land in the agent's own input.
    static func isShell(_ name: String) -> Bool {
        let bare = name.hasPrefix("-") ? String(name.dropFirst()) : name
        return ["zsh", "bash", "fish", "sh", "dash", "ksh", "mksh", "tcsh", "csh",
                "nu", "xonsh", "elvish", "pwsh"].contains(bare)
    }

    /// Walk up the parent chain, bounded so a cycle in a torn process table
    /// can't spin here — this runs on the main thread during termination.
    /// How many generations `pid` is below `ancestor`: 1 for a child. nil when
    /// it is not below it. Bounded like `isDescendant`.
    static func depth(of pid: pid_t, below ancestor: pid_t, parentOf: [pid_t: pid_t]) -> Int? {
        var current = pid
        for generation in 1...64 {
            guard let parent = parentOf[current], parent > 0 else { return nil }
            if parent == ancestor { return generation }
            current = parent
        }
        return nil
    }

    static func isDescendant(_ pid: pid_t, of ancestor: pid_t,
                             parentOf: [pid_t: pid_t]) -> Bool {
        var current = pid
        for _ in 0..<64 {
            guard let parent = parentOf[current], parent > 0 else { return false }
            if parent == ancestor { return true }
            current = parent
        }
        return false
    }
}

/// Calls a handler once, on `queue`, when a process exits.
///
/// Any process this user can see, not only a child: `EVFILT_PROC` through a
/// dispatch source, which needs no `waitpid` and so works for the keeper
/// whether this launch started it or found it already running.
final class ProcessExitWatch {
    private var source: DispatchSourceProcess?
    private var fired = false

    init(pid: pid_t, queue: DispatchQueue = .main, handler: @escaping () -> Void) {
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        let fire: () -> Void = { [weak self] in
            guard let self, !self.fired else { return }
            self.fired = true
            self.cancel()
            handler()
        }
        source.setEventHandler(handler: fire)
        self.source = source
        source.resume()
        // Gone before the source was armed: then it never fires.
        if kill(pid, 0) != 0, errno == ESRCH { queue.async(execute: fire) }
    }

    deinit { cancel() }

    func cancel() {
        source?.cancel()
        source = nil
    }
}

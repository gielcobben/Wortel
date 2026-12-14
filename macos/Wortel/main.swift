import AppKit

// Read first, because the scrub below deletes it. WORTEL_NO_KEEPER opts this
// launch out of process survival (see PtyHost), and `WORTEL_` is exactly the
// prefix InheritedEnvironment throws away — so a flag read any later is always
// unset, and the escape hatch would silently do nothing.
PtyHost.readEnableFlag()

// Where this launch keeps its state, read before the scrub for the same reason
// (WORTEL_DATA_DIR), and then claimed: one Wortel per data folder, settled
// before anything reads or writes one. A second copy brings the first forward
// and exits here. See InstanceLock.
_ = DataDirectory.url
InstanceLock.acquireOrHandOff()

// Whether this launch opens on the welcome, read from the files and keys an
// earlier Wortel leaves before anything of this one writes them (Sparkle
// writes its keys while the app delegate is made), and before the scrub
// clears WORTEL_WELCOME. See Welcome.
Welcome.settle()

#if DEBUG
// Pictures of the welcome's pages, drawn and written, then exit: for looking
// at a change without driving the app. See WelcomeSnapshots.
MainActor.assumeIsolated { WelcomeSnapshots.runIfAsked() }
#endif

// Same reason: WORTEL_HIBERNATE_AFTER shortens how long a terminal out of
// sight keeps its surface, for a test.
_ = HibernationPolicy.after

// And the two clocks of deep sleep (WORTEL_SLEEP_AFTER,
// WORTEL_SLEEP_WAITING_AFTER). Read later, a test's thirty seconds is the
// real hour, and the test waits for an agent that is not going anywhere.
_ = AgentSleep.finishedAfter
_ = AgentSleep.waitingAfter

// How the last run ended, read and re-armed now that this copy is the one that
// stays: a crash during launch is exactly the one worth seeing. One stat and
// one empty file, nothing on the network. See ExitMarker.
if ExitMarker.applies { ExitMarker.arm() }

// Same reason, same order. The scrub drops any variable whose value reaches
// into the temp directory, so a DO_NOT_TRACK read afterwards is one that can
// silently never fire, and an opt-out that fails open is the worst kind there
// is. See TelemetrySettings.
TelemetrySettings.readDoNotTrack()

// And a test copy's own downloads folder, for the same reason: the variable
// is a `WORTEL_` one, which the scrub removes. See BrowserDownloadsFolder.
_ = BrowserDownloadsFolder.override

// Before anything can spawn a child process — a surface's shell, a `git` read —
// forget the environment of whatever launched us. See InheritedEnvironment: an
// app opened from a coding agent's shell otherwise hands that agent's session
// markers to every terminal it opens.
InheritedEnvironment.apply()

// …and the data folder handed back, because what the scrub just removed is
// what the keeper, every shell and the `wortel` command find their sockets
// and files by. Only a custom one (a Debug build's own folder is one): the
// usual folder needs no variable.
if let custom = DataDirectory.custom { setenv(DataDirectory.variable, custom, 1) }

// The voice call's model downloads go through FluidAudio, whose `HFClient`
// sends a Hugging Face token from this process's environment as a Bearer
// header when one is set. The models are public, and a token would tie the
// download to the person's account: Wortel's own process forgets the three
// names it reads (2026-12-14). Here, before any thread, as the scrub above.
// A shell still has a token its rc file exports, since every surface starts
// a login shell; one set only with `launchctl setenv` is gone from shells
// started since, the one cost, and no patch to the package is needed.
for name in ["HF_TOKEN", "HUGGING_FACE_HUB_TOKEN", "HUGGINGFACEHUB_API_TOKEN"] { unsetenv(name) }

// Programmatic entry point (no storyboard). The shell is SwiftUI hosted in an
// AppKit window; see AppDelegate.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}

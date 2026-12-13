import Foundation

/// Hears Claude Code's transcript being written, for a voice call and an
/// armed callback (`VoiceCallback`): a file-system event source on the
/// file, on main, and nothing else. No timer and no reading: each event
/// only asks for a look, which `VoiceCallback.look` takes one at a time,
/// so a burst of writes costs at most one read in flight and one after it.
///
/// Why: Claude Code reports a turn that ends with background agents still
/// running by dropping the words of its root `working`, and a turn that
/// never had words ends with no report at all (measured 2026-12-12; a
/// live call missed one at 23:42). The transcript's `turn_duration` line is
/// written at every turn's end, so a write is the one cue that is always
/// there. That line is Claude Code's own and undocumented: this is the
/// fallback for a shell without Wortel's Stop hook, never the authority on
/// busy or done (OSC 7501 is).
///
/// The file is opened for events only (`O_EVTONLY`), so it never keeps a
/// deleted transcript alive or stops a volume from unmounting. A rename or
/// delete (the file replaced) ends the watch and asks the owner to open
/// it again on the path as it now is.
@MainActor
final class VoiceTranscriptWatch {
    let url: URL
    /// Touched on main only; `nonisolated(unsafe)` so `deinit` can cancel
    /// it (a source's cancel is safe from any thread).
    nonisolated(unsafe) private var source: DispatchSourceFileSystemObject?

    /// `wrote`: the file grew or was written. `replaced`: it was renamed or
    /// deleted, and this watch has ended.
    init?(url: URL, wrote: @escaping @MainActor () -> Void, replaced: @escaping @MainActor () -> Void) {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        self.url = url
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename, .revoke], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let source else { return }
            let events = source.data
            MainActor.assumeIsolated {
                if Self.isReplaced(events) {
                    self?.cancel()
                    replaced()
                } else {
                    wrote()
                }
            }
        }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
    }

    /// Whether the events mean the file this watch holds is no longer the
    /// one at its path.
    nonisolated static func isReplaced(_ events: DispatchSource.FileSystemEvent) -> Bool {
        !events.isDisjoint(with: [.delete, .rename, .revoke])
    }

    func cancel() {
        source?.cancel()
        source = nil
    }

    deinit {
        source?.cancel()
    }
}

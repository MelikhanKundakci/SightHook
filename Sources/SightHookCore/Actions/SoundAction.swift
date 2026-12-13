import AppKit
import Foundation

public struct SoundAction: Sendable {
    private let player: any SoundPlaying

    public init(player: any SoundPlaying = SystemSoundPlayer()) {
        self.player = player
    }

    public func perform(
        actionID: UUID,
        configuration: ActionConfig.SoundConfiguration,
        context: ActionContext
    ) async -> ActionOutcome {
        let startedAt = Date()

        do {
            try await player.play(named: configuration.name)
            return ActionOutcome(
                actionID: actionID,
                kind: .sound,
                succeeded: true,
                detail: "Played sound “\(configuration.name)”",
                duration: Date().timeIntervalSince(startedAt)
            )
        } catch {
            return ActionOutcome(
                actionID: actionID,
                kind: .sound,
                succeeded: false,
                detail: "Sound playback failed",
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: ActionSupport.errorDescription(error)
            )
        }
    }
}

public struct SystemSoundPlayer: SoundPlaying {
    public init() {}

    public func play(named name: String) async throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw SoundPlaybackError.soundNotFound(name)
        }

        try await MainActor.run {
            guard let baseSound = NSSound(named: NSSound.Name(trimmedName)) else {
                throw SoundPlaybackError.soundNotFound(trimmedName)
            }

            // `NSSound(named:)` can hand back a shared instance whose playback
            // state is already active. Clone it so rapid or concurrent triggers
            // of the same sound each get an independent player.
            let sound = (baseSound.copy() as? NSSound) ?? baseSound
            sound.stop()

            guard sound.play() else {
                throw SoundPlaybackError.playbackFailed(
                    "NSSound could not start playback for “\(trimmedName)”."
                )
            }
        }
    }
}

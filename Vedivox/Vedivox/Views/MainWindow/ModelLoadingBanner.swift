import SwiftUI

/// Top-of-window banner shown while a model load is running long enough to
/// be worth reporting, or when the warm-up failed — with a Retry button.
///
/// Before this, `modelLoadError` was written to `AppState` but never rendered
/// by any view, so an offline first run failed completely silently.
///
/// A load is a download, with real percentages, then a preparation, which
/// reports nothing: its bar runs on the time the same step took last time on
/// this Mac, and turns into a spinner with «taking longer than usual» when
/// that time has passed. Before the first measure: the step and a spinner.
struct ModelLoadingBanner: View {
    @Environment(AppState.self) private var appState

    /// Meetings whose processing failed — on a first run without network,
    /// every recording made before the models arrived.
    private var failedMeetings: [Meeting] { appState.failedMeetingsOffer.candidates(among: appState.meetings) }

    var body: some View {
        if let update = appState.libraryUpdate {
            // Before anything else: models are not even asked for until the
            // database opens.
            placed(VedivoxBanner(
                .neutral,
                title: "Updating your library…",
                message: update == .backingUp
                    ? "Making a safety copy of the database before this version changes it"
                    : "Applying this version's changes to the database — a large library takes a minute or two"
            ) {
                ProgressView().controlSize(.small)
            })
            .onAppear { Log.info("Banner appeared: library update (\(update))") }
        } else if let error = appState.modelLoadError {
            errorBanner(error)
                .onAppear { Log.info("Banner appeared: model load error") }
        } else if let first = appState.modelSteps.first {
            // Ticks while a load runs: the preparation bar moves on time alone.
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                if context.date.timeIntervalSince(first.startedAt) >= AppState.modelLoadRevealDelay {
                    loadingBanner(first, now: context.date)
                }
            }
            .onChange(of: first.stage, initial: true) { Log.info("Banner: model loading (\(first.stage.displayName))") }
        } else if appState.mergeInProgress {
            placed(VedivoxBanner(.neutral, title: "Merging meetings…") {
                ProgressView().controlSize(.small)
            })
        } else if !appState.failedMeetingsOffer.dismissed, !failedMeetings.isEmpty {
            failedBanner(failedMeetings)
                .onAppear { Log.info("Banner appeared: \(failedMeetings.count) failed meeting(s)") }
        }
    }

    private func failedBanner(_ failed: [Meeting]) -> some View {
        let names = failed.prefix(3).map { "“\($0.title)”" }.joined(separator: ", ")
            + (failed.count > 3 ? " and \(failed.count - 3) more" : "")
        return placed(VedivoxBanner(
            .warning,
            title: failed.count == 1 ? "1 meeting was not processed" : "\(failed.count) meetings were not processed",
            message: names
        ) {
            Image(systemName: "exclamationmark.triangle.fill")
        } trailing: {
            HStack(spacing: VedivoxSpace.s) {
                Button("Not Now") { appState.failedMeetingsOffer.dismissed = true }
                    .buttonStyle(.vedivoxGhost)
                Button("Reprocess") {
                    Task { await appState.reprocessFailedMeetings(failed) }
                }
                .buttonStyle(.vedivoxProminent)
                .disabled(appState.failedMeetingsOffer.isRunning)
            }
        })
    }

    private func loadingBanner(_ step: ModelLoadStep, now: Date) -> some View {
        let text = ModelLoadingText(step: step, now: now)
        return placed(VedivoxBanner(.neutral, title: text.title, message: text.message) {
            if text.fraction == nil {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: text.symbol)
            }
        } trailing: {
            if let fraction = text.fraction {
                HStack(spacing: VedivoxSpace.s) {
                    ProgressView(value: fraction).frame(width: 120)
                    if text.showsPercent {
                        Text("\(Int((fraction * 100).rounded()))%")
                            .vedivoxFont(.timecode)
                            .foregroundStyle(Color.Vedivox.fgSecondary)
                    }
                }
            }
        })
    }

    private func errorBanner(_ error: String) -> some View {
        placed(VedivoxBanner(.warning, title: "Could not load models", message: error) {
            Image(systemName: "exclamationmark.triangle.fill")
        } trailing: {
            Button("Retry") {
                Task { await appState.warmUpModel() }
            }
            .buttonStyle(.vedivoxProminent)
        })
    }

    private func placed(_ banner: some View) -> some View {
        banner
            .padding(.horizontal, VedivoxSpace.l)
            .padding(.top, VedivoxSpace.m)
    }
}

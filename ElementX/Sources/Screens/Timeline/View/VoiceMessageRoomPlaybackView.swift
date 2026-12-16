//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import DSWaveformImage
import DSWaveformImageViews
import SwiftUI

struct VoiceMessageRoomPlaybackView: View {
    @ObservedObject var playerState: AudioPlayerState
    @ScaledMetric private var waveformLineWidth = 2.0
    @ScaledMetric private var waveformLinePadding = 2.0
    @GestureState var isDragging = false
    
    /// Whether the voice message is being scanned by the content scanner, in which case
    /// the play button shows a spinner and playback isn't available (which prevents the audio file from being downloaded).
    var isScanning = false
    
    let onPlayPause: () -> Void
    let onSeek: (Double) -> Void
    let onScrubbing: (Bool) -> Void
    let onPlaybackSpeedChange: () -> Void
    
    var body: some View {
        HStack(spacing: 8) {
            VoiceMessageButton(state: buttonState,
                               size: .medium,
                               action: onPlayPause)
            VStack(spacing: 2) {
                PlaybackSpeedButton(speed: playerState.playbackSpeed,
                                    onTap: onPlaybackSpeedChange)
                Text(timeLabelContent)
                    .lineLimit(1)
                    .font(.compound.bodyXSSemibold)
                    .foregroundColor(.compound.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: true)
            }
            
            waveformView
                .waveformInteraction(isDragging: $isDragging,
                                     progress: playerState.progress,
                                     showCursor: playerState.showProgressIndicator,
                                     onSeek: onSeek)
        }
        .padding(.leading, 2)
        .padding(.trailing, 8)
        .onChange(of: isDragging) { _, newValue in
            onScrubbing(newValue)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.commonVoiceMessage)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(buttonState == .playing ? L10n.a11yPause : L10n.a11yPlay, isEnabled: buttonState != .loading)
        .accessibilityAddTraits(buttonState == .paused ? .startsMediaSession : [])
    }
    
    // MARK: - Private
    
    private var buttonState: VoiceMessageButton.State {
        isScanning ? .loading : .init(playerState.playerButtonPlaybackState)
    }
    
    private var timeLabelContent: String {
        // Display the duration if progress is 0.0
        let percent = playerState.progress > 0.0 ? playerState.progress : 1.0
        // If the duration is greater or equal 10 minutes, use the long format
        let elapsed = Date(timeIntervalSinceReferenceDate: playerState.duration * percent)
        if playerState.duration >= 600 {
            return DateFormatter.longElapsedTimeFormatter.string(from: elapsed)
        } else {
            return DateFormatter.elapsedTimeFormatter.string(from: elapsed)
        }
    }
    
    private var accessibilityValue: String {
        var components = [String]()
        
        switch buttonState {
        case .loading:
            components.append(L10n.commonLoading)
        case .playing:
            components.append(L10n.a11yPlaying)
        case .paused:
            if playerState.progress > 0 {
                components.append(L10n.a11yPaused)
            }
        }
        
        if playerState.progress > 0 {
            components.append(L10n.a11yPosition(spokenTime(playerState.duration * playerState.progress)))
        }
        components.append(L10n.a11yDuration(spokenTime(playerState.duration)))
        
        if playerState.playbackSpeed != .default {
            components.append(playerState.playbackSpeed.label)
        }
        
        return components.formatted(.list(type: .and, width: .narrow))
    }
    
    @ViewBuilder
    private var waveformView: some View {
        if let url = playerState.fileURL {
            WaveformView(audioURL: url,
                         configuration: .init(style: .striped(.init(color: .black, width: waveformLineWidth, spacing: waveformLinePadding)),
                                              verticalScalingFactor: 1.0)) {
                estimatedWaveformView
            }
            .progressMask(progress: playerState.progress)
        } else {
            estimatedWaveformView
        }
    }
    
    private var estimatedWaveformView: some View {
        EstimatedWaveformView(lineWidth: waveformLineWidth,
                              linePadding: waveformLinePadding,
                              waveform: playerState.waveform,
                              progress: playerState.progress)
    }
    
    /// Formats a time interval as spoken words, e.g. "1 minute, 5 seconds", truncated to match the visible time label.
    private func spokenTime(_ seconds: Double) -> String {
        Duration.seconds(Int(seconds.isFinite ? seconds : 0)).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}

private extension DateFormatter {
    static let elapsedTimeFormatter: DateFormatter = {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "m:ss"
        return dateFormatter
    }()
    
    static let longElapsedTimeFormatter: DateFormatter = {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "mm:ss"
        return dateFormatter
    }()
}

struct VoiceMessageRoomPlaybackView_Previews: PreviewProvider, TestablePreview {
    static let waveform = EstimatedWaveform(data: [3, 127, 400, 266, 126, 122, 373, 251, 45, 112,
                                                   334, 205, 99, 138, 397, 354, 125, 361, 199, 51,
                                                   294, 131, 19, 2, 3, 3, 1, 2, 0, 0,
                                                   0, 0, 0, 0, 0, 3])
    
    static var playerState = AudioPlayerState(id: .timelineItemIdentifier(.randomEvent),
                                              title: L10n.commonVoiceMessage,
                                              duration: 10.0,
                                              waveform: waveform,
                                              progress: 0.3)
    
    static var previews: some View {
        VoiceMessageRoomPlaybackView(playerState: playerState,
                                     onPlayPause: { },
                                     onSeek: { value in Task { await playerState.updateState(progress: value) } },
                                     onScrubbing: { _ in },
                                     onPlaybackSpeedChange: { })
            .fixedSize(horizontal: false, vertical: true)
    }
}

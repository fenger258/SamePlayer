import Foundation
import MediaPlayer
import UIKit

/// 锁屏 / 控制中心信息，以及耳机线控。
final class PXNowPlaying {
    static let shared = PXNowPlaying()

    private var activated = false

    private init() {}

    func activate() {
        guard !activated else { return }
        activated = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { _ in
            PXPlaybackManager.shared.resume()
            return .success
        }
        center.pauseCommand.addTarget { _ in
            PXPlaybackManager.shared.pause()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { _ in
            PXPlaybackManager.shared.toggle()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            PXPlaybackManager.shared.seek(to: event.positionTime)
            return .success
        }
        center.nextTrackCommand.addTarget { _ in
            PXPlaybackManager.shared.playNext()
            return .success
        }
        center.previousTrackCommand.addTarget { _ in
            PXPlaybackManager.shared.playPrevious()
            return .success
        }
    }

    func update(title: String, duration: Double, position: Double, rate: Double, artwork: String) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: rate
        ]
        if let url = URL(string: artwork), !artwork.isEmpty,
           let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

import AppdeckKit
import AVFoundation
import AVKit
import SwiftUI

struct OnboardingFilm: View {
  let language: String
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var playback = FilmPlayback()
  @State private var paused = false
  @State private var poster: NSImage?

  private let titles = ["Import an IPA", "Decrypt on your Mac", "Inspect the saved IPA"]
  private let symbols = ["doc.badge.plus", "lock.open", "eye"]
  private var chapter: Int { playback.seconds < 4.0 ? 0 : playback.seconds < 9.0 ? 1 : 2 }
  private var suffix: String { language == "de" ? "-de" : "" }

  var body: some View {
    VStack(spacing: 0) {
      Color(red: 0.98, green: 0.96, blue: 0.93)
        .aspectRatio(1.6, contentMode: .fit)
        .overlay {
          if let poster {
            Image(nsImage: poster).resizable().scaledToFit().accessibilityHidden(true)
          }
          if !reduceMotion {
            FilmSurface(player: playback.player).accessibilityHidden(true)
          }
        }
      Divider()
      HStack(spacing: 12) {
        Image(systemName: reduceMotion ? "doc.zipper" : symbols[chapter])
          .foregroundStyle(Color.accentColor).frame(width: 20).accessibilityHidden(true)
        Text(L(reduceMotion ? "From IPA to archive" : titles[chapter]))
          .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
          .contentTransition(.opacity)
        if !reduceMotion {
          Button {
            paused.toggle()
            if paused { playback.player.pause() } else { playback.player.play() }
          } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill")
              .font(.system(size: 12, weight: .semibold)).frame(width: 24, height: 24)
          }
          .buttonStyle(.bordered).buttonBorderShape(.circle)
          .accessibilityLabel(L(paused ? "Play film" : "Pause film"))
        }
      }
      .padding(.horizontal, 16).frame(minHeight: 52)
      .background(.background)
    }
    .clipShape(RoundedRectangle(cornerRadius: 16))
    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.12), lineWidth: 1) }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: chapter)
    .onAppear { syncPlayback() }
    .onChange(of: reduceMotion) { syncPlayback() }
    .onChange(of: language) { syncPlayback() }
    .onDisappear { playback.stop() }
  }

  private func syncPlayback() {
    playback.stop()
    poster = Bundle.main.url(forResource: "ArchivePoster" + suffix, withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
    paused = false
    if !reduceMotion,
      let url = Bundle.main.url(forResource: "ArchiveFilm" + suffix, withExtension: "mp4") {
      playback.start(url: url)
    }
  }
}

@Observable @MainActor private final class FilmPlayback {
  let player = AVQueuePlayer()
  var seconds: Double = 0
  private var loop: AVPlayerLooper?
  private var observer: Any?

  func start(url: URL) {
    player.isMuted = true
    loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] time in
      MainActor.assumeIsolated { self?.seconds = time.seconds }
    }
    player.play()
  }

  func stop() {
    player.pause()
    if let observer { player.removeTimeObserver(observer); self.observer = nil }
    loop?.disableLooping()
    loop = nil
    player.removeAllItems()
    seconds = 0
  }
}

private struct FilmSurface: NSViewRepresentable {
  let player: AVPlayer
  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .none
    view.videoGravity = .resizeAspect
    view.player = player
    return view
  }
  func updateNSView(_ view: AVPlayerView, context: Context) { view.player = player }
}

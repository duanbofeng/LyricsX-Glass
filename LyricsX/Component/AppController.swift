//
//  AppController.swift
//  LyricsX - https://github.com/ddddxxx/LyricsX
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import AppKit
import CXShim
import CXExtensions
import LyricsService
import MusicPlayer
import OpenCC
import Regex

class AppController: NSObject {
    
    static let shared = AppController()
    
    let lyricsManager = LyricsProviders.Group()
    
    @Published var currentLyrics: Lyrics? {
        willSet {
            willChangeValue(forKey: "lyricsOffset")
            currentLineIndex = nil
        }
        didSet {
            didChangeValue(forKey: "lyricsOffset")
            scheduleCurrentLineCheck()
        }
    }
    
    @Published var currentLineIndex: Int?
    
    private struct TrackKey: Equatable {
        let id: String
        let title: String
        let artist: String
        let player: String
    }

    private var playerTrackKey: TrackKey? {
        guard let track = selectedPlayer.currentTrack else { return nil }
        return TrackKey(id: track.id, title: track.title ?? "", artist: track.artist ?? "",
                        player: String(describing: selectedPlayer.name))
    }

    private var loadedTrack: TrackKey?
    private var requestGeneration = UUID()
    private let trackMonitor = DispatchSource.makeTimerSource(queue: .lyricsDisplay)
    private var retryWork: DispatchWorkItem?
    private var searchRequest: LyricsSearchRequest?
    var searchCanceller: Cancellable?
    
    private var cancelBag = Set<AnyCancellable>()
    
    @objc dynamic var lyricsOffset: Int {
        get {
            return currentLyrics?.offset ?? 0
        }
        set {
            currentLyrics?.offset = newValue
            currentLyrics?.metadata.needsPersist = true
            scheduleCurrentLineCheck()
        }
    }
    
    private override init() {
        super.init()
        selectedPlayer.currentTrackWillChange
            .signal()
            .receive(on: DispatchQueue.lyricsDisplay.cx)
            .invoke(AppController.currentTrackChanged, weaklyOn: self)
            .store(in: &cancelBag)
        selectedPlayer.playbackStateWillChange
            .signal()
            .receive(on: DispatchQueue.lyricsDisplay.cx)
            .invoke(AppController.scheduleCurrentLineCheck, weaklyOn: self)
            .store(in: &cancelBag)
        
        workspaceNC.cx.publisher(for: NSWorkspace.didTerminateApplicationNotification, object: nil)
            .sink { n in
                let bundleID = (n.userInfo![NSWorkspace.applicationUserInfoKey] as! NSRunningApplication).bundleIdentifier
                if defaults[.launchAndQuitWithPlayer], (selectedPlayer.designatedPlayer as? MusicPlayers.Scriptable)?.playerBundleID == bundleID {
                    NSApplication.shared.terminate(nil)
                }
            }.store(in: &cancelBag)
        // Will-change notifications can arrive while the old track is still visible.
        // Reconcile the final metadata even when the player sends no second event.
        trackMonitor.schedule(deadline: .now(), repeating: .seconds(4), leeway: .seconds(1))
        trackMonitor.setEventHandler { [weak self] in self?.currentTrackChanged() }
        trackMonitor.resume()
    }

    func retryMissingLyrics() {
        DispatchQueue.lyricsDisplay.async {
            guard self.currentLyrics == nil else { return }
            self.loadCurrentTrack()
        }
    }
    
    var currentLineCheckSchedule: Cancellable?
    func scheduleCurrentLineCheck() {
        currentLineCheckSchedule?.cancel()
        guard let lyrics = currentLyrics else {
            return
        }
        let playbackState = MusicPlayers.Selected.shared.playbackState
        let playbackTime = playbackState.time
        let (index, next) = lyrics[playbackTime + lyrics.adjustedTimeDelay]
        if currentLineIndex != index {
            currentLineIndex = index
        }
        if let next = next, playbackState.isPlaying {
            let dt = lyrics.lines[next].position - playbackTime - lyrics.adjustedTimeDelay
            let q = DispatchQueue.lyricsDisplay.cx
            currentLineCheckSchedule = q.schedule(after: q.now.advanced(by: .seconds(dt)), interval: .seconds(42), tolerance: .milliseconds(20)) { [unowned self] in
                self.scheduleCurrentLineCheck()
            }
        }
    }
    
    func writeToiTunes(overwrite: Bool) {
        guard selectedPlayer.name == .appleMusic,
            let currentLyrics = currentLyrics,
            let sbTrack = selectedPlayer.currentTrack?.originalTrack,
            overwrite || (sbTrack.value(forKey: "lyrics") as! String?)?.isEmpty != false else {
            return
        }
        let content = currentLyrics.lines.map { line -> String in
            var content = line.content
            if let converter = ChineseConverter.shared {
                content = converter.convert(content)
            }
            if defaults[.writeiTunesWithTranslation] {
                // TODO: tagged translation
                let code = currentLyrics.metadata.translationLanguages.first
                if var translation = line.attachments[.translation(languageCode: code)] {
                    if let converter = ChineseConverter.shared {
                        translation = converter.convert(translation)
                    }
                    content += "\n" + translation
                }
            }
            return content
        }.joined(separator: "\n")
        // swiftlint:disable:next force_try
        let regex = Regex(#"\n{3,}"# as StaticString)
        let replaced = content.replacingMatches(of: regex, with: "\n\n")
        sbTrack.setValue(replaced, forKey: "lyrics")
    }
    
    func currentTrackChanged() {
        guard playerTrackKey != loadedTrack else { return }
        loadCurrentTrack()
    }

    private func loadCurrentTrack() {
        loadedTrack = playerTrackKey
        requestGeneration = UUID()
        searchRequest = nil
        retryWork?.cancel()
        retryWork = nil
        if currentLyrics?.metadata.needsPersist == true {
            currentLyrics?.persist()
        }
        currentLyrics = nil
        currentLineIndex = nil
        searchCanceller?.cancel()
        guard let track = selectedPlayer.currentTrack else {
            return
        }
        // FIXME: deal with optional value
        let title = track.title ?? ""
        let artist = track.artist ?? ""
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        guard !defaults[.noSearchingTrackIds].contains(track.id) else {
            return
        }
        
        var candidateLyricsURL: [(URL, Bool, Bool)] = []  // (fileURL, isSecurityScoped, needsSearching)
        
        if defaults[.loadLyricsBesideTrack] {
            if let fileName = track.fileURL?.deletingPathExtension() {
                candidateLyricsURL += [
                    (fileName.appendingPathExtension("lrcx"), false, false),
                    (fileName.appendingPathExtension("lrc"), false, false)
                ]
            }
        }
        let (url, security) = defaults.lyricsSavingPath()
        let titleForReading = title.replacingOccurrences(of: "/", with: ":")
        let artistForReading = artist.replacingOccurrences(of: "/", with: ":")
        let fileName = url.appendingPathComponent("\(titleForReading) - \(artistForReading)")
        candidateLyricsURL += [
            (fileName.appendingPathExtension("lrcx"), security, false),
            (fileName.appendingPathExtension("lrc"), security, true)
        ]
        
        for (url, security, needsSearching) in candidateLyricsURL {
            if security {
                guard url.startAccessingSecurityScopedResource() else {
                    continue
                }
            }
            defer {
                if security {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            
            if let lrcContents = try? String(contentsOf: url, encoding: String.Encoding.utf8),
                let lyrics = Lyrics(lrcContents) {
                lyrics.metadata.localURL = url
                lyrics.metadata.title = title
                lyrics.metadata.artist = artist
                lyrics.filtrate()
                guard hasDisplayableLine(lyrics) else { continue }
                lyrics.recognizeLanguage()
                currentLyrics = lyrics
                if needsSearching {
                    break
                } else {
                    return
                }
            }
        }
        
        #if IS_FOR_MAS
            guard defaults[.isInMASReview] == false else {
                return
            }
            checkForMASReview()
        #endif
        
        if let album = track.album, defaults[.noSearchingAlbumNames].contains(album) {
            return
        }
        
        let duration = track.duration ?? 0
        let req = LyricsSearchRequest(searchTerm: .info(title: title, artist: artist), duration: duration, limit: 5)
        searchRequest = req
        startSearch(req, generation: requestGeneration, attempt: 0)
    }

    private func mayAcceptResult(_ generation: UUID) -> Bool {
        guard generation == requestGeneration, let key = loadedTrack, key == playerTrackKey,
              !defaults[.noSearchingTrackIds].contains(key.id) else { return false }
        return selectedPlayer.currentTrack?.album.map { !defaults[.noSearchingAlbumNames].contains($0) } ?? true
    }

    private func hasDisplayableLine(_ lyrics: Lyrics) -> Bool {
        return lyrics.lines.contains { $0.enabled && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func startSearch(_ req: LyricsSearchRequest, generation: UUID, attempt: Int) {
        guard mayAcceptResult(generation) else { return }
        searchCanceller = lyricsManager.lyricsPublisher(request: req)
            .timeout(.seconds(10), scheduler: DispatchQueue.lyricsDisplay.cx)
            .receive(on: DispatchQueue.lyricsDisplay.cx)
            .sink(receiveCompletion: { [unowned self] _ in
                guard self.mayAcceptResult(generation) else { return }
                if self.currentLyrics == nil {
                    let delays = [2, 8, 30]
                    guard attempt < delays.count else { return }
                    let retry = DispatchWorkItem { [weak self] in
                        guard let self = self, self.currentLyrics == nil else { return }
                        self.startSearch(req, generation: generation, attempt: attempt + 1)
                    }
                    self.retryWork = retry
                    DispatchQueue.lyricsDisplay.asyncAfter(deadline: .now() + .seconds(delays[attempt]), execute: retry)
                    return
                }
                if defaults[.writeToiTunesAutomatically] {
                    self.writeToiTunes(overwrite: true)
                }
            }, receiveValue: { [unowned self] lyrics in
                guard self.mayAcceptResult(generation) else { return }
                self.lyricsReceived(lyrics: lyrics)
            })
    }
    
    // MARK: LyricsSourceDelegate
    
    func lyricsReceived(lyrics: Lyrics) {
        guard let req = searchRequest,
            lyrics.metadata.request == req,
            let track = selectedPlayer.currentTrack else {
            return
        }
        if defaults[.strictSearchEnabled] && !lyrics.isMatched() {
            return
        }
        lyrics.filtrate()
        guard hasDisplayableLine(lyrics) else { return }
        if let current = currentLyrics, current.quality >= lyrics.quality {
            return
        }
        lyrics.associateWithTrack(track)
        lyrics.recognizeLanguage()
        lyrics.metadata.needsPersist = true
        currentLyrics = lyrics
    }
}

extension AppController {
    
    func importLyrics(_ lyricsString: String) throws {
        guard let lrc = Lyrics(lyricsString) else {
            let errorInfo = [
                NSLocalizedDescriptionKey: "Invalid lyric file",
                NSLocalizedRecoverySuggestionErrorKey: "Please try another one."
            ]
            let error = NSError(domain: lyricsXErrorDomain, code: 0, userInfo: errorInfo)
            throw error
        }
        guard let track = selectedPlayer.currentTrack else {
            let errorInfo = [
                NSLocalizedDescriptionKey: "No music playing",
                NSLocalizedRecoverySuggestionErrorKey: "Play a music and try again."
            ]
            let error = NSError(domain: lyricsXErrorDomain, code: 0, userInfo: errorInfo)
            throw error
        }
        lrc.metadata.title = track.title
        lrc.metadata.artist = track.artist
        lrc.filtrate()
        lrc.recognizeLanguage()
        lrc.metadata.needsPersist = true
        currentLyrics = lrc
        if let index = defaults[.noSearchingTrackIds].firstIndex(of: track.id) {
            defaults[.noSearchingTrackIds].remove(at: index)
        }
        if let index = defaults[.noSearchingAlbumNames].firstIndex(of: track.album ?? "") {
            defaults[.noSearchingAlbumNames].remove(at: index)
        }
    }
}

import Foundation

/// Resolved (concrete) UI language after applying the `.system` preference.
enum ResolvedLanguage { case zh, en }

extension Preferences {
    /// All zh-* system variants intentionally collapse to Traditional Chinese (zh_TW) — Taiwan-focused app.
    var effectiveLanguage: ResolvedLanguage {
        switch language {
        case .zh: return .zh
        case .en: return .en
        case .system:
            return (Locale.preferredLanguages.first ?? "en").hasPrefix("zh") ? .zh : .en
        }
    }
}

/// Bilingual string table. Every UI string goes through here — never hardcode.
enum L10n {
    enum Key: CaseIterable {
        case recordFullScreen, recordWindow, recordRegion
        case hotkeyHint
        case recentRecording, applyZoom, revealInFinder
        case zoomRendering, zoomFailed, retry
        case settings, quit
        case statusTooltipIdle, statusTooltipRecording
        case tabGeneral, tabRecording, tabZoom, tabShortcuts, tabAbout
        case designerLabel, checkUpdate, upToDate, autoCheckUpdate
        case languageLabel, langSystem, langZh, langEn
        case saveLocation, choose
        case showPanelAfterStop
        case frameRate, systemAudio, microphone
        case zoomScaleLabel, zoomHoldLabel, zoomSmoothingLabel, resetDefaults
        case shortcutRecord, shortcutManualZoom, shortcutFieldHint, shortcutConflict
        case settingsTitle
        case aboutApp
        case editZoom, zoomEditorTitle, segmentClick, segmentManual
        case renderButton, noKeyframes, segmentToEnd
        case playPauseHint, noSelection
        case countdownToggle
        case deleteSegment
    }

    /// Translate using the current preference (formats args if given).
    static func t(_ key: Key, _ args: CVarArg...) -> String {
        formatted(key, Preferences.shared.effectiveLanguage, args: args)
    }

    /// Translate `key` in `lang`, substituting format args.
    static func formatted(_ key: Key, _ lang: ResolvedLanguage, _ args: CVarArg...) -> String {
        formatted(key, lang, args: args)
    }

    static func formatted(_ key: Key, _ lang: ResolvedLanguage, args: [CVarArg]) -> String {
        let fmt = string(key, lang)
        #if DEBUG
        assert(args.count == Self.specifierCount(fmt),
               "L10n arg mismatch for \(key): template needs \(Self.specifierCount(fmt)) args, got \(args.count)")
        #endif
        return args.isEmpty ? fmt : String(format: fmt, arguments: args)
    }

    #if DEBUG
    /// Number of format specifiers in `fmt` ("%" not part of an escaped "%%").
    private static func specifierCount(_ fmt: String) -> Int {
        var count = 0
        var i = fmt.startIndex
        while i < fmt.endIndex {
            if fmt[i] == "%" {
                let next = fmt.index(after: i)
                if next < fmt.endIndex, fmt[next] == "%" {
                    i = fmt.index(after: next) // skip escaped "%%"
                    continue
                }
                count += 1
            }
            i = fmt.index(after: i)
        }
        return count
    }
    #endif

    static func string(_ key: Key, _ lang: ResolvedLanguage) -> String {
        lang == .zh ? zh(key) : en(key)
    }

    /// Relative-time formatter matching the UI language ("2 分鐘前" / "2 minutes ago").
    static func relativeFormatter() -> RelativeDateTimeFormatter {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: Preferences.shared.effectiveLanguage == .zh ? "zh_TW" : "en_US")
        return f
    }

    // Exhaustive switches (not dictionaries) so adding a Key case is a compile
    // error until BOTH languages provide a translation.
    private static func zh(_ key: Key) -> String {
        switch key {
        case .recordFullScreen: return "全螢幕"
        case .recordWindow: return "視窗"
        case .recordRegion: return "區域"
        case .hotkeyHint: return "%@ 隨時開錄 / 停止全螢幕錄影"
        case .recentRecording: return "最近錄影"
        case .applyZoom: return "Auto-Zoom"
        case .revealInFinder: return "在 Finder 顯示"
        case .zoomRendering: return "Auto-Zoom 算圖中… %ld%%"
        case .zoomFailed: return "算圖失敗"
        case .retry: return "重試"
        case .settings: return "設定…"
        case .quit: return "結束 Purrcast"
        case .statusTooltipIdle: return "Purrcast — 點一下開啟面板"
        case .statusTooltipRecording: return "錄影中 — 點一下停止"
        case .tabGeneral: return "一般"
        case .tabRecording: return "錄影"
        case .tabZoom: return "Zoom"
        case .tabShortcuts: return "快捷鍵"
        case .tabAbout: return "關於"
        case .designerLabel: return "設計者 zhiii0x"
        case .checkUpdate: return "檢查更新"
        case .upToDate: return "已是最新版"
        case .autoCheckUpdate: return "自動檢查更新"
        case .languageLabel: return "語言"
        case .langSystem: return "跟隨系統"
        case .langZh: return "中文"
        case .langEn: return "English"
        case .saveLocation: return "儲存位置"
        case .choose: return "選擇…"
        case .showPanelAfterStop: return "停止錄影後顯示面板"
        case .frameRate: return "影格率"
        case .systemAudio: return "系統音訊"
        case .microphone: return "麥克風"
        case .zoomScaleLabel: return "放大倍率"
        case .zoomHoldLabel: return "停留時間"
        case .zoomSmoothingLabel: return "緩動平滑"
        case .resetDefaults: return "還原預設值"
        case .shortcutRecord: return "開始 / 停止錄影"
        case .shortcutManualZoom: return "手動縮放(錄影中)"
        case .shortcutFieldHint: return "點擊欄位後按新組合鍵即可更換"
        case .shortcutConflict: return "已被占用"
        case .settingsTitle: return "Purrcast 設定"
        case .aboutApp: return "關於 Purrcast"
        case .editZoom: return "編輯 Zoom…"
        case .zoomEditorTitle: return "Zoom 編輯"
        case .segmentClick: return "點擊"
        case .segmentManual: return "手動"
        case .renderButton: return "Render"
        case .noKeyframes: return "這支錄影沒有 zoom 標記"
        case .segmentToEnd: return "結尾"
        case .playPauseHint: return "空白鍵 播放/暫停 · 點時間軸跳播"
        case .noSelection: return "點時間軸色塊選取段落"
        case .countdownToggle: return "開始前倒數 3 秒"
        case .deleteSegment: return "刪除這個 zoom 點(⌫)"
        }
    }

    private static func en(_ key: Key) -> String {
        switch key {
        case .recordFullScreen: return "Screen"
        case .recordWindow: return "Window"
        case .recordRegion: return "Region"
        case .hotkeyHint: return "%@ to start / stop full-screen recording"
        case .recentRecording: return "Recent Recording"
        case .applyZoom: return "Auto-Zoom"
        case .revealInFinder: return "Reveal in Finder"
        case .zoomRendering: return "Rendering Auto-Zoom… %ld%%"
        case .zoomFailed: return "Render failed"
        case .retry: return "Retry"
        case .settings: return "Settings…"
        case .quit: return "Quit Purrcast"
        case .statusTooltipIdle: return "Purrcast — click to open the panel"
        case .statusTooltipRecording: return "Recording — click to stop"
        case .tabGeneral: return "General"
        case .tabRecording: return "Recording"
        case .tabZoom: return "Zoom"
        case .tabShortcuts: return "Shortcuts"
        case .tabAbout: return "About"
        case .designerLabel: return "Designed by zhiii0x"
        case .checkUpdate: return "Check for Updates"
        case .upToDate: return "Up to date"
        case .autoCheckUpdate: return "Check for updates automatically"
        case .languageLabel: return "Language"
        case .langSystem: return "System"
        case .langZh: return "中文"
        case .langEn: return "English"
        case .saveLocation: return "Save Location"
        case .choose: return "Choose…"
        case .showPanelAfterStop: return "Show panel after stopping"
        case .frameRate: return "Frame Rate"
        case .systemAudio: return "System Audio"
        case .microphone: return "Microphone"
        case .zoomScaleLabel: return "Zoom scale"
        case .zoomHoldLabel: return "Hold duration"
        case .zoomSmoothingLabel: return "Smoothing"
        case .resetDefaults: return "Reset Defaults"
        case .shortcutRecord: return "Start / Stop Recording"
        case .shortcutManualZoom: return "Manual zoom (while recording)"
        case .shortcutFieldHint: return "Click a field, then press the new key combo"
        case .shortcutConflict: return "In use"
        case .settingsTitle: return "Purrcast Settings"
        case .aboutApp: return "About Purrcast"
        case .editZoom: return "Edit Zoom…"
        case .zoomEditorTitle: return "Zoom Editor"
        case .segmentClick: return "Click"
        case .segmentManual: return "Manual"
        case .renderButton: return "Render"
        case .noKeyframes: return "No zoom keyframes in this recording"
        case .segmentToEnd: return "end"
        case .playPauseHint: return "Space to play/pause · click the timeline to seek"
        case .noSelection: return "Click a timeline block to select a segment"
        case .countdownToggle: return "Count down 3s before starting"
        case .deleteSegment: return "Delete this zoom point (⌫)"
        }
    }
}

import Foundation

/// Resolved (concrete) UI language after applying the `.system` preference.
enum ResolvedLanguage { case zh, en }

extension Preferences {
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
        case tabGeneral, tabRecording, tabZoom, tabShortcuts
        case languageLabel, langSystem, langZh, langEn
        case saveLocation, choose
        case showPanelAfterStop
        case frameRate, systemAudio, microphone
        case zoomScaleLabel, zoomHoldLabel, zoomSmoothingLabel, resetDefaults
        case shortcutRecord, shortcutManualZoom, shortcutFieldHint, shortcutConflict
        case settingsTitle
    }

    /// Translate using the current preference (formats args if given).
    static func t(_ key: Key, _ args: CVarArg...) -> String {
        let fmt = string(key, Preferences.shared.effectiveLanguage)
        return args.isEmpty ? fmt : String(format: fmt, arguments: args)
    }

    static func string(_ key: Key, _ lang: ResolvedLanguage) -> String {
        (lang == .zh ? zh[key] : en[key]) ?? ""
    }

    /// Relative-time formatter matching the UI language ("2 分鐘前" / "2 minutes ago").
    static func relativeFormatter() -> RelativeDateTimeFormatter {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: Preferences.shared.effectiveLanguage == .zh ? "zh_TW" : "en_US")
        return f
    }

    private static let zh: [Key: String] = [
        .recordFullScreen: "全螢幕", .recordWindow: "視窗", .recordRegion: "區域",
        .hotkeyHint: "%@ 隨時開錄 / 停止全螢幕錄影",
        .recentRecording: "最近錄影", .applyZoom: "套用 Auto-Zoom", .revealInFinder: "在 Finder 顯示",
        .zoomRendering: "Auto-Zoom 算圖中… %d%%", .zoomFailed: "算圖失敗", .retry: "重試",
        .settings: "設定…", .quit: "結束 ScreenMac",
        .statusTooltipIdle: "ScreenMac — 點一下開啟面板",
        .statusTooltipRecording: "錄影中 — 點一下停止",
        .tabGeneral: "一般", .tabRecording: "錄影", .tabZoom: "Zoom", .tabShortcuts: "快捷鍵",
        .languageLabel: "語言", .langSystem: "跟隨系統", .langZh: "中文", .langEn: "English",
        .saveLocation: "儲存位置", .choose: "選擇…",
        .showPanelAfterStop: "停止錄影後顯示面板",
        .frameRate: "影格率", .systemAudio: "系統音訊", .microphone: "麥克風",
        .zoomScaleLabel: "放大倍率", .zoomHoldLabel: "停留時間",
        .zoomSmoothingLabel: "緩動平滑", .resetDefaults: "還原預設值",
        .shortcutRecord: "開始 / 停止錄影", .shortcutManualZoom: "手動縮放(錄影中)",
        .shortcutFieldHint: "點擊欄位後按新組合鍵即可更換", .shortcutConflict: "已被占用",
        .settingsTitle: "ScreenMac 設定"
    ]

    private static let en: [Key: String] = [
        .recordFullScreen: "Screen", .recordWindow: "Window", .recordRegion: "Region",
        .hotkeyHint: "%@ to start / stop full-screen recording",
        .recentRecording: "Recent Recording", .applyZoom: "Apply Auto-Zoom", .revealInFinder: "Reveal in Finder",
        .zoomRendering: "Rendering Auto-Zoom… %d%%", .zoomFailed: "Render failed", .retry: "Retry",
        .settings: "Settings…", .quit: "Quit ScreenMac",
        .statusTooltipIdle: "ScreenMac — click to open the panel",
        .statusTooltipRecording: "Recording — click to stop",
        .tabGeneral: "General", .tabRecording: "Recording", .tabZoom: "Zoom", .tabShortcuts: "Shortcuts",
        .languageLabel: "Language", .langSystem: "System", .langZh: "中文", .langEn: "English",
        .saveLocation: "Save Location", .choose: "Choose…",
        .showPanelAfterStop: "Show panel after stopping",
        .frameRate: "Frame Rate", .systemAudio: "System Audio", .microphone: "Microphone",
        .zoomScaleLabel: "Zoom scale", .zoomHoldLabel: "Hold duration",
        .zoomSmoothingLabel: "Smoothing", .resetDefaults: "Reset Defaults",
        .shortcutRecord: "Start / Stop Recording", .shortcutManualZoom: "Manual zoom (while recording)",
        .shortcutFieldHint: "Click a field, then press the new key combo", .shortcutConflict: "In use",
        .settingsTitle: "ScreenMac Settings"
    ]
}

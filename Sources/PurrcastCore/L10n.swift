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
        case onboardingTitle, onboardingBack, onboardingNext, onboardingStart, obReplay
        case obWelcomeTitle, obWelcomeBody
        case obPermissionsTitle, obPermissionsBody
        case obScreenPermission, obMicPermission
        case obStatusGranted, obStatusDenied, obStatusNotAsked
        case obStatusChecking, obStatusStale, obStaleHint
        case obGrantScreen, obAllowMic, obRelaunch, obRelaunchHint
        case obRecordTitle, obRecordBody
        case obZoomTitle, obZoomBody
        case obStudioTitle, obStudioBody
        case obDoneTitle, obDoneBody, obManualLink
        case installMoveTitle, installMoveBody, installMoveAction, installMoveLater
        case installMoveFailed, ok
        case installExistsTitle, installExistsBody, installReplace, installOpenExisting
        case tabPermissions, permSettingsHint
        case permTitle, permScreenNeededBody, permScreenStaleBody, permMicDeniedBody
        case permOpenSettings, permCancel, permRecordWithoutMic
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
        case .onboardingTitle: return "功能導覽"
        case .onboardingBack: return "上一步"
        case .onboardingNext: return "下一步"
        case .onboardingStart: return "開始使用"
        case .obReplay: return "功能導覽"
        case .obWelcomeTitle: return "歡迎使用 Purrcast"
        case .obWelcomeBody: return "住在選單列的錄影貓:錄螢幕、自動變焦、匯出分享——全部在你的 Mac 上完成。"
        case .obPermissionsTitle: return "先把權限準備好"
        case .obPermissionsBody: return "螢幕錄製是必要權限;麥克風只在要收音時需要。"
        case .obScreenPermission: return "螢幕錄製"
        case .obMicPermission: return "麥克風"
        case .obStatusGranted: return "已授權"
        case .obStatusDenied: return "未授權"
        case .obStatusNotAsked: return "尚未詢問"
        case .obStatusChecking: return "檢查中…"
        case .obStatusStale: return "已授權但未生效"
        case .obStaleHint: return "重新啟動後仍未生效?到系統設定把 Purrcast 關掉再開。"
        case .obGrantScreen: return "前往授權"
        case .obAllowMic: return "允許"
        case .obRelaunch: return "重新啟動 Purrcast"
        case .obRelaunchHint: return "授權後要重新啟動才會生效。"
        case .obRecordTitle: return "三種來源,一顆熱鍵"
        case .obRecordBody: return "面板可錄全螢幕、視窗或區域;在任何地方按 %@ 直接開錄。開始前會倒數 3-2-1,點選單列計時器即可停止。"
        case .obZoomTitle: return "點擊就是運鏡"
        case .obZoomBody: return "錄影中的每次點擊都會記錄成關鍵影格——游標處會有漣漪確認,而且不會被錄進影片。按一下 %@ 推近並停留(角落顯示倍率徽章),再按一下拉遠。原始檔永遠不動。"
        case .obStudioTitle: return "Zoom Studio 精修"
        case .obStudioBody: return "即時預覽變焦效果;時間軸上圓點是點擊、色塊是手動變焦,逐段調整啟用/倍率/停留,不要的點按 ⌫ 刪除,再 Render 成 MOV、MP4 或 GIF。"
        case .obDoneTitle: return "準備好了!"
        case .obDoneBody: return "隨時按 %@ 開錄、%@ 手動變焦。想重看這份導覽,到 設定 ▸ 關於。"
        case .obManualLink: return "使用手冊"
        case .installMoveTitle: return "請先把 Purrcast 移到「應用程式」"
        case .installMoveBody: return """
            Purrcast 目前是從一個唯讀的臨時位置執行(macOS 的 App Translocation \
            保護機制),這個位置每次開啟都會變。因此你在「系統設定」給的螢幕錄影權限\
            下次開啟時就對不上,才會一直重複要求授權。
            移到「應用程式」資料夾後就會正常記住授權。
            """
        case .installMoveAction: return "移到「應用程式」並重新開啟"
        case .installMoveLater: return "稍後再說"
        case .installMoveFailed: return "無法移到「應用程式」"
        case .ok: return "好"
        case .installExistsTitle: return "「應用程式」裡已經有 Purrcast"
        case .installExistsBody: return
            "如果你剛下載的是新版本,選「取代」;舊版會移到垃圾桶,可以還原。"
        case .installReplace: return "取代並重新開啟"
        case .installOpenExisting: return "開啟已安裝的版本"
        case .tabPermissions: return "權限"
        case .permSettingsHint: return
            "螢幕錄影是必要的;麥克風只有在「錄影 ▸ 麥克風」開啟時才需要。狀態會即時更新。"
        case .permTitle: return "還不能開始錄影"
        case .permScreenNeededBody: return
            "Purrcast 需要「螢幕錄影」權限。到系統設定勾選 Purrcast,然後重新啟動 Purrcast。"
        case .permScreenStaleBody: return
            "「螢幕錄影」已經授權,但目前沒有生效——macOS 更新或 app 重新安裝後常發生。重新啟動 Purrcast 就會恢復。"
        case .permMicDeniedBody: return
            "麥克風沒有授權,這次錄影不會有你的聲音(畫面和系統音效不受影響)。"
        case .permOpenSettings: return "開啟系統設定"
        case .permCancel: return "取消"
        case .permRecordWithoutMic: return "不錄麥克風,繼續"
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
        case .onboardingTitle: return "Feature Tour"
        case .onboardingBack: return "Back"
        case .onboardingNext: return "Next"
        case .onboardingStart: return "Get Started"
        case .obReplay: return "Feature Tour"
        case .obWelcomeTitle: return "Welcome to Purrcast"
        case .obWelcomeBody: return "The recording cat in your menu bar: capture, auto-zoom, export — all on your Mac."
        case .obPermissionsTitle: return "Set up permissions"
        case .obPermissionsBody: return "Screen Recording is required; Microphone only if you want voice-over."
        case .obScreenPermission: return "Screen Recording"
        case .obMicPermission: return "Microphone"
        case .obStatusGranted: return "Granted"
        case .obStatusDenied: return "Not granted"
        case .obStatusNotAsked: return "Not asked yet"
        case .obStatusChecking: return "Checking…"
        case .obStatusStale: return "Granted but not active"
        case .obStaleHint: return "Still not active after a relaunch? Toggle Purrcast off and on in System Settings."
        case .obGrantScreen: return "Grant…"
        case .obAllowMic: return "Allow"
        case .obRelaunch: return "Relaunch Purrcast"
        case .obRelaunchHint: return "Grants take effect after a relaunch."
        case .obRecordTitle: return "Three sources, one hotkey"
        case .obRecordBody: return "Record the full screen, a window, or a region from the panel — or press %@ anywhere. A 3-2-1 countdown runs first; click the menu-bar timer to stop."
        case .obZoomTitle: return "Clicks become camera moves"
        case .obZoomBody: return "Every click while recording logs a keyframe — a ripple at the cursor confirms it, invisible to the video. Tap %@ to zoom and stay (a scale badge shows in the corner); tap again to zoom out. The original file is never touched."
        case .obStudioTitle: return "Fine-tune in Zoom Studio"
        case .obStudioBody: return "Preview zooms live. On the timeline, dots are clicks and blocks are manual zooms — tune enable, scale, and hold per segment, delete unwanted points with ⌫, then render MOV, MP4, or GIF."
        case .obDoneTitle: return "You're all set!"
        case .obDoneBody: return "Press %@ to record, %@ for manual zoom. Replay this tour from Settings ▸ About."
        case .obManualLink: return "User Manual"
        case .installMoveTitle: return "Move Purrcast to Applications first"
        case .installMoveBody: return """
            Purrcast is running from a read-only temporary copy (macOS App \
            Translocation). That location changes every launch, so the Screen \
            Recording permission you grant in System Settings never matches the \
            next launch — which is why Purrcast keeps asking for it.
            Moving it to your Applications folder makes the permission stick.
            """
        case .installMoveAction: return "Move to Applications & Relaunch"
        case .installMoveLater: return "Not Now"
        case .installMoveFailed: return "Couldn’t move to Applications"
        case .ok: return "OK"
        case .installExistsTitle: return "Purrcast is already in Applications"
        case .installExistsBody: return
            "If you just downloaded a newer version, choose Replace — the old one goes to the Trash, so it stays recoverable."
        case .installReplace: return "Replace & Relaunch"
        case .installOpenExisting: return "Open the Installed Copy"
        case .tabPermissions: return "Permissions"
        case .permSettingsHint: return
            "Screen Recording is required. The microphone is only needed when Recording ▸ Microphone is on. Status updates live."
        case .permTitle: return "Can’t start recording yet"
        case .permScreenNeededBody: return
            "Purrcast needs Screen Recording permission. Enable Purrcast in System Settings, then relaunch Purrcast."
        case .permScreenStaleBody: return
            "Screen Recording is granted but isn’t active right now — common after a macOS update or reinstalling the app. Relaunching Purrcast restores it."
        case .permMicDeniedBody: return
            "Microphone access is denied, so this recording won’t include your voice. Video and system audio are unaffected."
        case .permOpenSettings: return "Open System Settings"
        case .permCancel: return "Cancel"
        case .permRecordWithoutMic: return "Record Without Mic"
        }
    }
}

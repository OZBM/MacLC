/*****************************************************************************
 * MacLCSettingsCatalog.swift: complete catalog of MacLC settings and defaults
 *****************************************************************************
 * Copyright (C) 2026 Hazen Studio
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation; either version 2.1 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

/* Replaces the option definitions scattered across MacLCGeneralSettingsViewController,
 * MacLCPlaybackSettingsViewController, MacLCVideoSettingsViewController,
 * MacLCHDRSettingsViewController, MacLCUpscalingSettingsViewController,
 * MacLCAudioSettingsViewController, MacLCSubtitlesSettingsViewController,
 * MacLCInterfaceSettingsViewController, MacLCShortcutsSettingsViewController,
 * VLCSimplePrefsController, and UI/SimplePreferences.xib.
 * Every SettingDescriptor.id is the real core option name or defaults key. */

import Foundation

public enum MacLCSettingsCatalog {

    /// Every user-facing settings section in display order.
    public static let sections: [SettingSection] = [
        generalSection,
        interfaceSection,
        playbackSection,
        videoSection,
        hdrSection,
        upscalingSection,
        audioSection,
        subtitlesSection,
        inputAndCodecsSection,
        shortcutsSection,
    ].map { section in
        var localizedSection = section
        localizedSection.title = localized(section.title)
        localizedSection.groups = section.groups.map { group in
            var localizedGroup = group
            localizedGroup.title = group.title.map(localized)
            localizedGroup.settings = group.settings.map { setting in
                var localizedSetting = setting
                localizedSetting.title = localized(setting.title)
                localizedSetting.help = setting.help.map(localized)
                if case let .choice(choices) = setting.kind {
                    localizedSetting.kind = .choice(choices.map { choice in
                        .init(value: choice.value, label: localized(choice.label))
                    })
                }
                return localizedSetting
            }
            return localizedGroup
        }
        return localizedSection
    }

    nonisolated private static func localized(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: nil, table: "Settings")
    }

    /// Default value for every option in `sections`, used when a backend has no
    /// explicit stored value yet or when resetting a single shortcut.
    /// Options the screen shows in percent while the core counts on another
    /// scale: core value = shown value × factor (auhal: 256 is 100 %; the
    /// subtitle opacities run to 255).
    public static let coreScale: [String: Double] = [
        "auhal-volume": 2.56, "freetype-opacity": 2.55, "freetype-shadow-opacity": 2.55,
    ]

    /// Options only the macOS plugin registers: never handed to libvlc_new.
    public static func isPluginOnly(_ id: String) -> Bool {
        id.hasPrefix("macosx") || id.hasPrefix("maclc-hdr-")
    }

    public static let defaultValues: [String: SettingValue] = [
        // General
        "language": .string("auto"),
        "MacLCAppearanceMode": .string("system"),
        "macosx-icon-change": .bool(true),
        "macosx-continue-playback": .string("0"),
        "macosx-recentitems": .bool(true),
        "macosx-autoload-extensions": .bool(true),
        "metadata-network-access": .bool(false),
        "SUEnableAutomaticChecks": .bool(true),

        // Interface
        "macosx-statusicon": .bool(true),
        "macosx-mediakeys": .bool(true),
        "macosx-appleremote": .bool(true),
        "macosx-appleremote-sysvol": .bool(false),
        "macosx-appleremote-prevnext": .bool(false),
        "macosx-control-itunes": .string("1"),
        "VLCDisplayTrackNumberPlayQueueKey": .bool(false),
        "VLCPlaybackEndViewEnabledKey": .bool(true),
        "control-growl": .bool(false),
        "MacLCSupportPromptEnabled": .bool(true),
        "extraintf-http": .bool(false),
        "http-password": .string(""),

        // Playback
        "rate": .double(1.0),
        "input-fast-seek": .bool(false),
        "playlist-autostart": .bool(true),
        "macosx-load-folder-files": .bool(true),
        "loop": .bool(false),
        "repeat": .bool(false),
        "random": .bool(false),
        "extrashort-jump-size": .int(3),
        "short-jump-size": .int(10),
        "medium-jump-size": .int(60),
        "long-jump-size": .int(300),

        // Video
        "video": .bool(true),
        "macosx-vdev": .string("0"),
        "video-on-top": .bool(false),
        "macosx-video-autoresize": .bool(true),
        "macosx-pause-minimized": .bool(false),
        "embedded-video": .bool(true),
        "video-deco": .bool(true),
        "fullscreen": .bool(false),
        "macosx-nativefullscreenmode": .bool(true),
        "macosx-black": .bool(false),
        "macosx-dim-keyboard": .bool(false),
        "deinterlace": .string("-1"),
        "deinterlace-mode": .string("auto"),
        "aspect-ratio": .string(""),
        "crop": .string(""),
        "macosx-lock-aspect-ratio": .bool(true),
        "maclc-frc-engine": .string("-1"),
        "maclc-frc-target": .string("0"),
        "maclc-frc-overrun": .string("0"),
        "maclc-frc-rife": .bool(false),
        "maclc-frc-rife-scale": .string("1.0"),
        "maclc-frc-rife-model": .string(""),
        "maclc-frc-svp-path": .string(""),
        "snapshot-path": .string(""),
        "snapshot-prefix": .string("maclcsnap-"),
        "snapshot-format": .string("png"),
        "snapshot-sequential": .bool(false),

        // HDR & Colour
        "maclc-hdr-presentation": .string("auto"),
        "maclc-hdr-picture": .string("auto"),
        "maclc-hdr-hlg": .string("reference"),
        "maclc-hdr-card": .string("1"),
        "macosx-hdr-mode": .string("0"),
        "macosx-sdr-to-hdr": .bool(false),
        "macosx-sdr-to-hdr-quality": .string("auto"),
        "macosx-sdr-to-hdr-boost": .double(4.0),
        "macosx-sdr-to-hdr-midtones": .double(0.0),
        "macosx-sdr-to-hdr-saturation": .double(1.0),
        "macosx-sdr-to-hdr-deband": .string("normal"),
        "macosx-sdr-to-hdr-protect": .bool(true),
        "macosx-edr-headroom": .double(0.0),
        "gl-tone-mapping-function": .string("0"),
        "gl-tone-mapping-param": .double(0.0),
        "gl-gamut-mapping": .string("0"),
        "gl-inverse-tone-mapping": .bool(false),
        "gl-upscaler": .string("0"),
        "gl-downscaler": .string("0"),
        "dither-algo": .string("-1"),
        "vout": .string("any"),
        "force-darwin-legacy-display": .bool(false),
        "videotoolbox-cvpx-chroma": .string(""),

        // Upscaling
        "maclc-upscale": .bool(false),
        "maclc-upscale-method": .string("auto"),
        "maclc-upscale-sharpness": .int(50),
        "maclc-upscale-target": .string("0"),

        // Audio
        "audio": .bool(true),
        "volume-save": .bool(true),
        "auhal-volume": .int(100),
        "macosx-max-volume": .int(125),
        "audio-language": .string(""),
        "audio-replay-gain-mode": .string("none"),
        "audio-filter-normvol": .bool(false),
        "norm-max-level": .double(2.0),
        "audio-filter-headphone": .bool(false),
        "headphone-dim": .int(10),
        "audio-visual": .string(""),
        "control-audioscrobbler": .bool(false),
        "lastfm-username": .string(""),
        "lastfm-password": .string(""),

        // Subtitles & OSD
        "osd": .bool(true),
        "sub-language": .string(""),
        "subsdec-encoding": .string(""),
        "sub-autodetect-file": .bool(true),
        "freetype-font": .string("Helvetica Neue"),
        "sub-text-scale": .int(100),
        "freetype-color": .string("16777215"),
        "freetype-opacity": .int(100),
        "freetype-bold": .bool(false),
        "freetype-outline-thickness": .string("2"),
        "freetype-outline-color": .string("0"),
        "freetype-shadow-opacity": .int(50),

        // Input & Codecs
        "videotoolbox": .bool(true),
        "videotoolbox-hw-decoder-only": .bool(false),
        "avi-index": .string("0"),
        "avcodec-skiploopfilter": .string("0"),
        "input-record-path": .string(""),
        "file-caching": .string("300"),
        "network-caching": .int(1000),
        "disc-caching": .int(300),
        "live-caching": .int(300),

        // Shortcuts (macOS defaults from src/libvlc-module.c)
        "key-play-pause": .string("Space"),
        "key-stop": .string("Command+."),
        "key-next": .string("Command+Right"),
        "key-prev": .string("Command+Left"),
        "key-faster": .string("Command+="),
        "key-slower": .string("Command+-"),
        "key-rate-normal": .string(""),
        "key-rate-faster-fine": .string(""),
        "key-rate-slower-fine": .string(""),
        "key-frame-next": .string("e"),
        "key-frame-previous": .string("Shift+e"),
        "key-position": .string("t"),
        "key-random": .string("Command+z"),
        "key-loop": .string("Shift+l"),
        "key-record": .string("Command+Shift+r"),
        "key-jump-extrashort": .string("Command+Ctrl+Left"),
        "key-jump+extrashort": .string("Command+Ctrl+Right"),
        "key-jump-short": .string("Command+Alt+Left"),
        "key-jump+short": .string("Command+Alt+Right"),
        "key-jump-medium": .string("Command+Shift+Left"),
        "key-jump+medium": .string("Command+Shift+Right"),
        "key-jump-long": .string("Command+Shift+Alt+Left"),
        "key-jump+long": .string("Command+Shift+Alt+Right"),
        "key-toggle-fullscreen": .string("Command+f"),
        "key-leave-fullscreen": .string("Esc"),
        "key-snapshot": .string("Command+Alt+s"),
        "key-aspect-ratio": .string("a"),
        "key-crop": .string("c"),
        "key-deinterlace": .string("d"),
        "key-deinterlace-mode": .string("Shift+d"),
        "key-zoom": .string("z"),
        "key-unzoom": .string("Shift+z"),
        "key-toggle-autoscale": .string("o"),
        "key-vol-up": .string("Command+Up"),
        "key-vol-down": .string("Command+Down"),
        "key-vol-mute": .string("Command+Alt+Down"),
        "key-audio-track": .string("l"),
        "key-audiodevice-cycle": .string("Shift+a"),
        "key-audiodelay-up": .string("g"),
        "key-audiodelay-down": .string("f"),
        "key-subtitle-track": .string("s"),
        "key-subtitle-toggle": .string("Shift+s"),
        "key-subtitle-revtrack": .string("Alt+s"),
        "key-subdelay-up": .string("j"),
        "key-subdelay-down": .string("h"),
        "key-subtitle-text-scale-normal": .string("Command+0"),
        "key-chapter-prev": .string("Ctrl+u"),
        "key-chapter-next": .string("Ctrl+d"),
        "key-title-prev": .string("Ctrl+p"),
        "key-title-next": .string("Ctrl+n"),
        "key-disc-menu": .string("Ctrl+m"),
        "key-quit": .string("Command+q"),
    ]

    /// All hotkey descriptors from the catalog.
    public static var allHotkeys: [SettingDescriptor] {
        shortcutsSection.groups.flatMap(\.settings).filter { $0.kind == .hotkey }
    }

    // MARK: - General

    private static var interfaceLanguageHelp: String {
        #if os(macOS)
        "Choose the display language for menus, labels, and dialogs. Reopen MacLC to apply the change."
        #else
        "Choose the display language for menus, labels, and dialogs."
        #endif
    }

    public static let generalSection = SettingSection(
        id: "general",
        title: "General",
        symbol: "gearshape",
        groups: [
            .init(title: "Appearance and language", settings: [
                SettingDescriptor(
                    id: "language",
                    title: "Interface language",
                    help: interfaceLanguageHelp,
                    kind: .choice([
                        .init(value: "auto", label: "System default"),
                        .init(value: "en", label: "English"),
                        .init(value: "en_GB", label: "British English"),
                        .init(value: "fr", label: "Français"),
                        .init(value: "de", label: "Deutsch"),
                        .init(value: "es", label: "Español"),
                        .init(value: "es_MX", label: "Español Mexicano"),
                        .init(value: "it", label: "Italiano"),
                        .init(value: "ja", label: "日本語"),
                        .init(value: "zh_CN", label: "简体中文"),
                        .init(value: "zh_TW", label: "繁體中文"),
                        .init(value: "nl", label: "Nederlands"),
                        .init(value: "pt_PT", label: "Português"),
                        .init(value: "pt_BR", label: "Português Brasileiro"),
                        .init(value: "ru", label: "Русский"),
                        .init(value: "ko", label: "한국어"),
                        .init(value: "ar", label: "عربي"),
                        .init(value: "pl", label: "Polski"),
                        .init(value: "sv", label: "Svenska"),
                        .init(value: "tr", label: "Türkçe"),
                        .init(value: "uk", label: "Українська"),
                    ])
                ),
                SettingDescriptor(
                    id: "MacLCAppearanceMode",
                    title: "Appearance",
                    help: "Match your system appearance or lock MacLC to light or dark mode.",
                    kind: .choice([
                        .init(value: "system", label: "System"),
                        .init(value: "light", label: "Light"),
                        .init(value: "dark", label: "Dark"),
                    ])
                ),
                SettingDescriptor(
                    id: "macosx-icon-change",
                    title: "Dynamic application icon",
                    help: "Allow the Dock icon to change for seasonal occasions or playback states.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Startup and history", settings: [
                SettingDescriptor(
                    id: "macosx-continue-playback",
                    title: "Continue playback",
                    help: "Resume playback from your last position when reopening recent media.",
                    kind: .choice([
                        .init(value: "0", label: "Ask"),
                        .init(value: "1", label: "Always"),
                        .init(value: "2", label: "Never"),
                    ])
                ),
                SettingDescriptor(
                    id: "macosx-recentitems",
                    title: "Keep recent media items",
                    help: "Record recently played items in the Open Recent menu and resume list.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-autoload-extensions",
                    title: "Load extensions on launch",
                    help: "Automatically enable installed MacLC extensions when the app starts.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Privacy and network", settings: [
                SettingDescriptor(
                    id: "metadata-network-access",
                    title: "Fetch artwork and metadata online",
                    help: "Allow MacLC to query the internet for cover artwork and track information.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "SUEnableAutomaticChecks",
                    title: "Check for updates automatically",
                    help: "Periodically verify whether a newer version of MacLC is available.",
                    kind: .toggle
                ),
            ]),
        ]
    )

    // MARK: - Interface

    public static let interfaceSection = SettingSection(
        id: "interface",
        title: "Interface",
        symbol: "macwindow",
        groups: [
            .init(title: "Menu bar and remote controls", settings: [
                SettingDescriptor(
                    id: "macosx-statusicon",
                    title: "Show status bar menu icon",
                    help: "Place a playback control menu icon in the macOS menu bar.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-mediakeys",
                    title: "Use hardware media keys",
                    help: "Respond to keyboard Play/Pause, Fast Forward, and Rewind media keys.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-appleremote",
                    title: "Accept Apple Remote commands",
                    help: "Allow infrared hardware Apple Remote signals to control MacLC.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-appleremote-sysvol",
                    title: "Apple Remote controls system volume",
                    help: "Adjust system volume instead of MacLC internal volume.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-appleremote-prevnext",
                    title: "Apple Remote next and previous track mode",
                    help: "Jump directly to adjacent queue tracks instead of seeking.",
                    kind: .toggle
                ),
            ]),
            .init(title: "External music players", settings: [
                SettingDescriptor(
                    id: "macosx-control-itunes",
                    title: "Pause music on playback",
                    help: "Pause Apple Music or Spotify automatically when MacLC begins playback.",
                    kind: .choice([
                        .init(value: "0", label: "Do nothing"),
                        .init(value: "1", label: "Pause Music or Spotify"),
                        .init(value: "2", label: "Pause and resume Music or Spotify"),
                    ])
                ),
            ]),
            .init(title: "Play queue and notifications", settings: [
                SettingDescriptor(
                    id: "VLCDisplayTrackNumberPlayQueueKey",
                    title: "Show track numbers in play queue",
                    help: "Display index numbers next to media items in the play queue.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "VLCPlaybackEndViewEnabledKey",
                    title: "Show end-of-playback screen",
                    help: "Display suggestions and replay shortcuts when a video reaches its end.",
                    kind: .toggle
                ),
                // Maps to module "growl" inside the core "control" module list.
                SettingDescriptor(
                    id: "control-growl",
                    title: "Post notifications on track change",
                    help: "Show banner alerts when a new song or video begins playing.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "MacLCSupportPromptEnabled",
                    title: "Suggest supporting MacLC occasionally",
                    help: "Occasionally show a quiet card on a title page offering a way to support MacLC.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Web remote control", settings: [
                // Maps to module "http" inside the core "extraintf" module list.
                SettingDescriptor(
                    id: "extraintf-http",
                    title: "Enable HTTP web remote",
                    help: "Host a local web server allowing browser-based and mobile remote control.",
                    kind: .toggle,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "http-password",
                    title: "Web remote password",
                    help: "Password required for browsers and remote apps to connect.",
                    kind: .text,
                    isAdvanced: true
                ),
            ]),
        ]
    )

    // MARK: - Playback

    public static let playbackSection = SettingSection(
        id: "playback",
        title: "Playback",
        symbol: "play.circle",
        groups: [
            .init(title: "Playback behavior", settings: [
                SettingDescriptor(
                    id: "rate",
                    title: "Default playback speed",
                    help: "Initial playback speed multiplier for newly opened media files.",
                    kind: .decimal(0.25...4.0, step: 0.25)
                ),
                SettingDescriptor(
                    id: "input-fast-seek",
                    title: "Fast keyframe seeking",
                    help: "Jump directly to keyframes when scrubbing for immediate response.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "playlist-autostart",
                    title: "Auto-start queue items",
                    help: "Automatically begin playback as soon as media items are added.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-load-folder-files",
                    title: "Add files in the same folder automatically",
                    help: "Opening a video or a song from Finder queues every media file in its folder, in name order, starting with the one you opened.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Repeat and shuffle defaults", settings: [
                SettingDescriptor(
                    id: "loop",
                    title: "Repeat playlist",
                    help: "Restart playback from the beginning when the last queue item finishes.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "repeat",
                    title: "Repeat current item",
                    help: "Continuously loop the currently playing video or audio track.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "random",
                    title: "Shuffle playback",
                    help: "Play queue tracks in randomized sequence by default.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Skip and jump amounts", settings: [
                SettingDescriptor(
                    id: "extrashort-jump-size",
                    title: "Extra-short jump (seconds)",
                    help: "Number of seconds to skip forward or backward on extra-short jumps.",
                    kind: .integer(1...30, step: 1)
                ),
                SettingDescriptor(
                    id: "short-jump-size",
                    title: "Short jump (seconds)",
                    help: "Number of seconds to skip forward or backward on short jumps.",
                    kind: .integer(1...60, step: 1)
                ),
                SettingDescriptor(
                    id: "medium-jump-size",
                    title: "Medium jump (seconds)",
                    help: "Number of seconds to skip forward or backward on medium jumps.",
                    kind: .integer(5...300, step: 5)
                ),
                SettingDescriptor(
                    id: "long-jump-size",
                    title: "Long jump (seconds)",
                    help: "Number of seconds to skip forward or backward on long jumps.",
                    kind: .integer(30...1800, step: 30)
                ),
            ]),
        ]
    )

    // MARK: - Video

    private static let aspectRatios: [SettingDescriptor.Choice] = [
        .init(value: "", label: "Default"),
        .init(value: "16:9", label: "16:9"),
        .init(value: "16:10", label: "16:10"),
        .init(value: "4:3", label: "4:3"),
        .init(value: "2.35:1", label: "2.35:1"),
        .init(value: "1:1", label: "1:1"),
    ]

    public static let videoSection = SettingSection(
        id: "video",
        title: "Video",
        symbol: "display",
        groups: [
            .init(title: "Video display", settings: [
                SettingDescriptor(
                    id: "video",
                    title: "Enable video",
                    help: "Render visual output during video playback.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-vdev",
                    title: "Target display",
                    help: "Monitor used for video display when entering fullscreen.",
                    kind: .choice([
                        .init(value: "0", label: "Default"),
                        .init(value: "1", label: "Display 1"),
                        .init(value: "2", label: "Display 2"),
                    ])
                ),
                SettingDescriptor(
                    id: "video-on-top",
                    title: "Keep on top",
                    help: "Keep the video window above other application windows.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-video-autoresize",
                    title: "Resize window to video size",
                    help: "Automatically adjust window dimensions to match the source video resolution.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-pause-minimized",
                    title: "Pause when minimized",
                    help: "Automatically pause video playback when the player window is minimized.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "embedded-video",
                    title: "Show video inside main window",
                    help: "Embed video within the main window instead of opening a separate window.",
                    kind: .toggle,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "video-deco",
                    title: "Window decorations",
                    help: "Show title bar and borders around detached video windows.",
                    kind: .toggle,
                    isAdvanced: true
                ),
            ]),
            .init(title: "Fullscreen", settings: [
                SettingDescriptor(
                    id: "fullscreen",
                    title: "Start in fullscreen",
                    help: "Automatically expand newly played videos to fill the screen.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-nativefullscreenmode",
                    title: "Native macOS fullscreen",
                    help: "Use standard macOS Spaces fullscreen mode rather than a custom overlay.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-black",
                    title: "Black other displays",
                    help: "Blank connected secondary displays during fullscreen playback.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-dim-keyboard",
                    title: "Dim keyboard backlight",
                    help: "Turn off keyboard backlight illumination while video plays in fullscreen.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Deinterlacing and proportions", settings: [
                SettingDescriptor(
                    id: "deinterlace",
                    title: "Deinterlacing",
                    help: "Eliminate horizontal comb artifacts from interlaced broadcast and disc content.",
                    kind: .choice([
                        .init(value: "-1", label: "Automatic"),
                        .init(value: "1", label: "On"),
                        .init(value: "0", label: "Off"),
                    ])
                ),
                SettingDescriptor(
                    id: "deinterlace-mode",
                    title: "Deinterlace mode",
                    help: "Algorithm used to blend or interpolate alternating video field lines.",
                    kind: .choice([
                        .init(value: "auto", label: "Automatic"),
                        .init(value: "discard", label: "Discard"),
                        .init(value: "blend", label: "Blend"),
                        .init(value: "bob", label: "Bob"),
                        .init(value: "linear", label: "Linear"),
                        .init(value: "yadif", label: "Yadif"),
                        .init(value: "yadif2x", label: "Yadif (2x)"),
                    ])
                ),
                SettingDescriptor(
                    id: "aspect-ratio",
                    title: "Default aspect ratio",
                    help: "Force newly opened videos to display at a specific width-to-height proportion.",
                    kind: .choice(aspectRatios)
                ),
                SettingDescriptor(
                    id: "crop",
                    title: "Default crop ratio",
                    help: "Crop frame borders to conform to a specific ratio without stretching.",
                    kind: .choice(aspectRatios)
                ),
                SettingDescriptor(
                    id: "macosx-lock-aspect-ratio",
                    title: "Lock aspect ratio on resize",
                    help: "Maintain correct width-to-height proportions when manually resizing windows.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Frame interpolation", settings: [
                SettingDescriptor(
                    id: "maclc-frc-engine",
                    title: "Motion interpolation",
                    help: "Synthesize intermediate frames so motion matches the refresh rate of the display.",
                    kind: .choice([
                        .init(value: "-1", label: "Off"),
                        .init(value: "0", label: "Automatic"),
                        .init(value: "1", label: "Quality (optical flow)"),
                        .init(value: "2", label: "Balanced (optical flow)"),
                        .init(value: "3", label: "Low latency (up to 720p)"),
                        .init(value: "4", label: "Motion compensation"),
                        .init(value: "5", label: "Blend"),
                        .init(value: "6", label: "SmoothVideo Project"),
                        .init(value: "7", label: "RIFE neural network"),
                    ])
                ),
                SettingDescriptor(
                    id: "maclc-frc-target",
                    title: "Target frame rate",
                    help: "Frame rate to aim for. Matching the display picks the largest whole multiple of the source.",
                    kind: .choice([
                        .init(value: "0", label: "Match the display"),
                        .init(value: "1", label: "60 fps"),
                        .init(value: "2", label: "120 fps"),
                        .init(value: "3", label: "Twice the source"),
                    ])
                ),
                SettingDescriptor(
                    id: "maclc-frc-overrun",
                    title: "When too slow",
                    help: "What to do when a pass no longer fits in the duration of one source frame.",
                    kind: .choice([
                        .init(value: "0", label: "Fall back to a cheaper method"),
                        .init(value: "1", label: "Stop interpolating"),
                        .init(value: "2", label: "Keep going"),
                    ])
                ),
                SettingDescriptor(
                    id: "maclc-frc-rife",
                    title: "Use RIFE neural network with SVP",
                    help: "Replace SmoothVideo Project motion vectors with the RIFE neural network.",
                    kind: .toggle,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "maclc-frc-rife-scale",
                    title: "RIFE detail level",
                    help: "Fraction of the picture motion is computed at. Half costs about a third as much, letting 4K keep up.",
                    kind: .choice([
                        .init(value: "1.0", label: "Full picture"),
                        .init(value: "0.75", label: "Three quarters"),
                        .init(value: "0.5", label: "Half"),
                    ]),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "maclc-frc-rife-model",
                    title: "RIFE model folder",
                    help: "Folder or Core ML package holding the network. Leave empty to use MacLC's bundled resources.",
                    kind: .path,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "maclc-frc-svp-path",
                    title: "SmoothVideo Project folder",
                    help: "Where SVP 4 Mac is installed. Leave empty to search the Applications folder.",
                    kind: .path,
                    isAdvanced: true
                ),
            ]),
            .init(title: "Video snapshots", settings: [
                SettingDescriptor(
                    id: "snapshot-path",
                    title: "Snapshot folder",
                    help: "Folder where captured screenshot image files are stored.",
                    kind: .path
                ),
                SettingDescriptor(
                    id: "snapshot-prefix",
                    title: "Filename prefix",
                    help: "Text added to the beginning of saved snapshot filenames.",
                    kind: .text
                ),
                SettingDescriptor(
                    id: "snapshot-format",
                    title: "Snapshot format",
                    help: "Image format used for captured screenshots.",
                    kind: .choice([
                        .init(value: "png", label: "PNG"),
                        .init(value: "jpg", label: "JPEG"),
                        .init(value: "tiff", label: "TIFF"),
                        .init(value: "webp", label: "WebP"),
                    ])
                ),
                SettingDescriptor(
                    id: "snapshot-sequential",
                    title: "Sequential numbering",
                    help: "Name snapshots with incrementing numbers (00001, 00002) instead of dates.",
                    kind: .toggle
                ),
            ]),
        ]
    )

    // MARK: - HDR & Colour

    private static let glScalers: [SettingDescriptor.Choice] = [
        .init(value: "0", label: "Built-in (fast bilinear)"),
        .init(value: "1", label: "Bicubic Mitchell-Netravali"),
        .init(value: "2", label: "Bicubic Catmull-Rom"),
        .init(value: "3", label: "Lanczos (sharp 3-tap)"),
        .init(value: "4", label: "Spline16"),
        .init(value: "5", label: "Spline36 (high quality)"),
        .init(value: "6", label: "Spline64"),
        .init(value: "7", label: "EWA Lanczos (Jinc)"),
    ]

    public static let hdrSection = SettingSection(
        id: "video-hdr",
        title: "HDR and colour",
        symbol: "sun.max",
        groups: [
            .init(title: "When an HDR video opens", settings: [
                SettingDescriptor(
                    id: "maclc-hdr-presentation",
                    title: "Format",
                    help: "Automatic compares the video with your display: Dolby Vision or HDR10+ when scene data helps, HDR10 when the whole video fits.",
                    kind: .choice([
                        .init(value: "auto", label: "Automatic (recommended)"),
                        .init(value: "dolbyvision", label: "Dolby Vision"),
                        .init(value: "hdr10plus", label: "HDR10+"),
                        .init(value: "hdr10", label: "HDR10"),
                        .init(value: "hlg", label: "HLG"),
                        .init(value: "sdr", label: "SDR"),
                    ])
                ),
                SettingDescriptor(
                    id: "maclc-hdr-picture",
                    title: "Picture",
                    help: "Accurate keeps the master intent; Balanced preserves highlight detail on dimmer displays; Bright lifts the image.",
                    kind: .choice([
                        .init(value: "auto", label: "Automatic (recommended)"),
                        .init(value: "accurate", label: "Accurate"),
                        .init(value: "balanced", label: "Balanced"),
                        .init(value: "bright", label: "Bright"),
                    ])
                ),
                SettingDescriptor(
                    id: "maclc-hdr-hlg",
                    title: "HLG brightness",
                    help: "Like HDR10 matches HDR10 brightness and rolls off highlights; Fitted to display renders for your display's current brightness.",
                    kind: .choice([
                        .init(value: "reference", label: "Like HDR10 (recommended)"),
                        .init(value: "display", label: "Fitted to display"),
                    ])
                ),
                SettingDescriptor(
                    id: "maclc-hdr-card",
                    title: "Format card",
                    help: "Briefly appears when playback starts to show what HDR format is active.",
                    kind: .choice([
                        .init(value: "0", label: "Always"),
                        .init(value: "1", label: "When there is a choice"),
                        .init(value: "2", label: "Never"),
                    ])
                ),
            ]),
            .init(title: "HDR playback", settings: [
                SettingDescriptor(
                    id: "macosx-hdr-mode",
                    title: "HDR mode",
                    help: "Automatic outputs HDR on capable displays and tone-maps on SDR displays.",
                    kind: .choice([
                        .init(value: "0", label: "Automatic (recommended)"),
                        .init(value: "1", label: "Always use HDR"),
                        .init(value: "2", label: "Convert HDR to SDR"),
                        .init(value: "3", label: "Turn HDR off"),
                    ])
                ),
            ]),
            .init(title: "SDR to HDR", settings: [
                SettingDescriptor(
                    id: "macosx-sdr-to-hdr",
                    title: "Play SDR video in HDR",
                    help: "Brighten highlights of ordinary video into your display's extra range. Shadows and mid-tones stay as graded.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "macosx-sdr-to-hdr-quality",
                    title: "Quality",
                    help: "Processing quality for SDR-to-HDR expansion.",
                    kind: .choice([
                        .init(value: "auto", label: "Automatic (recommended)"),
                        .init(value: "fast", label: "Fast"),
                        .init(value: "balanced", label: "Balanced"),
                        .init(value: "high", label: "High"),
                        .init(value: "maximum", label: "Maximum"),
                    ])
                ),
                SettingDescriptor(
                    id: "macosx-sdr-to-hdr-boost",
                    title: "Highlight boost (x SDR white)",
                    help: "Target highlight peak as a multiple of 100 cd/m² SDR white (4.0 = 400 cd/m²).",
                    kind: .decimal(1.0...16.0, step: 0.5)
                ),
                SettingDescriptor(
                    id: "macosx-sdr-to-hdr-midtones",
                    title: "Mid-tones lift",
                    help: "Brightens the whole picture toward HDR reference white. Uses more power.",
                    kind: .decimal(0.0...1.0, step: 0.05),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "macosx-sdr-to-hdr-saturation",
                    title: "Highlight colour",
                    help: "How colourful brightened highlights appear. The rest of the picture is unchanged.",
                    kind: .decimal(0.5...1.5, step: 0.05),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "macosx-sdr-to-hdr-deband",
                    title: "Smooth banding",
                    help: "Hides steps in skies and gradients where highlights are brightened. Balanced and above.",
                    kind: .choice([
                        .init(value: "off", label: "Off"),
                        .init(value: "normal", label: "Normal"),
                        .init(value: "strong", label: "Strong"),
                    ]),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "macosx-sdr-to-hdr-protect",
                    title: "Protect subtitles and logos",
                    help: "Keep burnt-in subtitles and channel logos from getting brighter. Balanced and above.",
                    kind: .toggle,
                    isAdvanced: true
                ),
            ]),
            .init(title: "Brightness headroom", settings: [
                SettingDescriptor(
                    id: "macosx-edr-headroom",
                    title: "EDR headroom override",
                    help: "Maximum extended dynamic range brightness factor. Set to 0.0 to follow the display automatically.",
                    kind: .decimal(0.0...4.0, step: 0.1)
                ),
            ]),
            .init(title: "Picture processing", settings: [
                SettingDescriptor(
                    id: "gl-tone-mapping-function",
                    title: "Tone-mapping curve",
                    help: "How HDR highlights are fitted to what the display can show. Applies with the Metal engine.",
                    kind: .choice([
                        .init(value: "0", label: "Automatic (recommended)"),
                        .init(value: "1", label: "Hard clip"),
                        .init(value: "2", label: "ITU-R BT.2390 EETF"),
                        .init(value: "3", label: "Reinhard"),
                        .init(value: "4", label: "Mobius"),
                        .init(value: "5", label: "Hable (filmic)"),
                        .init(value: "6", label: "Gamma-power law"),
                        .init(value: "7", label: "Linear stretch"),
                        .init(value: "8", label: "ITU-R BT.2446A"),
                        .init(value: "9", label: "Single-pivot spline"),
                    ]),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "gl-tone-mapping-param",
                    title: "Tone-mapping parameter",
                    help: "Fine-tune the chosen curve roll-off; 0.0 uses the curve default. Applies with the Metal engine.",
                    kind: .decimal(0.0...5.0, step: 0.05),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "gl-gamut-mapping",
                    title: "Gamut mapping",
                    help: "How BT.2020 colours beyond what the display shows are brought in. Applies with the Metal engine.",
                    kind: .choice([
                        .init(value: "0", label: "Automatic (recommended)"),
                        .init(value: "1", label: "Clip"),
                        .init(value: "2", label: "Perceptual"),
                        .init(value: "3", label: "Relative colorimetric"),
                        .init(value: "4", label: "Saturation preserving"),
                        .init(value: "5", label: "Absolute colorimetric"),
                        .init(value: "6", label: "Desaturate"),
                    ]),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "gl-inverse-tone-mapping",
                    title: "Inverse tone mapping (OpenGL)",
                    help: "libplacebo SDR-to-HDR expansion for the legacy OpenGL engine.",
                    kind: .toggle,
                    isAdvanced: true
                ),
            ]),
            .init(title: "Sharpness and smoothing", settings: [
                SettingDescriptor(
                    id: "gl-upscaler",
                    title: "Upscaler filter",
                    help: "Filter used to enlarge lower-resolution video. Applies with the Metal engine.",
                    kind: .choice(glScalers),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "gl-downscaler",
                    title: "Downscaler filter",
                    help: "Filter used to shrink high-resolution video on a smaller display. Applies with the Metal engine.",
                    kind: .choice(glScalers),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "dither-algo",
                    title: "Dithering algorithm",
                    help: "Adds subtle noise to reduce gradient banding on lower bit-depth panels (OpenGL engine only).",
                    kind: .choice([
                        .init(value: "-1", label: "Disabled"),
                        .init(value: "0", label: "Blue noise"),
                        .init(value: "1", label: "White noise"),
                        .init(value: "2", label: "Bayer 16x16"),
                    ]),
                    isAdvanced: true
                ),
            ]),
            .init(title: "Video engine and precision", settings: [
                SettingDescriptor(
                    id: "vout",
                    title: "Video output engine",
                    help: "Automatic uses Native, switching to Metal for Dolby Vision, HDR10+, or upscaling.",
                    kind: .choice([
                        .init(value: "any", label: "Automatic"),
                        .init(value: "samplebufferdisplay", label: "Native"),
                        .init(value: "maclc_metal", label: "Metal"),
                        .init(value: "caopengllayer", label: "OpenGL (legacy)"),
                    ]),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "force-darwin-legacy-display",
                    title: "Legacy display fallback",
                    help: "Force video output to OpenGL for troubleshooting. Resets when MacLC restarts.",
                    kind: .toggle,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "videotoolbox-cvpx-chroma",
                    title: "Decoder pixel format",
                    help: "Force a VideoToolbox pixel format. Incompatible formats can abort playback.",
                    kind: .choice([
                        .init(value: "", label: "Auto (10-bit P010)"),
                        .init(value: "x420", label: "Y'CbCr 10-bit 4:2:0 (video range)"),
                        .init(value: "xf20", label: "Y'CbCr 10-bit 4:2:0 (full range)"),
                        .init(value: "BGRA", label: "BGRA 8-bit"),
                        .init(value: "y420", label: "Y'CbCr 8-bit 4:2:0 (planar)"),
                        .init(value: "420v", label: "Y'CbCr 8-bit 4:2:0 (bi-planar)"),
                    ]),
                    isAdvanced: true
                ),
            ]),
        ]
    )

    // MARK: - Upscaling

    public static let upscalingSection = SettingSection(
        id: "video-upscaling",
        title: "Upscaling",
        symbol: "wand.and.stars",
        groups: [
            .init(title: "Upscaling", settings: [
                SettingDescriptor(
                    id: "maclc-upscale",
                    title: "Upscale videos smaller than the window",
                    help: "Sharpen a video that is smaller than its window, so a DVD or 720p stream looks closer to your display.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "maclc-upscale-method",
                    title: "Method",
                    help: "Neural network or spatial scaler used to upscale lower-resolution video.",
                    kind: .choice([
                        .init(value: "auto", label: "Auto"),
                        .init(value: "apple4x", label: "Apple Neural 4x"),
                        .init(value: "anime", label: "Anime (ArtCNN)"),
                        .init(value: "anime4k", label: "Anime4K"),
                        .init(value: "fsrcnnx", label: "FSRCNNX"),
                        .init(value: "sharp", label: "Sharp (AMD FSR 1)"),
                        .init(value: "nis", label: "NIS (NVIDIA Image Scaling)"),
                        .init(value: "fast", label: "Efficient (MetalFX)"),
                        .init(value: "classic", label: "Classic (EWA Lanczos)"),
                    ])
                ),
                SettingDescriptor(
                    id: "maclc-upscale-sharpness",
                    title: "Sharpness",
                    help: "How strongly Sharp and NIS sharpen edges. Other methods do not sharpen.",
                    kind: .integer(0...100, step: 1)
                ),
                SettingDescriptor(
                    id: "maclc-upscale-target",
                    title: "Output size",
                    help: "Cap the size the picture is upscaled to. A smaller cap saves energy on a large display.",
                    kind: .choice([
                        .init(value: "0", label: "Window size"),
                        .init(value: "1080", label: "Up to 1080p"),
                        .init(value: "1440", label: "Up to 1440p"),
                        .init(value: "2160", label: "Up to 4K"),
                    ])
                ),
            ]),
        ]
    )

    // MARK: - Audio

    public static let audioSection = SettingSection(
        id: "audio",
        title: "Audio",
        symbol: "speaker.wave.3",
        groups: [
            .init(title: "Audio output and volume", settings: [
                SettingDescriptor(
                    id: "audio",
                    title: "Enable audio",
                    help: "Output sound during media playback.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "volume-save",
                    title: "Remember volume across launches",
                    help: "Restore the previous volume level when MacLC opens rather than resetting to default.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "auhal-volume",
                    title: "Default volume level (%)",
                    help: "Volume percentage applied when opening files if not remembering previous volume.",
                    kind: .integer(0...200, step: 1)
                ),
                SettingDescriptor(
                    id: "macosx-max-volume",
                    title: "Maximum volume boost (%)",
                    help: "Upper limit available on the player volume slider (up to 200%).",
                    kind: .integer(60...200, step: 5)
                ),
                SettingDescriptor(
                    id: "audio-language",
                    title: "Preferred audio languages",
                    help: "Comma-separated two-letter language codes (e.g. en, ja) for automatic track selection.",
                    kind: .text
                ),
            ]),
            .init(title: "Volume normalization and ReplayGain", settings: [
                SettingDescriptor(
                    id: "audio-replay-gain-mode",
                    title: "ReplayGain mode",
                    help: "Prevent sudden volume jumps between songs using embedded album or track tags.",
                    kind: .choice([
                        .init(value: "none", label: "Disabled"),
                        .init(value: "track", label: "Track"),
                        .init(value: "album", label: "Album"),
                    ])
                ),
                // Maps to filter "normvol" inside the core "audio-filter" list.
                SettingDescriptor(
                    id: "audio-filter-normvol",
                    title: "Dynamic volume normalizer",
                    help: "Compress wide volume fluctuations so quiet passages and loud scenes play evenly.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "norm-max-level",
                    title: "Max normalization multiplier",
                    help: "Maximum amplification factor applied to quiet passages.",
                    kind: .decimal(0.5...10.0, step: 0.1)
                ),
            ]),
            .init(title: "Headphones and effects", settings: [
                // Maps to filter "headphone" inside the core "audio-filter" list.
                SettingDescriptor(
                    id: "audio-filter-headphone",
                    title: "Headphone surround spatializer",
                    help: "Simulate room acoustics when listening to multi-channel surround on headphones.",
                    kind: .toggle,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "headphone-dim",
                    title: "Room dimension (meters)",
                    help: "Simulated listening room characteristic in meters.",
                    kind: .integer(5...30, step: 1),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "audio-visual",
                    title: "Audio visualizations",
                    help: "Display animated graphic patterns synchronized to playing audio.",
                    kind: .choice([
                        .init(value: "", label: "Disabled"),
                        .init(value: "goom", label: "Goom"),
                        .init(value: "visual", label: "Visualizer"),
                    ]),
                    isAdvanced: true
                ),
            ]),
            .init(title: "Last.fm scrobbling", settings: [
                SettingDescriptor(
                    id: "control-audioscrobbler",
                    title: "Scrobble to Last.fm",
                    help: "Automatically submit played tracks and artists to your Last.fm music profile.",
                    kind: .toggle,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "lastfm-username",
                    title: "Last.fm username",
                    help: "Your Last.fm user account handle.",
                    kind: .text,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "lastfm-password",
                    title: "Last.fm password",
                    help: "Your Last.fm user account password.",
                    kind: .text,
                    isAdvanced: true
                ),
            ]),
        ]
    )

    // MARK: - Subtitles & OSD

    public static let subtitlesSection = SettingSection(
        id: "subtitles",
        title: "Subtitles and OSD",
        symbol: "captions.bubble",
        groups: [
            .init(title: "Subtitles and OSD", settings: [
                SettingDescriptor(
                    id: "osd",
                    title: "Enable on-screen display (OSD)",
                    help: "Show subtitles, volume adjustments, and playback indicators over video.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "sub-language",
                    title: "Preferred subtitle languages",
                    help: "Comma-separated two-letter codes (e.g. en, fr, de) for automatic subtitle selection.",
                    kind: .text
                ),
                SettingDescriptor(
                    id: "subsdec-encoding",
                    title: "Default text encoding",
                    help: "Character encoding used for subtitle files that do not declare their own.",
                    kind: .choice([
                        .init(value: "", label: "Default (UTF-8)"),
                        .init(value: "ISO-8859-1", label: "ISO-8859-1 (Latin 1)"),
                        .init(value: "Windows-1252", label: "Windows-1252"),
                        .init(value: "UTF-16", label: "UTF-16"),
                        .init(value: "ISO-8859-15", label: "ISO-8859-15"),
                        .init(value: "Big5", label: "Big5"),
                        .init(value: "GB18030", label: "GB18030"),
                        .init(value: "Shift_JIS", label: "Shift-JIS"),
                    ])
                ),
                SettingDescriptor(
                    id: "sub-autodetect-file",
                    title: "Auto-detect subtitle files",
                    help: "Automatically load external subtitle files (.srt, .vtt) located next to the video.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Font and styling", settings: [
                SettingDescriptor(
                    id: "freetype-font",
                    title: "Font family",
                    help: "Typeface name used to render subtitle characters.",
                    kind: .text
                ),
                SettingDescriptor(
                    id: "sub-text-scale",
                    title: "Font size scale (%)",
                    help: "Relative text size multiplier for subtitle readability.",
                    kind: .integer(50...200, step: 5)
                ),
                SettingDescriptor(
                    id: "freetype-color",
                    title: "Text colour",
                    help: "Foreground colour of subtitle characters.",
                    kind: .choice([
                        .init(value: "16777215", label: "White"),
                        .init(value: "16776960", label: "Yellow"),
                        .init(value: "65535", label: "Cyan"),
                        .init(value: "65280", label: "Green"),
                        .init(value: "16711935", label: "Magenta"),
                        .init(value: "16711680", label: "Red"),
                        .init(value: "255", label: "Blue"),
                        .init(value: "0", label: "Black"),
                    ])
                ),
                SettingDescriptor(
                    id: "freetype-opacity",
                    title: "Text opacity (%)",
                    help: "Subtitle transparency level from transparent to solid.",
                    kind: .integer(0...100, step: 5)
                ),
                SettingDescriptor(
                    id: "freetype-bold",
                    title: "Bold text",
                    help: "Draw subtitle characters with heavier stroke weight for improved contrast.",
                    kind: .toggle
                ),
            ]),
            .init(title: "Outline and shadow", settings: [
                SettingDescriptor(
                    id: "freetype-outline-thickness",
                    title: "Outline thickness",
                    help: "Width of the contrast border drawn around subtitle letters.",
                    kind: .choice([
                        .init(value: "0", label: "None"),
                        .init(value: "1", label: "Thin"),
                        .init(value: "2", label: "Normal"),
                        .init(value: "3", label: "Thick"),
                    ]),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "freetype-outline-color",
                    title: "Outline colour",
                    help: "Colour of the contrast outline drawn around subtitle characters.",
                    kind: .choice([
                        .init(value: "0", label: "Black"),
                        .init(value: "8421504", label: "Dark gray"),
                        .init(value: "12632256", label: "Light gray"),
                        .init(value: "16777215", label: "White"),
                    ]),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "freetype-shadow-opacity",
                    title: "Drop shadow opacity (%)",
                    help: "Intensity of the drop shadow rendered beneath subtitle characters.",
                    kind: .integer(0...100, step: 5),
                    isAdvanced: true
                ),
            ]),
        ]
    )

    // MARK: - Input & Codecs

    public static let inputAndCodecsSection = SettingSection(
        id: "input",
        title: "Input and codecs",
        symbol: "cpu",
        groups: [
            .init(title: "Hardware decoding and codecs", settings: [
                SettingDescriptor(
                    id: "videotoolbox",
                    title: "Enable hardware acceleration",
                    help: "Use Apple VideoToolbox hardware decoding for smoother video and lower battery use.",
                    kind: .toggle
                ),
                SettingDescriptor(
                    id: "videotoolbox-hw-decoder-only",
                    title: "Require hardware decoders only",
                    help: "Disallow software fallback. Formats without hardware decode will fail to open.",
                    kind: .toggle,
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "avi-index",
                    title: "Repair broken AVI files",
                    help: "Automatically rebuild damaged index blocks when opening AVI files.",
                    kind: .choice([
                        .init(value: "0", label: "Ask"),
                        .init(value: "1", label: "Always fix"),
                        .init(value: "2", label: "Never fix"),
                    ])
                ),
                SettingDescriptor(
                    id: "avcodec-skiploopfilter",
                    title: "Skip in-loop deblocking filter",
                    help: "Skip H.264/HEVC deblocking filter stages on slower hardware; may introduce blocky artifacts.",
                    kind: .choice([
                        .init(value: "0", label: "None"),
                        .init(value: "1", label: "Non-reference"),
                        .init(value: "2", label: "Bidirectional"),
                        .init(value: "3", label: "Non-key"),
                        .init(value: "4", label: "All"),
                    ]),
                    isAdvanced: true
                ),
            ]),
            .init(title: "Recording", settings: [
                SettingDescriptor(
                    id: "input-record-path",
                    title: "Record folder",
                    help: "Folder where recorded media streams are stored.",
                    kind: .path
                ),
            ]),
            .init(title: "Caching", settings: [
                SettingDescriptor(
                    id: "file-caching",
                    title: "Default caching level",
                    help: "Default buffer duration in milliseconds for local files and playback.",
                    kind: .choice([
                        .init(value: "100", label: "Lowest latency (100 ms)"),
                        .init(value: "200", label: "Low latency (200 ms)"),
                        .init(value: "300", label: "Normal (300 ms)"),
                        .init(value: "500", label: "Higher latency (500 ms)"),
                        .init(value: "1000", label: "Highest latency (1000 ms)"),
                    ])
                ),
                SettingDescriptor(
                    id: "network-caching",
                    title: "Network caching (ms)",
                    help: "Caching buffer duration in milliseconds for network streams.",
                    kind: .integer(0...10000, step: 100),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "disc-caching",
                    title: "Disc caching (ms)",
                    help: "Caching buffer duration in milliseconds for optical media.",
                    kind: .integer(0...10000, step: 100),
                    isAdvanced: true
                ),
                SettingDescriptor(
                    id: "live-caching",
                    title: "Live capture caching (ms)",
                    help: "Caching buffer duration in milliseconds for capture devices.",
                    kind: .integer(0...10000, step: 100),
                    isAdvanced: true
                ),
            ]),
        ]
    )

    // MARK: - Shortcuts (Hotkeys)

    public static let shortcutsSection = SettingSection(
        id: "shortcuts",
        title: "Shortcuts",
        symbol: "command",
        groups: [
            .init(title: "Playback", settings: [
                SettingDescriptor(id: "key-play-pause", title: "Play/Pause", kind: .hotkey),
                SettingDescriptor(id: "key-stop", title: "Stop", kind: .hotkey),
                SettingDescriptor(id: "key-next", title: "Next", kind: .hotkey),
                SettingDescriptor(id: "key-prev", title: "Previous", kind: .hotkey),
                SettingDescriptor(id: "key-faster", title: "Faster", kind: .hotkey),
                SettingDescriptor(id: "key-slower", title: "Slower", kind: .hotkey),
                SettingDescriptor(id: "key-rate-normal", title: "Normal speed", kind: .hotkey),
                SettingDescriptor(id: "key-rate-faster-fine", title: "Faster (fine)", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-rate-slower-fine", title: "Slower (fine)", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-frame-next", title: "Next frame", kind: .hotkey),
                SettingDescriptor(id: "key-frame-previous", title: "Previous frame", kind: .hotkey),
                SettingDescriptor(id: "key-position", title: "Show position", kind: .hotkey),
                SettingDescriptor(id: "key-random", title: "Toggle shuffle", kind: .hotkey),
                SettingDescriptor(id: "key-loop", title: "Cycle repeat mode", kind: .hotkey),
                SettingDescriptor(id: "key-record", title: "Record", kind: .hotkey),
            ]),
            .init(title: "Seeking and jumps", settings: [
                SettingDescriptor(id: "key-jump-extrashort", title: "Very short backwards jump", kind: .hotkey),
                SettingDescriptor(id: "key-jump+extrashort", title: "Very short forward jump", kind: .hotkey),
                SettingDescriptor(id: "key-jump-short", title: "Short backwards jump", kind: .hotkey),
                SettingDescriptor(id: "key-jump+short", title: "Short forward jump", kind: .hotkey),
                SettingDescriptor(id: "key-jump-medium", title: "Medium backwards jump", kind: .hotkey),
                SettingDescriptor(id: "key-jump+medium", title: "Medium forward jump", kind: .hotkey),
                SettingDescriptor(id: "key-jump-long", title: "Long backwards jump", kind: .hotkey),
                SettingDescriptor(id: "key-jump+long", title: "Long forward jump", kind: .hotkey),
            ]),
            .init(title: "Video and fullscreen", settings: [
                SettingDescriptor(id: "key-toggle-fullscreen", title: "Toggle fullscreen", kind: .hotkey),
                SettingDescriptor(id: "key-leave-fullscreen", title: "Exit fullscreen", kind: .hotkey),
                SettingDescriptor(id: "key-snapshot", title: "Take video snapshot", kind: .hotkey),
                SettingDescriptor(id: "key-aspect-ratio", title: "Cycle aspect ratio", kind: .hotkey),
                SettingDescriptor(id: "key-crop", title: "Cycle video crop", kind: .hotkey),
                SettingDescriptor(id: "key-deinterlace", title: "Toggle deinterlacing", kind: .hotkey),
                SettingDescriptor(id: "key-deinterlace-mode", title: "Cycle deinterlace mode", kind: .hotkey),
                SettingDescriptor(id: "key-zoom", title: "Zoom", kind: .hotkey),
                SettingDescriptor(id: "key-unzoom", title: "Un-zoom", kind: .hotkey),
                SettingDescriptor(id: "key-toggle-autoscale", title: "Toggle autoscaling", kind: .hotkey, isAdvanced: true),
            ]),
            .init(title: "Audio and subtitles", settings: [
                SettingDescriptor(id: "key-vol-up", title: "Volume up", kind: .hotkey),
                SettingDescriptor(id: "key-vol-down", title: "Volume down", kind: .hotkey),
                SettingDescriptor(id: "key-vol-mute", title: "Mute", kind: .hotkey),
                SettingDescriptor(id: "key-audio-track", title: "Cycle audio track", kind: .hotkey),
                SettingDescriptor(id: "key-audiodevice-cycle", title: "Cycle audio device", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-audiodelay-up", title: "Audio delay up", kind: .hotkey),
                SettingDescriptor(id: "key-audiodelay-down", title: "Audio delay down", kind: .hotkey),
                SettingDescriptor(id: "key-subtitle-track", title: "Cycle subtitle track", kind: .hotkey),
                SettingDescriptor(id: "key-subtitle-toggle", title: "Toggle subtitles", kind: .hotkey),
                SettingDescriptor(id: "key-subtitle-revtrack", title: "Previous subtitle track", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-subdelay-up", title: "Subtitle delay up", kind: .hotkey),
                SettingDescriptor(id: "key-subdelay-down", title: "Subtitle delay down", kind: .hotkey),
                SettingDescriptor(id: "key-subtitle-text-scale-normal", title: "Reset subtitle scale", kind: .hotkey),
            ]),
            .init(title: "Chapters and navigation", settings: [
                SettingDescriptor(id: "key-chapter-prev", title: "Previous chapter", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-chapter-next", title: "Next chapter", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-title-prev", title: "Previous title", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-title-next", title: "Next title", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-disc-menu", title: "Disc menu", kind: .hotkey, isAdvanced: true),
                SettingDescriptor(id: "key-quit", title: "Quit", kind: .hotkey, isAdvanced: true),
            ]),
        ]
    )
}

/*****************************************************************************
 * VLCMainVideoViewControlsBar.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2023 VLC authors and VideoLAN
 *
 * Authors: Claudio Cambra <developer@claudiocambra.com>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston MA 02110-1301, USA.
 *****************************************************************************/

#import "VLCMainVideoViewControlsBar.h"

#import "theme/MacLCDesign.h"

#import "extensions/NSString+Helpers.h"

#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDataTypes.h"

#import "main/VLCMain.h"

#import "menus/VLCMainMenu.h"

#import "panels/VLCBookmarksWindowController.h"

#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayerController.h"

#import "settings/MacLCConfigSafe.h"
#import "settings/panes/MacLCHDRSettingsViewController.h"
#import "hdr/MacLCHDRController.h"
#import "hdr/MacLCHDRPanelViewController.h"
#import "hdr/MacLCSDRToHDRPanelViewController.h"
#import "hdr/MacLCSDRToHDRState.h"
#import "coreinteraction/MacLCOSDController.h"
#import "frameinterp/MacLCFrameInterpolation.h"
#import "frameinterp/MacLCFrameInterpolationPanelViewController.h"
#import "upscale/MacLCUpscaling.h"
#import "upscale/MacLCUpscalingPanelViewController.h"
#import "cast/MacLCCastController.h"
#import "sound/MacLCSoundMode.h"
#import "sound/MacLCSoundPanelViewController.h"
#import "views/VLCImageButton.h"

#import <vlc_configuration.h>

#import "windows/video/VLCMainVideoViewController.h"
#import "windows/video/VLCVideoOutputProvider.h"
#import "windows/video/VLCVideoWindowCommon.h"
#import "menus/MacLCGlassMenuPopover.h"
#import "menus/VLCMainMenu.h"
#import "windows/video/MacLCStatsOverlay.h"
#import <objc/runtime.h>

static char kBadgeStyleKey;
#include "../../../../video_output/apple/maclc_upscale_vars.h"

@interface VLCMainVideoViewControlsBar ()
{
    VLCPlayQueueController *_playQueueController;
    VLCPlayerController *_playerController;
    NSButton *_soundButton;
    NSButton *_upscaleButton;
    NSString *_upscaleBadge;      /* last title shown, to announce changes */
    NSView *_airPlayButton;
    NSButton *_castButton;
    NSButton *_compareButton;
    NSButton *_statsButton;
}

@end

@implementation VLCMainVideoViewControlsBar

- (void)awakeFromNib
{
    [super awakeFromNib];

    self.bookmarksButton.toolTip = _NS("Bookmarks");
    self.bookmarksButton.accessibilityLabel = self.bookmarksButton.toolTip;
    self.bookmarksButton.image = [MacLCDesign symbolNamed:@"bookmark.fill" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Bookmarks")];

    self.subtitlesButton.toolTip = _NS("Subtitles");
    self.subtitlesButton.accessibilityLabel = self.subtitlesButton.toolTip;
    self.subtitlesButton.image = [MacLCDesign symbolNamed:@"text.bubble" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Subtitles")];

    self.audioButton.toolTip = _NS("Audio");
    self.audioButton.accessibilityLabel = self.audioButton.toolTip;
    self.audioButton.image = [MacLCDesign symbolNamed:@"waveform" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Audio")];

    self.videoButton.toolTip = _NS("Video");
    self.videoButton.accessibilityLabel = self.videoButton.toolTip;
    self.videoButton.image = [MacLCDesign symbolNamed:@"tv" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Video")];

    self.lyricsButton.toolTip = _NS("Lyrics");
    self.lyricsButton.accessibilityLabel = self.lyricsButton.toolTip;
    self.lyricsButton.image = [MacLCDesign symbolNamed:@"music.note.list" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Lyrics")];

    self.playbackRateButton.toolTip = _NS("Playback Rate");
    self.playbackRateButton.accessibilityLabel = self.playbackRateButton.toolTip;
    self.playbackRateButton.font = [MacLCDesign monospacedDigitFontForTextStyle:NSFontTextStyleCaption1 weight:NSFontWeightMedium];

    self.floatOnTopButton.toolTip = _NS("Keep on Top");
    self.floatOnTopButton.accessibilityLabel = self.floatOnTopButton.toolTip;
    self.floatOnTopButton.image = [MacLCDesign symbolNamed:@"play.rectangle.on.rectangle" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Float on Top")];

    self.hdrButton.title = @"HDR";
    self.hdrButton.accessibilityLabel = _NS("Play SDR video in HDR");
    self.hdrButton.font = MacLCDesign.badgeFont;

    self.frameRateButton.title = @"FPS";
    self.frameRateButton.accessibilityLabel = _NS("Motion interpolation");
    self.frameRateButton.font = MacLCDesign.badgeFont;

    self.pipButton.toolTip = _NS("Picture in Picture");
    self.pipButton.accessibilityLabel = self.pipButton.toolTip;
    self.pipButton.image = [MacLCDesign symbolNamed:@"pip" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Picture in Picture")];

    NSArray<NSButton *> * const buttons = @[
        self.playButton,
        self.backwardButton,
        self.forwardButton,
        self.jumpBackwardButton,
        self.jumpForwardButton,
        self.bookmarksButton,
        self.subtitlesButton,
        self.audioButton,
        self.videoButton,
        self.lyricsButton,
        self.fullscreenButton,
        self.floatOnTopButton,
        self.playbackRateButton,
        self.pipButton,
        self.muteVolumeButton
    ];

    for (NSButton * const button in buttons) {
        if (!button) continue;
        button.contentTintColor = MacLCDesign.primaryLabel;
    }

    _playQueueController = VLCMain.sharedInstance.playQueueController;
    _playerController = _playQueueController.playerController;

    VLCLibraryController * const libraryController = VLCMain.sharedInstance.libraryController;
    self.bookmarksButton.hidden = !libraryController.shouldUseMediaLibrary;
    self.bookmarksButton.enabled = libraryController.libraryModel != nil;

    NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self
                           selector:@selector(floatOnTopChanged:)
                               name:VLCWindowFloatOnTopChangedNotificationName
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playbackRateChanged:)
                               name:VLCPlayerRateChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playbackRateChanged:)
                               name:VLCPlayerCapabilitiesChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(updateAvailableButtons:)
                               name:VLCPlayerCurrentMediaItemChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(updateLyricsButton:)
                               name:VLCPlayerShowLyricsChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(updateLyricsButton:)
                               name:VLCPlayerLyricsAvailableChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(fullscreenChanged:)
                               name:VLCPlayerFullscreenChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(hdrExpansionChanged:)
                               name:MacLCHDRExpansionChangedNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(hdrExpansionChanged:)
                               name:VLCPlayerTrackListChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(hdrExpansionChanged:)
                               name:VLCPlayerTrackSelectionChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(hdrExpansionChanged:)
                               name:NSApplicationDidChangeScreenParametersNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(hdrExpansionChanged:)
                               name:NSWindowDidChangeScreenNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(hdrExpansionChanged:)
                               name:MacLCHDRStateDidChangeNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(hdrExpansionChanged:)
                               name:MacLCSDRToHDRStateDidChangeNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(frameInterpolationChanged:)
                               name:MacLCFrameInterpolationChangedNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(frameInterpolationChanged:)
                               name:VLCPlayerTrackSelectionChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(frameInterpolationChanged:)
                               name:NSApplicationDidChangeScreenParametersNotification
                             object:nil];

    [notificationCenter addObserver:self
                           selector:@selector(frameInterpolationChanged:)
                               name:MacLCPlaybackMetricsDidChangeNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(statsOrCompareChanged:)
                               name:VLCPlayerListOfVideoOutputThreadsChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(statsOrCompareChanged:)
                               name:MacLCStatsOverlayToggleNotification
                             object:nil];

    [self setupSoundAndCastButtons];
    [self update];
}

/* Sound sits with the other enhancements (HDR, FPS); AirPlay and Play On sit
 * before Picture in Picture, in the lower-right corner the HIG asks for. They
 * are added in code so both control bar layouts get them. */
- (void)setupSoundAndCastButtons
{
    NSStackView * const stack = (NSStackView *)self.frameRateButton.superview;
    if (![stack isKindOfClass:NSStackView.class])
        return;

    VLCImageButton * const sound = [[VLCImageButton alloc] initWithFrame:NSMakeRect(0, 0, 44, 28)];
    sound.bezelStyle = NSBezelStyleRecessed;
    sound.controlSize = NSControlSizeLarge;
    sound.imagePosition = NSImageOnly;
    sound.imageScaling = NSImageScaleProportionallyDown;
    sound.image = [MacLCDesign symbolNamed:@"slider.vertical.3" pointSize:14. weight:NSFontWeightMedium accessibilityLabel:_NS("Sound")];
    sound.toolTip = _NS("Sound");
    sound.accessibilityLabel = _NS("Sound");
    sound.target = self;
    sound.action = @selector(openSound:);
    sound.translatesAutoresizingMaskIntoConstraints = NO;
    [sound setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    _soundButton = sound;
    NSUInteger index = [stack.arrangedSubviews indexOfObject:self.frameRateButton];
    [stack insertArrangedSubview:sound atIndex:index == NSNotFound ? stack.arrangedSubviews.count : index + 1];
    [MacLCSoundPanelViewController registerAnchorView:sound];

    /* Upscaling sits between FPS and Sound, a badge like them. */
    VLCImageButton * const upscale = [[VLCImageButton alloc] initWithFrame:NSMakeRect(0, 0, 49, 28)];
    upscale.bezelStyle = NSBezelStyleRecessed;
    upscale.font = MacLCDesign.badgeFont;
    upscale.title = @"RES";
    upscale.target = self;
    upscale.action = @selector(openUpscaling:);
    upscale.translatesAutoresizingMaskIntoConstraints = NO;
    [upscale setContentHuggingPriority:500 forOrientation:NSLayoutConstraintOrientationHorizontal];
    _upscaleButton = upscale;
    [stack insertArrangedSubview:upscale atIndex:index == NSNotFound ? stack.arrangedSubviews.count : index + 1];
    [MacLCUpscaling startWatching];

    /* Compare and Stats for Nerds sit after the enhancements they report on. */
    const NSUInteger after = [stack.arrangedSubviews indexOfObject:sound];
    _compareButton = [self makeSymbolButton:@"rectangle.split.2x1"
                                      label:_NS("Compare Before and After")
                                     action:@selector(toggleCompare:)];
    [stack insertArrangedSubview:_compareButton atIndex:after + 1];
    _statsButton = [self makeSymbolButton:@"info.circle"
                                    label:_NS("Stats for Nerds")
                                   action:@selector(toggleStats:)];
    [stack insertArrangedSubview:_statsButton atIndex:after + 2];

    MacLCCastController * const cast = MacLCCastController.sharedController;
    _airPlayButton = [cast makeAirPlayButtonWithTint:MacLCDesign.primaryLabel];
    _airPlayButton.translatesAutoresizingMaskIntoConstraints = NO;
    _castButton = [cast makeCastButton];
    _castButton.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [_airPlayButton.widthAnchor constraintEqualToConstant:28.0],
        [_airPlayButton.heightAnchor constraintEqualToConstant:28.0],
        [_castButton.widthAnchor constraintEqualToConstant:28.0],
        [_castButton.heightAnchor constraintEqualToConstant:28.0],
    ]];
    index = self.pipButton != nil ? [stack.arrangedSubviews indexOfObject:self.pipButton] : NSNotFound;
    if (index == NSNotFound)
        index = stack.arrangedSubviews.count;
    [stack insertArrangedSubview:_castButton atIndex:index];
    [stack insertArrangedSubview:_airPlayButton atIndex:index];

    NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self
                           selector:@selector(soundModeChanged:)
                               name:MacLCSoundModeDidChangeNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(castStateChanged:)
                               name:MacLCCastStateDidChangeNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(upscalingChanged:)
                               name:MacLCUpscalingChangedNotification
                             object:nil];
}

- (NSButton *)makeSymbolButton:(NSString *)symbol label:(NSString *)label action:(SEL)action
{
    VLCImageButton * const button = [[VLCImageButton alloc] initWithFrame:NSMakeRect(0, 0, 44, 28)];
    button.bezelStyle = NSBezelStyleRecessed;
    button.controlSize = NSControlSizeLarge;
    button.imagePosition = NSImageOnly;
    button.imageScaling = NSImageScaleProportionallyDown;
    button.image = [MacLCDesign symbolNamed:symbol pointSize:14. weight:NSFontWeightMedium accessibilityLabel:label];
    button.toolTip = label;
    button.accessibilityLabel = label;
    button.contentTintColor = MacLCDesign.primaryLabel;
    button.target = self;
    button.action = action;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return button;
}

- (BOOL)isComparing
{
    vout_thread_t * const vout = _playerController.mainVideoOutputThread;
    if (vout == NULL)
        return NO;
    const BOOL on = var_Type(vout, MACLC_SPLIT_COMPARE_VAR) != 0
        && var_GetBool(vout, MACLC_SPLIT_COMPARE_VAR);
    vout_Release(vout);
    return on;
}

- (void)updateCompareAndStatsButtons
{
    if (_compareButton == nil)
        return;
    _compareButton.hidden = _playerController.currentMediaIsAudioOnly;
    _statsButton.hidden = _playerController.currentMediaIsAudioOnly;
    [MacLCDesign performAnimated:^{
        self->_compareButton.animator.contentTintColor =
            [self isComparing] ? MacLCDesign.accent : MacLCDesign.primaryLabel;
        self->_statsButton.animator.contentTintColor =
            MacLCStatsOverlayView.isShown ? MacLCDesign.accent : MacLCDesign.primaryLabel;
    }];
}

/* Left half as decoded, right half with SDR to HDR, upscaling and frame
 * interpolation applied. */
- (IBAction)toggleCompare:(id)sender
{
    [VLCMain.sharedInstance.mainMenu toggleSplitCompare:sender];
    [self updateCompareAndStatsButtons];
}

- (IBAction)toggleStats:(id)sender
{
    [NSNotificationCenter.defaultCenter postNotificationName:MacLCStatsOverlayToggleNotification
                                                      object:((NSView *)self.bottomBarView).window];
}

- (void)statsOrCompareChanged:(NSNotification *)notification
{
    /* The overlay is shown once the video view has handled the toggle. */
    dispatch_async(dispatch_get_main_queue(), ^{ [self updateCompareAndStatsButtons]; });
}

- (void)upscalingChanged:(NSNotification *)notification

{
    [self updateUpscaleButton];
}

/* The badge names the method drawing and the size the picture is shown at
 * once upscaled ("NIS 4K"); off, or with nothing to upscale, it reads RES.
 * A change while a video plays is announced on screen. */
- (void)updateUpscaleButton
{
    if (_upscaleButton == nil)
        return;
    _upscaleButton.hidden = _playerController.currentMediaIsAudioOnly;

    const BOOL enabled = MacLCUpscaling.isEnabled;
    NSString * const size = MacLCUpscaling.badgeTitle;
    NSString * const method = MacLCUpscaling.activeMethodName;
    NSString * const output = size != nil && method != nil
        ? [NSString stringWithFormat:@"%@ %@", method, size] : size;
    NSString * const badge = output ?: @"RES";
    if (_upscaleBadge != nil && ![badge isEqualToString:_upscaleBadge] && enabled
        && _playerController.selectedVideoTrack != nil)
        [[MacLCOSDController sharedController]
            showMessage:output != nil ? [NSString stringWithFormat:_NS("Upscaling: %@"), output]
                                      : _NS("Upscaling idle: the video fits the window")
             symbolName:@"arrow.up.left.and.arrow.down.right"];
    _upscaleBadge = badge;
    [self styleBadge:_upscaleButton
           withTitle:badge
              filled:enabled
              dimmed:NO];
    _upscaleButton.toolTip = [NSString stringWithFormat:@"%@ %@", MacLCUpscaling.statusText,
        enabled ? _NS("Click for the settings, or hold Option and click to switch it off.")
                : _NS("Click for the settings, or hold Option and click to switch it on.")];
    _upscaleButton.accessibilityLabel = output != nil
        ? [NSString stringWithFormat:_NS("Upscaling on, showing %@"), output]
        : (enabled ? _NS("Upscaling on, nothing to upscale") : _NS("Upscaling off"));
}

- (IBAction)openUpscaling:(id)sender
{
    if ((NSApp.currentEvent.modifierFlags & NSEventModifierFlagOption) != 0) {
        const BOOL on = !MacLCUpscaling.isEnabled;
        MacLCUpscaling.enabled = on;
        [[MacLCOSDController sharedController]
            showMessage:on ? _NS("Upscaling On") : _NS("Upscaling Off")
             symbolName:@"arrow.up.left.and.arrow.down.right"];
        return;
    }
    [MacLCUpscalingPanelViewController showRelativeToView:_upscaleButton
                                            preferredEdge:NSRectEdgeMaxY];
}

- (IBAction)openSound:(id)sender
{
    /* Option-click turns the current Sound mode on or off. */
    if ((NSApp.currentEvent.modifierFlags & NSEventModifierFlagOption) != 0) {
        MacLCSoundMode.sharedMode.enabled = !MacLCSoundMode.sharedMode.isEnabled;
        return;
    }
    [MacLCSoundPanelViewController showRelativeToView:_soundButton preferredEdge:NSRectEdgeMaxY];
}

- (void)soundModeChanged:(NSNotification *)notification
{
    [self updateSoundButton];
}

- (void)updateSoundButton
{
    MacLCSoundMode * const mode = MacLCSoundMode.sharedMode;
    _soundButton.contentTintColor = mode.isEnabled ? MacLCDesign.accent : MacLCDesign.primaryLabel;
    _soundButton.toolTip = mode.isEnabled ? _NS("Sound: on") : _NS("Sound");
}

- (void)castStateChanged:(NSNotification *)notification
{
    [self updateAirPlayButton];
}

- (void)updateAirPlayButton
{
    MacLCCastController * const cast = MacLCCastController.sharedController;
    _airPlayButton.hidden = !cast.hasAirPlayRoutes && !cast.destinationIsAirPlay;
}

- (void)update
{
    [super update];
    [self updateSoundButton];
    [self updateAirPlayButton];
    [self updateFloatOnTopButton];
    [self updatePlaybackRateButton];
    [self updateLyricsButton:nil];
    [self updateHdrButton];
    [self updateFrameRateButton];
    [self updateUpscaleButton];
    [self updateCompareAndStatsButtons];
}

- (void)floatOnTopChanged:(NSNotification *)notification
{
    [self updateFloatOnTopButton];
}

- (void)fullscreenChanged:(NSNotification *)notification
{
    [self updateFloatOnTopButton];
}

- (void)updateLyricsButton:(NSNotification *)notification
{
    const BOOL lyricsAvailable = _playerController.lyricsAvailable;
    self.lyricsButton.enabled = lyricsAvailable;
    self.lyricsButton.hidden = !_playerController.currentMediaIsAudioOnly && !lyricsAvailable;
    self.lyricsButton.state = _playerController.showLyrics ? NSControlStateValueOn : NSControlStateValueOff;
    self.lyricsButton.contentTintColor =
        _playerController.showLyrics ? MacLCDesign.accent : MacLCDesign.primaryLabel;
}

- (vout_thread_t *)windowVoutThread
{
    NSWindow * const window = self.floatOnTopButton.window;
    if ([window isKindOfClass:VLCVideoWindowCommon.class]) {
        vout_thread_t * const p_vout =
            ((VLCVideoWindowCommon *)window).videoViewController.voutView.voutThread;
        if (p_vout) return p_vout;
    }
    return _playerController.mainVideoOutputThread;
}

- (void)updateFloatOnTopButton
{
    vout_thread_t * const voutThread = [self windowVoutThread];
    if (voutThread == NULL) {
        return;
    }

    const bool floatOnTopEnabled = var_GetBool(voutThread, "video-on-top");
    vout_Release(voutThread);

    const BOOL isFullscreen = _playerController.fullscreen;
    self.floatOnTopButton.enabled = !isFullscreen;
    self.floatOnTopButton.contentTintColor =
        (floatOnTopEnabled && !isFullscreen) ? MacLCDesign.accent : MacLCDesign.primaryLabel;
}

/* The expansion only has somewhere to go on a screen that can offer extended
 * range. How much it offers is not a fixed property of the display: it moves
 * with the brightness slider and with what else is on screen, which is why the
 * button is re-evaluated on screen changes (the panel says when there is no
 * room right now). */
- (BOOL)hdrExpansionAvailable
{
    NSWindow * const window = self.hdrButton.window;
    NSScreen * const screen = window.screen ?: NSScreen.mainScreen;
    /* The current headroom stays at 1 until something asks for extended
     * range; the potential one says whether the screen can offer it. */
    return screen.maximumExtendedDynamicRangeColorComponentValue > 1.0
        || screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1.0;
}

/* The expansion only ever runs on standard range video: a picture that is
 * already PQ or HLG is passed to the display layer untouched, so the switch
 * would have nothing to act on and is taken off the bar entirely. Read from the
 * elementary stream rather than from the video output, which is not up yet at
 * the point the bar first draws itself. */
- (BOOL)currentVideoIsAlreadyHDR
{
    /* The HDR controller also knows Dolby Vision found while decoding
     * (profile 5 does not signal PQ in the stream). */
    if ([MacLCHDRController sharedController].stream.isHDR)
        return YES;
    const video_transfer_func_t transfer =
        _playerController.selectedVideoTrack.videoTransferFunction;
    return transfer == TRANSFER_FUNC_SMPTE_ST2084
        || transfer == TRANSFER_FUNC_HLG;
}

- (void)hdrExpansionChanged:(NSNotification *)notification
{
    /* Posted from work queued on the main thread, which can run after the
     * interface and the player are gone. */
    if (getIntf() == NULL)
        return;
    [self updateHdrButton];
}

/* The HDR control is a format badge. For HDR video it names what is being
 * shown (DOLBY VISION, HDR10+, HDR10, HLG) and opens the HDR panel; for SDR
 * video on a display with extended range it switches SDR-to-HDR expansion. */
- (void)styleBadge:(NSButton *)button
         withTitle:(NSString *)title
            filled:(BOOL)filled
            dimmed:(BOOL)dimmed
{
    /* On reads at a glance: the accent fill and white text of a switched-on
     * control. Off is an outline; unavailable is a faint outline. */
    /* Playback metrics call this every second: a new title relays out the
     * whole bar, so only a real change restyles. */
    NSString * const style = [NSString stringWithFormat:@"%@|%d|%d|%@", title, filled, dimmed,
                              button.effectiveAppearance.name];
    if ([objc_getAssociatedObject(button, &kBadgeStyleKey) isEqualToString:style])
        return;
    objc_setAssociatedObject(button, &kBadgeStyleKey, style, OBJC_ASSOCIATION_COPY_NONATOMIC);

    NSColor * const textColor = filled ? NSColor.whiteColor
                              : dimmed ? MacLCDesign.tertiaryLabel : MacLCDesign.primaryLabel;
    button.attributedTitle =
        [[NSAttributedString alloc] initWithString:title
                                        attributes:[MacLCDesign badgeTextAttributesWithColor:textColor]];
    button.wantsLayer = YES;
    CALayer * const layer = button.layer;
    layer.cornerRadius = 5.0;
    layer.borderWidth = 1.0;

    __block CGColorRef border = NULL, fill = NULL;
    [button.effectiveAppearance performAsCurrentDrawingAppearance:^{
        border = filled ? MacLCDesign.accent.CGColor
               : (dimmed ? MacLCDesign.tertiaryLabel : MacLCDesign.primaryLabel).CGColor;
        fill = filled ? MacLCDesign.accent.CGColor : NSColor.clearColor.CGColor;
        CGColorRetain(border);
        CGColorRetain(fill);
    }];

    const BOOL wasFilled = layer.backgroundColor != NULL && CGColorGetAlpha(layer.backgroundColor) > 0.5;
    const BOOL changed = wasFilled != filled && button.window != nil;
    if (changed && !MacLCDesign.reducedMotion) {
        CABasicAnimation * const fade = [CABasicAnimation animationWithKeyPath:@"backgroundColor"];
        fade.fromValue = (__bridge id)(layer.presentationLayer.backgroundColor ?: layer.backgroundColor);
        fade.toValue = (__bridge id)fill;
        fade.duration = 0.25;
        [layer addAnimation:fade forKey:@"badgeFill"];

        CASpringAnimation * const pop = [CASpringAnimation animationWithKeyPath:@"transform"];
        pop.fromValue = [NSValue valueWithCATransform3D:[MacLCDesign centeredScale:(filled ? 0.86 : 1.08) forLayer:layer]];
        pop.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
        pop.damping = 12.0;
        pop.stiffness = 300.0;
        pop.duration = pop.settlingDuration;
        [layer addAnimation:pop forKey:@"badgePop"];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.borderColor = border;
    layer.backgroundColor = fill;
    [CATransaction commit];
    CGColorRelease(border);
    CGColorRelease(fill);
}

- (void)styleHdrBadgeWithTitle:(NSString *)title filled:(BOOL)filled dimmed:(BOOL)dimmed
{
    [self styleBadge:self.hdrButton withTitle:title filled:filled dimmed:dimmed];
}

- (void)updateHdrButton
{
    if (self.hdrButton == nil) {
        return;
    }

    if (_playerController.currentMediaIsAudioOnly) {
        self.hdrButton.hidden = YES;
        return;
    }
    self.hdrButton.hidden = NO;

    if ([self currentVideoIsAlreadyHDR]) {
        MacLCHDRController * const hdr = [MacLCHDRController sharedController];
        NSString * const name = MacLCHDRPresentationDisplayName(hdr.activePresentation);
        self.hdrButton.enabled = YES;
        self.hdrButton.state = NSControlStateValueOff;
        [self styleHdrBadgeWithTitle:MacLCHDRPresentationBadgeTitle(hdr.activePresentation)
                              filled:YES
                              dimmed:NO];
        self.hdrButton.toolTip =
            [NSString stringWithFormat:_NS("Playing in %@. Click for HDR options."), name];
        self.hdrButton.accessibilityLabel =
            [NSString stringWithFormat:_NS("HDR options, playing in %@"), name];
        return;
    }

    MacLCSDRToHDRState *state = [MacLCSDRToHDRState sharedState];
    const BOOL enabled = state.enabled;
    const BOOL available = [self hdrExpansionAvailable];

    self.hdrButton.enabled = YES;
    self.hdrButton.state =
        (enabled && available) ? NSControlStateValueOn : NSControlStateValueOff;
    [self styleHdrBadgeWithTitle:@"HDR" filled:(enabled && available) dimmed:!available];
    self.hdrButton.accessibilityLabel = _NS("Play SDR video in HDR");

    if (!available) {
        self.hdrButton.toolTip =
            [NSString stringWithFormat:@"%@ %@",
                _NS("This display has no extended range right now, so there is "
                    "nothing to play SDR video into."),
                _NS("Click for details.")];
    } else if (enabled) {
        NSString *levelDesc;
        if (state.quality == MacLCSDRToHDRQualityAuto) {
            levelDesc = [NSString stringWithFormat:_NS("Automatic (%@)"),
                         [MacLCSDRToHDRState displayNameForQuality:state.activeQuality]];
        } else {
            levelDesc = [MacLCSDRToHDRState displayNameForQuality:state.quality];
        }
        self.hdrButton.toolTip =
            [NSString stringWithFormat:_NS("Playing in HDR with %@. Click for options, Option-click to turn off."), levelDesc];
    } else {
        self.hdrButton.toolTip =
            _NS("Click to play this video in HDR. Option-click to turn on at once.");
    }
}

/* HDR video: open the HDR panel. SDR video: open SDR to HDR options panel,
 * or direct toggle on Option-click with OSD message. */
- (IBAction)toggleHDR:(id)sender
{
    if ([self currentVideoIsAlreadyHDR]) {
        [MacLCSDRToHDRPanelViewController closePanel];
        [MacLCHDRPanelViewController showRelativeToView:self.hdrButton
                                          preferredEdge:NSRectEdgeMaxY];
        return;
    }

    const BOOL optionPressed = ([NSEvent modifierFlags] & NSEventModifierFlagOption) != 0;
    if (optionPressed) {
        MacLCSDRToHDRState *state = [MacLCSDRToHDRState sharedState];
        const BOOL newEnabled = !state.enabled;
        state.enabled = newEnabled;
        if (newEnabled) {
            NSString *name = [MacLCSDRToHDRState displayNameForQuality:state.activeQuality];
            [[MacLCOSDController sharedController]
                showMessage:[NSString stringWithFormat:_NS("SDR to HDR: %@"), name]
                 symbolName:@"sun.max"];
        } else {
            [[MacLCOSDController sharedController]
                showMessage:_NS("SDR to HDR Off")
                 symbolName:@"sun.min"];
        }
    } else {
        [MacLCHDRPanelViewController closePanel];
        [MacLCSDRToHDRPanelViewController showRelativeToView:self.hdrButton
                                               preferredEdge:NSRectEdgeMaxY];
    }
}

- (void)frameInterpolationChanged:(NSNotification *)notification
{
    [self updateFrameRateButton];
}

/* The frame rate badge names what the video will be shown at once the frames
 * in between have been made up: "120" for 24 fps material on a ProMotion
 * panel. Off, or with nothing to gain, it just reads FPS. */
- (void)updateFrameRateButton
{
    if (self.frameRateButton == nil) {
        return;
    }

    if (_playerController.currentMediaIsAudioOnly) {
        self.frameRateButton.hidden = YES;
        return;
    }
    self.frameRateButton.hidden = NO;

    const BOOL enabled = MacLCFrameInterpolation.isEnabled;
    /* Declared by the file, else measured while it plays. */
    const unsigned source = MacLCPlaybackMetrics.sharedMetrics.sourceFrameRate;
    const unsigned output =
        [MacLCFrameInterpolation outputFrameRateForSourceFrameRate:source];
    const BOOL worthwhile = output > 0;

    self.frameRateButton.enabled = YES;
    self.frameRateButton.state = enabled ? NSControlStateValueOn : NSControlStateValueOff;

    /* On shows the rate really reaching the screen once it is measured. */
    const double shown = MacLCPlaybackMetrics.sharedMetrics.displayedFrameRate;
    NSString *title = @"FPS";
    if (enabled && shown > source + 2.0)
        title = [NSString stringWithFormat:@"%.0f", shown];
    else if (enabled && worthwhile)
        title = [NSString stringWithFormat:@"%u", output];
    [self styleBadge:self.frameRateButton
           withTitle:title
              filled:enabled
              dimmed:!enabled && source != 0 && !worthwhile];

    if (source == 0) {
        self.frameRateButton.toolTip =
            _NS("Motion interpolation. Click for the switch and its settings.");
        self.frameRateButton.accessibilityLabel = _NS("Motion interpolation");
    } else if (!worthwhile) {
        self.frameRateButton.toolTip =
            [NSString stringWithFormat:
                _NS("This video runs at %u fps, which the display already matches, "
                    "so there is nothing to interpolate. Click for the settings."),
                source];
        self.frameRateButton.accessibilityLabel =
            _NS("Motion interpolation, nothing to interpolate");
    } else if (enabled) {
        self.frameRateButton.toolTip =
            [NSString stringWithFormat:
                _NS("Playing %u fps as %u fps. Click for the switch and its settings, "
                    "or hold Option and click to switch it off."), source, output];
        self.frameRateButton.accessibilityLabel =
            [NSString stringWithFormat:_NS("Motion interpolation on, playing at %u fps"),
                                       output];
    } else {
        self.frameRateButton.toolTip =
            [NSString stringWithFormat:
                _NS("Make up the frames in between and play %u fps as %u fps. Motion "
                    "gets smoother, and invented frames can smear around fast edges. "
                    "Click for the settings, or hold Option and click to switch it on."),
                source, output];
        self.frameRateButton.accessibilityLabel = _NS("Motion interpolation off");
    }
}

/* Click opens the panel, whose switch is the first thing in it. Option-click
 * is the shortcut for people who only want it on or off. */
- (IBAction)openFrameInterpolation:(id)sender
{
    if ((NSApp.currentEvent.modifierFlags & NSEventModifierFlagOption) != 0) {
        [MacLCFrameInterpolation setEnabled:!MacLCFrameInterpolation.isEnabled];
        [self updateFrameRateButton];
        return;
    }

    [MacLCFrameInterpolationPanelViewController
        showRelativeToView:self.frameRateButton preferredEdge:NSRectEdgeMaxY];
}

- (void)playbackRateChanged:(NSNotification *)notification
{
    [self updatePlaybackRateButton];
}

- (void)updatePlaybackRateButton
{
    self.playbackRateButton.title =
        [NSString stringWithFormat:@"%.1fx", _playerController.playbackRate];
    self.playbackRateButton.enabled = _playerController.rateChangable;
    self.playbackRateButton.font = [MacLCDesign monospacedDigitFontForTextStyle:NSFontTextStyleCaption1 weight:NSFontWeightMedium];
    self.playbackRateButton.contentTintColor = MacLCDesign.primaryLabel;
}

- (IBAction)openPlaybackRate:(id)sender
{
    NSSlider * const playbackRateSlider = [[NSSlider alloc] init];
    playbackRateSlider.frame = NSMakeRect(0, 0, 272, 17);
    playbackRateSlider.target = self;
    playbackRateSlider.action = @selector(rateSliderAction:);
    playbackRateSlider.minValue = -34.;
    playbackRateSlider.maxValue = 34.;
    playbackRateSlider.sliderType = NSSliderTypeLinear;
    playbackRateSlider.numberOfTickMarks = 17;
    playbackRateSlider.controlSize = NSControlSizeSmall;

    const double value = 17.0 * log(_playerController.playbackRate) / log(2.);
    const int sliderIntValue = (int)((value > 0) ? value + 0.5 : value - 0.5);
    playbackRateSlider.intValue = sliderIntValue;

    const CGFloat inset = 12.;
    const CGFloat verticalInset = inset / 2.;
    const NSSize sliderSize = playbackRateSlider.frame.size;
    NSView * const containerView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, sliderSize.width + inset * 2, sliderSize.height + verticalInset * 2)];
    playbackRateSlider.frame = NSMakeRect(inset, verticalInset, sliderSize.width, sliderSize.height);
    [containerView addSubview:playbackRateSlider];

    NSMenuItem * const menuItem = [[NSMenuItem alloc] init];
    menuItem.title = _NS("Playback rate");
    menuItem.view = containerView;

    NSMenu * const menu = [[NSMenu alloc] initWithTitle:_NS("Playback rate")];
    [menu addItem:menuItem];
    [menu popUpMenuPositioningItem:nil
                        atLocation:self.playbackRateButton.frame.origin
                            inView:((NSView *)sender).superview];
}

- (IBAction)rateSliderAction:(id)sender
{
    NSSlider * const slider = (NSSlider *)sender;
    _playerController.playbackRate = pow(2, (double)slider.intValue / 17);
}

- (IBAction)openBookmarks:(id)sender
{
    [VLCMain.sharedInstance.bookmarks toggleWindow:sender];
}

- (IBAction)openSubtitlesMenu:(id)sender
{
    [MacLCGlassMenuPopover showMenu:VLCMain.sharedInstance.mainMenu.subtitlesMenu relativeToView:_subtitlesButton];
}

- (IBAction)openAudioMenu:(id)sender
{
    [MacLCGlassMenuPopover showMenu:VLCMain.sharedInstance.mainMenu.audioMenu relativeToView:_audioButton];
}

- (IBAction)openVideoMenu:(id)sender
{
    [MacLCGlassMenuPopover showMenu:VLCMain.sharedInstance.mainMenu.videoMenu relativeToView:self.videoButton];
}

- (IBAction)toggleFloatOnTop:(id)sender
{
    vout_thread_t * const p_vout = [self windowVoutThread];
    if (!p_vout) {
        return;
    }
    [_playerController performVideoOutputRequest:^{ var_ToggleBool(p_vout, "video-on-top"); }
                                         cleanup:^{ vout_Release(p_vout); }];
}

- (IBAction)toggleLyrics:(id)sender
{
    _playerController.showLyrics = !_playerController.showLyrics;
}

- (void)updateAvailableButtons:(id)sender
{
    const BOOL currentItemIsAudio = _playerController.currentMediaIsAudioOnly;
    self.videoButton.hidden = currentItemIsAudio;
    self.subtitlesButton.hidden = currentItemIsAudio;

    if (!VLCMain.sharedInstance.libraryController.shouldUseMediaLibrary) {
        self.bookmarksButton.hidden = YES;
    }

    [self updateLyricsButton:nil];
    [self updateHdrButton];
}

- (void)playerStateUpdated:(NSNotification *)notification
{
    [super playerStateUpdated:notification];
    self.playButton.contentTintColor = MacLCDesign.primaryLabel;
}

- (void)updateCurrentItemDisplayControls:(NSNotification *)notification
{
    [super updateCurrentItemDisplayControls:notification];
    self.forwardButton.contentTintColor = MacLCDesign.primaryLabel;
    self.backwardButton.contentTintColor = MacLCDesign.primaryLabel;
    self.jumpForwardButton.contentTintColor = MacLCDesign.primaryLabel;
    self.jumpBackwardButton.contentTintColor = MacLCDesign.primaryLabel;
}

- (void)updateMuteVolumeButtonImage
{
    [super updateMuteVolumeButtonImage];
    self.muteVolumeButton.contentTintColor = MacLCDesign.primaryLabel;
}

@end

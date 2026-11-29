/*****************************************************************************
 * VLCMainVideoViewController.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2024 VLC authors and VideoLAN
 *
 * Authors: Claudio Cambra <developer@claudiocambra.com>
 *          Maxime Chapelet <umxprime at videolabs dot io>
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

#import "VLCMainVideoViewController.h"

#import <vlc_common.h>

#import "extensions/NSAnimationContext+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"
#import "extensions/NSView+VLCAdditions.h"
#import "extensions/NSWindow+VLCAdditions.h"

#import "library/VLCInputItem.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryWindow.h"
#import "library/VLCLibraryWindowSidebarRootViewController.h"
#import "library/VLCLibraryWindowSplitViewController.h"

#import "main/VLCMain.h"

#import "playqueue/VLCPlayerController.h"
#import "playqueue/VLCPlayQueueController.h"

#import "private/PIPSPI.h"

#import "theme/MacLCDesign.h"

#import "views/VLCBottomBarView.h"
#import "views/VLCPlaybackEndViewController.h"
#import "views/VLCUIUnits.h"

#import "windows/controlsbar/VLCMainVideoViewControlsBar.h"

#import "windows/video/VLCMainVideoViewAudioMediaDecorativeView.h"
#import "windows/video/VLCMainVideoViewOverlayView.h"
#import "windows/video/VLCVideoOutputProvider.h"
#import "windows/video/VLCVideoWindowCommon.h"

#import "hdr/MacLCHDRCardView.h"
#import "theme/MacLCGlassView.h"
#import "windows/video/MacLCStatsOverlay.h"
#import "theme/MacLCDesign.h"
#import "theme/MacLCOSDView.h"
#import "hdr/MacLCHDRController.h"
#import "coreinteraction/MacLCOSDController.h"
#import "cast/MacLCCastStatusView.h"
#import "torrent/MacLCTorrentLoadingView.h"

#import "MacLC-Swift.h"

NSString * const VLCUseClassicVideoPlayerLayoutKey = @"VLCUseClassicVideoPlayerLayoutKey";

/* The back and play queue glass circles: the large control size, the
 * tallest that fits the 32 pt title bar beside the traffic lights. */
static const CGFloat VLCMainVideoTopButtonDiameter = 28.0;
/* From the traffic lights to the back button, as in the library toolbar. */
static const CGFloat VLCMainVideoTopButtonGap = 14.0;

@interface PIPVoutViewController : NSViewController
@property (nonatomic) NSRect previousBounds;
@property (nonatomic, copy) void (^boundsChangeHandler)(void);
@end

@implementation PIPVoutViewController

- (void)setView:(NSView *)view {
    [super setView:view];
    self.previousBounds = NSZeroRect;
}

- (void)viewDidLoad {
    [super viewDidLoad];
}

- (void)viewWillAppear {
    [super viewWillAppear];

    if (self.view.superview) {
        [self.view applyConstraintsToFillSuperview];
    }
}

- (void)viewDidAppear {
    [super viewDidAppear];
}

- (void)viewDidLayout 
{
    [super viewDidLayout];

    NSRect currentBounds = self.view.bounds;
    if (!NSIsEmptyRect(currentBounds) && !NSEqualRects(currentBounds, _previousBounds)) {
            _previousBounds = currentBounds;

            dispatch_async(dispatch_get_main_queue(), ^{
                if (self.boundsChangeHandler) {
                    self.boundsChangeHandler();
                    self.boundsChangeHandler = nil;
                }
            });
    }
}
@end

@interface VLCMainVideoViewController() <PIPViewControllerDelegate>
{
    NSTimer *_hideControlsTimer;
    NSLayoutConstraint *_returnButtonBottomConstraint;
    NSLayoutConstraint *_playQueueButtonBottomConstraint;
    PIPViewController *_pipViewController;
    PIPVoutViewController *_voutViewController;
    MacLCOSDView *_osdView;
    NSLayoutConstraint *_osdTopConstraint;
    MacLCCastStatusView *_castStatusView;
    MacLCTorrentLoadingController *_torrentLoading;

    BOOL _isFadingIn;
}

@property NSWindow *retainedWindow;
@property (readonly) BOOL classic;
@property (readwrite) BOOL voutTaken;
@property BOOL supportPromptShown;

@end

@implementation VLCMainVideoViewController

- (instancetype)init
{
    const BOOL classic = [NSUserDefaults.standardUserDefaults boolForKey:VLCUseClassicVideoPlayerLayoutKey];
    NSString * const nibName = classic ? @"VLCClassicMainVideoView" : @"VLCMainVideoView";
    self = [super initWithNibName:nibName bundle:nil];
    if (self) {
        _classic = classic;
        _isFadingIn = NO;
        _voutTaken = NO;

        NSNotificationCenter * const notificationCenter = NSNotificationCenter.defaultCenter;
        [notificationCenter addObserver:self
                               selector:@selector(playerCurrentMediaItemChanged:)
                                   name:VLCPlayerCurrentMediaItemChanged
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(toggleStatsOverlay:)
                                   name:MacLCStatsOverlayToggleNotification
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(playerCurrentItemTrackListChanged:)
                                   name:VLCPlayerTrackListChanged
                                 object:nil];
        [notificationCenter addObserver:self
                                   selector:@selector(playerBufferChanged:)
                                   name:VLCPlayerBufferChanged
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(floatOnTopChanged:)
                                   name:VLCWindowFloatOnTopChangedNotificationName
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(shouldShowControls:)
                                   name:VLCVideoWindowShouldShowFullscreenController
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(pictureInPictureChanged:)
                                   name:VLCPlayerPictureInPictureChanged
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(hdrCardShouldAppear:)
                                   name:MacLCHDRCardShouldAppearNotification
                                 object:nil];
        [notificationCenter addObserver:self
                               selector:@selector(osdShouldShow:)
                                   name:MacLCOSDShouldShowNotification
                                 object:nil];

        Class PIPViewControllerClass = NSClassFromString(@"PIPViewController");
        _pipViewController = [[PIPViewControllerClass alloc] init];
        _pipViewController.delegate = self;
        _pipViewController.userCanResize = true;
    }
    return self;
}

/* The HDR card belongs to the video the user is watching: only the visible
 * video view that is actually showing a picture presents it. */
- (void)hdrCardShouldAppear:(NSNotification *)notification
{
    NSWindow * const window = self.view.window;
    if (window == nil || !window.isVisible || self.view.hiddenOrHasHiddenAncestor)
        return;
    if (!(window.occlusionState & NSWindowOcclusionStateVisible))
        return;
    VLCPlayerController * const player =
        VLCMain.sharedInstance.playQueueController.playerController;
    if (player.currentMediaIsAudioOnly)
        return;
    msg_Dbg(getIntf(), "presenting the HDR format card");
    [MacLCHDRCardView presentInView:self.view fullScreen:player.fullscreen];
}

/* Messages over the video (volume, speed, tracks...) go to the video the
 * user is watching; those the controls already show wait until they hide. */
- (void)osdShouldShow:(NSNotification *)notification
{
    NSWindow * const window = self.view.window;
    if (window == nil || !window.isVisible || self.view.hiddenOrHasHiddenAncestor)
        return;
    if (!(window.occlusionState & NSWindowOcclusionStateVisible))
        return;
    VLCPlayerController * const player =
        VLCMain.sharedInstance.playQueueController.playerController;
    /* One capsule at a time: the view the video plays in, or - for audio,
     * which has no video output - the one in the key window. */
    vout_thread_t * const hosted = self.voutView.voutThread; /* held */
    if (hosted != NULL)
        vout_Release(hosted);
    if (hosted == NULL && !(window.isKeyWindow && player.currentMediaIsAudioOnly))
        return;
    NSDictionary *info = notification.userInfo;
    if ([info[MacLCOSDOnlyWithoutControlsKey] boolValue]
        && self.mainControlsView.alphaValue > 0.5)
        return;

    const CGFloat inset = player.fullscreen ? MacLCDesign.overlayInsetFullScreen
                                            : MacLCDesign.overlayInsetWindowed;
    if (_osdView == nil) {
        _osdView = [[MacLCOSDView alloc] initWithFrame:NSZeroRect];
        [self.view addSubview:_osdView positioned:NSWindowAbove relativeTo:nil];
        _osdTopConstraint = [_osdView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor
                                                               constant:inset];
        [NSLayoutConstraint activateConstraints:@[
            [_osdView.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
            [_osdView.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor
                                                         multiplier:0.8],
            _osdTopConstraint,
        ]];
    } else {
        _osdTopConstraint.constant = inset;
        /* Stay above whatever was added since (the HDR card, panels). */
        [self.view addSubview:_osdView positioned:NSWindowAbove relativeTo:nil];
    }

    NSNumber *level = info[MacLCOSDLevelKey];
    [_osdView showMessage:info[MacLCOSDMessageKey]
               symbolName:info[MacLCOSDSymbolKey]
                    level:level ? level.doubleValue : -1.0];
}

- (void)setupAudioDecorativeView
{
    _audioDecorativeView = [VLCMainVideoViewAudioMediaDecorativeView fromNibWithOwner:self];
    _audioDecorativeView.translatesAutoresizingMaskIntoConstraints = NO;

    if (!self.classic) {
        // Only set up button constraints for standard layout
        _bottomButtonStackViewConstraint =
            [self.bottomBarView.topAnchor constraintEqualToAnchor:self.centralControlsStackView.bottomAnchor];
        [self updateLyricsInsets];
    }

    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    [self updateDecorativeViewVisibilityOnControllerChange:controller];
}

- (void)viewDidLoad
{
    self.loadingIndicator.hidden = YES;

    /* While the media plays on a TV there is no local picture: say where it
     * plays, over the (black) video area. The view hides itself otherwise. */
    _castStatusView = [[MacLCCastStatusView alloc] initWithFrame:NSZeroRect];
    [self.voutContainingView addSubview:_castStatusView positioned:NSWindowAbove relativeTo:nil];
    [_castStatusView applyConstraintsToFillSuperview];

    /* The animated "torrent is opening" screen: above the video, below the
     * controls (the controller follows the torrent monitor by itself). */
    _torrentLoading = [[MacLCTorrentLoadingController alloc] initWithHostView:self.view
                                                                 controlsView:self.mainControlsView
                                                                  avoidedView:self.bottomBarView];

    BOOL floatOnTopActive = NO;
    VLCVideoWindowCommon * const window = (VLCVideoWindowCommon *)self.view.window;
    vout_thread_t * const p_vout = window.videoViewController.voutView.voutThread;
    if (p_vout) {
        floatOnTopActive = var_GetBool(p_vout, "video-on-top");
        vout_Release(p_vout);
    }
    self.floatOnTopIndicatorImageView.hidden = !floatOnTopActive;

    _autohideControls = YES;

    [self setDisplayLibraryControls:NO];
    [self updatePlayQueueToggleState];
    [self updateLibraryControls];

    self.returnButton.image = [MacLCDesign symbolNamed:@"chevron.backward"
                                             pointSize:15.
                                                weight:NSFontWeightSemibold
                                    accessibilityLabel:_NS("Back to Library")];
    self.returnButton.toolTip = _NS("Back to Library");
    [self.returnButton.cell setAccessibilityLabel:_NS("Back to Library")];

    self.playQueueButton.image = [MacLCDesign symbolNamed:@"list.bullet"
                                                pointSize:15.
                                                   weight:NSFontWeightSemibold
                                       accessibilityLabel:_NS("Play Queue")];
    self.playQueueButton.toolTip = _NS("Play Queue");
    [self.playQueueButton.cell setAccessibilityLabel:_NS("Play Queue")];

    _returnButtonBottomConstraint = [NSLayoutConstraint constraintWithItem:_returnButton
                                                                 attribute:NSLayoutAttributeBottom
                                                                 relatedBy:NSLayoutRelationEqual
                                                                    toItem:_fakeTitleBar
                                                                 attribute:NSLayoutAttributeBottom
                                                                multiplier:1.
                                                                  constant:0];
    _playQueueButtonBottomConstraint = [NSLayoutConstraint constraintWithItem:_playQueueButton
                                                                    attribute:NSLayoutAttributeBottom
                                                                    relatedBy:NSLayoutRelationEqual
                                                                       toItem:_fakeTitleBar
                                                                    attribute:NSLayoutAttributeBottom
                                                                   multiplier:1.
                                                                     constant:0];

    _returnButtonBottomConstraint.active = NO;
    _playQueueButtonBottomConstraint.active = NO;

    [self setupAudioDecorativeView];
    [self.controlsBar update];
    [self updateFloatOnTopIndicator];
    [self updateLyricsInsets];
    
    // For classic layout, create constraint for video view to fill main view when controls are hidden
    if (self.classic) {
        _videoViewBottomToViewConstraint = [self.voutContainingView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor];
        self.videoViewBottomToViewConstraint.active = NO;

        NSVisualEffectView * const controlsBackgroundView = [[NSVisualEffectView alloc] initWithFrame:self.bottomBarView.frame];
        controlsBackgroundView.translatesAutoresizingMaskIntoConstraints = NO;
        controlsBackgroundView.blendingMode = NSVisualEffectBlendingModeWithinWindow;
        controlsBackgroundView.material = NSVisualEffectMaterialTitlebar;
        [self.bottomBarView addSubview:controlsBackgroundView positioned:NSWindowBelow relativeTo:self.bottomBarView.subviews.firstObject];
        [controlsBackgroundView applyConstraintsToFillSuperview];
    } else {
        [self installGlassSurfaces];
    }
}

/* Stats for Nerds, below the title bar of the window whose bar asked. */
- (void)toggleStatsOverlay:(NSNotification *)notification
{
    if (notification.object != nil && notification.object != self.view.window)
        return;
    [MacLCStatsOverlayView toggleInView:self.view topInset:56.0];
}

/* Liquid Glass for everything that floats over the picture (macOS 26; a HUD
 * material with a hairline edge elsewhere or under Reduce Transparency):
 * the controls capsule at the bottom, a pill behind the central transport
 * controls, and round glass behind the back and play queue buttons. The
 * controls themselves stay where the layout puts them; the glass sits under
 * them and follows their frames. */
- (void)installGlassSurfaces
{
    self.bottomBarView.wantsLayer = YES;
    self.bottomBarView.layer.cornerRadius = MacLCDesign.capsuleCornerRadius;
    self.bottomBarView.layer.masksToBounds = NO;

    MacLCGlassView * const barGlass = [[MacLCGlassView alloc] initWithFrame:self.bottomBarView.bounds];
    barGlass.translatesAutoresizingMaskIntoConstraints = NO;
    barGlass.cornerRadius = MacLCDesign.capsuleCornerRadius;
    barGlass.forcesDarkAppearance = YES;
    [self.bottomBarView addSubview:barGlass
                        positioned:NSWindowBelow
                        relativeTo:self.bottomBarView.subviews.firstObject];
    [barGlass applyConstraintsToFillSuperview];
    /* The bar's controls go inside the glass, so the glass answers presses
     * (macOS 27 interactive glass) instead of lying inert behind them. */
    [barGlass adoptSubviewsOfView:self.bottomBarView];
    barGlass.interactive = YES;

    NSView * const container = self.centralControlsStackView.superview;
    if (container != nil) {
        MacLCGlassView * const transportGlass = [[MacLCGlassView alloc] initWithFrame:NSZeroRect];
        transportGlass.translatesAutoresizingMaskIntoConstraints = NO;
        transportGlass.forcesDarkAppearance = YES;
        /* Capsule: the radius is clamped to half the height whatever the
         * button size (32, 48 or 64 pt) the window size selects. */
        transportGlass.cornerRadius = 40.0;
        [container addSubview:transportGlass
                   positioned:NSWindowBelow
                   relativeTo:self.centralControlsStackView];
        [NSLayoutConstraint activateConstraints:@[
            [transportGlass.leadingAnchor constraintEqualToAnchor:self.centralControlsStackView.leadingAnchor constant:-20.0],
            [transportGlass.trailingAnchor constraintEqualToAnchor:self.centralControlsStackView.trailingAnchor constant:20.0],
            [transportGlass.topAnchor constraintEqualToAnchor:self.centralControlsStackView.topAnchor constant:-8.0],
            [transportGlass.bottomAnchor constraintEqualToAnchor:self.centralControlsStackView.bottomAnchor constant:8.0],
        ]];
        [transportGlass bind:NSHiddenBinding
                    toObject:self.centralControlsStackView
                 withKeyPath:@"hidden"
                     options:nil];
    }

    /* Back and play queue: system glass circles, so the glass itself shows
     * hover, press, focus and the queue's on state. -updateLibraryControls
     * centres them on the traffic lights. */
    for (NSButton * const button in @[self.returnButton, self.playQueueButton]) {
        button.shadow = nil;
        button.bezelStyle = NSBezelStyleGlass;
        button.borderShape = NSControlBorderShapeCircle;
        button.controlSize = NSControlSizeLarge;
        button.contentTintColor = nil;
        button.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [NSLayoutConstraint activateConstraints:@[
            [button.widthAnchor constraintEqualToConstant:VLCMainVideoTopButtonDiameter],
            [button.heightAnchor constraintEqualToConstant:VLCMainVideoTopButtonDiameter],
        ]];
    }

    /* No title bar strip behind them: glass floats on the picture, and the
     * overlay's gradient, pulled up to the window's top edge, keeps the
     * traffic lights and the circles readable on a bright frame. The strip
     * stays as an invisible spacer (lyrics insets, cover art). */
    self.fakeTitleBar.hidden = YES;
    for (NSLayoutConstraint * const constraint in self.overlayView.superview.constraints) {
        if (constraint.firstItem == self.overlayView &&
            constraint.firstAttribute == NSLayoutAttributeTop &&
            constraint.secondItem == self.fakeTitleBar) {
            constraint.active = NO;
        }
    }
    [self.overlayView.topAnchor constraintEqualToAnchor:self.fakeTitleBar.topAnchor].active = YES;
    self.overlayView.drawGradientForTopControls = YES;
}

- (void)updateLyricsInsets
{
    const CGFloat topInset = self.fakeTitleBar.frame.size.height + VLCUIUnits.largeSpacing;
    const CGFloat bottomInset = self.bottomBarView.frame.size.height + VLCUIUnits.largeSpacing;

    NSScrollView * const scrollView = self.audioDecorativeView.lyricsScrollView;
    scrollView.automaticallyAdjustsContentInsets = NO;
    scrollView.contentInsets = NSEdgeInsetsMake(topInset, 0, bottomInset, 0);
    scrollView.scrollerInsets = NSEdgeInsetsMake(topInset, 0, 0, 0);
}

- (BOOL)isVisualizationActive
{
    BOOL isVisualActive;
    VLCPlayerController * const controller = VLCMain.sharedInstance.playQueueController.playerController;
    audio_output_t * const p_aout = controller.mainAudioOutput;
    if (!p_aout) {
        return NO;
    }
    
    char *psz_visual = var_GetString(p_aout, "visual");
    isVisualActive = psz_visual && psz_visual[0] != '\0';
    
    free(psz_visual);
    aout_Release(p_aout);
    
    return isVisualActive;
}

- (void)updateDecorativeViewVisibilityOnControllerChange:(VLCPlayerController *)controller
{
    const BOOL isAudioOnly = controller.currentMediaIsAudioOnly;
    const BOOL isVisualActive = [self isVisualizationActive];
    const BOOL decorativeViewVisible = isAudioOnly && !isVisualActive;

    // Keep voutView mounted so the macOS vout module always finds an in-window
    // NSView when WindowEnable runs. Otherwise an audio item that later exposes
    // a video track (e.g. m4b chapter slides) races: WindowEnable can land
    // before VLCPlayerTrackListChanged re-attaches voutView, and the vout
    // module then binds its layer to a detached view.
    if (self.voutView.superview != self.voutContainingView) {
        [self.voutContainingView addSubview:self.voutView
                                 positioned:NSWindowBelow
                                 relativeTo:nil];
        [self.voutView applyConstraintsToFillSuperview];
    }

    if (decorativeViewVisible) {
        if (self.audioDecorativeView.superview != self.voutContainingView) {
            [self.voutContainingView addSubview:self.audioDecorativeView];
            [self.audioDecorativeView applyConstraintsToFillSuperview];
        }
    } else {
        [self.audioDecorativeView removeFromSuperview];
    }

    if (decorativeViewVisible) {
        [self setAutohideControls:NO];
        self.centerButtonStackInViewConstraint.active = NO;
        self.bottomButtonStackViewConstraint.active = YES;
        self.prevButtonSizeConstraint.constant = VLCUIUnits.smallPlaybackControlButtonSize;
        self.playButtonSizeConstraint.constant = VLCUIUnits.smallPlaybackControlButtonSize;
        self.nextButtonSizeConstraint.constant = VLCUIUnits.smallPlaybackControlButtonSize;
        self.jumpBackwardButtonSizeConstraint.constant = VLCUIUnits.smallPlaybackControlButtonSize;
        self.jumpForwardButtonSizeConstraint.constant = VLCUIUnits.smallPlaybackControlButtonSize;
        [self applyAudioDecorativeViewForegroundCoverArtViewConstraints];
    } else {
        [self setAutohideControls:!self.classic];
        self.bottomButtonStackViewConstraint.active = NO;
        self.centerButtonStackInViewConstraint.active = YES;
        self.prevButtonSizeConstraint.constant = VLCUIUnits.mediumPlaybackControlButtonSize;
        self.playButtonSizeConstraint.constant = VLCUIUnits.largePlaybackControlButtonSize;
        self.nextButtonSizeConstraint.constant = VLCUIUnits.mediumPlaybackControlButtonSize;
        self.jumpBackwardButtonSizeConstraint.constant = VLCUIUnits.mediumPlaybackControlButtonSize;
        self.jumpForwardButtonSizeConstraint.constant = VLCUIUnits.mediumPlaybackControlButtonSize;
    }
}

- (void)applyAudioDecorativeViewForegroundCoverArtViewConstraints
{
    if (self.classic) {
        return;
    }
    if (![self.view.subviews containsObject:self.voutContainingView] ||
        ![self.voutContainingView.subviews containsObject:self.audioDecorativeView]) {
        return;
    }

    NSView * const foregroundCoverArtView = self.audioDecorativeView.foregroundCoverArtView;
    [NSLayoutConstraint activateConstraints:@[
        [self.centralControlsStackView.topAnchor constraintGreaterThanOrEqualToAnchor:foregroundCoverArtView.bottomAnchor constant:VLCUIUnits.largeSpacing],
        [self.fakeTitleBar.bottomAnchor constraintLessThanOrEqualToAnchor:foregroundCoverArtView.topAnchor constant:-VLCUIUnits.largeSpacing]
    ]];
}

- (void)playerCurrentMediaItemChanged:(NSNotification *)notification
{
    NSParameterAssert(notification);
    VLCPlayerController * const controller = notification.object;
    NSAssert(controller != nil, 
             @"Player current media item changed notification should have valid player controller");
    [self updateDecorativeViewVisibilityOnControllerChange:controller];

    // New item playing, dismiss playback end view
    [self.playbackEndViewController.countdownTimer invalidate];
    [self.playbackEndViewController.view removeFromSuperview];

    /* After the HDR card has had its six seconds. The first call into Swift
     * would load SwiftUI's type data in the middle of a start of playback:
     * only when a pill was shown. */
    if (_supportPromptShown) {
        _supportPromptShown = NO;
        [MacLCSupport dismissPromptIn:self.view];
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(askForSupportIfDue:)
                                               object:nil];
    [self performSelector:@selector(askForSupportIfDue:) withObject:@0 afterDelay:8.0];
}

/* Now and then, a few seconds into a film, a pill offers Support MacLC;
 * MacLCSupportNudge.swift decides when (never at every film). One count per
 * film even when several video views see it start; a film still buffering
 * (a torrent) is looked at again for about a minute. */
- (void)askForSupportIfDue:(NSNumber *)attempt
{
    static NSString *lastFilm;
    NSWindow * const window = self.view.window;
    if (window == nil || !window.isVisible || self.view.hiddenOrHasHiddenAncestor)
        return;
    if (!(window.occlusionState & NSWindowOcclusionStateVisible))
        return;
    VLCPlayerController * const player =
        VLCMain.sharedInstance.playQueueController.playerController;
    NSString * const film = player.currentMedia.MRL;
    if (film == nil || [film isEqualToString:lastFilm] || player.currentMediaIsAudioOnly)
        return;
    if (player.playerState != VLC_PLAYER_STATE_PLAYING || player.length <= 0) {
        if (attempt.integerValue < 8)
            [self performSelector:@selector(askForSupportIfDue:)
                       withObject:@(attempt.integerValue + 1)
                       afterDelay:8.0];
        return;
    }
    if (player.length < VLC_TICK_FROM_SEC(20 * 60))
        return;
    lastFilm = film;
    if (![MacLCSupport shouldAskForFilm])
        return;
    _supportPromptShown = YES;
    [MacLCSupport presentPromptIn:self.view fullScreen:player.fullscreen support:^{
        const BOOL wasPlaying = player.playerState == VLC_PLAYER_STATE_PLAYING;
        if (wasPlaying)
            [player pause];
        [MacLCSupport presentSheetIn:self.view.window completion:^{
            if (wasPlaying)
                [player resume];
        }];
    }];
}

- (void)playerCurrentItemTrackListChanged:(NSNotification *)notification
{
    NSParameterAssert(notification);
    VLCPlayerController * const controller = notification.object;
    NSAssert(controller != nil, 
             @"Player current item track list changed notification should have valid player controller");
    [self updateDecorativeViewVisibilityOnControllerChange:controller];
}

- (void)playerBufferChanged:(NSNotification *)notification
{
    NSParameterAssert(notification);
    NSParameterAssert(notification.userInfo != nil);

    NSNumber * const bufferFillNumber = notification.userInfo[VLCPlayerBufferFill];
    NSAssert(bufferFillNumber != nil, @"Buffer fill number should not be nil");

    const float bufferFill = bufferFillNumber.floatValue;
    self.loadingIndicator.hidden = bufferFill == 1.0;
    if (self.loadingIndicator.hidden) {
        [self.loadingIndicator stopAnimation:self];
    } else {
        [self.loadingIndicator startAnimation:self];
    }
}

- (void)floatOnTopChanged:(NSNotification *)notification
{
    VLCVideoWindowCommon * const videoWindow = (VLCVideoWindowCommon *)notification.object;
    NSAssert(videoWindow != nil, @"Received video window should not be nil!");
    VLCVideoWindowCommon * const selfVideoWindow = (VLCVideoWindowCommon *)self.view.window;

    if (videoWindow != selfVideoWindow) {
        return;
    }

    [self updateFloatOnTopIndicator];
}

- (void)updateFloatOnTopIndicator
{
    vout_thread_t * const voutThread = self.voutView.voutThread;
    if (voutThread == NULL) {
        return;
    }

    const bool floatOnTopEnabled = var_GetBool(voutThread, "video-on-top");
    vout_Release(voutThread);
    self.floatOnTopIndicatorImageView.hidden = !floatOnTopEnabled;
}

- (BOOL)mouseOnControls
{
    NSPoint mousePos = [self.view.window mouseLocationOutsideOfEventStream];

    return [_centralControlsStackView mouse:mousePos inRect:_centralControlsStackView.frame] ||
        [_controlsBar.bottomBarView mouse:mousePos inRect: _controlsBar.bottomBarView.frame] ||
        [_returnButton mouse:mousePos inRect: _returnButton.frame] ||
        [_playQueueButton mouse:mousePos inRect: _playQueueButton.frame];
}

- (void)stopAutohideTimer
{
    [_hideControlsTimer invalidate];
}

- (void)startAutohideTimer
{
    /* Do nothing if timer is already in place */
    if (_hideControlsTimer.valid) {
        return;
    }

    /* The interface is gone while the application quits, but fade
     * animations queued before can still complete and land here: there
     * is nothing left to hide then, and no object to read the timeout
     * from (var_Create asserts on a NULL object). */
    intf_thread_t * const p_intf = getIntf();
    if (p_intf == NULL) {
        return;
    }

    /* Get timeout and make sure it is not lower than 1 second */
    long long timeToKeepVisibleInSec = MAX(var_InheritInteger(p_intf, "mouse-hide-timeout") / 1000, 1);

    _hideControlsTimer = [NSTimer scheduledTimerWithTimeInterval:timeToKeepVisibleInSec
                                                          target:self
                                                        selector:@selector(shouldHideControls:)
                                                        userInfo:nil
                                                         repeats:NO];
}

- (void)shouldHideControls:(id)sender
{
    [self hideControls];
    [NSCursor setHiddenUntilMouseMoves: YES];
}

- (void)hideControls
{
    if (self.voutTaken) {
        return;
    }

    [self stopAutohideTimer];

    if ([self mouseOnControls]) {
        [self showControls];
        return;
    }

    if (self.classic) {
        self.videoViewBottomConstraint.active = NO;
        self.videoViewBottomToViewConstraint.active = YES;
    }

    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:VLCUIUnits.controlsFadeAnimationDuration
                                                              changes:^(NSAnimationContext * const _Nonnull __unused context) {
        [self->_mainControlsView.animator setAlphaValue:0.0f];
        [self->_floatOnTopIndicatorImageView.animator setAlphaValue:0.0f];
    } completionHandler:nil];
}

- (void)setAutohideControls:(BOOL)autohide
{
    if (_autohideControls == autohide) {
        return;
    }

    _autohideControls = autohide;

    if (autohide) {
        [self startAutohideTimer];
    } else {
        [self showControls];
    }
}

- (void)shouldShowControls:(NSNotification *)aNotification
{
    [self showControls];
}

- (void)showControls
{
    if (self.voutTaken) {
        return;
    }

    [self stopAutohideTimer];
    [self updatePlayQueueToggleState];
    [self updateLibraryControls];

    if (self.classic) {
        self.videoViewBottomToViewConstraint.active = NO;
        self.videoViewBottomConstraint.active = YES;
    }

    if (!_autohideControls) {
        _mainControlsView.alphaValue = 1.0f;        
        return;
    }


    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:VLCUIUnits.controlsFadeAnimationDuration
                                                              changes:^(NSAnimationContext * const _Nonnull __unused context) {
        self->_isFadingIn = YES;
        [self->_mainControlsView.animator setAlphaValue:1.0f];
        [self->_floatOnTopIndicatorImageView.animator setAlphaValue:1.0f];
    } completionHandler:^{
        self->_isFadingIn = NO;
        [self startAutohideTimer];
    }];
}

- (void)setDisplayLibraryControls:(BOOL)displayLibraryControls
{
    _displayLibraryControls = displayLibraryControls;

    _returnButton.hidden = !displayLibraryControls;
    _playQueueButton.hidden = !displayLibraryControls;
}

- (void)updatePlayQueueToggleState
{
    VLCLibraryWindow * const libraryWindow = (VLCLibraryWindow*)self.view.window;
    if (libraryWindow != nil && _displayLibraryControls) {
        const BOOL sidebarCollapsed = libraryWindow.splitViewController.multifunctionSidebarItem.isCollapsed;
        self.playQueueButton.state = sidebarCollapsed ? NSControlStateValueOff : NSControlStateValueOn;
    }
}

- (NSRect)windowButtonsRect
{
    NSWindow * const window = self.view.window;
    NSRect buttonBox = NSZeroRect;

    NSButton * const closeButton = [window standardWindowButton:NSWindowCloseButton];
    if (closeButton) {
        buttonBox = NSUnionRect(buttonBox, closeButton.frame);
    }

    NSButton * const minimizeButton = [window standardWindowButton:NSWindowMiniaturizeButton];
    if (minimizeButton) {
        buttonBox = NSUnionRect(buttonBox, minimizeButton.frame);
    }

    NSButton * const zoomButton = [window standardWindowButton:NSWindowZoomButton];
    if (zoomButton) {
        buttonBox = NSUnionRect(buttonBox, zoomButton.frame);
    }

    return buttonBox;
}

- (void)updateLibraryControls:(NSNotification *)notification
{
    [self updateLibraryControls];
}

/* The glass circles. In a window: on the traffic lights' centre line, the
 * back button VLCMainVideoTopButtonGap after them, the play queue as far from
 * the right edge as the lights are from the left. In full screen (no lights):
 * at the overlay inset. */
- (void)placeGlassTopButtonsInTitleBar:(BOOL)inTitleBar
{
    CGFloat top = VLCUIUnits.largeSpacing;
    CGFloat leading = VLCUIUnits.largeSpacing;
    CGFloat trailing = VLCUIUnits.largeSpacing;

    NSView * const container = _returnButton.superview;
    NSWindow * const window = self.view.window;
    NSButton * const closeButton = [window standardWindowButton:NSWindowCloseButton];
    NSButton * const zoomButton = [window standardWindowButton:NSWindowZoomButton];
    if (inTitleBar && container != nil && closeButton.superview != nil && zoomButton.superview != nil) {
        const NSRect close = [container convertRect:closeButton.bounds fromView:closeButton];
        const NSRect zoom = [container convertRect:zoomButton.bounds fromView:zoomButton];
        const CGFloat lightsMidFromTop = container.isFlipped
            ? NSMidY(close) : NSHeight(container.bounds) - NSMidY(close);
        top = MAX(0.0, round(lightsMidFromTop - VLCMainVideoTopButtonDiameter / 2.0));
        leading = MAX(VLCUIUnits.largeSpacing, round(NSMaxX(zoom) + VLCMainVideoTopButtonGap));
        trailing = MAX(8.0, NSMinX([closeButton convertRect:closeButton.bounds toView:nil]));
    }
    _returnButtonTopConstraint.constant = top;
    _playQueueButtonTopConstraint.constant = top;
    _returnButtonBottomConstraint.active = NO;
    _playQueueButtonBottomConstraint.active = NO;
    _returnButtonLeadingConstraint.constant = leading;
    _playQueueButtonTrailingConstraint.constant = trailing;
}

- (void)updateLibraryControls
{
    const NSWindow * const viewWindow = self.view.window;
    const CGFloat windowTitlebarHeight = viewWindow.titlebarHeight;

    const BOOL windowFullscreen = [(VLCWindow*)viewWindow isInNativeFullscreen] ||
                                  [(VLCWindow*)viewWindow fullscreen];
    const BOOL placeInFakeToolbar = viewWindow.titlebarAppearsTransparent &&
                                    !windowFullscreen;

    const CGFloat buttonTopSpace = placeInFakeToolbar ? 0 : VLCUIUnits.largeSpacing;

    _fakeTitleBarHeightConstraint.constant = windowFullscreen ? 0 : windowTitlebarHeight;

    if (!self.displayLibraryControls) {
        return;
    }

    [NSNotificationCenter.defaultCenter addObserver:self
                                             selector:@selector(updateLibraryControls:)
                                                 name:VLCVideoWindowDidEnterFullscreen
                                               object:nil];

    if (!self.classic) {
        [self placeGlassTopButtonsInTitleBar:placeInFakeToolbar];
        return;
    }

    _returnButtonTopConstraint.constant = buttonTopSpace;
    _playQueueButtonTopConstraint.constant = buttonTopSpace;
    _returnButtonBottomConstraint.active = placeInFakeToolbar;
    _playQueueButtonBottomConstraint.active = placeInFakeToolbar;

    NSControlSize buttonSize = NSControlSizeRegular;

    if (@available(macOS 11.0, *)) {
        if (!placeInFakeToolbar) {
            buttonSize = NSControlSizeLarge;
        } else if (viewWindow.toolbarStyle != NSWindowToolbarStyleUnified) {
            buttonSize = NSControlSizeMini;
        }
    } else if (placeInFakeToolbar) {
        buttonSize = NSControlSizeMini;
    }

    NSControlSize previousButtonSize = _playQueueButton.controlSize;
    _returnButton.controlSize = buttonSize;
    _playQueueButton.controlSize = buttonSize;

    // HACK: Upon changing the control size the actual highlight of toggled/hovered buttons doesn't change
    // properly, at least for recessed buttons. This is most obvious on the toggleable playlist button.
    // So reset the state and then retoggle once done.
    if (previousButtonSize != buttonSize) {
        const NSControlStateValue returnButtonControlState = _returnButton.state;
        const NSControlStateValue playQueueButtonControlState = _playQueueButton.state;
        _returnButton.state = NSControlStateValueOff;
        _playQueueButton.state = NSControlStateValueOff;
        _returnButton.state = returnButtonControlState;
        _playQueueButton.state = playQueueButtonControlState;
    }

    const CGFloat realButtonSpace = (windowTitlebarHeight - _playQueueButton.cell.cellSize.height) / 2;
    const NSRect windowButtonBox = [self windowButtonsRect];

    _returnButtonLeadingConstraint.constant = placeInFakeToolbar ? windowButtonBox.size.width + VLCUIUnits.mediumSpacing + realButtonSpace : VLCUIUnits.largeSpacing;
    /* Mirror the traffic lights' left margin so the button stays clear of the rounded corner. */
    const CGFloat closeButtonMargin = NSMinX([viewWindow standardWindowButton:NSWindowCloseButton].frame);
    _playQueueButtonTrailingConstraint.constant = placeInFakeToolbar ? MAX(realButtonSpace, closeButtonMargin) : VLCUIUnits.largeSpacing;

    _overlayView.drawGradientForTopControls = !placeInFakeToolbar;
    [_overlayView setNeedsDisplay:YES];
}

- (BOOL)pipIsActive
{
    return _voutViewController != nil;
}

- (void)pictureInPictureChanged:(NSNotification *)notification
{
    if (self.pipIsActive) {
        return;
    }

    VLCVideoWindowCommon * const videoWindow =
        [VLCMain.sharedInstance.voutProvider videoWindowForVoutView:self.voutView];
    if (videoWindow.fullscreen && !videoWindow.isInNativeFullscreen) {
        [videoWindow leaveFullscreenWithAnimation:NO];
    }

    NSWindow * const window = self.view.window;
    [window orderOut:window];
    self.retainedWindow = window;

    _voutViewController = [PIPVoutViewController new];
    _voutViewController.view = [self acquireVideoView];
    NSAssert(_voutViewController.view != nil, @"Vout view should not be nil");
    VLCPlayerController * const controller = notification.object;
    _pipViewController.playing = controller.playerState == VLC_PLAYER_STATE_PLAYING;
    
    VLCInputItem * const item = controller.currentMedia;
    input_item_t * const p_input = item.vlcInputItem;
    vlc_mutex_lock(&p_input->lock);
    const struct input_item_es *item_es;
    vlc_vector_foreach_ref(item_es, &p_input->es_vec) {
        if (item_es->es.i_cat != VIDEO_ES) {
            continue;
        }
        const video_format_t * const fmt = &item_es->es.video;
        unsigned int width = fmt->i_visible_width;
        unsigned int height = fmt->i_visible_height;
        if (fmt->i_sar_num && fmt->i_sar_den) {
            height = (height * fmt->i_sar_den) / fmt->i_sar_num;
        }
        _pipViewController.aspectRatio = CGSizeMake(width, height);
        break;
    }
    vlc_mutex_unlock(&p_input->lock);
    _pipViewController.title = window.title;
    
    __weak typeof(self) weakSelf = self;

    void (^presentVcAsPip)(void) = ^() {
        typeof(self) strongSelf = weakSelf;
        if (strongSelf && strongSelf->_voutViewController.presentingViewController == nil) {
            [strongSelf->_pipViewController presentViewControllerAsPictureInPicture:strongSelf->_voutViewController];
        }
    };

    if (!controller.currentMediaIsAudioOnly) {
        _voutViewController.boundsChangeHandler = presentVcAsPip;
    }

    // Present PiP asynchronously. Previously the video path waited for
    // PIPVoutViewController's viewDidLayout to fire via boundsChangeHandler, but
    // on macOS 26 Tahoe the detached view never receives a layout pass, so the
    // handler never fired. The acquired view already has valid bounds so we can
    // present immediately on the next run-loop cycle for both paths.
    dispatch_async(dispatch_get_main_queue(), ^{
        presentVcAsPip();
    });

    if ([window isKindOfClass:VLCLibraryWindow.class]) {
        [self returnToLibrary:self];
    }
}

- (IBAction)togglePlayQueue:(id)sender
{
    VLCLibraryWindow * const libraryWindow = (VLCLibraryWindow*)self.view.window;
    if (libraryWindow != nil) {
        [libraryWindow.splitViewController toggleMultifunctionSidebar:self];
    }
}

- (IBAction)returnToLibrary:(id)sender
{
    if (self.playbackEndViewController) { // Stop any pending automatic return to library
        [self.playbackEndViewController.countdownTimer invalidate];
        [self.playbackEndViewController.view removeFromSuperview];
    }
    if (self.view.window.class == VLCLibraryWindow.class) {
        [(VLCLibraryWindow *)self.view.window disableVideoPlaybackAppearance];
    } else {
        [self.view.window close];
    }
}

- (nullable NSView *)acquireVideoView
{
    if (self.voutTaken) {
        return nil;
    }
    self.voutTaken = YES;
    [self.voutContainingView removeFromSuperview];
    return self.voutContainingView;
}

- (void)returnVideoView:(NSView *)videoView
{
    NSParameterAssert(videoView != nil);
    [videoView removeFromSuperview];
    [self.view addSubview:videoView
               positioned:NSWindowBelow
               relativeTo:self.mainControlsView];
    
    if (self.classic) {
        videoView.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [videoView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [videoView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
            [videoView.topAnchor constraintEqualToAnchor:self.view.topAnchor]
        ]];
        
        // Create constraint for video view bottom to main view bottom (for when controls are hidden)
        _videoViewBottomToViewConstraint = [videoView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor];
        _videoViewBottomConstraint = [videoView.bottomAnchor constraintEqualToAnchor:self.bottomBarView.topAnchor];
        
        // The videoViewBottomConstraint outlet connects video bottom to controls top (for when controls are visible)
        // Start with controls visible, so activate the XIB constraint
        self.videoViewBottomConstraint.active = YES;
        self.videoViewBottomToViewConstraint.active = NO;
    } else {
        [videoView applyConstraintsToFillSuperview];
    }
    
    [self applyAudioDecorativeViewForegroundCoverArtViewConstraints];
    self.voutTaken = NO;
}

- (void)displayPlaybackEndView
{
    if (_playbackEndViewController == nil) {
        _playbackEndViewController = [[VLCPlaybackEndViewController alloc] init];

        NSNotificationCenter * const defaultCenter = NSNotificationCenter.defaultCenter;
        [defaultCenter addObserver:self
                          selector:@selector(playbackEndViewReturnToLibrary:)
                              name:VLCPlaybackEndViewReturnToLibraryNotificationName
                            object:self.playbackEndViewController];
        [defaultCenter addObserver:self
                          selector:@selector(playbackEndViewHide:)
                              name:VLCPlaybackEndViewHideNotificationName
                            object:self.playbackEndViewController];
    }

    self.playbackEndViewController.hideLibraryControls = !self.displayLibraryControls;
    [self.view addSubview:self.playbackEndViewController.view];
    [self.playbackEndViewController.view.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor].active = YES;
    [self.playbackEndViewController.view.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor].active = YES;
    [self.playbackEndViewController.view.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor].active = YES;
    [self.playbackEndViewController.view.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor].active = YES;
    [self.playbackEndViewController startCountdown];
}

- (void)playbackEndViewReturnToLibrary:(NSNotification *)notification
{
    if (self.endViewDismissHandler)
        self.endViewDismissHandler();
    else
        [self returnToLibrary:self];
}

- (void)playbackEndViewHide:(NSNotification *)notification
{
    [self.playbackEndViewController.view removeFromSuperview];
    if (self.endViewDismissHandler)
        self.endViewDismissHandler();
}

#pragma mark - PIPViewControllerDelegate

- (BOOL)pipShouldClose:(PIPViewController *)pip
{
    return YES;
}

- (void)pipWillClose:(PIPViewController *)pip
{
    NSWindow * const window = self.retainedWindow;
    pip.replacementWindow = window;
    pip.replacementRect = self.view.frame;
    if ([window isKindOfClass:VLCLibraryWindow.class]) {
        [(VLCLibraryWindow *)window enableVideoPlaybackAppearance];
    }
    [window makeKeyAndOrderFront:window];
    self.retainedWindow = nil;
}

- (void)pipDidClose:(PIPViewController *)pip
{
    [self returnVideoView:_voutViewController.view];
    _voutViewController = nil;
}

- (void)pipActionPlay:(PIPViewController *)pip
{
    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    if (controller.playerState == VLC_PLAYER_STATE_PAUSED) {
        [controller resume];
    } else {
        [controller start];
    }
}

- (void)pipActionStop:(PIPViewController *)pip
{
    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    [controller pause];
}

- (void)pipActionPause:(PIPViewController *)pip
{
    VLCPlayerController * const controller =
        VLCMain.sharedInstance.playQueueController.playerController;
    [controller pause];
}

@end

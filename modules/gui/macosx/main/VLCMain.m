/*****************************************************************************
 * VLCMain.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2002-2020 VLC authors and VideoLAN
 *
 * Authors: Derk-Jan Hartman <hartman at videolan.org>
 *          Felix Paul Kühne <fkuehne at videolan dot org>
 *          Pierre d'Herbemont <pdherbemont # videolan org>
 *          David Fuhrmann <david dot fuhrmann at googlemail dot com>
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

/*****************************************************************************
 * Preamble
 *****************************************************************************/
#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#import "main/VLCMain.h"
#import "windows/video/MacLCStatsOverlay.h"

#include <stdlib.h>                                      /* malloc(), free() */
#include <string.h>
#include <stdatomic.h>
#include <sys/sysctl.h>

#include <vlc_common.h>
#include <vlc_actions.h>
#include <vlc_dialog.h>
#include <vlc_url.h>
#include <vlc_variables.h>
#include <vlc_preparser.h>

#import "extensions/NSString+Helpers.h"
#import "extensions/NSScreen+VLCAdditions.h"
#import "extensions/NSWindow+VLCAdditions.h"

#import "library/VLCLibraryController.h"
#import "webvideo/MacLCWebVideoPanelController.h"
#import "addons/MacLCAddons.h"

#import "main/CompatibilityFixes.h"
#import "main/VLCMain+OldPrefs.h"
#import "main/VLCApplication.h"

#import "menus/VLCMainMenu.h"
#import "hdr/MacLCHDRController.h"
#import "cast/MacLCCastController.h"
#import "sound/MacLCSoundMode.h"
#import "sound/MacLCSoundPanelViewController.h"
#import "coreinteraction/MacLCOSDController.h"
#import "hdr/MacLCHDRMenuController.h"
#import "hdr/MacLCHDRPanelViewController.h"
#import "hdr/MacLCSDRToHDRPanelViewController.h"
#import "upscale/MacLCUpscalingPanelViewController.h"
#import "menus/VLCStatusBarIcon.h"

#import "os-integration/VLCClickerManager.h"

#import "panels/dialogs/VLCCoreDialogProvider.h"
#import "panels/VLCAudioEffectsWindowController.h"
#import "panels/VLCBookmarksWindowController.h"
#import "panels/VLCVideoEffectsWindowController.h"
#import "panels/VLCTrackSynchronizationWindowController.h"

#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayerController.h"
#import "playqueue/VLCPlayQueueModel.h"
#import "playqueue/VLCPlayQueueTableCellView.h"
#import "playqueue/VLCPlaybackContinuityController.h"

#import "preferences/prefs.h"

#import "views/VLCPlaybackEndViewController.h"

#import "windows/VLCDetachedAudioWindow.h"
#import "windows/VLCOpenWindowController.h"
#import "windows/VLCOpenInputMetadata.h"
#import "windows/convertandsave/VLCConvertAndSaveWindowController.h"
#import "windows/extensions/VLCExtensionsManager.h"
#import "windows/logging/VLCLogWindowController.h"
#import "windows/video/VLCVoutView.h"
#import "windows/video/VLCVideoOutputProvider.h"
#import "windows/video/VLCMainVideoViewController.h"

#ifdef HAVE_SPARKLE
#import "main/VLCMain+Sparkle.h"
#endif

#import "MacLC-Swift.h"
#import "torrent/MacLCTorrentLoadingView.h"

NSString *VLCConfigurationChangedNotification = @"VLCConfigurationChangedNotification";

NSString * const kVLCPreferencesVersion = @"VLCPreferencesVersion";

#pragma mark -
#pragma mark Private extension

@interface VLCMain ()
<NSApplicationDelegate>
{
    intf_thread_t *_p_intf;
    BOOL _launched;

    VLCMainMenu *_mainmenu;
    VLCPrefs *_prefs;
    VLCOpenWindowController *_open;
    VLCCoreDialogProvider *_coredialogs;
    VLCBookmarksWindowController *_bookmarks;
    VLCPlaybackContinuityController *_continuityController;
    VLCLogWindowController *_messagePanelController;
    VLCStatusBarIcon *_statusBarIcon;
    VLCTrackSynchronizationWindowController *_trackSyncPanel;
    VLCAudioEffectsWindowController *_audioEffectsPanel;
    VLCVideoEffectsWindowController *_videoEffectsPanel;
    VLCConvertAndSaveWindowController *_convertAndSaveWindow;
    VLCClickerManager *_clickerManager;
    VLCDetachedAudioWindow *_detachedAudioWindow;
    MacLCTorrentLoadingController *_torrentLoading;
#ifdef HAVE_SPARKLE
    SPUStandardUpdaterController *_sparkleUpdaterController;
#endif

    bool _interfaceIsTerminating; /* Makes sure applicationWillTerminate will be called only once */
}
+ (void)killInstance;
- (void)applicationWillTerminate:(NSNotification *)notification;
#ifdef HAVE_SPARKLE
@property (readwrite) SPUStandardUpdaterController *sparkleUpdaterController;
#endif

@end

#pragma mark -
#pragma mark VLC Interface Object Callbacks

/*****************************************************************************
 * OpenIntf: initialize interface
 *****************************************************************************/

static intf_thread_t *p_interface_thread;
static vlc_preparser_t *p_network_preparser;
static vlc_preparser_t *p_thumbnailer;
vlc_sem_t g_wait_quit;

intf_thread_t *getIntf()
{
    return p_interface_thread;
}

vlc_preparser_t *getNetworkPreparser()
{
    return p_network_preparser;
}

vlc_preparser_t *getThumbnailer()
{
    return p_thumbnailer;
}

int OpenIntf (vlc_object_t *p_this)
{
    __block int retcode = VLC_SUCCESS;
    __block dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopDefaultMode, ^{
        @autoreleasepool {
            intf_thread_t *p_intf = (intf_thread_t*) p_this;
            p_interface_thread = p_intf;

            const struct vlc_preparser_cfg cfg = {
                .types = VLC_PREPARSER_TYPE_PARSE,
                .max_parser_threads = 1,
                .timeout = 0,
                .external_process = false,
            };
            p_network_preparser = vlc_preparser_New(p_this, &cfg);
            if (p_network_preparser == nil)
            {
                retcode = VLC_ENOMEM;
                dispatch_semaphore_signal(sem);
                return;
            }

            const struct vlc_preparser_cfg thumbnailer_cfg = {
                .types = VLC_PREPARSER_TYPE_THUMBNAIL_TO_FILES,
                .max_thumbnailer_threads = 1,
                .timeout = VLC_TICK_FROM_SEC(3),
                .external_process = false,
            };
            p_thumbnailer = vlc_preparser_New(p_this, &thumbnailer_cfg);
            if (p_thumbnailer == NULL) {
                msg_Warn(p_intf, "Could not initialize the thumbnailer");
            }
            msg_Dbg(p_intf, "Starting macosx interface");

            @try {
                VLCApplication * const application = VLCApplication.sharedApplication;
                NSCAssert(application != nil, @"VLCApplication must not be nil");
                [application setIntf:p_intf];

                VLCMain * const main = VLCMain.sharedInstance;
                NSCAssert(main != nil, @"VLCMain must not be nil");

                msg_Dbg(p_intf, "Finished loading macosx interface");
            } @catch (NSException *exception) {
                msg_Err(p_intf, "Loading the macosx interface failed. Do you have a valid window server?");
                retcode = VLC_EGENERIC;
                dispatch_semaphore_signal(sem);
                return;
            }
            dispatch_semaphore_signal(sem);
            [NSApp run];
        }
        vlc_sem_post(&g_wait_quit);
    });
    CFRunLoopWakeUp(CFRunLoopGetMain());

    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);

    return retcode;
}

/* -[NSApplication stop:] only takes effect once the event loop dequeues
 * something, and a session nobody is typing into may never produce another
 * event; a single nudge can also be swallowed by whatever else is pumping
 * events while the interface tears itself down. Both leave -run blocked
 * forever while CloseIntf waits for it below. Keep offering one until -run
 * has actually returned. */
enum { kMacLCStopAttempts = 500 };  /* ten seconds, far more than it takes */

static void MacLCStopApplication(int attempts)
{
    if (NSApp == nil || !NSApp.running || attempts <= 0)
        return;

    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                        location:NSZeroPoint
                                   modifierFlags:0
                                       timestamp:0.0
                                    windowNumber:0
                                         context:nil
                                         subtype:0
                                          data1:0
                                          data2:0]
             atStart:YES];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC),
                   dispatch_get_main_queue(), ^{
        MacLCStopApplication(attempts - 1);
    });
}

void CloseIntf (vlc_object_t *p_this)
{
    void (^release_intf)() = ^{
        @autoreleasepool {
            msg_Dbg(p_this, "Closing macosx interface");
            [VLCMain.sharedInstance applicationWillTerminate:nil];
            if (p_thumbnailer != NULL) {
                vlc_preparser_Cancel(p_thumbnailer, NULL);
                vlc_preparser_Delete(p_thumbnailer);
                p_thumbnailer = NULL;
            }
            [VLCMain killInstance];
        }
        /* The interface object is destroyed as soon as this callback returns.
         * Clear the global so that getIntf() reports the interface as gone
         * instead of handing out a dangling pointer to work that is still
         * queued on the main thread. */
        p_interface_thread = NULL;
        [VLCApplication.sharedApplication setIntf:NULL];
        VLCApplication.sharedApplication.delegate = nil;
        vlc_preparser_Delete(p_network_preparser);
        MacLCStopApplication(kMacLCStopAttempts);
    };
    if (CFRunLoopGetCurrent() == CFRunLoopGetMain())
        release_intf();
    else
        dispatch_sync(dispatch_get_main_queue(), release_intf);
    vlc_sem_wait(&g_wait_quit);
}

/*****************************************************************************
 * VLCMain implementation
 *****************************************************************************/
@implementation VLCMain

#pragma mark -
#pragma mark Initialization

static VLCMain *sharedInstance = nil;

+ (VLCMain *)sharedInstance
{
    static dispatch_once_t pred;
    dispatch_once(&pred, ^{
        sharedInstance = [[VLCMain alloc] init];
    });

    return sharedInstance;
}

+ (void)killInstance
{
    sharedInstance = nil;
}

+ (void)relaunchApplication
{
    const char *path = [[[NSBundle mainBundle] executablePath] UTF8String];

    /* For some reason we need to fork(), not just execl(), which reports a ENOTSUP then. */
    if (fork() != 0) {
        exit(0);
    }
    execl(path, path, (char *)NULL);
}

- (id)init
{
    self = [super init];
    if (self) {
        _p_intf = getIntf();

        VLCApplication.sharedApplication.delegate = self;

        _playQueueController = [[VLCPlayQueueController alloc] initWithPlaylist:vlc_intf_GetMainPlaylist(_p_intf)];
        _libraryController = [[VLCLibraryController alloc] init];
        _continuityController = [[VLCPlaybackContinuityController alloc] init];

        // first initialize extensions dialog provider, then core dialog
        // provider which will register both at the core
        _extensionsManager = [[VLCExtensionsManager alloc] init];
        _coredialogs = [[VLCCoreDialogProvider alloc] init];

        _mainmenu = [[VLCMainMenu alloc] init];
        _voutProvider = [[VLCVideoOutputProvider alloc] init];

        // Load them here already to apply stored profiles
        _videoEffectsPanel = [[VLCVideoEffectsWindowController alloc] init];
        _audioEffectsPanel = [[VLCAudioEffectsWindowController alloc] init];

        if ([NSApp currentSystemPresentationOptions] & NSApplicationPresentationFullScreen)
            [_playQueueController.playerController setFullscreen:YES];
    }

    return self;
}

- (void)applicationWillFinishLaunching:(NSNotification *)aNotification
{
    _clickerManager = [[VLCClickerManager alloc] init];

#ifdef HAVE_SPARKLE
    [self setupSparkle];
#endif

    [[NSBundle mainBundle] loadNibNamed:@"MainMenu" owner:_mainmenu topLevelObjects:nil];

    /* HDR: start following the player before the first file opens, and
     * give the Video menu its HDR submenu. */
    [MacLCHDRController sharedController];
    [MacLCOSDController sharedController];
    [[MacLCHDRMenuController sharedMenuController] installInVideoMenu:_mainmenu.videoMenu];

    NSImage *appIconImage = [VLCApplication.sharedApplication vlcAppIconImage];
    [VLCApplication.sharedApplication
        setApplicationIconImage:appIconImage];
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification
{
    _launched = YES;

    [MacLCShellHost.shared showWindow];
    /* The torrent loading screen over the main window, and the flag that
     * keeps the BitTorrent module's own progress dialog away, from launch:
     * a video window (with its own controller) opens only once tracks exist. */
    _torrentLoading = [[MacLCTorrentLoadingController alloc] initWithHostView:nil controlsView:nil];

    if (NSScreen.touchInterfaceEnabled) {
        [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification * const notification) {
            [(NSWindow *)notification.object installTouchContextMenuGesture];
        }];
        [MacLCShellHost.shared.window installTouchContextMenuGesture];
    }

    /* Play on TV (Chromecast discovery, AirPlay route) starts 2 s later, so
     * the first frame does not wait on AVFoundation and renderer discovery
     * (anything that needs it earlier starts it); the Sound modes apply now,
     * their filters live on the player's audio output. */
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (getIntf() != NULL && !self->_interfaceIsTerminating)
            [MacLCCastController.sharedController start];
    });
    [MacLCSoundMode.sharedMode applyToAudioOutput];

    /* Developer hook for headless library checks: MACLC_DEBUG_ML_FOLDER=/dir
     * adds that folder to the media library at launch. Unset, it does nothing. */
    const char * const debugLibraryFolder = getenv("MACLC_DEBUG_ML_FOLDER");
    if (debugLibraryFolder != NULL && [NSString stringWithUTF8String:debugLibraryFolder] != nil) {
        NSURL * const folderURL =
            [NSURL fileURLWithPath:[NSString stringWithUTF8String:debugLibraryFolder] isDirectory:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            [self.libraryController addFolderWithFileURL:folderURL];
        });
    }

    /* What a new version brings, once, after launch has settled
     * (MACLC_WHATS_NEW=1 shows it every time); never over a film opened
     * from the Finder or the command line: it waits for the next launch. */
    if (!_launchedToOpenFiles) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            const BOOL forced = getenv("MACLC_WHATS_NEW") != NULL;
            if (!forced && self->_playQueueController.playerController.currentMedia != nil)
                return;
            [MacLCWhatsNew presentIfNeededIn:MacLCShellHost.shared.window];
        });
    }
    /* MACLC_DEBUG_SUPPORT=1 opens the Support MacLC sheet 2.5 s after launch
     * (headless captures). */
    if (getenv("MACLC_DEBUG_SUPPORT") != NULL) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            [MacLCSupport presentSheetIn:MacLCShellHost.shared.window completion:nil];
        });
    }

    /* Developer hooks for headless screenshots:
     * MACLC_DEBUG_APPEARANCE=dark|light forces the appearance,
     * MACLC_DEBUG_WINDOW_SIZE=<width>x<height> resizes the main window.
     * Unset, they do nothing. */
    const char * const debugAppearance = getenv("MACLC_DEBUG_APPEARANCE");
    if (debugAppearance != NULL) {
        NSApp.appearance = [NSAppearance appearanceNamed:strcmp(debugAppearance, "dark") == 0
                                                             ? NSAppearanceNameDarkAqua
                                                             : NSAppearanceNameAqua];
    }
    const char * const debugWindowSize = getenv("MACLC_DEBUG_WINDOW_SIZE");
    if (debugWindowSize != NULL) {
        int width = 0, height = 0;
        if (sscanf(debugWindowSize, "%dx%d", &width, &height) == 2 && width > 0 && height > 0) {
            /* After the window has restored its own frame. */
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (getIntf() == NULL || self->_interfaceIsTerminating)
                    return;
                NSWindow * const window = MacLCShellHost.shared.window;
                if (window == nil)
                    return;
                const NSRect visible = window.screen.visibleFrame;
                NSRect frame = NSMakeRect(NSMinX(visible), NSMaxY(visible) - height, width, height);
                [window setFrame:NSIntersectionRect(frame, visible) display:YES];
            });
        }
    }
    /* MACLC_DEBUG_FRONT=1 floats the main window over the current Stage
     * Manager stage without activating MacLC (no keyboard focus is taken), so
     * a background launch can still be captured at full size. */
    if (getenv("MACLC_DEBUG_FRONT") != NULL) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            NSWindow * const window = MacLCShellHost.shared.window;
            window.level = NSFloatingWindowLevel;
            [window orderFrontRegardless];
        });
    }
    /* MACLC_DEBUG_STATS=1 opens Stats for Nerds 5 s after launch. */
    if (getenv("MACLC_DEBUG_STATS") != NULL) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            [NSNotificationCenter.defaultCenter postNotificationName:MacLCStatsOverlayToggleNotification object:nil];
        });
    }
    /* MACLC_DEBUG_SNAPSHOT=<prefix> draws every visible MacLC window at least
     * 200 points wide into <prefix>-<window number>.png, 3 s after the panel
     * hook fires (or 9 s after launch). The app draws its own views, so it
     * works when the screen is locked or cannot be recorded; materials that
     * sample what lies behind a window (Liquid Glass) come out plain. */
    const char * const debugSnapshot = getenv("MACLC_DEBUG_SNAPSHOT");
    if (debugSnapshot != NULL) {
        const char * const panelDelay = getenv("MACLC_DEBUG_SHOW_PANEL_DELAY");
        const double delay = (panelDelay != NULL ? atof(panelDelay) : 6.0) + 3.0;
        NSString * const prefix = @(debugSnapshot);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            for (NSWindow * const window in NSApp.windows) {
                NSView * const view = window.contentView.superview ?: window.contentView;
                if (!window.isVisible || view == nil || NSWidth(view.bounds) < 200.0)
                    continue;
                NSBitmapImageRep *rep = nil;
                NSView * const content = window.contentView;
                if (getenv("MACLC_DEBUG_SNAPSHOT_LAYERS") != NULL && content.layer != nil) {
                    const CGFloat scale = window.backingScaleFactor > 0.0 ? window.backingScaleFactor : 2.0;
                    rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:(NSInteger)(NSWidth(content.bounds) * scale)
                                                                  pixelsHigh:(NSInteger)(NSHeight(content.bounds) * scale)
                                                               bitsPerSample:8
                                                             samplesPerPixel:4
                                                                    hasAlpha:YES
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:0
                                                                bitsPerPixel:0];
                    CGContextRef const context = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep].CGContext;
                    CGContextScaleCTM(context, scale, scale);
                    [window.effectiveAppearance performAsCurrentDrawingAppearance:^{
                        CGContextSetFillColorWithColor(context, NSColor.windowBackgroundColor.CGColor);
                    }];
                    CGContextFillRect(context, content.bounds);
                    [content.layer renderInContext:context];
                } else {
                    rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
                    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
                }
                NSData * const png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
                NSString * const path = [NSString stringWithFormat:@"%@-%ld.png", prefix, (long)window.windowNumber];
                [png writeToFile:path atomically:YES];
                NSLog(@"SNAPSHOT %@ %@ %@", path, window.title, NSStringFromRect(window.frame));
            }
        });
    }
    /* MACLC_DEBUG_SHOW_PANEL=sound|sound-panel|sdr2hdr|hdr|upscale opens, after
     * MACLC_DEBUG_SHOW_PANEL_DELAY seconds (6 by default), the requested
     * popover anchored to the main window, so headless captures can see them. */
    const char * const debugPanel = getenv("MACLC_DEBUG_SHOW_PANEL");
    if (debugPanel != NULL) {
        const char * const debugPanelDelay = getenv("MACLC_DEBUG_SHOW_PANEL_DELAY");
        const double delay = debugPanelDelay != NULL ? atof(debugPanelDelay) : 6.0;
        NSString * const panel = @(debugPanel);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            NSView * const anchor = MacLCShellHost.shared.window.contentView;
            if (anchor == nil)
                return;
            if ([panel isEqualToString:@"sound"]) {
                [MacLCSoundPanelViewController showRelativeToView:anchor preferredEdge:NSRectEdgeMinY];
            } else if ([panel isEqualToString:@"sound-panel"]) {
                [MacLCSoundPanelViewController showPanel];
            } else if ([panel isEqualToString:@"sdr2hdr"]) {
                [MacLCSDRToHDRPanelViewController showRelativeToView:anchor preferredEdge:NSRectEdgeMinY];
            } else if ([panel isEqualToString:@"hdr"]) {
                [MacLCHDRPanelViewController showRelativeToView:anchor preferredEdge:NSRectEdgeMinY];
            } else if ([panel isEqualToString:@"upscale"]) {
                [MacLCUpscalingPanelViewController showRelativeToView:anchor preferredEdge:NSRectEdgeMinY];
            }
        });
    }

    /* Developer hook for headless UI checks: MACLC_DEBUG_OPEN_WEB_VIDEO opens
     * the web video panel at launch, pre-filled with the address it holds
     * (an empty value opens it empty, a "play:" prefix plays it as soon as it
     * resolves). Unset, it does nothing. */
    const char * const debugOpenWebVideo = getenv("MACLC_DEBUG_OPEN_WEB_VIDEO");
    if (debugOpenWebVideo != NULL) {
        NSString *address = [NSString stringWithUTF8String:debugOpenWebVideo];
        const BOOL playWhenResolved = [address hasPrefix:@"play:"];
        if (playWhenResolved) {
            address = [address substringFromIndex:5];
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            [MacLCWebVideoPanelController.sharedController
                showPanelWithAddress:address.length > 0 ? address : nil
                    playWhenResolved:playWhenResolved];
        });
    }

    /* Developer hook for headless checks: MACLC_DEBUG_ADDONS_INSTALL=<address>
     * installs that add-on at launch (several: separated by spaces). Unset, it
     * does nothing. */
    const char * const debugAddonsInstall = getenv("MACLC_DEBUG_ADDONS_INSTALL");
    if (debugAddonsInstall != NULL) {
        NSArray<NSString *> * const addresses = [@(debugAddonsInstall)
            componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (getIntf() == NULL || self->_interfaceIsTerminating)
                return;
            for (NSString * const address in addresses) {
                if (address.length == 0)
                    continue;
                [MacLCAddonStore.sharedStore installFromAddress:address
                                                     completion:^(MacLCAddon *addon, BOOL __unused replaced, NSError *error) {
                    if (addon != nil)
                        msg_Dbg(getIntf(), "addons: debug hook installed \"%s\"", addon.name.UTF8String);
                    else
                        msg_Warn(getIntf(), "addons: debug hook could not install %s: %s",
                                 address.UTF8String, error.localizedDescription.UTF8String);
                }];
            }
        });
    }

    if (!_p_intf)
        return;

    [self migrateFromLegacyBundleIdentifier];

    NSUserDefaults * const defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults integerForKey:kVLCPreferencesVersion] != 4) {
        [defaults setBool:YES forKey:VLCPlaybackEndViewEnabledKey];
        [defaults setBool:NO forKey:VLCDisplayTrackNumberPlayQueueKey];
        [defaults setBool:YES forKey:VLCUseClassicVideoPlayerLayoutKey];
        [self migrateOldPreferences];
    }

    _statusBarIcon = [[VLCStatusBarIcon alloc] init:_p_intf];

    /* on macOS 11 and later, check whether the user attempts to deploy
     * the x86_64 binary on ARM-64 - if yes, log it */
    if (OSX_BIGSUR_AND_HIGHER) {
        if ([self processIsTranslated] > 0) {
            msg_Warn(getIntf(), "Process is translated!");
        }
    }
}

- (int)processIsTranslated
{
   int ret = 0;
   size_t size = sizeof(ret);
   if (sysctlbyname("sysctl.proc_translated", &ret, &size, NULL, 0) == -1) {
      if (errno == ENOENT)
         return 0;
      return -1;
   }
   return ret;
}

#pragma mark -
#pragma mark Termination

- (BOOL)isTerminating
{
    return _interfaceIsTerminating;
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    if (_interfaceIsTerminating)
        return;
    _interfaceIsTerminating = true;

    NSNotificationCenter *notiticationCenter = NSNotificationCenter.defaultCenter;
    if (notification == nil) {
        [notiticationCenter postNotificationName: NSApplicationWillTerminateNotification object: nil];
    }
    [notiticationCenter removeObserver: self];

    // closes all open vouts
    _voutProvider = nil;
    _continuityController = nil;

    /* write cached user defaults to disk */
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
}

#pragma mark -
#pragma mark File opening over dock icon

- (void)application:(NSApplication *)o_app openFiles:(NSArray *)o_names
{
    // Only add items here which are getting dropped to to the application icon
    // or are given at startup. If a file is passed via command line, libvlccore
    // will add the item, but cocoa also calls this function. In this case, the
    // invocation is ignored here.
    NSArray *resultItems = o_names;
    if (_launched == NO) {
        NSArray *launchArgs = [[NSProcessInfo processInfo] arguments];

        if (launchArgs) {
            NSSet *launchArgsSet = [NSSet setWithArray:launchArgs];
            NSMutableSet *itemSet = [NSMutableSet setWithArray:o_names];
            [itemSet minusSet:launchArgsSet];
            resultItems = [itemSet allObjects];
        }
    }

    NSArray *o_sorted_names = [resultItems sortedArrayUsingSelector: @selector(caseInsensitiveCompare:)];
    NSMutableArray *o_result = [NSMutableArray arrayWithCapacity: [o_sorted_names count]];
    for (NSString *filepath in o_sorted_names) {
        VLCOpenInputMetadata *inputMetadata;

        inputMetadata = [VLCOpenInputMetadata inputMetaWithPath:filepath];
        if (!inputMetadata)
            continue;

        [o_result addObject:inputMetadata];
    }

    if (!_launched && o_result.count > 0)
        _launchedToOpenFiles = YES;

    /* One media file opened from Finder (a double-click, Open With, a drop on
     * the Dock icon or a startup item) brings the rest of its folder along:
     * every media file sitting beside it joins the queue in name order and
     * the file that was opened starts playing. */
    if (o_sorted_names.count == 1 && var_InheritBool(getIntf(), "macosx-load-folder-files")) {
        NSString * const openedPath = o_sorted_names.firstObject;
        NSArray<NSURL *> * const folderPlaylist = [MacLCFolderPlaylistBridge playlistURLsOpeningFileURL:[NSURL fileURLWithPath:openedPath]];
        if (folderPlaylist.count > 1) {
            NSMutableArray<VLCOpenInputMetadata *> *items = [NSMutableArray arrayWithCapacity:folderPlaylist.count];
            NSUInteger startIndex = 0;
            for (NSURL *fileURL in folderPlaylist) {
                VLCOpenInputMetadata *inputMetadata = [VLCOpenInputMetadata inputMetaWithPath:fileURL.path];
                if (!inputMetadata)
                    continue;
                if ([fileURL.path isEqualToString:openedPath])
                    startIndex = items.count;
                [items addObject:inputMetadata];
            }
            if (items.count > 1) {
                [_playQueueController addPlayQueueItems:items startingWithItemIndex:startIndex];
                return;
            }
        }
    }
    [_playQueueController addPlayQueueItems:o_result];
}

/* When user click in the Dock icon our double click in the finder */
- (BOOL)applicationShouldHandleReopen:(NSApplication *)theApplication hasVisibleWindows:(BOOL)hasVisibleWindows
{
    if (!hasVisibleWindows)
        [MacLCShellHost.shared showWindow];

    return YES;
}

- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app
{
    return YES;
}

#pragma mark -
#pragma mark Other objects getters

- (VLCMainMenu *)mainMenu
{
    return _mainmenu;
}

- (VLCLogWindowController *)debugMsgPanel
{
    if (!_messagePanelController)
        _messagePanelController = [[VLCLogWindowController alloc] init];

    return _messagePanelController;
}

- (VLCTrackSynchronizationWindowController *)trackSyncPanel
{
    if (!_trackSyncPanel)
        _trackSyncPanel = [[VLCTrackSynchronizationWindowController alloc] init];

    return _trackSyncPanel;
}

- (VLCAudioEffectsWindowController *)audioEffectsPanel
{
    return _audioEffectsPanel;
}

- (VLCVideoEffectsWindowController *)videoEffectsPanel
{
    return _videoEffectsPanel;
}

- (VLCBookmarksWindowController *)bookmarks
{
    if (!self.libraryController.libraryModel) {
        return nil;
    }

    if (!_bookmarks)
        _bookmarks = [[VLCBookmarksWindowController alloc] init];

    return _bookmarks;
}

- (VLCOpenWindowController *)open
{
    if (!_open)
        _open = [[VLCOpenWindowController alloc] init];

    return _open;
}

- (VLCConvertAndSaveWindowController *)convertAndSaveWindow
{
    if (_convertAndSaveWindow == nil)
        _convertAndSaveWindow = [[VLCConvertAndSaveWindowController alloc] init];

    return _convertAndSaveWindow;
}

- (VLCPrefs *)preferences
{
    if (!_prefs)
        _prefs = [[VLCPrefs alloc] init];

    return _prefs;
}

- (VLCCoreDialogProvider *)coreDialogProvider
{
    return _coredialogs;
}

- (VLCDetachedAudioWindow *)detachedAudioWindow
{
    if (_detachedAudioWindow == nil) {
        NSWindowController * const windowController = [[NSWindowController alloc] initWithWindowNibName:NSStringFromClass(VLCDetachedAudioWindow.class)];
        [windowController loadWindow];
        _detachedAudioWindow = (VLCDetachedAudioWindow *)windowController.window;
    }

    return _detachedAudioWindow;
}

@end

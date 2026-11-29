/*****************************************************************************
 * VLCLibraryWindow.m: MacOS X interface module
 *****************************************************************************
 * Copyright (C) 2019 VLC authors and VideoLAN
 *
 * Authors: Felix Paul Kühne <fkuehne # videolan -dot- org>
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

#import "VLCLibraryWindow.h"

#import <objc/message.h>

#import <vlc_common.h>
#import <vlc_configuration.h>
#import <vlc_media_library.h>
#import <vlc_url.h>

#import "VLCLibraryDataTypes.h"

#import "extensions/NSAnimationContext+VLCAdditions.h"
#import "extensions/NSColor+VLCAdditions.h"
#import "extensions/NSFont+VLCAdditions.h"
#import "extensions/NSImage+VLCAdditions.h"
#import "extensions/NSString+Helpers.h"
#import "extensions/NSView+VLCAdditions.h"
#import "extensions/NSWindow+VLCAdditions.h"

#import "theme/MacLCDesign.h"

#import "library/VLCInputItem.h"
#import "library/VLCLibraryAbstractMediaLibrarySegmentViewController.h"
#import "library/VLCLibraryCollectionViewSupplementaryElementView.h"
#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDynamicToolbarFlagsCapable.h"
#import "library/VLCLibraryDynamicViewModeCapable.h"
#import "library/VLCLibraryModel.h"
#import "library/VLCLibrarySegment.h"
#import "library/VLCLibrarySortingMenuController.h"
#import "library/VLCLibraryWindowChaptersSidebarViewController.h"
#import "library/VLCLibraryWindowNavigationSidebarViewController.h"
#import "medialib/shell/MacLCLibrarySidebarViewController.h"
#import "library/VLCLibraryWindowPersistentPreferences.h"
#import "library/VLCLibraryWindowSidebarRootViewController.h"
#import "library/VLCLibraryWindowSplitViewController.h"
#import "library/VLCLibraryWindowToolbarDelegate.h"

#import "library/audio-library/VLCLibraryAlbumTableCellView.h"
#import "library/audio-library/VLCLibraryAudioDataSource.h"
#import "library/audio-library/VLCLibraryAudioViewController.h"

#import "library/groups-library/VLCLibraryGroupsViewController.h"

#import "library/home-library/VLCLibraryHomeViewController.h"

#import "library/playlist-library/VLCLibraryPlaylistViewController.h"

#import "library/video-library/VLCLibraryVideoDataSource.h"
#import "library/video-library/VLCLibraryVideoViewController.h"

#import "main/VLCApplication.h"
#import "main/VLCMain.h"

#import "media-source/VLCLibraryMediaSourceViewController.h"
#import "media-source/VLCLibraryMediaSourceViewNavigationStack.h"
#import "media-source/VLCMediaSourceBaseDataSource.h"

#import "medialib/data/MacLCLibraryActions.h"
#import "medialib/data/MacLCLibraryStore.h"
#import "medialib/shell/MacLCLibraryFoldersController.h"
#import "medialib/shell/MacLCLibraryRouter.h"
#import "medialib/shell/MacLCLibraryToolbarController.h"
#import "medialib/shell/MacLCNowPlayingBar.h"
#import "medialib/shell/MacLCUpNextViewController.h"

#import "menus/MacLCLibraryMenus.h"
#import "menus/VLCMainMenu.h"

#import "playqueue/VLCPlayerController.h"
#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayQueueModel.h"

#import "views/VLCBottomBarView.h"
#import "views/VLCDragDropView.h"
#import "views/VLCImageView.h"
#import "views/VLCLoadingOverlayView.h"
#import "views/MacLCNestedScrollRouter.h"
#import "views/VLCNoResultsLabel.h"
#import "views/VLCPlaybackEndViewController.h"
#import "views/VLCRoundedCornerTextField.h"
#import "views/VLCSnowEffectView.h"
#import "views/VLCTrackingView.h"
#import "views/VLCUIUnits.h"

#import "windows/VLCDetachedAudioWindow.h"
#import "windows/VLCOpenInputMetadata.h"
#import "windows/VLCOpenWindowController.h"

#import "windows/controlsbar/VLCMainWindowControlsBar.h"

#import "windows/video/VLCMainVideoViewController.h"
#import "windows/video/VLCVideoOutputProvider.h"
#import "windows/video/VLCVoutView.h"

#import "webvideo/MacLCWebVideoPanelController.h"
#import "webvideo/MacLCWebVideoResolver.h"

const NSUInteger VLCLibrarySearchMaxMatchingTitles = 5;
const CGFloat VLCLibraryWindowMinimalWidth = 604.;
const CGFloat VLCLibraryWindowMinimalHeight = 307.;
const NSUserInterfaceItemIdentifier VLCLibraryWindowIdentifier = @"VLCLibraryWindow";
NSString * const VLCLibraryWindowEmbeddedVideoPlaybackActiveKey = @"embeddedVideoPlaybackActive";

@interface VLCLibraryWindow () <NSControlTextEditingDelegate, MacLCLibraryMenuActions>
{
    MacLCLibraryToolbarController *_libraryToolbarController;
    NSInteger _currentSelectedViewModeSegment;
    VLCVideoWindowCommon *_temporaryAudioDecorativeWindow;
    NSView *_acquiredVideoView;
    libvlc_int_t *_libvlc;
    NSWindowTitleVisibility _titleVisibilityBeforeVideo;
    MacLCNestedScrollRouter *_nestedScrollRouter;
    NSHashTable<NSScrollView *> *_liveScrollViews;
    BOOL _appCursorRectsSuspended;
    BOOL _sectionShown;
    BOOL _sectionDeferred;
}

@property NSTimer *searchInputTimer;

@end

static int ShowFullscreenController(vlc_object_t * __unused p_this,
                                    const char * __unused psz_variable,
                                    vlc_value_t __unused old_val,
                                    vlc_value_t __unused new_val,
                                    void * __unused param)
{
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCVideoWindowShouldShowFullscreenController
                                                                object:nil];
        });

        return VLC_SUCCESS;
    }
}

static int ShowController(vlc_object_t * __unused p_this,
                          const char * __unused psz_variable,
                          vlc_value_t __unused old_val,
                          vlc_value_t __unused new_val,
                          void * __unused param)
{
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:VLCWindowShouldShowController
                                                                object:nil];
        });

        return VLC_SUCCESS;
    }
}

@interface VLCLibraryWindow ()

@property BOOL presentLoadingOverlayOnVideoPlaybackHide;

@end

/* Implemented by VLCVideoWindowCommon: names the window after the media. */
@interface VLCVideoWindowCommon (MacLCMediaTitle)
- (void)mediaMetadataChanged:(NSNotification *)notification;
@end

@implementation VLCLibraryWindow

@synthesize libraryTargetView = _libraryTargetView;

/* A trackpad gesture over a shelf goes whole to the shelf or to its page. */
- (void)sendEvent:(NSEvent *)event
{
    if (event.type == NSEventTypeScrollWheel) {
        if (_nestedScrollRouter == nil)
            _nestedScrollRouter = [[MacLCNestedScrollRouter alloc] init];
        if ([_nestedScrollRouter routeScrollEvent:event inWindow:self])
            return;
    } else if (_appCursorRectsSuspended && _liveScrollViews.allObjects.count == 0) {
        /* A scroll view went away during its scroll, so no end came. */
        [self setAppCursorRectsSuspended:NO];
    }
    [super sendEvent:event];
}

/* While content moves under the pointer, AppKit works out the cursor again
 * on every frame and sets it. With a customised pointer (Accessibility >
 * Display > Pointer) each set rebuilds the cursor images and waits for the
 * window server: measured 2026-11-18, more than half of the main thread's
 * time while scrolling, which held scrolling at 60 Hz on a 120 Hz display.
 * Cursor rects are off for the length of a scroll; the cursor keeps its shape.
 * The window's go off too: AppKit rebuilds them for every control that moves.
 * shortcut: -[NSApplication disableCursorRects] is not public (NSWindow's still
 * sets the arrow on every frame); if it goes away, scrolling is as before. */
- (void)setAppCursorRectsSuspended:(BOOL)suspended
{
    if (suspended == _appCursorRectsSuspended)
        return;
    /* AppKit counts these: an enable without its disable raises. */
    SEL const selector = suspended ? @selector(disableCursorRects) : @selector(enableCursorRects);
    if (![NSApp respondsToSelector:selector])
        return;
    ((void (*)(id, SEL))objc_msgSend)(NSApp, selector);
    if (suspended)
        [self disableCursorRects];
    else
        [self enableCursorRects];
    _appCursorRectsSuspended = suspended;
}

- (void)liveScrollWillStart:(NSNotification *)notification
{
    NSScrollView * const scrollView = notification.object;
    if (scrollView.window != self)
        return;
    if (_liveScrollViews == nil)
        _liveScrollViews = [NSHashTable weakObjectsHashTable];
    [_liveScrollViews addObject:scrollView];
    [self setAppCursorRectsSuspended:YES];
}

- (void)liveScrollDidEnd:(NSNotification *)notification
{
    if (![_liveScrollViews containsObject:notification.object])
        return;
    [_liveScrollViews removeObject:notification.object];
    if (_liveScrollViews.allObjects.count == 0)
        [self setAppCursorRectsSuspended:NO];
}

- (void)awakeFromNib
{
    [super awakeFromNib];
    self.identifier = VLCLibraryWindowIdentifier;
    self.minSize = NSMakeSize(VLCLibraryWindowMinimalWidth, VLCLibraryWindowMinimalHeight);

    self.titlebarAppearsTransparent = YES;
    self.titleVisibility = NSWindowTitleHidden;
    self.styleMask |= NSWindowStyleMaskFullSizeContentView;
    self.toolbarStyle = NSWindowToolbarStyleUnified;

    /* The toolbar carries the only navigation, search and view-mode controls
     * this window has, so it is structural rather than decorative. Because the
     * toolbar autosaves its configuration, a single hidden state would persist
     * across every later launch and leave the window with no way to navigate
     * and no menu item to bring the toolbar back. Keep the saved item
     * arrangement, but always show it. */
    self.toolbar.visible = YES;

    if (@available(macOS 10.15, *)) {
        self.colorSpace = [NSColorSpace extendedSRGBColorSpace];
    }

    self.tabbingMode = NSWindowTabbingModeDisallowed;

    VLCMain *mainInstance = VLCMain.sharedInstance;
    _playQueueController = [mainInstance playQueueController];

    /* Keep the instance around so that -dealloc can unregister even when it
     * runs after the interface has already been torn down and getIntf()
     * no longer returns a usable object. */
    _libvlc = vlc_object_instance(getIntf());
    var_AddCallback(_libvlc, "intf-toggle-fscontrol", ShowFullscreenController, (__bridge void *)self);
    var_AddCallback(_libvlc, "intf-show", ShowController, (__bridge void *)self);

    /* The split view controller may have asked for it first (getter). */
    if (_libraryTargetView == nil) {
        _libraryTargetView = [[NSView alloc] init];
    }

    self.videoViewController.view.frame = self.mainSplitView.frame;
    self.videoViewController.view.hidden = YES;
    self.videoViewController.displayLibraryControls = YES;
    [self hideControlsBarImmediately];

    NSNotificationCenter *notificationCenter = NSNotificationCenter.defaultCenter;
    [notificationCenter addObserver:self
                           selector:@selector(shouldShowController:)
                               name:VLCWindowShouldShowController
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playerStateChanged:)
                               name:VLCPlayerCurrentMediaItemChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playerCurrentMediaItemChanged:)
                               name:VLCPlayerCurrentMediaItemChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playerStateChanged:)
                               name:VLCPlayerStateChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(playerTrackSelectionChanged:)
                               name:VLCPlayerTrackSelectionChanged
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(liveScrollWillStart:)
                               name:NSScrollViewWillStartLiveScrollNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(liveScrollDidEnd:)
                               name:NSScrollViewDidEndLiveScrollNotification
                             object:nil];

    [self setViewForSelectedSegment];
    [self setupLoadingOverlayView];

    self.librarySearchField.delegate = self;

    self.placeholderLabel.font = MacLCDesign.title3;
    self.placeholderLabel.textColor = MacLCDesign.secondaryLabel;
    self.placeholderGoToBrowseButton.bezelColor = MacLCDesign.accent;

    /* The native library brings its own chrome: a code-built toolbar replaces
     * the XIB one, and the floating Now Playing bar of the split view
     * controller replaces the XIB controls bar, which stays hidden. */
    _libraryToolbarController = [[MacLCLibraryToolbarController alloc] initWithLibraryWindow:self];
    [_libraryToolbarController install];
}

- (NSView *)libraryTargetView
{
    if (_libraryTargetView == nil) {
        _libraryTargetView = [[NSView alloc] init];
    }
    return _libraryTargetView;
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self setAppCursorRectsSuspended:NO];
    if (_libvlc != NULL) {
        var_DelCallback(_libvlc, "intf-toggle-fscontrol", ShowFullscreenController, (__bridge void *)self);
        var_DelCallback(_libvlc, "intf-show", ShowController, (__bridge void *)self);
        _libvlc = NULL;
    }
}

- (void)encodeRestorableStateWithCoder:(NSCoder *)coder
{
    [super encodeRestorableStateWithCoder:coder];
    [coder encodeInteger:_librarySegmentType forKey:@"macosx-library-selected-segment"];
}

- (void)setupLoadingOverlayView
{
    _loadingOverlayView = [[VLCLoadingOverlayView alloc] init];
    self.loadingOverlayView.translatesAutoresizingMaskIntoConstraints = NO;
}

#pragma mark - misc. user interactions

- (void)updateGridVsListViewModeSegmentedControl
{
    _currentSelectedViewModeSegment = [self currentViewMode];
    _gridVsListSegmentedControl.selectedSegment = _currentSelectedViewModeSegment;
}

- (NSInteger)currentViewMode
{
    if ([self.librarySegmentViewController conformsToProtocol:@protocol(VLCLibraryDynamicViewModeCapable)]) {
        id<VLCLibraryDynamicViewModeCapable> const capableViewController =
            (id<VLCLibraryDynamicViewModeCapable>)self.librarySegmentViewController;
        return capableViewController.viewMode;
    }
    return [VLCLibrarySegment segmentWithSegmentType:self.librarySegmentType].viewMode;
}

- (void)setCurrentViewMode:(NSInteger)viewMode
{
    if ([self.librarySegmentViewController conformsToProtocol:@protocol(VLCLibraryDynamicViewModeCapable)]) {
        id<VLCLibraryDynamicViewModeCapable> const capableViewController =
            (id<VLCLibraryDynamicViewModeCapable>)self.librarySegmentViewController;
        capableViewController.viewMode = (VLCLibraryViewModeSegment)viewMode;
    } else {
        [VLCLibrarySegment segmentWithSegmentType:self.librarySegmentType].viewMode = viewMode;
    }
}

- (void)updateToolbarDisplayFlags
{
    NSParameterAssert([self.librarySegmentViewController conformsToProtocol:@protocol(VLCLibraryDynamicToolbarFlagsCapable)]);
    id<VLCLibraryDynamicToolbarFlagsCapable> const capableViewController =
        (id<VLCLibraryDynamicToolbarFlagsCapable>)self.librarySegmentViewController;
    [self.toolbarDelegate applyVisiblityFlags:capableViewController.toolbarDisplayFlags];
}

- (void)applyToolbarDisplayFlagsForSegment:(VLCLibrarySegment *)segment
{
    VLCLibraryWindowToolbarDisplayFlags flags;
    if ([self.librarySegmentViewController conformsToProtocol:@protocol(VLCLibraryDynamicToolbarFlagsCapable)]) {
        id<VLCLibraryDynamicToolbarFlagsCapable> const capableViewController =
            (id<VLCLibraryDynamicToolbarFlagsCapable>)self.librarySegmentViewController;
        flags = capableViewController.toolbarDisplayFlags;
    } else {
        flags = segment.toolbarDisplayFlags;
    }
    [self.toolbarDelegate applyVisiblityFlags:flags];
}

- (void)setViewForSelectedSegment
{
    /* Opened to play a file: the video is about to cover the library, and
     * building a section now (Watch is a SwiftUI page) holds the main thread
     * that the video output waits for. The section comes when the video
     * closes (-disableVideoPlaybackAppearance), or after 1.5 s if no video
     * took the window (audio, an error, a separate video window). */
    if (!_sectionShown && !_sectionDeferred && !self.embeddedVideoPlaybackActive &&
        (VLCMain.sharedInstance.launchedToOpenFiles ||
         self.playerController.playerState != VLC_PLAYER_STATE_STOPPED)) {
        /* Once only: the second call builds it. */
        _sectionDeferred = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!self->_sectionShown && !self.embeddedVideoPlaybackActive)
                [self setViewForSelectedSegment];
        });
        return;
    }
    _sectionShown = YES;

    const VLCLibrarySegmentType segmentType = self.librarySegmentType;
    VLCLibrarySegment * const segment = [VLCLibrarySegment segmentWithSegmentType:segmentType];
    [self applySegmentView:segment];
}

- (void)applySegmentView:(VLCLibrarySegment *)segment
{
    self.librarySearchField.placeholderString = segment.searchFieldPlaceholder;
    if (![self.librarySegmentViewController isKindOfClass:segment.libraryViewControllerClass]) {
        _librarySegmentViewController = [segment newLibraryViewController];
    }
    [self applyToolbarDisplayFlagsForSegment:segment];
    [segment presentLibraryViewUsingController:self.librarySegmentViewController];
    [self invalidateRestorableState];
}

- (void)setLibrarySegmentType:(NSInteger)segmentType
{
    if (segmentType == _librarySegmentType) {
        return;
    }

    _librarySegmentType = segmentType;
    [self setViewForSelectedSegment];
    [self updateGridVsListViewModeSegmentedControl];
}

- (IBAction)gridVsListSegmentedControlAction:(id)sender
{
    if (_gridVsListSegmentedControl.selectedSegment == _currentSelectedViewModeSegment) {
        return;
    }

    _currentSelectedViewModeSegment = _gridVsListSegmentedControl.selectedSegment;
    [self setCurrentViewMode:_currentSelectedViewModeSegment];
    [self setViewForSelectedSegment];
}

- (void)displayLibraryView:(NSView *)view
{
    /* Library views are held weakly by their controllers, so they are already
     * gone when the window is being torn down. There is nothing to display
     * then. */
    if (view == nil) {
        return;
    }

    view.translatesAutoresizingMaskIntoConstraints = NO;
    const BOOL changed = ![self.libraryTargetView.subviews containsObject:view];
    if ([self.libraryTargetView.subviews containsObject:self.loadingOverlayView]) {
        self.libraryTargetView.subviews = @[view, self.loadingOverlayView];
    } else {
        self.libraryTargetView.subviews = @[view];
    }

    /* The sidebar and the inspector float over the content (macOS 26). The
     * native library sections extend under them and inset their own content;
     * the other views (Browse) stay between them. */
    const BOOL fullBleed = [self.librarySegmentViewController isKindOfClass:MacLCLibraryRouter.class];
    NSLayoutXAxisAnchor * const leading =
        fullBleed ? self.libraryTargetView.leadingAnchor : self.libraryTargetView.safeAreaLayoutGuide.leadingAnchor;
    NSLayoutXAxisAnchor * const trailing =
        fullBleed ? self.libraryTargetView.trailingAnchor : self.libraryTargetView.safeAreaLayoutGuide.trailingAnchor;
    [NSLayoutConstraint activateConstraints:@[
        [view.topAnchor constraintEqualToAnchor:self.libraryTargetView.topAnchor],
        [view.bottomAnchor constraintEqualToAnchor:self.libraryTargetView.bottomAnchor],
        [view.leadingAnchor constraintEqualToAnchor:leading],
        [view.trailingAnchor constraintEqualToAnchor:trailing]
    ]];
    /* A new section rises into place instead of popping in. */
    if (changed)
        [MacLCDesign animatePageEntranceOfView:view fromOffset:0.0];

    if (VLCMain.sharedInstance.metalLibrary && ((VLCApplication *)NSApplication.sharedApplication).winterHolidaysTheming) {
        VLCSnowEffectView * const snowView =
            [[VLCSnowEffectView alloc] initWithFrame:self.contentView.bounds];
        [self.libraryTargetView addSubview:snowView];
        snowView.translatesAutoresizingMaskIntoConstraints = NO;
        [snowView applyConstraintsToFillSuperview];
    }
}

- (void)displayLibraryPlaceholderViewWithImage:(NSImage *)image
                              usingConstraints:(NSArray<NSLayoutConstraint *> *)constraints
                             displayingMessage:(NSString *)message
{
    for (NSLayoutConstraint * const constraint in self.placeholderImageViewConstraints) {
        constraint.active = NO;
    }
    _placeholderImageViewConstraints = constraints;
    for (NSLayoutConstraint * const constraint in constraints) {
        constraint.active = YES;
    }

    [self displayLibraryView:self.emptyLibraryView];
    self.placeholderImageView.image = image;
    self.placeholderImageView.contentTintColor = NSColor.tertiaryLabelColor;
    self.placeholderLabel.stringValue = message;
    self.placeholderLabel.font = MacLCDesign.title3;
    self.placeholderLabel.textColor = MacLCDesign.secondaryLabel;
}

- (void)displayNoResultsMessage
{
    if (self.noResultsLabel == nil) {
        _noResultsLabel = [[VLCNoResultsLabel alloc] init];
        _noResultsLabel.translatesAutoresizingMaskIntoConstraints = NO;
        __weak typeof(self) weakSelf = self;
        _noResultsLabel.actionBlock = ^{
            [weakSelf clearFilterString];
            [weakSelf updateFilterString];
        };
    }
    
    if ([self.libraryTargetView.subviews containsObject:self.loadingOverlayView]) {
        self.libraryTargetView.subviews = @[self.noResultsLabel, self.loadingOverlayView];
    } else {
        self.libraryTargetView.subviews = @[_noResultsLabel];
    }

    [NSLayoutConstraint activateConstraints:@[
        [self.noResultsLabel.centerXAnchor constraintEqualToAnchor:self.libraryTargetView.centerXAnchor],
        [self.noResultsLabel.centerYAnchor constraintEqualToAnchor:self.libraryTargetView.centerYAnchor]
    ]];
}

- (void)presentLibraryItem:(id<VLCMediaLibraryItemProtocol>)libraryItem
{
    VLCLibrarySegment * const segment = [VLCLibrarySegment segmentForLibraryItem:libraryItem];
    [self.splitViewController.navSidebarViewController selectSegment:segment.segmentType];
    if ([self.librarySegmentViewController conformsToProtocol:@protocol(VLCLibraryItemPresentingCapable)]) {
        [(VLCLibraryAbstractSegmentViewController<VLCLibraryItemPresentingCapable> *)self.librarySegmentViewController presentLibraryItem:libraryItem];
    }
}

- (void)browseFolderByMrl:(NSString *)mrl
{
    [self goToBrowseSection:self];
    [(VLCLibraryMediaSourceViewController *)self.librarySegmentViewController browseFolderByMrl:mrl];
}

- (IBAction)sortLibrary:(id)sender
{
    if (!_librarySortingMenuController) {
        _librarySortingMenuController = [[VLCLibrarySortingMenuController alloc] init];
    }
    [NSMenu popUpContextMenu:_librarySortingMenuController.librarySortingMenu withEvent:[NSApp currentEvent] forView:sender];
}

- (void)stopSearchTimer
{
    [self.searchInputTimer invalidate];
    self.searchInputTimer = nil;
}

- (IBAction)filterLibrary:(id)sender
{
    [self stopSearchTimer];
    self.searchInputTimer = [NSTimer scheduledTimerWithTimeInterval:0.3
                                                            target:self
                                                           selector:@selector(updateFilterString)
                                                           userInfo:nil
                                                            repeats:NO];
    
    if (self.librarySegmentType == VLCLibraryHomeSegmentType) {
        return;
    }

    // Trigger completions
    NSText * const fieldEditor = self.librarySearchField.currentEditor;
    if (fieldEditor) {
        [fieldEditor complete:sender];
    }
}

- (void)updateFilterString
{
    if (self.librarySegmentType == VLCLibraryHomeSegmentType) {
        return;
    }

    [VLCMain.sharedInstance.libraryController filterByString:_librarySearchField.stringValue];
}

- (void)clearFilterString
{
    [self stopSearchTimer];
    _librarySearchField.stringValue = @"";
    [self updateFilterString];
}

- (BOOL)handlePasteBoardFromDragSession:(NSPasteboard *)paste
{
    return [VLCFileDragRecognisingView handlePasteboardFromDragSessionAsPlayQueueItems:paste];
}

- (IBAction)goToBrowseSection:(id)sender
{
    [self.splitViewController.navSidebarViewController selectSegment:VLCLibraryBrowseSegmentType];
}

- (IBAction)backwardsNavigationAction:(id)sender
{
    !self.embeddedVideoPlaybackActive
        ? [((VLCLibraryMediaSourceViewController *)self.librarySegmentViewController).navigationStack backwards]
        : [self disableVideoPlaybackAppearance];
}

- (IBAction)forwardsNavigationAction:(id)sender
{
    [((VLCLibraryMediaSourceViewController *)self.librarySegmentViewController).navigationStack forwards];
}

#pragma mark - video output controlling

- (void)playerStateChanged:(NSNotification *)notification
{
    if (_playQueueController.playerController.playerState == VLC_PLAYER_STATE_STOPPED) {
        [self hideControlsBar];
        return;
    }

    if (!self.embeddedVideoPlaybackActive) {
        [self showControlsBar];
    }
}

- (void)playerCurrentMediaItemChanged:(NSNotification *)notification
{
    NSParameterAssert(notification);
    VLCPlayerController * const controller = notification.object;
    NSAssert(controller != nil,
             @"Player current media item changed notification should have valid player controller");

    // Live video playback in controls bar artwork button handling
    if (self.splitViewController.mainVideoModeEnabled) {
        return;
    }

    if (controller.currentMediaIsAudioOnly && _acquiredVideoView) {
        [self.splitViewController.nowPlayingBar setLiveVideoView:nil];
        [self.videoViewController returnVideoView:_acquiredVideoView];
        _acquiredVideoView = nil;
    } else if (!controller.currentMediaIsAudioOnly && _acquiredVideoView == nil) {
        [self configureArtworkButtonLiveVideoView];
    }
}

- (void)playerTrackSelectionChanged:(NSNotification *)notification
{
    [self updateArtworkButtonEnabledState];
}

- (void)updateArtworkButtonEnabledState
{
    VLCPlayerController * const playerController = self.playerController;
    const BOOL videoTrackDisabled =
        !playerController.videoTracksEnabled || !playerController.selectedVideoTrack.selected;
    const BOOL audioTrackDisabled =
        !playerController.audioTracksEnabled || !playerController.selectedAudioTrack.selected;
    const BOOL currentItemIsAudio =
        playerController.videoTracks.count == 0 && playerController.audioTracks.count > 0;
    const BOOL pipOpen = self.videoViewController.pipIsActive;
    const BOOL artworkButtonDisabled =
        (videoTrackDisabled && audioTrackDisabled) ||
        (videoTrackDisabled && !currentItemIsAudio) ||
        pipOpen;
    self.artworkButton.enabled = !artworkButtonDisabled;
    self.artworkButton.hidden = artworkButtonDisabled;
    self.controlsBar.thumbnailTrackingView.enabled = !artworkButtonDisabled;
    for (NSView * const view in self.controlsBar.thumbnailTrackingView.viewsToHide) {
        view.hidden = artworkButtonDisabled;
    }
}

- (void)configureArtworkButtonLiveVideoView
{
    VLCPlayerController * const playerController = self.playerController;
    const BOOL videoTrackDisabled =
        !playerController.videoTracksEnabled || !playerController.selectedVideoTrack.selected;
        
    if (videoTrackDisabled || !var_InheritBool(getIntf(), "embedded-video"))
        return;

    _acquiredVideoView = [self.videoViewController acquireVideoView];
    if (_acquiredVideoView) {
        [self.splitViewController.nowPlayingBar setLiveVideoView:_acquiredVideoView];
    }
}

- (void)hideControlsBarImmediately
{
    self.controlsBar.bottomBarView.hidden = YES;
    self.controlsBar.bottomBarView.alphaValue = 0;
}

- (void)hideControlsBar
{
     [NSAnimationContext runAnimationRespectingPreferencesWithDuration:VLCUIUnits.controlsFadeAnimationDuration
                                                               changes:^(NSAnimationContext * const context) {
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        self.controlsBar.bottomBarView.animator.alphaValue = 0;
    } completionHandler:^{
        self.controlsBar.bottomBarView.hidden = self.controlsBar.bottomBarView.alphaValue == 0;
    }];
}

/* The XIB controls bar is replaced by MacLCNowPlayingBar, which shows and
 * hides itself from the play queue and the video state: the old bar must
 * never come back. */
- (void)showControlsBarImmediately
{
    [self hideControlsBarImmediately];
}

- (void)showControlsBar
{
    [self hideControlsBarImmediately];
}

- (BOOL)shouldShowControlsBarForPlaybackContext
{
    VLCPlayerController * const playerController = self.playQueueController.playerController;
    return playerController.playerState != VLC_PLAYER_STATE_STOPPED &&
           self.playQueueController.playQueueModel.numberOfPlayQueueItems > 0;
}

- (void)presentExternalWindows
{
    VLCVideoOutputProvider * const voutProvider = VLCMain.sharedInstance.voutProvider;
    NSArray<NSWindow *> * const voutWindows = voutProvider.voutWindows.allValues;

    if (voutWindows.count == 0 && self.playerController.videoTracks.count == 0) {
        // If we have no video windows in the video provider but are being asked to present a window
        // then we are dealing with an audio item and the user wants to see the decorative artwork
        // window for said audio
        [VLCMain.sharedInstance.detachedAudioWindow makeKeyAndOrderFront:self];
        return;
    }

    for (NSWindow * const window in voutWindows) {
        [window makeKeyAndOrderFront:self];
    }
}

- (void)presentVideoView
{
    for (NSView *subview in _libraryTargetView.subviews) {
        [subview removeFromSuperview];
    }

    NSLog(@"Presenting video view in main library window.");

    NSView * const videoView = self.videoViewController.view;
    videoView.translatesAutoresizingMaskIntoConstraints = NO;
    videoView.hidden = NO;

    [_libraryTargetView addSubview:videoView];
    [videoView applyConstraintsToFillSuperview];
    [MacLCDesign animatePageEntranceOfView:videoView fromOffset:0.0];
}

- (void)enableVideoPlaybackAppearance
{
    VLCPlayerController * const playerController = self.playerController;
    const BOOL videoTrackDisabled =
        !playerController.videoTracksEnabled || !playerController.selectedVideoTrack.selected;
    const BOOL audioTrackDisabled =
        !playerController.audioTracksEnabled || !playerController.selectedAudioTrack.selected;
    const BOOL currentItemIsAudio =
        playerController.videoTracks.count == 0 && playerController.audioTracks.count > 0;
    if ((videoTrackDisabled && audioTrackDisabled) || (videoTrackDisabled && !currentItemIsAudio)) {
        return;
    }

    const BOOL isEmbedded = var_InheritBool(getIntf(), "embedded-video");
    if (!isEmbedded) {
        [self presentExternalWindows];
        return;
    }

    NSAppearance *darkAppearance = nil;
    if (@available(macOS 10.14, *)) {
        darkAppearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    } else {
        darkAppearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
    }

    if (darkAppearance) {
        self.appearance = darkAppearance;
    }

    /* The controls bar names the media; in the title bar the title and its
     * proxy icon would sit on the back button. */
    if (!self.embeddedVideoPlaybackActive) {
        _titleVisibilityBeforeVideo = self.titleVisibility;
    }
    self.titleVisibility = NSWindowTitleHidden;

    if (_acquiredVideoView) {
        [self.splitViewController.nowPlayingBar setLiveVideoView:nil];
        [self.videoViewController returnVideoView:_acquiredVideoView];
        _acquiredVideoView = nil;
    }

    [self presentVideoView];
    [self enableVideoTitleBarMode];
    [self hideControlsBarImmediately];
    [self.videoViewController showControls];

    self.splitViewController.mainVideoModeEnabled = YES;

    [self willChangeValueForKey:VLCLibraryWindowEmbeddedVideoPlaybackActiveKey];
    _embeddedVideoPlaybackActive = YES;
    [self didChangeValueForKey:VLCLibraryWindowEmbeddedVideoPlaybackActiveKey];
    self.subtitle = @"";
    [self mediaMetadataChanged:nil];

    if ([self.librarySegmentViewController isKindOfClass:VLCLibraryAbstractMediaLibrarySegmentViewController.class]) {
        [(VLCLibraryAbstractMediaLibrarySegmentViewController *)self.librarySegmentViewController disconnect];
    }

    [self layoutIfNeeded];
    if (self.videoFitSessionActive) {
        [self fitWindowToVideoAnimated:YES];
    } else {
        [self beginVideoFitSession];
    }
}

- (void)disableVideoPlaybackAppearance
{
    if (self.embeddedVideoPlaybackActive) {
        self.titleVisibility = _titleVisibilityBeforeVideo;
    }
    [self endVideoFitSessionRestoringFrame:YES];

    self.appearance = nil;

    // The sidebar is detached from the window while it is collapsed.
    NSView * const sidebarView = self.splitViewController.multifunctionSidebarViewController.view;
    [self makeFirstResponder:sidebarView.window == self ? sidebarView : nil];
    [VLCMain.sharedInstance.voutProvider updateWindowLevelForHelperWindows:NSNormalWindowLevel];

    // restore alpha value to 1 for the case that macosx-opaqueness is set to < 1
    self.alphaValue = 1.0;
    [self disableVideoTitleBarMode];
    [self setViewForSelectedSegment];
    if ([self shouldShowControlsBarForPlaybackContext]) {
        [self showControlsBarImmediately];
    } else {
        [self hideControlsBarImmediately];
    }
    /* Closing the video output is also part of interface termination, at which
     * point the player is being destroyed and must no longer be queried. The
     * window is going away with it, so there is no appearance left to update.
     * Note that VLCMain.sharedInstance is already nil at that point, so its
     * isTerminating would just return NO: ask getIntf() instead. */
    if (getIntf() != NULL && !VLCMain.sharedInstance.isTerminating) {
        [self updateArtworkButtonEnabledState];

        if (!self.playQueueController.playerController.currentMediaIsAudioOnly) {
            [self configureArtworkButtonLiveVideoView];
        }
    }

    self.splitViewController.mainVideoModeEnabled = NO;

    [self willChangeValueForKey:VLCLibraryWindowEmbeddedVideoPlaybackActiveKey];
    _embeddedVideoPlaybackActive = NO;
    [self didChangeValueForKey:VLCLibraryWindowEmbeddedVideoPlaybackActiveKey];
    /* Back to the section's own title, without the media's proxy icon. */
    self.representedURL = nil;
    [_libraryToolbarController refreshWindowTitle];

    if (self.presentLoadingOverlayOnVideoPlaybackHide) {
        [self showLoadingOverlay];
    }

    if ([self.librarySegmentViewController isKindOfClass:VLCLibraryAbstractMediaLibrarySegmentViewController.class]) {
        [(VLCLibraryAbstractMediaLibrarySegmentViewController *)self.librarySegmentViewController connect];
    }
}

- (void)showLoadingOverlay
{
    if ([self.libraryTargetView.subviews containsObject:self.loadingOverlayView]) {
        return;
    } else if ([self.libraryTargetView.subviews containsObject:self.videoViewController.view]) {
        self.presentLoadingOverlayOnVideoPlaybackHide = YES;
        return;
    }

    self.loadingOverlayView.wantsLayer = YES;
    self.loadingOverlayView.alphaValue = 0.0;

    NSArray * const views = [self.libraryTargetView.subviews arrayByAddingObject:self.loadingOverlayView];
    self.libraryTargetView.subviews = views;
    [self.loadingOverlayView applyConstraintsToFillSuperview];

    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:0.5
                                                              changes:^(NSAnimationContext * const __unused context) {
        self.loadingOverlayView.animator.alphaValue = 1.0;
    } completionHandler:nil];

    [self.loadingOverlayView.indicator startAnimation:self];

}

- (void)hideLoadingOverlay
{
    self.presentLoadingOverlayOnVideoPlaybackHide = NO;

    if (![self.libraryTargetView.subviews containsObject:self.loadingOverlayView]) {
        return;
    }

    self.loadingOverlayView.wantsLayer = YES;
    self.loadingOverlayView.alphaValue = 1.0;

    [NSAnimationContext runAnimationRespectingPreferencesWithDuration:1.0
                                                              changes:^(NSAnimationContext * const __unused context) {
        self.loadingOverlayView.animator.alphaValue = 0.0;
    } completionHandler:^{
        NSMutableArray * const mutableSubviews = self.libraryTargetView.subviews.mutableCopy;
        [mutableSubviews removeObject:self.loadingOverlayView];
        self.libraryTargetView.subviews = mutableSubviews;
        [self.loadingOverlayView.indicator stopAnimation:self];
    }];
}

- (void)mouseMoved:(NSEvent *)o_event
{
    if (self.embeddedVideoPlaybackActive) {
        NSPoint mouseLocation = [o_event locationInWindow];
        NSView *videoView = self.videoViewController.view;
        NSRect videoViewRect = [videoView convertRect:videoView.frame toView:self.contentView];

        if ([self.contentView mouse:mouseLocation inRect:videoViewRect]) {
            [NSNotificationCenter.defaultCenter postNotificationName:VLCVideoWindowShouldShowFullscreenController
                                                                object:self];
        }
    }

    [super mouseMoved:o_event];
}

#pragma mark - window title

/* The library names the window after the section on screen (the router
 * sets title and subtitle); the media's title only belongs to the embedded
 * video. */
- (void)mediaMetadataChanged:(NSNotification *)notification
{
    if (self.embeddedVideoPlaybackActive) {
        [super mediaMetadataChanged:notification];
    }
}

#pragma mark - library menu commands

/* The File and View menus send these through the responder chain
 * (menus/MacLCLibraryMenus.m); the toolbar controller does the work so the
 * toolbar and the menu bar always agree. */

- (IBAction)newLibraryPlaylist:(id)sender
{
    [MacLCLibraryActions newPlaylistWithItems:@[] fromWindow:self];
}

- (IBAction)addFolderToLibrary:(id)sender
{
    [MacLCLibraryFoldersController.sharedController chooseFoldersToAddForWindow:self];
}

- (IBAction)showLibraryFolders:(id)sender
{
    [MacLCLibraryFoldersController.sharedController beginSheetForWindow:self];
}

- (IBAction)goBackInLibrary:(id)sender
{
    if (self.embeddedVideoPlaybackActive) {
        [self disableVideoPlaybackAppearance];
        return;
    }
    [_libraryToolbarController goBack];
}

- (IBAction)goForwardInLibrary:(id)sender
{
    [_libraryToolbarController goForward];
}

- (IBAction)toggleSidebar:(id)sender
{
    [self.splitViewController toggleNavigationSidebar:sender];
}

- (IBAction)toggleUpNext:(id)sender
{
    [self.splitViewController toggleMultifunctionSidebar:sender];
}

- (IBAction)showLibraryAsGrid:(id)sender
{
    [_libraryToolbarController showViewMode:MacLCLibraryViewModeGrid];
}

- (IBAction)showLibraryAsList:(id)sender
{
    [_libraryToolbarController showViewMode:MacLCLibraryViewModeList];
}

- (nullable NSMenu *)macLCLibrarySortMenu
{
    return self.embeddedVideoPlaybackActive ? nil : _libraryToolbarController.sortMenu;
}

/* Edit ▸ Find */
- (IBAction)highlightSearchField:(id)sender
{
    if (self.embeddedVideoPlaybackActive) {
        [self disableVideoPlaybackAppearance];
    }
    [_libraryToolbarController focusSearchField];
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem
{
    const SEL action = menuItem.action;
    const BOOL libraryShown = !self.embeddedVideoPlaybackActive;

    if (action == @selector(newLibraryPlaylist:) ||
        action == @selector(addFolderToLibrary:) ||
        action == @selector(showLibraryFolders:)) {
        return MacLCLibraryStore.sharedStore != nil;
    } else if (action == @selector(goBackInLibrary:)) {
        return !libraryShown || _libraryToolbarController.canGoBack;
    } else if (action == @selector(goForwardInLibrary:)) {
        return libraryShown && _libraryToolbarController.canGoForward;
    } else if (action == @selector(toggleSidebar:)) {
        menuItem.title = self.splitViewController.navSidebarItem.isCollapsed ? _NS("Show Sidebar")
                                                                             : _NS("Hide Sidebar");
        return !self.splitViewController.mainVideoModeEnabled;
    } else if (action == @selector(toggleUpNext:)) {
        menuItem.title = self.splitViewController.multifunctionSidebarItem.isCollapsed ? _NS("Show Up Next")
                                                                                       : _NS("Hide Up Next");
        return YES;
    } else if (action == @selector(showLibraryAsGrid:) || action == @selector(showLibraryAsList:)) {
        const BOOL available = libraryShown && _libraryToolbarController.canChangeViewMode;
        const MacLCLibraryViewMode mode =
            action == @selector(showLibraryAsGrid:) ? MacLCLibraryViewModeGrid : MacLCLibraryViewModeList;
        menuItem.state = available && _libraryToolbarController.viewMode == mode ? NSControlStateValueOn
                                                                                 : NSControlStateValueOff;
        return available;
    } else if (action == @selector(highlightSearchField:)) {
        return YES;
    }
    return [super validateMenuItem:menuItem];
}

#pragma mark - NSControlTextEditingDelegate

- (NSArray<NSString *> *)control:(NSControl *)control
                         textView:(NSTextView *)textView
                      completions:(NSArray<NSString *> *)words
              forPartialWordRange:(NSRange)charRange
              indexOfSelectedItem:(NSInteger *)index
{
    // Get the partial word being completed
    NSString * const currentText = textView.string;
    NSString * const partialWord = [currentText substringWithRange:charRange];
    
    if (partialWord.length == 0) {
        return @[];
    }
    
    // Get cached titles from library model
    VLCLibraryModel * const libraryModel = VLCMain.sharedInstance.libraryController.libraryModel;
    if (!libraryModel) {
        return @[];
    }
    
    NSArray<NSString *> * const allTitles = libraryModel.listOfMediaTitles;
    NSMutableArray<NSString *> * const matchingTitles = [NSMutableArray arrayWithCapacity:VLCLibrarySearchMaxMatchingTitles];
    
    // Filter titles that match the partial word
    for (NSString * const title in allTitles) {
        if (![title.lowercaseString hasPrefix:partialWord.lowercaseString]) {
            continue;
        }
        [matchingTitles addObject:title];
        if (matchingTitles.count >= VLCLibrarySearchMaxMatchingTitles) {
            break;
        }
    }
    
    *index = -1;
    return matchingTitles;
}

#pragma mark -
#pragma mark respond to core events

- (void)shouldShowController:(NSNotification *)aNotification
{
    [self makeKeyAndOrderFront:nil];

    if (self.videoViewController.view.isHidden) {
        [self showControlsBar];
        NSView *standardWindowButtonsSuperView = [self standardWindowButton:NSWindowCloseButton].superview;
        standardWindowButtonsSuperView.hidden = NO;
    }
}

- (void)windowWillEnterFullScreen:(NSNotification *)notification
{
    [super windowWillEnterFullScreen:notification];

    if (self.splitViewController.mainVideoModeEnabled) {
        [self hideControlsBar];
    }

    if (self.splitViewController.mainVideoModeEnabled) {
        self.splitViewController.multifunctionSidebarItem.animator.collapsed = YES;
    }
}

- (void)windowDidEnterFullScreen:(NSNotification *)notification
{
    [super windowDidEnterFullScreen:notification];
    if (!self.splitViewController.mainVideoModeEnabled) {
        [self showControlsBar];
    }
}

- (void)paste:(id)sender
{
    NSPasteboard * const pasteboard = NSPasteboard.generalPasteboard;
    NSString *address = [pasteboard stringForType:NSPasteboardTypeString];
    if (address.length == 0) {
        address = [pasteboard stringForType:NSPasteboardTypeURL];
    }

    /* Nothing else in the responder chain claimed the paste, so a web address
     * is the only thing the library window can do with it. */
    if (address.length > 0 && [MacLCWebVideoResolver looksLikeWebVideoAddress:address]) {
        [MacLCWebVideoPanelController.sharedController showPanelWithAddress:address];
    } else {
        NSBeep();
    }
}

@end

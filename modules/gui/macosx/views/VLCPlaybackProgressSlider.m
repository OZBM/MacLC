/*****************************************************************************
 * VLCPlaybackProgressSlider.m
 *****************************************************************************
 * Copyright (C) 2017 VLC authors and VideoLAN
 *
 * Authors: Marvin Scholz <epirat07 at gmail dot com>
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

#import "VLCPlaybackProgressSlider.h"

#import "extensions/NSString+Helpers.h"
#import "extensions/NSView+VLCAdditions.h"
#import "main/CompatibilityFixes.h"
#import "torrent/MacLCTorrentBufferViews.h"
#import "views/VLCPlaybackProgressSliderCell.h"
#import "windows/video/MacLCTimelinePreviews.h"

@implementation VLCPlaybackProgressSlider {
    NSTrackingArea *_hoverTrackingArea;
    NSWindow *_hoverWindow;
    NSImageView *_hoverImageView;
    NSTextField *_hoverLabel;
    BOOL _hoverPictureHasAppeared;
    CGFloat _lastHoverXInSlider;
    vlc_tick_t _lastHoverTime;
}

+ (Class)cellClass
{
    return VLCPlaybackProgressSliderCell.class;
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
    self = [super initWithCoder:coder];

    if (self) {
        NSAssert([self.cell isKindOfClass:[VLCPlaybackProgressSlider cellClass]],
                 @"VLCPlaybackProgressSlider cell is not a VLCPlaybackProgressSliderCell");
        self.scrollable = YES;
        if (@available(macOS 10.14, *)) {
            [self viewDidChangeEffectiveAppearance];
            self.clipsToBounds = YES;
        } else {
            [(VLCPlaybackProgressSliderCell*)self.cell setSliderStyleLight];
        }

    }
    return self;
}

- (void)scrollWheel:(NSEvent *)event
{
    if (!self.scrollable) {
        return [super scrollWheel:event];
    }

    double increment;
    CGFloat deltaY = [event scrollingDeltaY];
    double range = [self maxValue] - [self minValue];

    // Scroll less for high precision, else it's too fast
    if (event.hasPreciseScrollingDeltas) {
        increment = (range * 0.002) * deltaY;
    } else {
        if (deltaY == 0.0) {
            return;
        }
        increment = (range * 0.01 * deltaY);
    }

    // If scrolling is inversed, increment in other direction
    if (!event.isDirectionInvertedFromDevice) {
        increment = -increment;
    }

    self.doubleValue = self.doubleValue - increment;
    [self sendAction:self.action to:self.target];
}

// Workaround for 10.7
// http://stackoverflow.com/questions/3985816/custom-nsslidercell
- (void)setNeedsDisplayInRect:(NSRect)invalidRect
{
    [super setNeedsDisplayInRect:self.bounds];
}

- (BOOL)indefinite
{
    return [(VLCPlaybackProgressSliderCell*)self.cell indefinite];
}

- (void)setIndefinite:(BOOL)indefinite
{
    [(VLCPlaybackProgressSliderCell*)self.cell setIndefinite:indefinite];
}

- (BOOL)knobHidden
{
    return [(VLCPlaybackProgressSliderCell*)self.cell knobHidden];
}

- (void)setKnobHidden:(BOOL)knobHidden
{
    [(VLCPlaybackProgressSliderCell*)self.cell setKnobHidden:knobHidden];
}

- (NSArray<NSNumber *> *)downloadedRanges
{
    return [(VLCPlaybackProgressSliderCell*)self.cell downloadedRanges];
}

- (void)setDownloadedRanges:(NSArray<NSNumber *> *)downloadedRanges
{
    [(VLCPlaybackProgressSliderCell*)self.cell setDownloadedRanges:downloadedRanges];
}

- (double)downloadHead
{
    return [(VLCPlaybackProgressSliderCell*)self.cell downloadHead];
}

- (void)setDownloadHead:(double)downloadHead
{
    [(VLCPlaybackProgressSliderCell*)self.cell setDownloadHead:downloadHead];
}

- (BOOL)downloading
{
    return [(VLCPlaybackProgressSliderCell*)self.cell downloading];
}

- (void)setDownloading:(BOOL)downloading
{
    [(VLCPlaybackProgressSliderCell*)self.cell setDownloading:downloading];
}

/* Played position, then how far the download has reached, then its speed. */
- (NSString *)accessibilityValueDescription
{
    const double head = self.downloadHead;
    if (head < 0.0) {
        return [super accessibilityValueDescription];
    }

    const double range = self.maxValue - self.minValue;
    const int played = range > 0.0 ? (int)lround(100.0 * (self.doubleValue - self.minValue) / range) : 0;
    const int downloaded = (int)lround(100.0 * MIN(head, 1.0));
    NSString * const position = [NSString stringWithFormat:_NS("%d %%"), played];
    NSString * const progress = [NSString stringWithFormat:_NS("downloaded to %d %%"), downloaded];
    if (!self.downloading || self.downloadRate <= 0) {
        return [NSString stringWithFormat:@"%@, %@", position, progress];
    }
    return [NSString stringWithFormat:@"%@, %@, %@", position, progress,
            [MacLCTorrentHeadMarker spokenRateString:self.downloadRate]];
}

- (BOOL)isFlipped
{
    return NO;
}

- (void)viewDidChangeEffectiveAppearance
{
    if (self.shouldShowDarkAppearance) {
        [(VLCPlaybackProgressSliderCell*)self.cell setSliderStyleDark];
    } else {
        [(VLCPlaybackProgressSliderCell*)self.cell setSliderStyleLight];
    }
    [self applyHoverAppearance];
}

#pragma mark -
#pragma mark Hover tracking

- (void)installHoverTrackingAreaIfNeeded
{
    if (_hoverTrackingArea != nil) {
        return;
    }
    _hoverTrackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                      options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow
                                                        owner:self
                                                     userInfo:nil];
    [self addTrackingArea:_hoverTrackingArea];
}

- (void)updateTrackingAreas
{
    [super updateTrackingAreas];
    [self installHoverTrackingAreaIfNeeded];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [_headMarker sliderDidMoveToWindow];
    if (self.window == nil) {
        [self hideHoverWindow];
        return;
    }
    [self installHoverTrackingAreaIfNeeded];

    /* MACLC_DEBUG_TIMELINE_HOVER=<0..1> hovers the timeline there 8 s and
     * 11 s after the slider appears (headless captures of the preview). */
    const char * const debugHover = getenv("MACLC_DEBUG_TIMELINE_HOVER");
    if (debugHover != NULL) {
        const double fraction = atof(debugHover);
        for (int i = 0; i < 2; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((8.0 + 3.0 * i) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                const NSRect track = [(NSSliderCell *)self.cell barRectFlipped:NO];
                [self reportHoverAtPoint:NSMakePoint(NSMinX(track) + fraction * NSWidth(track), NSMidY(track))];
            });
        }
    }
}

- (void)dealloc
{
    [self hideHoverWindow];
}

- (BOOL)hoverIsAvailable
{
    return self.enabled && !self.indefinite && self.mediaDuration > 0;
}

- (void)createHoverWindowIfNeeded
{
    if (_hoverWindow != nil) {
        return;
    }

    _hoverImageView = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _hoverImageView.imageScaling = NSImageScaleProportionallyUpOrDown;
    _hoverImageView.wantsLayer = YES;
    _hoverImageView.layer.cornerRadius = 6.0;
    _hoverImageView.layer.masksToBounds = YES;
    _hoverImageView.hidden = YES;

    _hoverLabel = [NSTextField labelWithString:@""];
    _hoverLabel.font =
        [NSFont monospacedDigitSystemFontOfSize:NSFont.smallSystemFontSize
                                         weight:NSFontWeightRegular];
    _hoverLabel.alignment = NSTextAlignmentCenter;
    _hoverLabel.textColor = NSColor.whiteColor;

    NSView * const contentView = [[NSView alloc] initWithFrame:NSZeroRect];
    contentView.wantsLayer = YES;
    contentView.layer.borderWidth = 0.5;
    contentView.layer.cornerRadius = 9.0;
    [contentView addSubview:_hoverImageView];
    [contentView addSubview:_hoverLabel];

    _hoverWindow = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 60, 20)
                                              styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    _hoverWindow.contentView = contentView;
    _hoverWindow.opaque = NO;
    _hoverWindow.backgroundColor = NSColor.clearColor;
    _hoverWindow.hasShadow = YES;
    _hoverWindow.ignoresMouseEvents = YES;
    _hoverWindow.releasedWhenClosed = NO;

    [self applyHoverAppearance];
}

- (void)applyHoverAppearance
{
    if (_hoverWindow == nil) {
        return;
    }
    const CGFloat scale = self.window.backingScaleFactor > 0.0 ? self.window.backingScaleFactor : 2.0;
    _hoverImageView.layer.borderWidth = 1.0 / scale;
    _hoverImageView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.12].CGColor;

    NSView * const contentView = _hoverWindow.contentView;
    if (@available(macOS 11.0, *)) {
        /* Always a dark capsule: it floats over the picture. */
        _hoverWindow.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        contentView.layer.backgroundColor = [NSColor colorWithWhite:0.08 alpha:0.82].CGColor;
        contentView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.18].CGColor;
        return;
    }
    if (@available(macOS 10.14, *)) {
        _hoverWindow.appearance = self.effectiveAppearance;
    }
    contentView.layer.backgroundColor =
        [NSColor.controlBackgroundColor colorWithAlphaComponent:0.95].CGColor;
    contentView.layer.borderColor = NSColor.gridColor.CGColor;
}

- (void)hideHoverWindow
{
    _hoverPictureHasAppeared = NO;
    if (_hoverImageView != nil) {
        _hoverImageView.image = nil;
        _hoverImageView.hidden = YES;
        _hoverImageView.alphaValue = 1.0;
    }
    if (_hoverWindow == nil) {
        return;
    }
    NSWindow * const parent = _hoverWindow.parentWindow;
    if (parent != nil) {
        [parent removeChildWindow:_hoverWindow];
    }
    [_hoverWindow orderOut:nil];
}

- (void)layoutHoverWindowAtSliderX:(CGFloat)xInSlider
                              time:(vlc_tick_t)time
                             image:(nullable NSImage *)image
{
    NSWindow * const parentWindow = self.window;
    if (parentWindow == nil) {
        return;
    }

    [self createHoverWindowIfNeeded];

    const CGFloat scale = parentWindow.backingScaleFactor > 0.0 ? parentWindow.backingScaleFactor : 2.0;
    _hoverImageView.layer.borderWidth = 1.0 / scale;

    _hoverLabel.stringValue = [NSString stringWithTimeFromTicks:time];
    [_hoverLabel sizeToFit];

    const NSSize textSize = _hoverLabel.frame.size;
    const CGFloat horizontalPadding = 9.0;
    const CGFloat verticalPadding = 3.0;
    const CGFloat verticalGap = 8.0;
    const CGFloat pictureWidth = 192.0;
    const CGFloat picturePadding = 6.0;

    NSSize windowSize;
    if (image != nil) {
        const NSSize imageSize = image.size;
        const CGFloat pictureHeight = (imageSize.width > 0.0 && imageSize.height > 0.0)
            ? MAX(1.0, pictureWidth * imageSize.height / imageSize.width)
            : 108.0;
        const CGFloat windowWidth = MAX(pictureWidth + picturePadding * 2.0,
                                        textSize.width + horizontalPadding * 2.0);
        const CGFloat windowHeight = verticalPadding + textSize.height + picturePadding + pictureHeight + picturePadding;
        windowSize = NSMakeSize(windowWidth, windowHeight);

        _hoverLabel.frame = NSMakeRect(floor((windowWidth - textSize.width) / 2.0),
                                       verticalPadding,
                                       textSize.width,
                                       textSize.height);
        _hoverImageView.frame = NSMakeRect(floor((windowWidth - pictureWidth) / 2.0),
                                           verticalPadding + textSize.height + picturePadding,
                                           pictureWidth,
                                           pictureHeight);
        _hoverImageView.image = image;
        _hoverImageView.hidden = NO;
        _hoverWindow.contentView.layer.cornerRadius = 12.0;

        if (!_hoverPictureHasAppeared) {
            _hoverPictureHasAppeared = YES;
            if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
                _hoverImageView.alphaValue = 1.0;
            } else {
                _hoverImageView.alphaValue = 0.0;
                [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
                    context.duration = 0.15;
                    self->_hoverImageView.animator.alphaValue = 1.0;
                } completionHandler:nil];
            }
        }
    } else {
        windowSize = NSMakeSize(textSize.width + horizontalPadding * 2.0,
                                textSize.height + verticalPadding * 2.0);
        _hoverLabel.frame = NSMakeRect(horizontalPadding, verticalPadding,
                                       textSize.width, textSize.height);
        _hoverImageView.image = nil;
        _hoverImageView.hidden = YES;
        _hoverWindow.contentView.layer.cornerRadius = 9.0;
    }

    const NSRect sliderOnScreen =
        [parentWindow convertRectToScreen:[self convertRect:self.bounds toView:nil]];
    const CGFloat anchorScreenX = NSMinX(sliderOnScreen) + xInSlider;

    CGFloat originX = anchorScreenX - windowSize.width / 2.0;
    originX = MAX(NSMinX(sliderOnScreen),
                  MIN(originX, NSMaxX(sliderOnScreen) - windowSize.width));
    const CGFloat originY = NSMaxY(sliderOnScreen) + verticalGap;

    [_hoverWindow setFrame:NSMakeRect(originX, originY,
                                      windowSize.width, windowSize.height)
                   display:YES];

    if (_hoverWindow.parentWindow != parentWindow) {
        [parentWindow addChildWindow:_hoverWindow ordered:NSWindowAbove];
    } else if (!_hoverWindow.visible) {
        [_hoverWindow orderFront:nil];
    }
}

- (void)showHoverAtSliderX:(CGFloat)xInSlider time:(vlc_tick_t)time
{
    if (self.window == nil) {
        return;
    }

    _lastHoverXInSlider = xInSlider;
    _lastHoverTime = time;
    const vlc_tick_t duration = self.mediaDuration;

    __weak typeof(self) weakSelf = self;
    NSImage * const previewImage = [[MacLCTimelinePreviews sharedPreviews]
        previewNearTime:time
               duration:duration
             completion:^(NSImage *image, vlc_tick_t previewTime) {
        VLCPlaybackProgressSlider * const strongSelf = weakSelf;
        if (strongSelf == nil || strongSelf->_hoverWindow == nil || !strongSelf->_hoverWindow.visible) {
            return;
        }
        const vlc_tick_t currentDuration = strongSelf.mediaDuration;
        if (currentDuration <= 0 || currentDuration != duration) {
            return;
        }
        const int64_t expectedBucket = [MacLCTimelinePreviews bucketForTime:strongSelf->_lastHoverTime
                                                                    duration:currentDuration];
        const int64_t returnedBucket = [MacLCTimelinePreviews bucketForTime:previewTime
                                                                    duration:currentDuration];
        if (expectedBucket != returnedBucket) {
            return;
        }
        [strongSelf layoutHoverWindowAtSliderX:strongSelf->_lastHoverXInSlider
                                          time:strongSelf->_lastHoverTime
                                         image:image];
    }];

    [self layoutHoverWindowAtSliderX:xInSlider time:time image:previewImage];
}

- (void)reportHoverAtPoint:(NSPoint)locationInSelf
{
    [_headMarker sliderPointerMovedToX:locationInSelf.x hoverVisible:[self hoverIsAvailable]];
    if (![self hoverIsAvailable]) {
        [self hideHoverWindow];
        return;
    }

    const NSRect trackRect = [(NSSliderCell *)self.cell barRectFlipped:NO];
    if (NSWidth(trackRect) <= 0) {
        [self hideHoverWindow];
        return;
    }

    CGFloat fraction = (locationInSelf.x - NSMinX(trackRect)) / NSWidth(trackRect);
    if (fraction < 0.0) {
        fraction = 0.0;
    } else if (fraction > 1.0) {
        fraction = 1.0;
    }

    const vlc_tick_t time = (vlc_tick_t)(fraction * self.mediaDuration);
    [self showHoverAtSliderX:locationInSelf.x time:time];
}

- (void)mouseEntered:(NSEvent *)event
{
    [(VLCPlaybackProgressSliderCell *)self.cell setHovered:YES];
    [self reportHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseMoved:(NSEvent *)event
{
    [self reportHoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseExited:(NSEvent *)event
{
    [(VLCPlaybackProgressSliderCell *)self.cell setHovered:NO];
    [self hideHoverWindow];
    [_headMarker sliderPointerExited];
}

- (void)mouseDown:(NSEvent *)event
{
    // NSSlider runs its own tracking loop here; mouseMoved is not delivered
    // during the drag, so the hover would otherwise show a stale time.
    [self hideHoverWindow];
    [_headMarker sliderPointerExited];
    [super mouseDown:event];
}

- (void)setMediaDuration:(vlc_tick_t)mediaDuration
{
    _mediaDuration = mediaDuration;
    if (![self hoverIsAvailable]) {
        [self hideHoverWindow];
    }
}

@end

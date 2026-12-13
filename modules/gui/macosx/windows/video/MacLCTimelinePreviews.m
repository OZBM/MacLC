/*****************************************************************************
 * MacLCTimelinePreviews.m: timeline scrub thumbnail previews
 *****************************************************************************
 * Copyright (C) 2026 Hazen Studio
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

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#import "MacLCTimelinePreviews.h"

#import <math.h>
#import <vlc_common.h>
#import <vlc_picture.h>
#import <vlc_preparser.h>

#import "extensions/NSImage+VLCAdditions.h"
#import "library/VLCInputItem.h"
#import "main/VLCMain.h"
#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayerController.h"

static const NSUInteger kTimelinePreviewCacheLimit = 240;
static const CGFloat kTimelinePreviewPixelWidth = 384.0;
static const NSUInteger kTimelinePreviewMaxFailures = 2;

typedef void (^MacLCTimelinePreviewCompletion)(NSImage *image, vlc_tick_t time);

@interface MacLCTimelinePreviewRequestContext : NSObject
@property (nonatomic, weak) MacLCTimelinePreviews *owner;
@property (nonatomic) uint64_t generation;
@property (nonatomic) int64_t bucket;
@property (nonatomic) vlc_tick_t time;
@end

@implementation MacLCTimelinePreviewRequestContext
@end

@interface MacLCTimelinePreviews ()
- (void)handleRequest:(vlc_preparser_req *)req
              context:(MacLCTimelinePreviewRequestContext *)context
               status:(int)status
                image:(nullable NSImage *)image;
@end

static void MacLCTimelineThumbnailOnEnded(vlc_preparser_req *req,
                                          int status,
                                          picture_t *thumbnail,
                                          void *data)
{
    MacLCTimelinePreviewRequestContext * const context =
        (__bridge_transfer MacLCTimelinePreviewRequestContext *)data;
    if (context == nil) {
        return;
    }

    NSImage *image = nil;
    if (status == VLC_SUCCESS && thumbnail != NULL && context.owner != nil) {
        intf_thread_t * const intf = getIntf();
        if (intf != NULL) {
            /* Zero height asks picture_Export to deduce height from SAR without cropping. */
            image = [NSImage imageFromVLCPicture:thumbnail
                                       vlcObject:VLC_OBJECT(intf)
                                            size:NSMakeSize(kTimelinePreviewPixelWidth, 0.0)];
        }
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        [context.owner handleRequest:req context:context status:status image:image];
    });
}

@implementation MacLCTimelinePreviews {
    NSCache<NSNumber *, NSImage *> *_cache;
    NSMutableSet<NSNumber *> *_cachedBuckets;
    vlc_preparser_t *_preparser;
    vlc_preparser_req *_activeReq;
    int64_t _activeBucket;
    MacLCTimelinePreviewCompletion _activeCompletion;

    BOOL _hasPendingRequest;
    int64_t _pendingBucket;
    vlc_tick_t _pendingDuration;
    MacLCTimelinePreviewCompletion _pendingCompletion;

    uint64_t _generation;
    NSUInteger _failedRequestCount;
    NSString *_currentMediaMRL;
    BOOL _tornDown;
}

+ (instancetype)sharedPreviews
{
    static MacLCTimelinePreviews *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[MacLCTimelinePreviews alloc] init];
    });
    return shared;
}

+ (vlc_tick_t)stepForDuration:(vlc_tick_t)duration
{
    const vlc_tick_t minimumStep = VLC_TICK_FROM_SEC(2);
    return duration > 0 ? MAX(minimumStep, duration / (vlc_tick_t)kTimelinePreviewCacheLimit) : minimumStep;
}

+ (int64_t)bucketForTime:(vlc_tick_t)time duration:(vlc_tick_t)duration
{
    const vlc_tick_t step = [self stepForDuration:duration];
    if (time <= 0) {
        return 0;
    }
    return llround((double)time / (double)step);
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _cache = [[NSCache alloc] init];
        _cache.countLimit = kTimelinePreviewCacheLimit;
        _cachedBuckets = [[NSMutableSet alloc] init];

        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        [center addObserver:self
                   selector:@selector(mediaChanged:)
                       name:VLCPlayerCurrentMediaItemChanged
                     object:nil];
        [center addObserver:self
                   selector:@selector(applicationWillTerminate:)
                       name:NSApplicationWillTerminateNotification
                     object:nil];
    }
    return self;
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self tearDownPreparser];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    [self tearDownPreparser];
}

- (void)tearDownPreparser
{
    _tornDown = YES;
    [self resetStateForMedia:nil];
    if (_preparser != NULL) {
        vlc_preparser_Cancel(_preparser, NULL);
        vlc_preparser_Delete(_preparser);
        _preparser = NULL;
    }
}

- (void)mediaChanged:(NSNotification *)notification
{
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self mediaChanged:notification];
        });
        return;
    }
    [self resetStateForMedia:nil];
}

- (void)cancelActiveRequest
{
    if (_activeReq != NULL) {
        if (_preparser != NULL) {
            vlc_preparser_Cancel(_preparser, _activeReq);
        }
        vlc_preparser_req_Release(_activeReq);
        _activeReq = NULL;
    }
    _activeCompletion = nil;
}

- (void)resetStateForMedia:(nullable NSString *)mediaMRL
{
    _generation++;
    [self cancelActiveRequest];
    _hasPendingRequest = NO;
    _pendingCompletion = nil;
    _failedRequestCount = 0;
    _currentMediaMRL = [mediaMRL copy];
    [_cache removeAllObjects];
    [_cachedBuckets removeAllObjects];
}

- (nullable VLCInputItem *)eligibleLocalMediaForDuration:(vlc_tick_t)duration
{
    if (_tornDown || duration <= 0) {
        return nil;
    }
    VLCPlayerController * const player = VLCMain.sharedInstance.playQueueController.playerController;
    if (player == nil || player.currentMediaIsAudioOnly) {
        return nil;
    }
    VLCInputItem * const media = player.currentMedia;
    if (media == nil || media.vlcInputItem == NULL) {
        return nil;
    }
    NSString * const mrl = media.MRL;
    if (mrl == nil || ![mrl hasPrefix:@"file://"]) {
        return nil;
    }
    return media;
}

- (BOOL)ensurePreparser
{
    if (_preparser != NULL) {
        return YES;
    }
    if (_tornDown) {
        return NO;
    }
    intf_thread_t * const intf = getIntf();
    if (intf == NULL) {
        return NO;
    }
    const struct vlc_preparser_cfg cfg = {
        .types = VLC_PREPARSER_TYPE_THUMBNAIL,
        .max_thumbnailer_threads = 1,
        .timeout = VLC_TICK_FROM_SEC(4),
        .external_process = false,
    };
    _preparser = vlc_preparser_New(VLC_OBJECT(intf), &cfg);
    return _preparser != NULL;
}

- (nullable NSImage *)nearestCachedImageToBucket:(int64_t)targetBucket
{
    NSImage *bestImage = nil;
    int64_t bestDistance = INT64_MAX;
    NSMutableArray<NSNumber *> *evicted = nil;

    for (NSNumber * const bucketKey in _cachedBuckets) {
        NSImage * const candidate = [_cache objectForKey:bucketKey];
        if (candidate == nil) {
            if (evicted == nil) {
                evicted = [[NSMutableArray alloc] init];
            }
            [evicted addObject:bucketKey];
            continue;
        }
        const int64_t dist = llabs(bucketKey.longLongValue - targetBucket);
        if (dist < bestDistance) {
            bestDistance = dist;
            bestImage = candidate;
        }
    }

    for (NSNumber * const staleKey in evicted) {
        [_cachedBuckets removeObject:staleKey];
    }

    return bestImage;
}

- (void)startRequestForBucket:(int64_t)bucket
                     duration:(vlc_tick_t)duration
                        media:(VLCInputItem *)media
                   completion:(MacLCTimelinePreviewCompletion)completion
{
    if (_failedRequestCount >= kTimelinePreviewMaxFailures || ![self ensurePreparser]) {
        return;
    }

    const vlc_tick_t step = [MacLCTimelinePreviews stepForDuration:duration];
    const vlc_tick_t bucketTime = (vlc_tick_t)bucket * step;
    const vlc_tick_t maxSeekTime = duration > VLC_TICK_FROM_MS(200)
        ? duration - VLC_TICK_FROM_MS(200)
        : 0;
    const vlc_tick_t seekTime = bucket <= 0 ? 0 : MIN(bucketTime, maxSeekTime);

    const struct vlc_thumbnailer_arg arg = {
        .seek = {
            .type = VLC_THUMBNAILER_SEEK_TIME,
            .time = seekTime,
            .speed = VLC_THUMBNAILER_SEEK_FAST,
        },
        .hw_dec = true,
    };
    static const struct vlc_thumbnailer_cbs cbs = {
        .on_ended = MacLCTimelineThumbnailOnEnded,
    };

    // Some demuxers remove stream information when the thumbnail input
    // closes. Keep their changes off the item the player is still using.
    input_item_t * const previewItem = input_item_Copy(media.vlcInputItem);
    if (previewItem == NULL) {
        _failedRequestCount++;
        return;
    }

    MacLCTimelinePreviewRequestContext * const context = [[MacLCTimelinePreviewRequestContext alloc] init];
    context.owner = self;
    context.generation = _generation;
    context.bucket = bucket;
    context.time = bucketTime;

    void * const opaqueContext = (__bridge_retained void *)context;
    vlc_preparser_req * const req = vlc_preparser_GenerateThumbnail(
        _preparser,
        previewItem,
        &arg,
        &cbs,
        opaqueContext);
    input_item_Release(previewItem);
    if (req == NULL) {
        (void)(__bridge_transfer MacLCTimelinePreviewRequestContext *)opaqueContext;
        _failedRequestCount++;
        return;
    }

    _activeReq = req;
    _activeBucket = bucket;
    _activeCompletion = [completion copy];
}

- (void)handleRequest:(vlc_preparser_req *)req
              context:(MacLCTimelinePreviewRequestContext *)context
               status:(int)status
                image:(nullable NSImage *)image
{
    if (_tornDown || context.generation != _generation) {
        return;
    }

    if (_activeReq == req) {
        vlc_preparser_req_Release(_activeReq);
        _activeReq = NULL;
    }
    MacLCTimelinePreviewCompletion const completion = _activeCompletion;
    _activeCompletion = nil;

    if (image != nil) {
        NSNumber * const key = @(context.bucket);
        [_cache setObject:image forKey:key];
        [_cachedBuckets addObject:key];
        if (completion != nil) {
            completion(image, context.time);
        }
    } else if (status != -EINTR) {
        _failedRequestCount++;
    }

    if (_hasPendingRequest) {
        _hasPendingRequest = NO;
        const int64_t nextBucket = _pendingBucket;
        const vlc_tick_t nextDuration = _pendingDuration;
        MacLCTimelinePreviewCompletion const nextCompletion = _pendingCompletion;
        _pendingCompletion = nil;

        NSNumber * const nextKey = @(nextBucket);
        NSImage * const cached = [_cache objectForKey:nextKey];
        if (cached != nil) {
            if (nextCompletion != nil) {
                const vlc_tick_t step = [MacLCTimelinePreviews stepForDuration:nextDuration];
                nextCompletion(cached, (vlc_tick_t)nextBucket * step);
            }
            return;
        }

        VLCInputItem * const media = [self eligibleLocalMediaForDuration:nextDuration];
        if (media != nil && _failedRequestCount < kTimelinePreviewMaxFailures) {
            [self startRequestForBucket:nextBucket
                               duration:nextDuration
                                  media:media
                             completion:nextCompletion];
        }
    }
}

- (nullable NSImage *)previewNearTime:(vlc_tick_t)time
                             duration:(vlc_tick_t)duration
                           completion:(void (^)(NSImage *image, vlc_tick_t time))completion
{
    VLCInputItem * const media = [self eligibleLocalMediaForDuration:duration];
    if (media == nil) {
        return nil;
    }

    if (_currentMediaMRL == nil || ![_currentMediaMRL isEqualToString:media.MRL]) {
        [self resetStateForMedia:media.MRL];
    }

    const int64_t bucket = [MacLCTimelinePreviews bucketForTime:time duration:duration];
    NSNumber * const key = @(bucket);
    NSImage * const exactImage = [_cache objectForKey:key];
    if (exactImage != nil) {
        _hasPendingRequest = NO;
        _pendingCompletion = nil;
        return exactImage;
    }

    NSImage * const nearestImage = [self nearestCachedImageToBucket:bucket];
    if (_failedRequestCount >= kTimelinePreviewMaxFailures) {
        return nearestImage;
    }

    if (_activeReq == NULL) {
        [self startRequestForBucket:bucket
                           duration:duration
                              media:media
                         completion:completion];
    } else if (_activeBucket == bucket) {
        _activeCompletion = [completion copy];
        _hasPendingRequest = NO;
        _pendingCompletion = nil;
    } else {
        _hasPendingRequest = YES;
        _pendingBucket = bucket;
        _pendingDuration = duration;
        _pendingCompletion = [completion copy];
    }

    return nearestImage;
}

@end

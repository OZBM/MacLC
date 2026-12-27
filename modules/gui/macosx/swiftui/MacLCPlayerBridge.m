/*****************************************************************************
 * MacLCPlayerBridge.m: the player and play queue, for Swift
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

#import "swiftui/MacLCPlayerBridge.h"

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <vlc_common.h>
#include <vlc_aout.h>
#include <vlc_configuration.h>
#include <vlc_es.h>
#include <vlc_player.h>
#include <vlc_playlist.h>

#import "coreinteraction/VLCVideoFilterHelper.h"
#import "library/VLCInputItem.h"
#import "main/VLCMain.h"
#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayQueueItem.h"
#import "playqueue/VLCPlayQueueModel.h"
#import "playqueue/VLCPlayerController.h"
#import "windows/VLCOpenInputMetadata.h"

@implementation MacLCBridgeMedia
- (instancetype)initWithIdentifier:(NSString *)identifier title:(NSString *)title artist:(NSString *)artist
                             album:(NSString *)album URL:(NSURL *)URL artworkURL:(NSURL *)artworkURL
                          duration:(int64_t)duration
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _title = [title copy] ?: @"";
        _artist = artist.length > 0 ? [artist copy] : nil;
        _album = album.length > 0 ? [album copy] : nil;
        _URL = [URL copy];
        _artworkURL = [artworkURL copy];
        _duration = duration;
    }
    return self;
}
@end

@implementation MacLCBridgeTrack
- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name
                              kind:(MacLCBridgeTrackKind)kind selected:(BOOL)selected
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _name = [name copy] ?: @"";
        _kind = kind;
        _selected = selected;
    }
    return self;
}
@end

@implementation MacLCPlayerBridge
{
    NSMutableArray<id> *_observers;
    BOOL _playerChangePending;
    BOOL _queueChangePending;
    BOOL _terminating;
}

- (VLCPlayQueueController *)queue { return VLCMain.sharedInstance.playQueueController; }
- (VLCPlayerController *)player { return self.queue.playerController; }

- (instancetype)init
{
    self = [super init];
    if (self) {
        _observers = [NSMutableArray array];
        NSArray<NSString *> * const playerNames = @[
            VLCPlayerCurrentMediaItemChanged, VLCPlayerMetadataChangedForCurrentMedia,
            VLCPlayerStateChanged, VLCPlayerErrorChanged, VLCPlayerBufferChanged, VLCPlayerRateChanged,
            VLCPlayerCapabilitiesChanged, VLCPlayerTimeAndPositionChanged, VLCPlayerLengthChanged,
            VLCPlayerTitleSelectionChanged, VLCPlayerTitleListChanged, VLCPlayerChapterSelectionChanged,
            VLCPlayerABLoopStateChanged, VLCPlayerAudioDelayChanged, VLCPlayerSubtitlesDelayChanged,
            VLCPlayerTrackListChanged, VLCPlayerTrackSelectionChanged, VLCPlayerVolumeChanged,
            VLCPlayerMuteChanged,
        ];
        NSArray<NSString *> * const queueNames = @[
            VLCPlaybackOrderChanged, VLCPlaybackRepeatChanged, VLCPlayQueueCurrentItemIndexChanged,
            VLCPlayQueueItemsAdded, VLCPlayQueueItemsRemoved, VLCPlayQueueItemsChanged,
        ];
        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        __weak typeof(self) weakSelf = self;
        for (NSString *name in playerNames)
            [_observers addObject:[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *note) { [weakSelf schedulePlayerChange]; }]];
        for (NSString *name in queueNames)
            [_observers addObject:[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *note) { [weakSelf scheduleQueueChange]; }]];
        [_observers addObject:[center addObserverForName:NSApplicationWillTerminateNotification object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification * __unused note) { [weakSelf handleTermination]; }]];
    }
    return self;
}

- (void)handleTermination
{
    _terminating = YES;
    for (id observer in _observers)
        [NSNotificationCenter.defaultCenter removeObserver:observer];
    [_observers removeAllObjects];
}

- (void)dealloc
{
    for (id observer in _observers)
        [NSNotificationCenter.defaultCenter removeObserver:observer];
}

/* The controllers post a burst of notifications for one change (a new media
 * sends a dozen); one callback per run loop turn is enough. */
- (void)schedulePlayerChange
{
    if (_terminating || _playerChangePending || getIntf() == NULL)
        return;
    _playerChangePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_playerChangePending = NO;
        if (self->_terminating || getIntf() == NULL)
            return;
        if (self.playerDidChange)
            self.playerDidChange();
    });
}

- (void)scheduleQueueChange
{
    if (_terminating || _queueChangePending || getIntf() == NULL)
        return;
    _queueChangePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_queueChangePending = NO;
        if (self->_terminating || getIntf() == NULL)
            return;
        if (self.queueDidChange)
            self.queueDidChange();
    });
}

#pragma mark - Player state

- (MacLCBridgePlayerState)state
{
    VLCPlayerController * const player = self.player;
    if (player.error != VLC_PLAYER_ERROR_NONE)
        return MacLCBridgePlayerStateFailed;
    switch (player.playerState) {
        case VLC_PLAYER_STATE_STARTED: return MacLCBridgePlayerStateOpening;
        case VLC_PLAYER_STATE_PLAYING: return MacLCBridgePlayerStatePlaying;
        case VLC_PLAYER_STATE_PAUSED: return MacLCBridgePlayerStatePaused;
        default: return MacLCBridgePlayerStateStopped;
    }
}

- (float)bufferFill { return self.player.bufferFill; }
- (int64_t)time { return self.player.time; }
- (int64_t)length { return self.player.length; }
- (double)position { return self.player.position; }
- (float)rate { return self.player.playbackRate; }
- (float)volume { return self.player.volume; }
- (BOOL)muted { return self.player.mute; }
- (BOOL)seekable { return self.player.seekable; }
- (BOOL)hasVideo { return self.player.currentMedia != nil && !self.player.currentMediaIsAudioOnly; }
- (BOOL)abLoopActive { return self.player.abLoopState == VLC_PLAYER_ABLOOP_B; }
- (int64_t)audioDelay { return self.player.audioDelay; }
- (int64_t)subtitleDelay { return self.player.subtitlesDelay; }

- (nullable MacLCBridgeMedia *)currentMedia
{
    VLCInputItem * const input = self.player.currentMedia;
    if (input == nil)
        return nil;
    NSString * const title = input.title.length > 0 ? input.title : input.name;
    return [[MacLCBridgeMedia alloc] initWithIdentifier:input.MRL title:title artist:input.artist
                                                  album:input.album URL:self.player.URLOfCurrentMediaItem
                                             artworkURL:input.artworkURL duration:input.duration];
}

- (NSArray<MacLCBridgeTrack *> *)tracks
{
    NSMutableArray<MacLCBridgeTrack *> * const tracks = [NSMutableArray array];
    void (^add)(NSArray<VLCTrackMetaData *> *, MacLCBridgeTrackKind) = ^(NSArray<VLCTrackMetaData *> *list, MacLCBridgeTrackKind kind) {
        for (VLCTrackMetaData *track in list) {
            const char * const strID = vlc_es_id_GetStrId(track.esID);
            if (strID == NULL)
                continue;
            [tracks addObject:[[MacLCBridgeTrack alloc] initWithIdentifier:@(strID) name:track.name
                                                                       kind:kind selected:track.selected]];
        }
    };
    add(self.player.videoTracks, MacLCBridgeTrackKindVideo);
    add(self.player.audioTracks, MacLCBridgeTrackKindAudio);
    add(self.player.subtitleTracks, MacLCBridgeTrackKindSubtitle);
    return tracks;
}

- (NSArray<NSString *> *)chapterNames
{
    NSMutableArray<NSString *> * const names = [NSMutableArray array];
    const size_t count = self.player.numberOfChaptersForCurrentTitle;
    for (size_t i = 0; i < count; i++) {
        const struct vlc_player_chapter * const chapter = [self.player chapterAtIndexForCurrentTitle:i];
        NSString * const name = chapter && chapter->name ? @(chapter->name) : nil;
        [names addObject:name.length > 0 ? name : [NSString stringWithFormat:@"Chapter %zu", i + 1]];
    }
    return names;
}

- (NSArray<NSNumber *> *)chapterTimes
{
    NSMutableArray<NSNumber *> * const times = [NSMutableArray array];
    const size_t count = self.player.numberOfChaptersForCurrentTitle;
    for (size_t i = 0; i < count; i++) {
        const struct vlc_player_chapter * const chapter = [self.player chapterAtIndexForCurrentTitle:i];
        [times addObject:@(chapter ? chapter->time : 0)];
    }
    return times;
}

- (NSInteger)chapterIndex
{
    if (self.player.numberOfChaptersForCurrentTitle == 0)
        return -1;
    return (NSInteger)self.player.selectedChapterIndex;
}

- (nullable NSString *)aspectRatio
{
    NSString * const ratio = [self.player mainVideoOutputString:"aspect-ratio"];
    return ratio.length > 0 ? ratio : nil;
}

#pragma mark - Player actions

- (void)togglePlayPause { [self.player togglePlayPause]; }
- (void)stop { [self.queue stopPlayback]; }
- (void)seekToPosition:(double)position { [self.player setPositionPrecise:(float)position]; }

- (void)jumpBySeconds:(double)seconds
{
    const vlc_tick_t target = self.player.time + VLC_TICK_FROM_MS((int64_t)(seconds * 1000.));
    [self.player setTimePrecise:MAX(target, 0)];
}

- (void)setRate:(float)rate { self.player.playbackRate = rate; }
- (void)setVolume:(float)volume { self.player.volume = volume; }
- (void)setMuted:(BOOL)muted { self.player.mute = muted; }

- (void)selectTrackWithIdentifier:(nullable NSString *)identifier kind:(MacLCBridgeTrackKind)kind
{
    VLCPlayerController * const player = self.player;
    NSArray<VLCTrackMetaData *> *list;
    enum es_format_category_e category;
    switch (kind) {
        case MacLCBridgeTrackKindVideo: list = player.videoTracks; category = VIDEO_ES; break;
        case MacLCBridgeTrackKindAudio: list = player.audioTracks; category = AUDIO_ES; break;
        default: list = player.subtitleTracks; category = SPU_ES; break;
    }
    if (identifier == nil) {
        [player unselectTracksFromCategory:category];
        return;
    }
    for (VLCTrackMetaData *track in list) {
        const char * const strID = vlc_es_id_GetStrId(track.esID);
        if (strID != NULL && [identifier isEqualToString:@(strID)]) {
            [player selectTrack:track exclusively:YES];
            return;
        }
    }
}

- (void)selectSubtitleTracksWithIdentifiers:(NSArray<NSString *> *)identifiers
{
    VLCPlayerController * const player = self.player;
    NSArray<VLCTrackMetaData *> * const subtitleTracks = player.subtitleTracks;
    NSMutableArray<VLCTrackMetaData *> * const selected = [NSMutableArray arrayWithCapacity:identifiers.count];
    for (NSString *identifier in identifiers) {
        for (VLCTrackMetaData *track in subtitleTracks) {
            if (track.esID == NULL)
                continue;
            const char * const strID = vlc_es_id_GetStrId(track.esID);
            if (strID != NULL && [identifier isEqualToString:@(strID)]) {
                [selected addObject:track];
                break;
            }
        }
    }
    [player selectSubtitleTracks:selected];
}

- (void)setSubtitleStyleTextScale:(NSInteger)scale
                 primaryAlignment:(NSInteger)primaryAlignment margin:(NSInteger)margin
               secondaryAlignment:(NSInteger)alignment secondaryMargin:(NSInteger)secondaryMargin
                            color:(NSInteger)color outline:(NSInteger)outline
                backgroundOpacity:(NSInteger)opacity
{
    VLCPlayerController * const player = self.player;
    player.subtitleTextScalingFactor = (unsigned int)MAX(scale, 0);

    const struct { const char *name; int64_t value; } voutOptions[] = {
        { "primary-sub-alignment", primaryAlignment },
        { "sub-margin", margin },
        { "secondary-sub-alignment", alignment },
        { "secondary-sub-margin", secondaryMargin },
    };
    for (size_t i = 0; i < ARRAY_SIZE(voutOptions); i++) {
        config_PutInt(voutOptions[i].name, voutOptions[i].value);
        [player setVideoOutputInteger:voutOptions[i].value forVariable:voutOptions[i].name];
    }

    const struct { const char *name; int64_t value; } rendererOptions[] = {
        { "freetype-color", color },
        { "freetype-outline-thickness", outline },
        { "freetype-background-opacity", opacity },
    };
    for (size_t i = 0; i < ARRAY_SIZE(rendererOptions); i++) {
        config_PutInt(rendererOptions[i].name, rendererOptions[i].value);
    }
}

- (void)selectChapter:(NSInteger)index
{
    if (index >= 0 && (size_t)index < self.player.numberOfChaptersForCurrentTitle)
        self.player.selectedChapterIndex = (size_t)index;
}

- (void)setAudioDelay:(int64_t)delay { self.player.audioDelay = delay; }
- (void)setSubtitleDelay:(int64_t)delay { self.player.subtitlesDelay = delay; }

- (void)setAspectRatio:(nullable NSString *)ratio
{
    [self.player setVideoOutputString:ratio ?: @"" forVariable:"aspect-ratio"];
}

- (void)setABLoop:(BOOL)on
{
    VLCPlayerController * const player = self.player;
    if (!on) {
        [player disableABLoop];
        return;
    }
    // The core takes A on the first call and B on the second, as the menu
    // item always did; abLoopActive stays NO until B is set.
    if (player.abLoopState != VLC_PLAYER_ABLOOP_B)
        [player setABLoop];
}

- (void)nextFrame { [self.player nextVideoFrame]; }
- (void)takeSnapshot { [self.player takeSnapshot]; }

- (void)addSubtitleFile:(NSURL *)URL select:(BOOL)select
{
    [self.player addAssociatedMediaToCurrentFromURL:URL ofCategory:SPU_ES shallSelectTrack:select
                                    shallDisplayOSD:select shallVerifyExtension:NO];
}

- (void)setVideoAdjustEnabled:(BOOL)enabled brightness:(float)brightness contrast:(float)contrast
                   saturation:(float)saturation hue:(float)hue gamma:(float)gamma
{
    [VLCVideoFilterHelper setVideoFilter:"adjust" on:enabled];
    if (!enabled)
        return;
    [VLCVideoFilterHelper setVideoFilterProperty:"brightness" forFilter:"adjust" withValue:(vlc_value_t){ .f_float = brightness }];
    [VLCVideoFilterHelper setVideoFilterProperty:"contrast" forFilter:"adjust" withValue:(vlc_value_t){ .f_float = contrast }];
    [VLCVideoFilterHelper setVideoFilterProperty:"saturation" forFilter:"adjust" withValue:(vlc_value_t){ .f_float = saturation }];
    [VLCVideoFilterHelper setVideoFilterProperty:"hue" forFilter:"adjust" withValue:(vlc_value_t){ .f_float = hue }];
    [VLCVideoFilterHelper setVideoFilterProperty:"gamma" forFilter:"adjust" withValue:(vlc_value_t){ .f_float = gamma }];
}

- (void)setEqualizerEnabled:(BOOL)enabled preamp:(float)preamp bands:(NSArray<NSNumber *> *)bands
{
    VLCPlayerController * const player = self.player;
    [player enableAudioFilterWithName:@"equalizer" state:enabled];
    if (!enabled)
        return;
    audio_output_t * const aout = player.mainAudioOutput;
    if (aout == NULL)
        return;
    NSMutableArray<NSString *> * const values = [NSMutableArray array];
    for (NSNumber *band in bands)
        [values addObject:[NSString stringWithFormat:@"%.1f", band.floatValue]];
    var_SetString(aout, "equalizer-bands", [values componentsJoinedByString:@" "].UTF8String);
    var_SetFloat(aout, "equalizer-preamp", preamp);
    aout_Release(aout);
}

#pragma mark - Play queue

- (NSArray<MacLCBridgeMedia *> *)queueItems
{
    NSMutableArray<MacLCBridgeMedia *> * const items = [NSMutableArray array];
    for (VLCPlayQueueItem *item in self.queue.playQueueModel.playQueueItems) {
        // The queue item's id stays the same while the item is in the queue.
        NSString * const identifier = [NSString stringWithFormat:@"%llu", (unsigned long long)item.uniqueID];
        [items addObject:[[MacLCBridgeMedia alloc] initWithIdentifier:identifier title:item.title
                                                              artist:item.artistName album:item.albumName
                                                                 URL:item.url artworkURL:item.artworkURL
                                                            duration:item.duration]];
    }
    return items;
}

- (NSInteger)currentIndex
{
    const ssize_t index = (ssize_t)self.queue.currentPlayQueueIndex;
    return index >= 0 && (NSUInteger)index < self.queue.playQueueModel.numberOfPlayQueueItems ? index : -1;
}

- (NSInteger)repeatMode
{
    switch (self.queue.playbackRepeat) {
        case VLC_PLAYLIST_PLAYBACK_REPEAT_CURRENT: return 1;
        case VLC_PLAYLIST_PLAYBACK_REPEAT_ALL: return 2;
        default: return 0;
    }
}

- (BOOL)shuffled { return self.queue.playbackOrder == VLC_PLAYLIST_PLAYBACK_ORDER_RANDOM; }

static NSArray<VLCOpenInputMetadata *> *Metadata(NSArray<NSURL *> *URLs, NSArray<NSString *> *titles)
{
    NSMutableArray<VLCOpenInputMetadata *> * const items = [NSMutableArray array];
    [URLs enumerateObjectsUsingBlock:^(NSURL *URL, NSUInteger i, BOOL *stop) {
        VLCOpenInputMetadata * const metadata = [[VLCOpenInputMetadata alloc] init];
        metadata.MRLString = URL.absoluteString;
        if (i < titles.count && titles[i].length > 0)
            metadata.itemName = titles[i];
        [items addObject:metadata];
    }];
    return items;
}

- (void)playURLs:(NSArray<NSURL *> *)URLs titles:(NSArray<NSString *> *)titles startAtIndex:(NSInteger)index
{
    if (URLs.count == 0)
        return;
    [self.queue clearPlayQueue];
    [self.queue addPlayQueueItems:Metadata(URLs, titles) atPosition:-1 startPlayback:NO];
    [self.queue playItemAtIndex:(size_t)MIN(MAX(index, 0), (NSInteger)URLs.count - 1)];
}

- (void)enqueueURLs:(NSArray<NSURL *> *)URLs titles:(NSArray<NSString *> *)titles next:(BOOL)next
{
    const NSInteger current = self.currentIndex;
    const size_t position = next && current >= 0 ? (size_t)current + 1 : (size_t)-1;
    [self.queue addPlayQueueItems:Metadata(URLs, titles) atPosition:position startPlayback:NO];
}

- (void)playItemAtIndex:(NSInteger)index
{
    if (index >= 0)
        [self.queue playItemAtIndex:(size_t)index];
}

- (void)removeItemsAtIndexes:(NSIndexSet *)indexes
{
    NSIndexSet * const valid = [indexes indexesPassingTest:^BOOL(NSUInteger idx, BOOL *stop) {
        return idx < self.queue.playQueueModel.numberOfPlayQueueItems;
    }];
    [self.queue removeItemsAtIndexes:valid];
}

- (void)moveItemsAtIndexes:(NSIndexSet *)indexes toIndex:(NSInteger)destination
{
    VLCPlayQueueModel * const model = self.queue.playQueueModel;
    const NSUInteger count = model.numberOfPlayQueueItems;
    NSIndexSet * const valid = [indexes indexesPassingTest:^BOOL(NSUInteger idx, BOOL *stop) { return idx < count; }];
    if (valid.count == 0)
        return;
    vlc_playlist_item_t ** const items = calloc(valid.count, sizeof(*items));
    if (items == NULL)
        return;
    __block size_t n = 0;
    [valid enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
        items[n++] = [model playQueueItemAtIndex:(NSInteger)idx].playlistItem;
    }];
    // SwiftUI's destination counts the moved rows; the core's target does not.
    const NSUInteger before = [valid countOfIndexesInRange:NSMakeRange(0, (NSUInteger)MAX(destination, 0))];
    const size_t target = (size_t)MAX(destination, 0) - before;
    vlc_playlist_t * const playlist = self.queue.p_playlist;
    vlc_playlist_Lock(playlist);
    vlc_playlist_RequestMove(playlist, items, n, MIN(target, vlc_playlist_Count(playlist) - n), (ssize_t)valid.firstIndex);
    vlc_playlist_Unlock(playlist);
    free(items);
}

- (void)clearQueue { [self.queue clearPlayQueue]; }
- (void)playNext { [self.queue playNextItem]; }
- (void)playPrevious { [self.queue playPreviousItem]; }

- (void)setRepeatMode:(NSInteger)mode
{
    self.queue.playbackRepeat = mode == 1 ? VLC_PLAYLIST_PLAYBACK_REPEAT_CURRENT
                              : mode == 2 ? VLC_PLAYLIST_PLAYBACK_REPEAT_ALL
                                          : VLC_PLAYLIST_PLAYBACK_REPEAT_NONE;
}

- (void)setShuffled:(BOOL)shuffled
{
    self.queue.playbackOrder = shuffled ? VLC_PLAYLIST_PLAYBACK_ORDER_RANDOM : VLC_PLAYLIST_PLAYBACK_ORDER_NORMAL;
}

- (void)sortByKey:(NSInteger)key ascending:(BOOL)ascending
{
    static const enum vlc_playlist_sort_key keys[] = {
        VLC_PLAYLIST_SORT_KEY_TITLE, VLC_PLAYLIST_SORT_KEY_ARTIST, VLC_PLAYLIST_SORT_KEY_ALBUM,
        VLC_PLAYLIST_SORT_KEY_DURATION, VLC_PLAYLIST_SORT_KEY_URL,
    };
    if (key < 0 || (size_t)key >= ARRAY_SIZE(keys))
        return;
    [self.queue sortByKey:keys[key] andOrder:ascending ? VLC_PLAYLIST_SORT_ORDER_ASCENDING : VLC_PLAYLIST_SORT_ORDER_DESCENDING];
}

@end

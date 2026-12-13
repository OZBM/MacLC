/*****************************************************************************
 * MacLCPlayerBridge.h: the player and play queue, for Swift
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

/* The plugin's VLCPlayerController and VLCPlayQueueController with
 * Foundation types only, because Swift imports this header without the core's
 * headers. MacLCPluginPlayerBackend reads it into the shared stores. */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MacLCBridgePlayerState) {
    MacLCBridgePlayerStateStopped,
    MacLCBridgePlayerStateOpening,
    MacLCBridgePlayerStatePlaying,
    MacLCBridgePlayerStatePaused,
    MacLCBridgePlayerStateFailed,
};

typedef NS_ENUM(NSInteger, MacLCBridgeTrackKind) {
    MacLCBridgeTrackKindVideo,
    MacLCBridgeTrackKindAudio,
    MacLCBridgeTrackKindSubtitle,
};

/// A media in the play queue, or the one playing.
@interface MacLCBridgeMedia : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *title;
@property (readonly, copy, nullable) NSString *artist;
@property (readonly, copy, nullable) NSString *album;
@property (readonly, copy, nullable) NSURL *URL;
@property (readonly, copy, nullable) NSURL *artworkURL;
/// Microseconds; 0 or less when unknown.
@property (readonly) int64_t duration;
@end

@interface MacLCBridgeTrack : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *name;
@property (readonly) MacLCBridgeTrackKind kind;
@property (readonly) BOOL selected;
@end

@interface MacLCPlayerBridge : NSObject

/// Called on the main thread after the player or the queue changed (bursts of
/// notifications are coalesced into one call per run loop turn).
@property (nonatomic, copy, nullable) void (^playerDidChange)(void);
@property (nonatomic, copy, nullable) void (^queueDidChange)(void);

// Player
@property (readonly) MacLCBridgePlayerState state;
@property (readonly) float bufferFill;
/// Microseconds.
@property (readonly) int64_t time;
@property (readonly) int64_t length;
@property (readonly) double position;
@property (readonly) float rate;
/// 0...2
@property (readonly) float volume;
@property (readonly) BOOL muted;
@property (readonly) BOOL seekable;
@property (readonly) BOOL hasVideo;
@property (readonly) BOOL abLoopActive;
@property (readonly, nullable) MacLCBridgeMedia *currentMedia;
@property (readonly) NSArray<MacLCBridgeTrack *> *tracks;
@property (readonly) NSArray<NSString *> *chapterNames;
/// Microseconds, one per chapter name.
@property (readonly) NSArray<NSNumber *> *chapterTimes;
/// -1 when the media has no chapters.
@property (readonly) NSInteger chapterIndex;
/// Microseconds.
@property (readonly) int64_t audioDelay;
@property (readonly) int64_t subtitleDelay;
@property (readonly, copy, nullable) NSString *aspectRatio;

- (void)togglePlayPause;
- (void)stop;
- (void)seekToPosition:(double)position;
- (void)jumpBySeconds:(double)seconds;
- (void)setRate:(float)rate;
- (void)setVolume:(float)volume;
- (void)setMuted:(BOOL)muted;
/// nil identifier: no track of that kind.
- (void)selectTrackWithIdentifier:(nullable NSString *)identifier kind:(MacLCBridgeTrackKind)kind;
/// First identifier is primary, second is secondary; empty unselects subtitles.
- (void)selectSubtitleTracksWithIdentifiers:(NSArray<NSString *> *)identifiers;
- (void)setSubtitleStyleTextScale:(NSInteger)scale
                 primaryAlignment:(NSInteger)primaryAlignment margin:(NSInteger)margin
               secondaryAlignment:(NSInteger)alignment secondaryMargin:(NSInteger)secondaryMargin
                            color:(NSInteger)color outline:(NSInteger)outline
                backgroundOpacity:(NSInteger)opacity;
- (void)selectChapter:(NSInteger)index;
- (void)setAudioDelay:(int64_t)delay;
- (void)setSubtitleDelay:(int64_t)delay;
- (void)setAspectRatio:(nullable NSString *)ratio;
- (void)setABLoop:(BOOL)on;
- (void)nextFrame;
- (void)takeSnapshot;
- (void)addSubtitleFile:(NSURL *)URL select:(BOOL)select;
/// enabled NO switches the adjust filter off.
- (void)setVideoAdjustEnabled:(BOOL)enabled brightness:(float)brightness contrast:(float)contrast
                   saturation:(float)saturation hue:(float)hue gamma:(float)gamma;
/// bands: ten values in dB; enabled NO switches the equalizer off.
- (void)setEqualizerEnabled:(BOOL)enabled preamp:(float)preamp bands:(NSArray<NSNumber *> *)bands;

// Play queue
@property (readonly) NSArray<MacLCBridgeMedia *> *queueItems;
/// -1 when nothing is current.
@property (readonly) NSInteger currentIndex;
/// 0 off, 1 the current item, 2 all.
@property (readonly) NSInteger repeatMode;
@property (readonly) BOOL shuffled;

/// Replaces the queue and plays URLs[index].
- (void)playURLs:(NSArray<NSURL *> *)URLs titles:(NSArray<NSString *> *)titles startAtIndex:(NSInteger)index;
- (void)enqueueURLs:(NSArray<NSURL *> *)URLs titles:(NSArray<NSString *> *)titles next:(BOOL)next;
- (void)playItemAtIndex:(NSInteger)index;
- (void)removeItemsAtIndexes:(NSIndexSet *)indexes;
/// SwiftUI's move(fromOffsets:toOffset:) semantics.
- (void)moveItemsAtIndexes:(NSIndexSet *)indexes toIndex:(NSInteger)destination;
- (void)clearQueue;
- (void)playNext;
- (void)playPrevious;
- (void)setRepeatMode:(NSInteger)mode;
- (void)setShuffled:(BOOL)shuffled;
/// key: 0 title, 1 artist, 2 album, 3 duration, 4 URL.
- (void)sortByKey:(NSInteger)key ascending:(BOOL)ascending;

@end

NS_ASSUME_NONNULL_END

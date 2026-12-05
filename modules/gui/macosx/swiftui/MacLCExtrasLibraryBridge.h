/*****************************************************************************
 * MacLCExtrasLibraryBridge.h: library, titles, resume, info and bookmarks, for Swift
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

/* Foundation types only (Swift imports this header without the core's
 * headers). Backs the library half of MacLCPluginExtrasBackend: music
 * metadata, video library movies/seasons/details, playlist item editing,
 * disc titles, resume prompt, media info and bookmarks. */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MacLCBridgeExtrasMedia : NSObject
@property (readonly) int64_t libraryID;
@property (readonly, copy) NSString *title;
@property (readonly, copy, nullable) NSString *subtitle;
@property (readonly, copy, nullable) NSURL *URL;
@property (readonly, copy, nullable) NSURL *artworkURL;
@property (readonly) BOOL isVideo;
/// Microseconds; 0 when unknown.
@property (readonly) int64_t duration;
/// 0...1, negative when never played.
@property (readonly) double progress;
@property (readonly) NSInteger playCount;
@property (readonly) NSInteger year;
@property (readonly) NSInteger trackNumber;
@property (readonly) BOOL favorite;
@end

@interface MacLCBridgeExtrasGroup : NSObject
@property (readonly, copy) NSString *kindRaw;
@property (readonly, copy) NSString *groupID;
@property (readonly, copy) NSString *title;
@property (readonly, copy, nullable) NSString *subtitle;
@property (readonly, copy, nullable) NSURL *artworkURL;
@property (readonly) NSInteger itemCount;
/// Microseconds; 0 when unknown.
@property (readonly) int64_t duration;
@property (readonly) NSInteger year;
@end

@interface MacLCBridgeAudioTrackMetadata : NSObject
@property (readonly, copy, nullable) NSString *artist;
@property (readonly, copy, nullable) NSString *album;
@property (readonly, copy, nullable) NSString *genre;
@end

@interface MacLCBridgeVideoDetails : NSObject
@property (readonly, copy, nullable) NSString *summary;
@property (readonly, copy, nullable) NSString *director;
@property (readonly, copy, nullable) NSString *actors;
@property (readonly, copy, nullable) NSString *copyright;
@property (readonly, copy) NSArray<NSString *> *labels;
/// 0...5 stars; 0 means unrated.
@property (readonly) NSInteger rating;
@property (readonly, nullable) NSDate *lastPlayedDate;
@property (readonly, copy) NSArray<NSString *> *formatBadges;
/// 0 when unknown.
@property (readonly) NSInteger seasonNumber;
@property (readonly) NSInteger episodeNumber;
@end

@interface MacLCBridgeMediaTitle : NSObject
@property (readonly) NSInteger index;
@property (readonly, copy) NSString *name;
/// Microseconds; 0 when unknown.
@property (readonly) int64_t duration;
@end

@interface MacLCBridgeResumeOffer : NSObject
@property (readonly, copy) NSString *offerID;
@property (readonly, copy) NSString *title;
@property (readonly) int64_t positionSeconds;
@end

@interface MacLCBridgeMediaMetadata : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, copy) NSString *genre;
@property (nonatomic, copy) NSString *trackNumber;
@property (nonatomic, copy) NSString *trackTotal;
@property (nonatomic, copy) NSString *date;
@property (nonatomic, copy) NSString *language;
@property (nonatomic, copy) NSString *publisher;
@property (nonatomic, copy) NSString *copyright;
@property (nonatomic, copy) NSString *showName;
@property (nonatomic, copy) NSString *season;
@property (nonatomic, copy) NSString *episode;
@property (nonatomic, copy) NSString *director;
@property (nonatomic, copy) NSString *actors;
@property (nonatomic, copy) NSString *mediaDescription;
@property (nonatomic, copy) NSString *encodedBy;
@property (nonatomic, copy) NSString *nowPlaying;
@property (nonatomic, copy) NSString *location;
@property (nonatomic, copy, nullable) NSURL *artworkURL;
@end

@interface MacLCBridgeCodecDetail : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *name;
@property (readonly, copy) NSString *value;
@end

@interface MacLCBridgeCodecStream : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *name;
@property (readonly, copy) NSArray<MacLCBridgeCodecDetail *> *details;
@end

@interface MacLCBridgeMediaStatistics : NSObject
@property (readonly) int64_t inputReadBytes;
@property (readonly) NSInteger inputReadPackets;
@property (readonly) double inputBitrateKbps;
@property (readonly) int64_t demuxReadBytes;
@property (readonly) NSInteger demuxReadPackets;
@property (readonly) double demuxBitrateKbps;
@property (readonly) NSInteger demuxCorrupted;
@property (readonly) NSInteger demuxDiscontinuities;
@property (readonly) NSInteger decodedVideoBlocks;
@property (readonly) NSInteger displayedFrames;
@property (readonly) NSInteger lateFrames;
@property (readonly) NSInteger lostFrames;
@property (readonly) NSInteger decodedAudioBlocks;
@property (readonly) NSInteger playedAudioBuffers;
@property (readonly) NSInteger lostAudioBuffers;
@end

@interface MacLCBridgeBookmark : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *name;
@property (readonly, copy) NSString *notes;
@property (readonly) int64_t timeMs;
@end

@interface MacLCExtrasLibraryBridge : NSObject

@property (readonly) BOOL libraryAvailable;
@property (readonly, copy, nullable) NSString *libraryUnavailableReason;

@property (nonatomic, copy, nullable) void (^libraryDidChange)(void);
@property (nonatomic, copy, nullable) void (^titlesDidChange)(void);
@property (nonatomic, copy, nullable) void (^resumeOfferDidChange)(MacLCBridgeResumeOffer * _Nullable offer);
@property (nonatomic, copy, nullable) void (^mediaInfoDidChange)(void);
@property (nonatomic, copy, nullable) void (^statisticsDidUpdate)(MacLCBridgeMediaStatistics *statistics);
@property (nonatomic, copy, nullable) void (^bookmarksDidChange)(void);

// Music library
- (MacLCBridgeAudioTrackMetadata *)audioMetadataForMediaID:(int64_t)libraryID fallbackArtist:(nullable NSString *)fallbackArtist;
- (nullable NSString *)genreForAlbumWithID:(int64_t)albumID;
- (nullable MacLCBridgeExtrasGroup *)artistForAlbumWithID:(int64_t)albumID;
- (NSArray<MacLCBridgeExtrasGroup *> *)albumsForArtistWithID:(int64_t)artistID;
- (NSArray<MacLCBridgeExtrasGroup *> *)albumsForGenreWithID:(int64_t)genreID;
- (NSArray<MacLCBridgeExtrasGroup *> *)albumsForGenreNamed:(NSString *)genreName;

// Video library
@property (readonly) NSArray<MacLCBridgeExtrasMedia *> *movies;
- (NSArray<MacLCBridgeExtrasGroup *> *)seasonsOfShowWithID:(int64_t)showID
                                              showIDString:(NSString *)showIDString
                                            showArtworkURL:(nullable NSURL *)showArtworkURL;
- (int64_t)mediaIDForURL:(NSURL *)URL;
- (nullable MacLCBridgeVideoDetails *)videoDetailsForMediaID:(int64_t)mediaID;
- (void)setRating:(NSInteger)rating forMediaID:(int64_t)mediaID;

// Playlist editing
- (NSArray<MacLCBridgeExtrasMedia *> *)itemsInPlaylistWithID:(int64_t)playlistID;
- (void)moveItemsInPlaylist:(int64_t)playlistID fromIndexes:(NSIndexSet *)indexes toIndex:(NSInteger)destination;
- (void)removeItemsInPlaylist:(int64_t)playlistID atIndexes:(NSIndexSet *)indexes;

// Disc / media titles
@property (readonly) NSArray<MacLCBridgeMediaTitle *> *titles;
/// -1 when no title is selected.
@property (readonly) NSInteger selectedTitleIndex;
- (void)selectTitleAtIndex:(NSInteger)index;

// Resume prompt
@property (readonly) BOOL alwaysResume;
@property (readonly, nullable) MacLCBridgeResumeOffer *pendingResumeOffer;
- (void)resumeOfferWithID:(NSString *)offerID;
- (void)restartOfferWithID:(NSString *)offerID;
- (void)setAlwaysResume:(BOOL)always;

// Media info & statistics
@property (readonly) BOOL statisticsAvailable;
@property (readonly, nullable) MacLCBridgeExtrasMedia *currentMediaInfoItem;
@property (readonly) MacLCBridgeMediaMetadata *currentMediaMetadata;
@property (readonly) NSArray<MacLCBridgeCodecStream *> *currentCodecStreams;
@property (readonly) MacLCBridgeMediaStatistics *currentStatistics;
- (void)loadMediaInfoForLibraryID:(int64_t)libraryID URL:(nullable NSURL *)URL;
- (void)setPendingArtworkURL:(nullable NSURL *)URL;
- (BOOL)saveMetadata:(MacLCBridgeMediaMetadata *)metadata error:(NSError * _Nullable * _Nullable)error;
- (void)setStatisticsUpdatesEnabled:(BOOL)enabled;

// Bookmarks
@property (readonly, copy, nullable) NSString *currentBookmarksMediaTitle;
@property (readonly) NSArray<MacLCBridgeBookmark *> *currentBookmarks;
- (void)addBookmarkAtTimeMs:(int64_t)timeMs name:(NSString *)name notes:(NSString *)notes;
- (void)updateBookmarkWithOriginalTimeMs:(int64_t)originalTimeMs
                               newTimeMs:(int64_t)newTimeMs
                                    name:(NSString *)name
                                   notes:(NSString *)notes;
- (void)removeBookmarksAtTimesMs:(NSArray<NSNumber *> *)timesMs;
- (void)clearBookmarks;
- (void)jumpToTimeMs:(int64_t)timeMs;

@end

NS_ASSUME_NONNULL_END

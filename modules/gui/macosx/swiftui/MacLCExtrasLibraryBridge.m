/*****************************************************************************
 * MacLCExtrasLibraryBridge.m: library, titles, resume, info and bookmarks, for Swift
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

#import "swiftui/MacLCExtrasLibraryBridge.h"

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <vlc_common.h>
#include <vlc_configuration.h>
#include <vlc_input_item.h>
#include <vlc_media_library.h>
#include <vlc_tick.h>

#import "extensions/NSString+Helpers.h"
#import "library/VLCInputItem.h"
#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryModel.h"
#import "main/VLCMain.h"
#import "playqueue/MacLCResumePosition.h"
#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayerController.h"
#import "playqueue/VLCPlayerTitle.h"

static NSURL * _Nullable URLFromMRL(NSString * _Nullable MRL)
{
    return MRL.length > 0 ? [NSURL URLWithString:MRL] : nil;
}

static NSString * _Nullable NonEmptyString(NSString * _Nullable value)
{
    return value.length > 0 ? [value copy] : nil;
}

static NSString * _Nullable ResolutionBadgeForTrack(const vlc_ml_media_track_t *track)
{
    if (track == NULL || track->i_type != VLC_ML_TRACK_TYPE_VIDEO)
        return nil;
    const uint32_t width = track->v.i_width;
    const uint32_t height = track->v.i_height;
    if (width == 0 && height == 0)
        return nil;
    const double realHeight = (double)MIN(width, height);
    const double realWidth = (double)MAX(width, height);
    if (realHeight >= 4320.0 || realWidth >= 4320.0 * (16.0 / 9.0))
        return @"8K";
    if (realHeight >= 2160.0 || realWidth >= 2160.0 * (16.0 / 9.0))
        return @"4K";
    if (realHeight >= 1080.0 || realWidth >= 1080.0 * (16.0 / 9.0))
        return @"HD";
    if (realHeight >= 540.0 || realWidth >= 540.0 * (16.0 / 9.0))
        return @"SD";
    return nil;
}

static NSString * _Nullable MetadataString(input_item_t *p_input, char *(*getter)(input_item_t *))
{
    if (p_input == NULL)
        return nil;
    char *psz_value = getter(p_input);
    if (psz_value == NULL)
        return nil;
    NSString * const result = toNSStr(psz_value);
    free(psz_value);
    return result.length > 0 ? result : nil;
}

#pragma mark - Value Objects

@implementation MacLCBridgeExtrasMedia

- (instancetype)initWithCMedia:(const vlc_ml_media_t *)media artist:(nullable NSString *)artist
{
    self = [super init];
    if (self) {
        _libraryID = media->i_id;
        _title = [toNSStr(media->psz_title) copy] ?: @"";
        _subtitle = NonEmptyString(artist);
        NSString * const mrl = (media->p_files != NULL && media->p_files->i_nb_items > 0)
            ? toNSStr(media->p_files->p_items[0].psz_mrl)
            : nil;
        _URL = URLFromMRL(mrl);
        NSString * const artMRL = toNSStr(media->thumbnails[VLC_ML_THUMBNAIL_SMALL].psz_mrl);
        _artworkURL = URLFromMRL(artMRL);
        _isVideo = media->i_type == VLC_ML_MEDIA_TYPE_VIDEO;
        _duration = media->i_duration > 0 ? media->i_duration * 1000 : 0;
        _progress = media->f_progress;
        _playCount = (NSInteger)media->i_playcount;
        _year = (NSInteger)media->i_year;
        _trackNumber = media->i_subtype == VLC_ML_MEDIA_SUBTYPE_ALBUMTRACK
            ? (NSInteger)media->album_track.i_track_nb
            : 0;
        _favorite = media->b_is_favorite;
    }
    return self;
}

- (instancetype)initWithInputItem:(VLCInputItem *)inputItem URL:(nullable NSURL *)URL
{
    self = [super init];
    if (self) {
        _libraryID = 0;
        NSString * const title = inputItem.title.length > 0 ? inputItem.title : inputItem.name;
        _title = [title copy] ?: @"";
        _subtitle = NonEmptyString(inputItem.artist) ?: NonEmptyString(inputItem.album);
        _URL = [URL copy] ?: URLFromMRL(inputItem.MRL);
        _artworkURL = [inputItem.artworkURL copy];
        _isVideo = YES;
        _duration = inputItem.duration > 0 ? US_FROM_VLC_TICK(inputItem.duration) : 0;
        _progress = -1.0;
        _playCount = 0;
        _year = 0;
        _trackNumber = 0;
        _favorite = NO;
    }
    return self;
}

@end

@implementation MacLCBridgeExtrasGroup

- (instancetype)initWithKindRaw:(NSString *)kindRaw
                        groupID:(NSString *)groupID
                          title:(NSString *)title
                       subtitle:(nullable NSString *)subtitle
                     artworkURL:(nullable NSURL *)artworkURL
                      itemCount:(NSInteger)itemCount
                       duration:(int64_t)duration
                           year:(NSInteger)year
{
    self = [super init];
    if (self) {
        _kindRaw = [kindRaw copy];
        _groupID = [groupID copy];
        _title = [title copy] ?: @"";
        _subtitle = NonEmptyString(subtitle);
        _artworkURL = [artworkURL copy];
        _itemCount = itemCount;
        _duration = duration;
        _year = year;
    }
    return self;
}

+ (instancetype)groupFromAlbum:(const vlc_ml_album_t *)album
{
    NSString * const rawTitle = toNSStr(album->psz_title);
    NSString * const title = rawTitle.length > 0 ? rawTitle : _NS("Unknown Album");
    NSString * const groupID = [NSString stringWithFormat:@"album:%lld", album->i_id];
    NSString * const artMRL = toNSStr(album->thumbnails[VLC_ML_THUMBNAIL_SMALL].psz_mrl);
    return [[MacLCBridgeExtrasGroup alloc] initWithKindRaw:@"album"
                                                   groupID:groupID
                                                     title:title
                                                  subtitle:toNSStr(album->psz_artist)
                                                artworkURL:URLFromMRL(artMRL)
                                                 itemCount:(NSInteger)album->i_nb_tracks
                                                  duration:album->i_duration > 0 ? album->i_duration * 1000 : 0
                                                      year:(NSInteger)album->i_year];
}

+ (instancetype)groupFromArtist:(const vlc_ml_artist_t *)artist
{
    NSString * const rawName = toNSStr(artist->psz_name);
    NSString * const title = rawName.length > 0 ? rawName : _NS("Unknown Artist");
    NSString * const groupID = [NSString stringWithFormat:@"artist:%lld", artist->i_id];
    NSString * const artMRL = toNSStr(artist->thumbnails[VLC_ML_THUMBNAIL_SMALL].psz_mrl);
    return [[MacLCBridgeExtrasGroup alloc] initWithKindRaw:@"artist"
                                                   groupID:groupID
                                                     title:title
                                                  subtitle:nil
                                                artworkURL:URLFromMRL(artMRL)
                                                 itemCount:(NSInteger)artist->i_nb_tracks
                                                  duration:0
                                                      year:0];
}

@end

@implementation MacLCBridgeAudioTrackMetadata
- (instancetype)initWithArtist:(nullable NSString *)artist
                         album:(nullable NSString *)album
                         genre:(nullable NSString *)genre
{
    self = [super init];
    if (self) {
        _artist = NonEmptyString(artist);
        _album = NonEmptyString(album);
        _genre = NonEmptyString(genre);
    }
    return self;
}
@end

@implementation MacLCBridgeVideoDetails
- (instancetype)initWithSummary:(nullable NSString *)summary
                       director:(nullable NSString *)director
                         actors:(nullable NSString *)actors
                      copyright:(nullable NSString *)copyright
                         labels:(NSArray<NSString *> *)labels
                         rating:(NSInteger)rating
                 lastPlayedDate:(nullable NSDate *)lastPlayedDate
                   formatBadges:(NSArray<NSString *> *)formatBadges
                   seasonNumber:(NSInteger)seasonNumber
                  episodeNumber:(NSInteger)episodeNumber
{
    self = [super init];
    if (self) {
        _summary = NonEmptyString(summary);
        _director = NonEmptyString(director);
        _actors = NonEmptyString(actors);
        _copyright = NonEmptyString(copyright);
        _labels = [labels copy];
        _rating = rating;
        _lastPlayedDate = lastPlayedDate;
        _formatBadges = [formatBadges copy];
        _seasonNumber = seasonNumber;
        _episodeNumber = episodeNumber;
    }
    return self;
}
@end

@implementation MacLCBridgeMediaTitle
- (instancetype)initWithIndex:(NSInteger)index name:(NSString *)name duration:(int64_t)duration
{
    self = [super init];
    if (self) {
        _index = index;
        _name = [name copy] ?: @"";
        _duration = duration;
    }
    return self;
}
@end

@implementation MacLCBridgeResumeOffer
- (instancetype)initWithOfferID:(NSString *)offerID title:(NSString *)title positionSeconds:(int64_t)positionSeconds
{
    self = [super init];
    if (self) {
        _offerID = [offerID copy];
        _title = [title copy] ?: @"";
        _positionSeconds = positionSeconds;
    }
    return self;
}
@end

@implementation MacLCBridgeMediaMetadata
- (instancetype)init
{
    self = [super init];
    if (self) {
        _title = @"";
        _artist = @"";
        _album = @"";
        _genre = @"";
        _trackNumber = @"";
        _trackTotal = @"";
        _date = @"";
        _language = @"";
        _publisher = @"";
        _copyright = @"";
        _showName = @"";
        _season = @"";
        _episode = @"";
        _director = @"";
        _actors = @"";
        _mediaDescription = @"";
        _encodedBy = @"";
        _nowPlaying = @"";
        _location = @"";
    }
    return self;
}
@end

@implementation MacLCBridgeCodecDetail
- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name value:(NSString *)value
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _name = [name copy] ?: @"";
        _value = [value copy] ?: @"";
    }
    return self;
}
@end

@implementation MacLCBridgeCodecStream
- (instancetype)initWithIdentifier:(NSString *)identifier
                              name:(NSString *)name
                           details:(NSArray<MacLCBridgeCodecDetail *> *)details
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _name = [name copy] ?: @"";
        _details = [details copy];
    }
    return self;
}
@end

@implementation MacLCBridgeMediaStatistics
- (instancetype)initWithInputStats:(nullable VLCInputStats *)stats
{
    self = [super init];
    if (self && stats != nil) {
        _inputReadBytes = stats.inputReadBytes;
        _inputReadPackets = (NSInteger)stats.inputReadPackets;
        _inputBitrateKbps = (double)stats.inputBitrate * 8000.0;
        _demuxReadBytes = stats.demuxReadBytes;
        _demuxReadPackets = (NSInteger)stats.demuxReadPackets;
        _demuxBitrateKbps = (double)stats.demuxBitrate * 8000.0;
        _demuxCorrupted = (NSInteger)stats.demuxCorrupted;
        _demuxDiscontinuities = (NSInteger)stats.demuxDiscontinuity;
        _decodedVideoBlocks = (NSInteger)stats.decodedVideo;
        _displayedFrames = (NSInteger)stats.displayedPictures;
        _lateFrames = (NSInteger)stats.latePictures;
        _lostFrames = (NSInteger)stats.lostPictures;
        _decodedAudioBlocks = (NSInteger)stats.decodedAudio;
        _playedAudioBuffers = (NSInteger)stats.playedAudioBuffers;
        _lostAudioBuffers = (NSInteger)stats.lostAudioBuffers;
    }
    return self;
}
@end

@implementation MacLCBridgeBookmark
- (instancetype)initWithIdentifier:(NSString *)identifier
                              name:(NSString *)name
                             notes:(NSString *)notes
                            timeMs:(int64_t)timeMs
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _name = [name copy] ?: @"";
        _notes = [notes copy] ?: @"";
        _timeMs = timeMs;
    }
    return self;
}
@end

#pragma mark - Bridge

@interface MacLCExtrasLibraryBridge ()
{
    NSMutableArray<id> *_observers;
    vlc_medialibrary_t *_mediaLibrary;
    vlc_ml_event_callback_t *_mlEventCallback;
    dispatch_queue_t _playlistEditQueue;
    BOOL _terminating;
    BOOL _libraryChangePending;

    // Resume prompt state
    NSString *_pendingOfferID;
    BOOL _pendingResumeIsLibrary;
    float _pendingResumePosition;
    int64_t _pendingResumeLegacySeconds;

    // Media info state
    VLCInputItem *_mediaInfoInputItem;
    int64_t _mediaInfoLibraryID;
    NSURL *_pendingArtworkURL;
    BOOL _mediaInfoFollowsCurrentPlayer;
    BOOL _statisticsActive;
}
- (void)handleBookmarkLibraryEvent;
@end

static void MacLCExtrasLibraryMLEventCallback(void *p_data, const vlc_ml_event_t *p_event)
{
    if (p_event == NULL)
        return;
    switch (p_event->i_type) {
        case VLC_ML_EVENT_BOOKMARKS_ADDED:
        case VLC_ML_EVENT_BOOKMARKS_DELETED:
        case VLC_ML_EVENT_BOOKMARKS_UPDATED: {
            MacLCExtrasLibraryBridge * const bridge = (__bridge MacLCExtrasLibraryBridge *)p_data;
            dispatch_async(dispatch_get_main_queue(), ^{
                [bridge handleBookmarkLibraryEvent];
            });
            break;
        }
        default:
            break;
    }
}

@implementation MacLCExtrasLibraryBridge

- (nullable VLCLibraryModel *)model
{
    return VLCMain.sharedInstance.libraryController.libraryModel;
}

- (nullable VLCPlayerController *)player
{
    return VLCMain.sharedInstance.playQueueController.playerController;
}

- (nullable vlc_medialibrary_t *)activeMediaLibrary
{
    if (_terminating)
        return NULL;
    return getMediaLibrary();
}

- (BOOL)libraryAvailable
{
    return !_terminating && self.model != nil && getMediaLibrary() != NULL;
}

- (nullable NSString *)libraryUnavailableReason
{
    if (self.libraryAvailable)
        return nil;
    if (VLCMain.sharedInstance.libraryController.shouldUseMediaLibrary)
        return @"The media library could not be loaded. Library features will not be available.";
    return nil;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _observers = [NSMutableArray array];
        dispatch_queue_attr_t const attrs =
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0);
        _playlistEditQueue = dispatch_queue_create("org.maclc.extras-playlist-edit", attrs);

        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        __weak typeof(self) weakSelf = self;

        NSArray<NSString *> * const libraryNotifications = @[
            VLCLibraryModelArtistListReset, VLCLibraryModelAlbumListReset, VLCLibraryModelGenreListReset,
            VLCLibraryModelPlaylistAdded, VLCLibraryModelAllCachesDropped,
            VLCLibraryModelAudioMediaListReset, VLCLibraryModelVideoMediaListReset,
            VLCLibraryModelListOfShowsReset, VLCLibraryModelListOfMoviesReset,
            VLCLibraryModelAudioMediaItemDeleted, VLCLibraryModelVideoMediaItemDeleted,
            VLCLibraryModelAlbumDeleted, VLCLibraryModelArtistDeleted, VLCLibraryModelGenreDeleted,
            VLCLibraryModelPlaylistDeleted, VLCLibraryModelShowDeleted,
            VLCLibraryModelAudioMediaItemUpdated, VLCLibraryModelVideoMediaItemUpdated,
            VLCLibraryModelAlbumUpdated, VLCLibraryModelArtistUpdated, VLCLibraryModelGenreUpdated,
            VLCLibraryModelPlaylistUpdated, VLCLibraryModelShowUpdated,
            VLCLibraryModelMediaItemThumbnailGenerated,
        ];
        for (NSString *name in libraryNotifications) {
            [_observers addObject:[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *note) {
                [weakSelf scheduleLibraryChange];
            }]];
        }

        NSArray<NSString *> * const titleNotifications = @[
            VLCPlayerTitleListChanged, VLCPlayerTitleSelectionChanged, VLCPlayerCurrentMediaItemChanged,
        ];
        for (NSString *name in titleNotifications) {
            [_observers addObject:[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *note) {
                __strong typeof(self) strongSelf = weakSelf;
                if (strongSelf && !strongSelf->_terminating && strongSelf.titlesDidChange)
                    strongSelf.titlesDidChange();
            }]];
        }

        [_observers addObject:[center addObserverForName:VLCPlayerCurrentMediaItemChanged object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
            [weakSelf currentMediaItemChanged];
        }]];

        [_observers addObject:[center addObserverForName:VLCPlayerStateChanged object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
            [weakSelf playerStateChanged];
        }]];

        [_observers addObject:[center addObserverForName:VLCPlayerMetadataChangedForCurrentMedia object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
            [weakSelf currentMediaMetadataChanged];
        }]];

        [_observers addObject:[center addObserverForName:VLCInputItemParsingSucceeded object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
            [weakSelf inputItemParsed:note.object];
        }]];

        [_observers addObject:[center addObserverForName:VLCPlayerStatisticsUpdated object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
            [weakSelf statisticsUpdated:note];
        }]];

        [_observers addObject:[center addObserverForName:NSApplicationWillTerminateNotification object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
            [weakSelf handleTermination];
        }]];

        _mediaLibrary = getMediaLibrary();
        if (_mediaLibrary != NULL) {
            _mlEventCallback = vlc_ml_event_register_callback(_mediaLibrary,
                                                              MacLCExtrasLibraryMLEventCallback,
                                                              (__bridge void *)self);
        }
    }
    return self;
}

- (void)handleTermination
{
    _terminating = YES;
    for (id observer in _observers)
        [NSNotificationCenter.defaultCenter removeObserver:observer];
    [_observers removeAllObjects];
    [self unregisterMLCallback];
}

- (void)unregisterMLCallback
{
    if (_mlEventCallback != NULL && _mediaLibrary != NULL) {
        vlc_ml_event_unregister_callback(_mediaLibrary, _mlEventCallback);
        _mlEventCallback = NULL;
    }
    _mediaLibrary = NULL;
}

- (void)dealloc
{
    for (id observer in _observers)
        [NSNotificationCenter.defaultCenter removeObserver:observer];
    [self unregisterMLCallback];
}

- (void)scheduleLibraryChange
{
    if (_terminating || _libraryChangePending || getIntf() == NULL)
        return;
    _libraryChangePending = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(self) strongSelf = weakSelf;
        if (!strongSelf)
            return;
        strongSelf->_libraryChangePending = NO;
        if (!strongSelf->_terminating && getIntf() != NULL && strongSelf.libraryDidChange)
            strongSelf.libraryDidChange();
    });
}

- (void)handleBookmarkLibraryEvent
{
    if (!_terminating && self.bookmarksDidChange)
        self.bookmarksDidChange();
}

#pragma mark - Helpers

- (NSArray<MacLCBridgeExtrasMedia *> *)mediaArrayFromCList:(vlc_ml_media_list_t *)list
{
    if (list == NULL)
        return @[];
    NSDictionary<NSNumber *, NSString *> * const artists = self.model.artistDict ?: @{};
    NSMutableArray<MacLCBridgeExtrasMedia *> * const result = [NSMutableArray arrayWithCapacity:list->i_nb_items];
    for (size_t i = 0; i < list->i_nb_items; i++) {
        const vlc_ml_media_t * const media = &list->p_items[i];
        NSString *artist = nil;
        if (media->i_type == VLC_ML_MEDIA_TYPE_AUDIO && media->i_subtype == VLC_ML_MEDIA_SUBTYPE_ALBUMTRACK) {
            artist = artists[@(media->album_track.i_artist_id)];
        }
        [result addObject:[[MacLCBridgeExtrasMedia alloc] initWithCMedia:media artist:artist]];
    }
    return result;
}

- (nullable NSString *)artistNameForID:(int64_t)artistID ml:(vlc_medialibrary_t *)ml
{
    if (artistID <= 0 || ml == NULL)
        return nil;
    NSString * const cached = self.model.artistDict[@(artistID)];
    if (cached.length > 0)
        return cached;
    vlc_ml_artist_t * const artist = vlc_ml_get_artist(ml, artistID);
    if (artist == NULL)
        return nil;
    NSString * const name = toNSStr(artist->psz_name);
    vlc_ml_artist_release(artist);
    return name.length > 0 ? name : nil;
}

- (nullable NSString *)albumTitleForID:(int64_t)albumID ml:(vlc_medialibrary_t *)ml
{
    if (albumID <= 0 || ml == NULL)
        return nil;
    NSString * const cached = self.model.albumDict[@(albumID)];
    if (cached.length > 0)
        return cached;
    vlc_ml_album_t * const album = vlc_ml_get_album(ml, albumID);
    if (album == NULL)
        return nil;
    NSString * const title = toNSStr(album->psz_title);
    vlc_ml_album_release(album);
    return title.length > 0 ? title : nil;
}

- (nullable NSString *)genreNameForID:(int64_t)genreID ml:(vlc_medialibrary_t *)ml
{
    if (genreID <= 0 || ml == NULL)
        return nil;
    NSString * const cached = self.model.genreDict[@(genreID)];
    if (cached.length > 0)
        return cached;
    vlc_ml_genre_t * const genre = vlc_ml_get_genre(ml, genreID);
    if (genre == NULL)
        return nil;
    NSString * const name = toNSStr(genre->psz_name);
    vlc_ml_genre_release(genre);
    return name.length > 0 ? name : nil;
}

#pragma mark - Music Library

- (MacLCBridgeAudioTrackMetadata *)audioMetadataForMediaID:(int64_t)libraryID
                                            fallbackArtist:(nullable NSString *)fallbackArtist
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || libraryID <= 0)
        return [[MacLCBridgeAudioTrackMetadata alloc] initWithArtist:fallbackArtist album:nil genre:nil];

    vlc_ml_media_t * const media = vlc_ml_get_media(ml, libraryID);
    if (media == NULL)
        return [[MacLCBridgeAudioTrackMetadata alloc] initWithArtist:fallbackArtist album:nil genre:nil];

    NSString *artist = fallbackArtist;
    NSString *album = nil;
    NSString *genre = nil;

    if (media->i_subtype == VLC_ML_MEDIA_SUBTYPE_ALBUMTRACK) {
        NSString * const resolvedArtist = [self artistNameForID:media->album_track.i_artist_id ml:ml];
        if (resolvedArtist.length > 0)
            artist = resolvedArtist;
        album = [self albumTitleForID:media->album_track.i_album_id ml:ml];
        genre = [self genreNameForID:media->album_track.i_genre_id ml:ml];
    } else {
        input_item_t * const input = vlc_ml_get_input_item(ml, libraryID);
        if (input != NULL) {
            artist = MetadataString(input, input_item_GetArtist) ?: fallbackArtist;
            album = MetadataString(input, input_item_GetAlbum);
            genre = MetadataString(input, input_item_GetGenre);
            input_item_Release(input);
        }
    }

    vlc_ml_media_release(media);
    return [[MacLCBridgeAudioTrackMetadata alloc] initWithArtist:artist album:album genre:genre];
}

- (nullable NSString *)genreForAlbumWithID:(int64_t)albumID
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || albumID <= 0)
        return nil;

    vlc_ml_media_list_t * const tracks = vlc_ml_list_album_tracks(ml, NULL, albumID);
    if (tracks == NULL)
        return nil;

    NSMutableSet<NSNumber *> * const seenIDs = [NSMutableSet set];
    NSMutableArray<NSString *> * const genreNames = [NSMutableArray array];
    for (size_t i = 0; i < tracks->i_nb_items; i++) {
        const vlc_ml_media_t * const media = &tracks->p_items[i];
        if (media->i_subtype != VLC_ML_MEDIA_SUBTYPE_ALBUMTRACK)
            continue;
        const int64_t genreID = media->album_track.i_genre_id;
        if (genreID <= 0 || [seenIDs containsObject:@(genreID)])
            continue;
        [seenIDs addObject:@(genreID)];
        NSString * const name = [self genreNameForID:genreID ml:ml];
        if (name.length > 0)
            [genreNames addObject:name];
    }
    vlc_ml_media_list_release(tracks);

    if (genreNames.count == 0)
        return nil;
    if (genreNames.count == 1)
        return genreNames[0];
    if (genreNames.count == 2)
        return [NSString stringWithFormat:@"%@ and %@", genreNames[0], genreNames[1]];
    return [NSString stringWithFormat:@"%@, %@, and %lu other genres",
            genreNames[0], genreNames[1], (unsigned long)(genreNames.count - 2)];
}

- (nullable MacLCBridgeExtrasGroup *)artistForAlbumWithID:(int64_t)albumID
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || albumID <= 0)
        return nil;

    vlc_ml_album_t * const album = vlc_ml_get_album(ml, albumID);
    if (album == NULL)
        return nil;
    const int64_t artistID = album->i_artist_id;
    vlc_ml_album_release(album);

    if (artistID <= 0)
        return nil;

    vlc_ml_artist_t * const artist = vlc_ml_get_artist(ml, artistID);
    if (artist == NULL)
        return nil;
    MacLCBridgeExtrasGroup * const group = [MacLCBridgeExtrasGroup groupFromArtist:artist];
    vlc_ml_artist_release(artist);
    return group;
}

- (NSArray<MacLCBridgeExtrasGroup *> *)albumGroupsFromCList:(vlc_ml_album_list_t *)list
{
    if (list == NULL)
        return @[];
    NSMutableArray<MacLCBridgeExtrasGroup *> * const result = [NSMutableArray arrayWithCapacity:list->i_nb_items];
    for (size_t i = 0; i < list->i_nb_items; i++)
        [result addObject:[MacLCBridgeExtrasGroup groupFromAlbum:&list->p_items[i]]];
    return result;
}

- (NSArray<MacLCBridgeExtrasGroup *> *)albumsForArtistWithID:(int64_t)artistID
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || artistID <= 0)
        return @[];
    vlc_ml_album_list_t * const list = vlc_ml_list_artist_albums(ml, NULL, artistID);
    NSArray<MacLCBridgeExtrasGroup *> * const result = [self albumGroupsFromCList:list];
    if (list != NULL)
        vlc_ml_album_list_release(list);
    return result;
}

- (NSArray<MacLCBridgeExtrasGroup *> *)albumsForGenreWithID:(int64_t)genreID
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || genreID <= 0)
        return @[];
    vlc_ml_album_list_t * const list = vlc_ml_list_genre_albums(ml, NULL, genreID);
    NSArray<MacLCBridgeExtrasGroup *> * const result = [self albumGroupsFromCList:list];
    if (list != NULL)
        vlc_ml_album_list_release(list);
    return result;
}

- (NSArray<MacLCBridgeExtrasGroup *> *)albumsForGenreNamed:(NSString *)genreName
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || genreName.length == 0)
        return @[];
    vlc_ml_genre_list_t * const genres = vlc_ml_list_genres(ml, NULL);
    if (genres == NULL)
        return @[];
    int64_t foundID = 0;
    for (size_t i = 0; i < genres->i_nb_items; i++) {
        NSString * const name = toNSStr(genres->p_items[i].psz_name);
        if ([name isEqualToString:genreName]) {
            foundID = genres->p_items[i].i_id;
            break;
        }
    }
    vlc_ml_genre_list_release(genres);
    return foundID > 0 ? [self albumsForGenreWithID:foundID] : @[];
}

#pragma mark - Video Library

- (NSArray<MacLCBridgeExtrasMedia *> *)movies
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL)
        return @[];
    vlc_ml_media_list_t * const list = vlc_ml_list_movies(ml, NULL);
    if (list == NULL)
        return @[];
    NSMutableArray<MacLCBridgeExtrasMedia *> * const result = [NSMutableArray arrayWithCapacity:list->i_nb_items];
    for (size_t i = 0; i < list->i_nb_items; i++) {
        const vlc_ml_media_t * const media = &list->p_items[i];
        if (media->i_subtype == VLC_ML_MEDIA_SUBTYPE_MOVIE)
            [result addObject:[[MacLCBridgeExtrasMedia alloc] initWithCMedia:media artist:nil]];
    }
    vlc_ml_media_list_release(list);
    return result;
}

- (NSArray<MacLCBridgeExtrasGroup *> *)seasonsOfShowWithID:(int64_t)showID
                                              showIDString:(NSString *)showIDString
                                            showArtworkURL:(nullable NSURL *)showArtworkURL
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || showID <= 0)
        return @[];
    vlc_ml_media_list_t * const list = vlc_ml_list_show_episodes(ml, NULL, showID);
    if (list == NULL || list->i_nb_items == 0) {
        if (list != NULL)
            vlc_ml_media_list_release(list);
        return @[];
    }

    NSMutableDictionary<NSNumber *, NSMutableArray<NSNumber *> *> * const bySeason = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSURL *> * const seasonArt = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> * const seasonDurationMs = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> * const seasonMinYear = [NSMutableDictionary dictionary];

    for (size_t i = 0; i < list->i_nb_items; i++) {
        const vlc_ml_media_t * const ep = &list->p_items[i];
        const uint32_t seasonNumber = ep->i_subtype == VLC_ML_MEDIA_SUBTYPE_SHOW_EPISODE
            ? ep->show_episode.i_season_number
            : 0;
        NSNumber * const key = @(seasonNumber);
        if (bySeason[key] == nil)
            bySeason[key] = [NSMutableArray array];
        [bySeason[key] addObject:@(i)];

        if (seasonArt[key] == nil) {
            NSURL * const epArt = URLFromMRL(toNSStr(ep->thumbnails[VLC_ML_THUMBNAIL_SMALL].psz_mrl));
            if (epArt != nil)
                seasonArt[key] = epArt;
        }
        if (ep->i_duration > 0) {
            seasonDurationMs[key] = @(seasonDurationMs[key].longLongValue + ep->i_duration);
        }
        if (ep->i_year > 0) {
            NSNumber * const existing = seasonMinYear[key];
            if (existing == nil || ep->i_year < existing.intValue)
                seasonMinYear[key] = @(ep->i_year);
        }
    }
    vlc_ml_media_list_release(list);

    NSArray<NSNumber *> * const sortedKeys = [bySeason.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray<MacLCBridgeExtrasGroup *> * const result = [NSMutableArray arrayWithCapacity:sortedKeys.count];
    for (NSNumber *key in sortedKeys) {
        const uint32_t seasonNumber = key.unsignedIntValue;
        const NSInteger count = (NSInteger)bySeason[key].count;
        NSString * const groupID = [NSString stringWithFormat:@"%@-season-%u", showIDString, seasonNumber];
        NSString * const title = seasonNumber > 0
            ? [NSString stringWithFormat:@"Season %u", seasonNumber]
            : @"Episodes";
        NSString * const subtitle = count == 1
            ? @"1 episode"
            : [NSString stringWithFormat:@"%ld episodes", (long)count];
        const int64_t durationMs = seasonDurationMs[key].longLongValue;
        const NSInteger year = seasonMinYear[key] ? seasonMinYear[key].integerValue : 0;
        [result addObject:[[MacLCBridgeExtrasGroup alloc] initWithKindRaw:@"season"
                                                                  groupID:groupID
                                                                    title:title
                                                                 subtitle:subtitle
                                                               artworkURL:seasonArt[key] ?: showArtworkURL
                                                                itemCount:count
                                                                 duration:durationMs > 0 ? durationMs * 1000 : 0
                                                                     year:year]];
    }
    return result;
}

- (int64_t)mediaIDForURL:(NSURL *)URL
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || URL == nil || URL.absoluteString.length == 0)
        return 0;
    vlc_ml_media_t * const media = vlc_ml_get_media_by_mrl(ml, URL.absoluteString.UTF8String);
    if (media == NULL)
        return 0;
    const int64_t mediaID = media->i_id;
    vlc_ml_media_release(media);
    return mediaID;
}

- (nullable MacLCBridgeVideoDetails *)videoDetailsForMediaID:(int64_t)mediaID
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || mediaID <= 0)
        return nil;

    vlc_ml_media_t * const media = vlc_ml_get_media(ml, mediaID);
    if (media == NULL)
        return nil;

    NSString *summary = nil;
    NSInteger seasonNumber = 0;
    NSInteger episodeNumber = 0;
    if (media->i_subtype == VLC_ML_MEDIA_SUBTYPE_MOVIE) {
        summary = toNSStr(media->movie.psz_summary);
    } else if (media->i_subtype == VLC_ML_MEDIA_SUBTYPE_SHOW_EPISODE) {
        summary = toNSStr(media->show_episode.psz_summary);
        seasonNumber = (NSInteger)media->show_episode.i_season_number;
        episodeNumber = (NSInteger)media->show_episode.i_episode_nb;
    }

    NSDate * const lastPlayed = media->i_last_played_date > 0
        ? [NSDate dateWithTimeIntervalSince1970:media->i_last_played_date]
        : nil;

    NSMutableArray<NSString *> * const formatBadges = [NSMutableArray array];
    if (media->p_tracks != NULL) {
        for (size_t i = 0; i < media->p_tracks->i_nb_items; i++) {
            NSString * const badge = ResolutionBadgeForTrack(&media->p_tracks->p_items[i]);
            if (badge != nil && ![formatBadges containsObject:badge]) {
                [formatBadges addObject:badge];
                break;
            }
        }
    }
    vlc_ml_media_release(media);

    NSMutableArray<NSString *> * const labels = [NSMutableArray array];
    vlc_ml_label_list_t * const mlLabels = vlc_ml_list_media_labels(ml, NULL, mediaID);
    if (mlLabels != NULL) {
        for (size_t i = 0; i < mlLabels->i_nb_items; i++) {
            NSString * const name = toNSStr(mlLabels->p_items[i].psz_name);
            if (name.length > 0)
                [labels addObject:name];
        }
        vlc_ml_label_list_release(mlLabels);
    }

    NSInteger rating = 0;
    char *psz_rating = NULL;
    if (vlc_ml_media_get_playback_state(ml, mediaID, VLC_ML_PLAYBACK_STATE_RATING, &psz_rating) == VLC_SUCCESS
        && psz_rating != NULL) {
        const int rawRating = atoi(psz_rating);
        free(psz_rating);
        if (rawRating > 0)
            rating = MIN(MAX((rawRating + 10) / 20, 1), 5);
    }

    NSString *director = nil;
    NSString *actors = nil;
    NSString *copyright = nil;
    input_item_t * const input = vlc_ml_get_input_item(ml, mediaID);
    if (input != NULL) {
        director = MetadataString(input, input_item_GetDirector);
        actors = MetadataString(input, input_item_GetActors);
        copyright = MetadataString(input, input_item_GetCopyright);
        input_item_Release(input);
    }

    return [[MacLCBridgeVideoDetails alloc] initWithSummary:summary
                                                   director:director
                                                     actors:actors
                                                  copyright:copyright
                                                     labels:labels
                                                     rating:rating
                                             lastPlayedDate:lastPlayed
                                               formatBadges:formatBadges
                                               seasonNumber:seasonNumber
                                              episodeNumber:episodeNumber];
}

- (void)setRating:(NSInteger)rating forMediaID:(int64_t)mediaID
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || mediaID <= 0)
        return;
    const NSInteger clamped = MIN(MAX(rating, 0), 5);
    NSString * const value = [NSString stringWithFormat:@"%ld", (long)(clamped * 20)];
    vlc_ml_media_set_playback_state(ml, mediaID, VLC_ML_PLAYBACK_STATE_RATING, value.UTF8String);
}

#pragma mark - Playlist Editing

- (NSArray<MacLCBridgeExtrasMedia *> *)itemsInPlaylistWithID:(int64_t)playlistID
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    if (ml == NULL || playlistID <= 0)
        return @[];
    vlc_ml_media_list_t * const list = vlc_ml_list_playlist_media(ml, NULL, playlistID);
    NSArray<MacLCBridgeExtrasMedia *> * const result = [self mediaArrayFromCList:list];
    if (list != NULL)
        vlc_ml_media_list_release(list);
    return result;
}

- (void)moveItemsInPlaylist:(int64_t)playlistID fromIndexes:(NSIndexSet *)indexes toIndex:(NSInteger)destination
{
    if (playlistID <= 0 || indexes.count == 0 || destination < 0)
        return;
    NSMutableArray<NSNumber *> * const sources = [NSMutableArray arrayWithCapacity:indexes.count];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL * __unused stop) {
        [sources addObject:@(index)];
    }];
    const NSUInteger dest = (NSUInteger)destination;
    __weak typeof(self) weakSelf = self;
    dispatch_async(_playlistEditQueue, ^{
        __strong typeof(self) strongSelf = weakSelf;
        vlc_medialibrary_t * const ml = strongSelf ? [strongSelf activeMediaLibrary] : NULL;
        if (ml == NULL)
            return;
        NSUInteger target = dest;
        NSUInteger movedAbove = 0;
        for (NSNumber *source in sources) {
            NSUInteger from = source.unsignedIntegerValue;
            if (from < dest) {
                from -= movedAbove;
                vlc_ml_playlist_move(ml, playlistID, (uint32_t)from, (uint32_t)(target - 1), 1);
                movedAbove += 1;
            } else {
                vlc_ml_playlist_move(ml, playlistID, (uint32_t)from, (uint32_t)target, 1);
                target += 1;
            }
        }
    });
}

- (void)removeItemsInPlaylist:(int64_t)playlistID atIndexes:(NSIndexSet *)indexes
{
    if (playlistID <= 0 || indexes.count == 0)
        return;
    NSMutableArray<NSValue *> * const ranges = [NSMutableArray array];
    __block NSUInteger rangeStart = NSNotFound;
    __block NSUInteger rangeLen = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger pos, BOOL * __unused stop) {
        if (rangeStart == NSNotFound) {
            rangeStart = pos;
            rangeLen = 1;
        } else if (pos == rangeStart + rangeLen) {
            rangeLen += 1;
        } else {
            [ranges addObject:[NSValue valueWithRange:NSMakeRange(rangeStart, rangeLen)]];
            rangeStart = pos;
            rangeLen = 1;
        }
    }];
    if (rangeStart != NSNotFound)
        [ranges addObject:[NSValue valueWithRange:NSMakeRange(rangeStart, rangeLen)]];

    __weak typeof(self) weakSelf = self;
    dispatch_async(_playlistEditQueue, ^{
        __strong typeof(self) strongSelf = weakSelf;
        vlc_medialibrary_t * const ml = strongSelf ? [strongSelf activeMediaLibrary] : NULL;
        if (ml == NULL)
            return;
        for (NSValue *value in ranges.reverseObjectEnumerator) {
            const NSRange range = value.rangeValue;
            vlc_ml_playlist_remove(ml, playlistID, (uint32_t)range.location, (uint32_t)range.length);
        }
    });
}

#pragma mark - Titles

- (NSArray<MacLCBridgeMediaTitle *> *)titles
{
    NSArray<VLCPlayerTitle *> * const playerTitles = self.player.titlesOfCurrentMedia ?: @[];
    NSMutableArray<MacLCBridgeMediaTitle *> * const result = [NSMutableArray arrayWithCapacity:playerTitles.count];
    for (VLCPlayerTitle *title in playerTitles) {
        NSString * const name = title.name.length > 0
            ? title.name
            : [NSString stringWithFormat:@"Title %zu", title.index + 1];
        const int64_t durationUs = title.length > 0 ? US_FROM_VLC_TICK(title.length) : 0;
        [result addObject:[[MacLCBridgeMediaTitle alloc] initWithIndex:(NSInteger)title.index
                                                                  name:name
                                                              duration:durationUs]];
    }
    return result;
}

- (NSInteger)selectedTitleIndex
{
    VLCPlayerController * const player = self.player;
    const size_t count = player.numberOfTitlesOfCurrentMedia;
    if (count == 0)
        return -1;
    const size_t selected = player.selectedTitleIndex;
    return selected < count ? (NSInteger)selected : -1;
}

- (void)selectTitleAtIndex:(NSInteger)index
{
    VLCPlayerController * const player = self.player;
    if (index >= 0 && (size_t)index < player.numberOfTitlesOfCurrentMedia)
        player.selectedTitleIndex = (size_t)index;
}

#pragma mark - Resume Prompt

- (BOOL)alwaysResume
{
    return config_GetInt("macosx-continue-playback") == 1;
}

- (void)setAlwaysResume:(BOOL)always
{
    config_PutInt("macosx-continue-playback", always ? 1 : 0);
}

- (nullable MacLCBridgeResumeOffer *)pendingResumeOffer
{
    if (_pendingOfferID == nil)
        return nil;
    VLCInputItem * const inputItem = self.player.currentMedia;
    if (inputItem == nil)
        return nil;
    NSString * const title = inputItem.title.length > 0 ? inputItem.title : inputItem.name;
    int64_t seconds = _pendingResumeLegacySeconds;
    if (_pendingResumeIsLibrary) {
        NSURL * const url = URLFromMRL(inputItem.MRL);
        VLCMediaLibraryMediaItem * const libItem = url ? [VLCMediaLibraryMediaItem mediaItemForURL:url] : nil;
        const int64_t duration = MacLCMediaDurationInMilliseconds(self.player.durationOfCurrentMediaItem,
                                                                  libItem ? libItem.duration : -1);
        seconds = MacLCResumeTimeInSeconds(_pendingResumePosition, duration);
    }
    if (seconds < 0)
        return nil;
    return [[MacLCBridgeResumeOffer alloc] initWithOfferID:_pendingOfferID
                                                     title:title
                                           positionSeconds:seconds];
}

- (void)clearResumeOfferNotifying:(BOOL)notify
{
    const BOOL hadOffer = _pendingOfferID != nil;
    _pendingOfferID = nil;
    _pendingResumeIsLibrary = NO;
    _pendingResumePosition = 0.0f;
    _pendingResumeLegacySeconds = 0;
    if (notify && hadOffer && self.resumeOfferDidChange)
        self.resumeOfferDidChange(nil);
}

- (BOOL)isValidResumeInputItem:(VLCInputItem *)inputItem
{
    if (inputItem.MRL.length == 0)
        return NO;
    NSURL * const url = [NSURL URLWithString:inputItem.MRL];
    if (url == nil || !url.isFileURL)
        return NO;
    BOOL isDir = NO;
    if (![NSFileManager.defaultManager fileExistsAtPath:url.path isDirectory:&isDir] || isDir)
        return NO;
    return YES;
}

- (void)currentMediaItemChanged
{
    if (_terminating)
        return;

    // Bookmarks follow the current playing media
    if (self.bookmarksDidChange)
        self.bookmarksDidChange();

    // Media info follows the current player when loaded with item == nil
    if (_mediaInfoFollowsCurrentPlayer) {
        _mediaInfoInputItem = self.player.currentMedia;
        _mediaInfoLibraryID = 0;
        _pendingArtworkURL = nil;
        if (_mediaInfoInputItem != nil && !_mediaInfoInputItem.preparsed)
            [_mediaInfoInputItem parseInputItem];
        if (self.mediaInfoDidChange)
            self.mediaInfoDidChange();
    }

    // Resume prompt evaluation (mirrors VLCPlaybackContinuityController)
    [self clearResumeOfferNotifying:YES];

    const int settingValue = (int)config_GetInt("macosx-continue-playback");
    if (settingValue == 2)
        return;

    VLCPlayerController * const playerController = self.player;
    VLCInputItem * const inputItem = playerController.currentMedia;
    if (inputItem == nil)
        return;

    NSArray<NSString *> * const options = inputItem.options;
    if (options == nil)
        return;
    const NSUInteger runtimeOption = [options indexOfObjectPassingTest:^BOOL(NSString *obj, NSUInteger __unused idx, BOOL * __unused stop) {
        return [obj hasPrefix:@"start-time"] || [obj hasPrefix:@"stop-time"];
    }];
    if (runtimeOption != NSNotFound)
        return;

    if (![self isValidResumeInputItem:inputItem])
        return;

    NSURL * const url = [NSURL URLWithString:inputItem.MRL];
    if (url == nil)
        return;

    NSString * const displayTitle = inputItem.title.length > 0 ? inputItem.title : inputItem.name;
    VLCMediaLibraryMediaItem * const libraryMediaItem = [VLCMediaLibraryMediaItem mediaItemForURL:url];

    if (libraryMediaItem != nil) {
        if (libraryMediaItem.mediaSubType == VLC_ML_MEDIA_SUBTYPE_ALBUMTRACK)
            return;
        const float lastPosition = libraryMediaItem.progress;
        const int64_t duration = MacLCMediaDurationInMilliseconds(playerController.durationOfCurrentMediaItem,
                                                                  libraryMediaItem.duration);
        const int64_t resumeTime = MacLCResumeTimeInSeconds(lastPosition, duration);
        if (resumeTime < 0)
            return;
        if (settingValue == 1) {
            [playerController setPositionPrecise:lastPosition];
            return;
        }
        _pendingOfferID = NSUUID.UUID.UUIDString;
        _pendingResumeIsLibrary = YES;
        _pendingResumePosition = lastPosition;
        MacLCBridgeResumeOffer * const offer = [[MacLCBridgeResumeOffer alloc] initWithOfferID:_pendingOfferID
                                                                                         title:displayTitle
                                                                               positionSeconds:resumeTime];
        if (self.resumeOfferDidChange)
            self.resumeOfferDidChange(offer);
        return;
    }

    NSDictionary * const recentlyPlayed = [NSUserDefaults.standardUserDefaults objectForKey:@"recentlyPlayedMedia"];
    if (![recentlyPlayed isKindOfClass:NSDictionary.class])
        return;
    NSNumber * const lastPosition = recentlyPlayed[inputItem.MRL];
    if (![lastPosition isKindOfClass:NSNumber.class] || lastPosition.intValue <= 0)
        return;

    const int64_t duration = MacLCMediaDurationInMilliseconds(inputItem.duration, -1);
    if (duration > 0 && !MacLCCanResumeAtPosition(lastPosition.doubleValue * 1000.0 / (double)duration, duration))
        return;

    if (settingValue == 1) {
        [playerController setTimePrecise:vlc_tick_from_sec(lastPosition.intValue)];
        return;
    }
    _pendingOfferID = NSUUID.UUID.UUIDString;
    _pendingResumeIsLibrary = NO;
    _pendingResumeLegacySeconds = lastPosition.longLongValue;
    MacLCBridgeResumeOffer * const offer = [[MacLCBridgeResumeOffer alloc] initWithOfferID:_pendingOfferID
                                                                                     title:displayTitle
                                                                           positionSeconds:lastPosition.longLongValue];
    if (self.resumeOfferDidChange)
        self.resumeOfferDidChange(offer);
}

- (void)playerStateChanged
{
    if (_terminating)
        return;
    const enum vlc_player_state state = self.player.playerState;
    if (state == VLC_PLAYER_STATE_STOPPED || state == VLC_PLAYER_STATE_STOPPING)
        [self clearResumeOfferNotifying:YES];
}

- (void)resumeOfferWithID:(NSString *)offerID
{
    if (![offerID isEqualToString:_pendingOfferID])
        return;
    VLCPlayerController * const playerController = self.player;
    if (_pendingResumeIsLibrary)
        [playerController setPositionPrecise:_pendingResumePosition];
    else if (_pendingResumeLegacySeconds > 0)
        [playerController setTimePrecise:vlc_tick_from_sec(_pendingResumeLegacySeconds)];
    [self clearResumeOfferNotifying:NO];
}

- (void)restartOfferWithID:(NSString *)offerID
{
    if (![offerID isEqualToString:_pendingOfferID])
        return;
    [self clearResumeOfferNotifying:NO];
}

#pragma mark - Media Info & Statistics

- (BOOL)statisticsAvailable
{
    intf_thread_t * const p_intf = getIntf();
    if (p_intf == NULL)
        return NO;
    return var_InheritBool(p_intf, "stats") ? YES : NO;
}

- (void)loadMediaInfoForLibraryID:(int64_t)libraryID URL:(nullable NSURL *)URL
{
    _pendingArtworkURL = nil;
    _mediaInfoLibraryID = libraryID;
    _mediaInfoFollowsCurrentPlayer = (libraryID <= 0 && URL == nil);

    VLCPlayerController * const playerController = self.player;
    VLCInputItem * const currentPlaying = playerController.currentMedia;
    VLCInputItem *resolved = nil;

    if (libraryID > 0) {
        vlc_medialibrary_t * const ml = [self activeMediaLibrary];
        if (ml != NULL) {
            input_item_t * const p_input = vlc_ml_get_input_item(ml, libraryID);
            if (p_input != NULL) {
                VLCInputItem * const libInput = [[VLCInputItem alloc] initWithInputItem:p_input];
                input_item_Release(p_input);
                if (currentPlaying != nil && [currentPlaying.MRL isEqualToString:libInput.MRL])
                    resolved = currentPlaying;
                else
                    resolved = libInput;
            }
        }
    } else if (URL != nil) {
        if (currentPlaying != nil && [playerController.URLOfCurrentMediaItem isEqual:URL]) {
            resolved = currentPlaying;
        } else {
            VLCMediaLibraryMediaItem * const libItem = [VLCMediaLibraryMediaItem mediaItemForURL:URL];
            resolved = libItem.inputItem ?: [VLCInputItem inputItemFromURL:URL];
        }
    } else {
        resolved = currentPlaying;
    }

    _mediaInfoInputItem = resolved;
    if (resolved != nil && !resolved.preparsed)
        [resolved parseInputItem];
}

- (void)currentMediaMetadataChanged
{
    if (_terminating || _mediaInfoInputItem == nil)
        return;
    VLCInputItem * const currentPlaying = self.player.currentMedia;
    if (currentPlaying != nil && [currentPlaying.MRL isEqualToString:_mediaInfoInputItem.MRL]) {
        _mediaInfoInputItem = currentPlaying;
        if (self.mediaInfoDidChange)
            self.mediaInfoDidChange();
    }
}

- (void)inputItemParsed:(id)object
{
    if (_terminating || _mediaInfoInputItem == nil || object != _mediaInfoInputItem)
        return;
    if (self.mediaInfoDidChange)
        self.mediaInfoDidChange();
}

- (nullable MacLCBridgeExtrasMedia *)currentMediaInfoItem
{
    if (_mediaInfoInputItem == nil)
        return nil;
    return [[MacLCBridgeExtrasMedia alloc] initWithInputItem:_mediaInfoInputItem
                                                         URL:URLFromMRL(_mediaInfoInputItem.MRL)];
}

- (MacLCBridgeMediaMetadata *)currentMediaMetadata
{
    MacLCBridgeMediaMetadata * const metadata = [[MacLCBridgeMediaMetadata alloc] init];
    VLCInputItem * const item = _mediaInfoInputItem;
    if (item == nil)
        return metadata;

    metadata.title = item.title ?: @"";
    metadata.artist = item.artist ?: @"";
    metadata.album = item.album ?: @"";
    metadata.genre = item.genre ?: @"";
    metadata.trackNumber = item.trackNumber ?: @"";
    metadata.trackTotal = item.trackTotal ?: @"";
    metadata.date = item.date ?: @"";
    metadata.language = item.language ?: @"";
    metadata.publisher = item.publisher ?: @"";
    metadata.copyright = item.copyright ?: @"";
    metadata.showName = item.showName ?: @"";
    metadata.season = item.season ?: @"";
    metadata.episode = item.episode ?: @"";
    metadata.director = item.director ?: @"";
    metadata.actors = item.actors ?: @"";
    metadata.mediaDescription = item.contentDescription ?: @"";
    metadata.encodedBy = item.encodedBy ?: @"";
    metadata.nowPlaying = item.nowPlaying ?: @"";
    metadata.location = item.decodedMRL ?: @"";
    metadata.artworkURL = _pendingArtworkURL ?: item.artworkURL;
    return metadata;
}

- (NSArray<MacLCBridgeCodecStream *> *)currentCodecStreams
{
    VLCInputItem * const item = _mediaInfoInputItem;
    if (item == nil || item.vlcInputItem == NULL)
        return @[];

    input_item_t * const p_input = item.vlcInputItem;
    NSMutableArray<MacLCBridgeCodecStream *> * const streams = [NSMutableArray array];

    vlc_mutex_lock(&p_input->lock);
    info_category_t *cat = NULL;
    NSUInteger catIndex = 0;
    vlc_list_foreach(cat, &p_input->categories, node) {
        if (info_category_IsHidden(cat))
            continue;
        NSString * const streamName = toNSStr(cat->psz_name);
        NSMutableArray<MacLCBridgeCodecDetail *> * const details = [NSMutableArray array];
        info_t *info = NULL;
        NSUInteger infoIndex = 0;
        info_foreach(info, &cat->infos) {
            NSString * const detailID = [NSString stringWithFormat:@"%lu-%lu",
                                         (unsigned long)catIndex, (unsigned long)infoIndex];
            [details addObject:[[MacLCBridgeCodecDetail alloc] initWithIdentifier:detailID
                                                                             name:toNSStr(info->psz_name)
                                                                            value:toNSStr(info->psz_value)]];
            infoIndex++;
        }
        NSString * const streamID = [NSString stringWithFormat:@"%lu-%@", (unsigned long)catIndex, streamName];
        [streams addObject:[[MacLCBridgeCodecStream alloc] initWithIdentifier:streamID
                                                                         name:streamName
                                                                      details:details]];
        catIndex++;
    }
    vlc_mutex_unlock(&p_input->lock);

    return streams;
}

- (MacLCBridgeMediaStatistics *)currentStatistics
{
    return [[MacLCBridgeMediaStatistics alloc] initWithInputStats:self.player.statistics];
}

- (void)setPendingArtworkURL:(nullable NSURL *)URL
{
    _pendingArtworkURL = [URL copy];
}

- (BOOL)saveMetadata:(MacLCBridgeMediaMetadata *)metadata error:(NSError * _Nullable * _Nullable)error
{
    VLCInputItem * const item = _mediaInfoInputItem;
    if (item == nil) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"org.maclc.mediainfo"
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"No media item is loaded."}];
        }
        return NO;
    }

    item.name = metadata.title;
    item.title = metadata.title;
    item.artist = metadata.artist;
    item.album = metadata.album;
    item.genre = metadata.genre;
    item.trackNumber = metadata.trackNumber;
    item.date = metadata.date;
    item.actors = metadata.actors;
    item.director = metadata.director;
    item.showName = metadata.showName;
    item.copyright = metadata.copyright;
    item.publisher = metadata.publisher;
    item.language = metadata.language;
    item.contentDescription = metadata.mediaDescription;

    if (_pendingArtworkURL != nil) {
        item.artworkURL = _pendingArtworkURL;
    } else if (metadata.artworkURL != nil && ![metadata.artworkURL isEqual:item.artworkURL]) {
        item.artworkURL = metadata.artworkURL;
    }

    const int status = [item writeMetadataToFile];
    if (status != VLC_SUCCESS) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:@"org.maclc.mediainfo"
                                         code:status
                                     userInfo:@{NSLocalizedDescriptionKey: @"MacLC was unable to save the metadata."}];
        }
        return NO;
    }

    _pendingArtworkURL = nil;
    [VLCMain.sharedInstance.libraryController reloadMediaLibraryFoldersForInputItems:@[item]];
    return YES;
}

- (void)setStatisticsUpdatesEnabled:(BOOL)enabled
{
    _statisticsActive = enabled;
    if (enabled && self.statisticsDidUpdate)
        self.statisticsDidUpdate([self currentStatistics]);
}

- (void)statisticsUpdated:(NSNotification *)notification
{
    if (_terminating || !_statisticsActive || self.statisticsDidUpdate == nil)
        return;
    VLCInputStats * const stats = notification.userInfo[VLCPlayerInputStats];
    if (stats != nil)
        self.statisticsDidUpdate([[MacLCBridgeMediaStatistics alloc] initWithInputStats:stats]);
}

#pragma mark - Bookmarks

- (int64_t)currentBookmarksMediaLibraryID
{
    NSURL * const url = self.player.URLOfCurrentMediaItem;
    if (url == nil)
        return -1;
    VLCMediaLibraryMediaItem * const currentMediaItem = [VLCMediaLibraryMediaItem mediaItemForURL:url];
    return currentMediaItem != nil ? currentMediaItem.libraryID : -1;
}

- (nullable NSString *)currentBookmarksMediaTitle
{
    NSURL * const url = self.player.URLOfCurrentMediaItem;
    if (url != nil) {
        VLCMediaLibraryMediaItem * const currentMediaItem = [VLCMediaLibraryMediaItem mediaItemForURL:url];
        if (currentMediaItem != nil && currentMediaItem.displayString.length > 0)
            return currentMediaItem.displayString;
    }
    return NonEmptyString(self.player.nameOfCurrentMediaItem);
}

- (NSArray<MacLCBridgeBookmark *> *)currentBookmarks
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    const int64_t mediaID = [self currentBookmarksMediaLibraryID];
    if (ml == NULL || mediaID <= 0)
        return @[];

    vlc_ml_bookmark_list_t * const list = vlc_ml_list_media_bookmarks(ml, NULL, mediaID);
    if (list == NULL)
        return @[];

    NSMutableArray<MacLCBridgeBookmark *> * const result = [NSMutableArray arrayWithCapacity:list->i_nb_items];
    for (size_t i = 0; i < list->i_nb_items; i++) {
        const vlc_ml_bookmark_t * const bm = &list->p_items[i];
        NSString * const identifier = [NSString stringWithFormat:@"%lld", bm->i_time];
        [result addObject:[[MacLCBridgeBookmark alloc] initWithIdentifier:identifier
                                                                     name:toNSStr(bm->psz_name)
                                                                    notes:toNSStr(bm->psz_description)
                                                                   timeMs:bm->i_time]];
    }
    vlc_ml_bookmark_list_release(list);

    [result sortUsingComparator:^NSComparisonResult(MacLCBridgeBookmark *a, MacLCBridgeBookmark *b) {
        if (a.timeMs < b.timeMs) return NSOrderedAscending;
        if (a.timeMs > b.timeMs) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    return result;
}

- (void)addBookmarkAtTimeMs:(int64_t)timeMs name:(NSString *)name notes:(NSString *)notes
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    const int64_t mediaID = [self currentBookmarksMediaLibraryID];
    if (ml == NULL || mediaID <= 0)
        return;

    const int64_t clampedTime = MAX(timeMs, 0);
    vlc_ml_media_add_bookmark(ml, mediaID, clampedTime);
    vlc_ml_media_update_bookmark(ml, mediaID, clampedTime,
                                 (name ?: @"").UTF8String,
                                 (notes ?: @"").UTF8String);
    if (self.bookmarksDidChange)
        self.bookmarksDidChange();
}

- (void)updateBookmarkWithOriginalTimeMs:(int64_t)originalTimeMs
                               newTimeMs:(int64_t)newTimeMs
                                    name:(NSString *)name
                                   notes:(NSString *)notes
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    const int64_t mediaID = [self currentBookmarksMediaLibraryID];
    if (ml == NULL || mediaID <= 0)
        return;

    const int64_t clampedNewTime = MAX(newTimeMs, 0);
    if (originalTimeMs != clampedNewTime) {
        vlc_ml_media_remove_bookmark(ml, mediaID, originalTimeMs);
        vlc_ml_media_add_bookmark(ml, mediaID, clampedNewTime);
    }
    vlc_ml_media_update_bookmark(ml, mediaID, clampedNewTime,
                                 (name ?: @"").UTF8String,
                                 (notes ?: @"").UTF8String);
    if (self.bookmarksDidChange)
        self.bookmarksDidChange();
}

- (void)removeBookmarksAtTimesMs:(NSArray<NSNumber *> *)timesMs
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    const int64_t mediaID = [self currentBookmarksMediaLibraryID];
    if (ml == NULL || mediaID <= 0 || timesMs.count == 0)
        return;

    for (NSNumber *timeNumber in timesMs)
        vlc_ml_media_remove_bookmark(ml, mediaID, timeNumber.longLongValue);
    if (self.bookmarksDidChange)
        self.bookmarksDidChange();
}

- (void)clearBookmarks
{
    vlc_medialibrary_t * const ml = [self activeMediaLibrary];
    const int64_t mediaID = [self currentBookmarksMediaLibraryID];
    if (ml == NULL || mediaID <= 0)
        return;

    vlc_ml_media_remove_all_bookmarks(ml, mediaID);
    if (self.bookmarksDidChange)
        self.bookmarksDidChange();
}

- (void)jumpToTimeMs:(int64_t)timeMs
{
    [self.player setTimeFast:VLC_TICK_FROM_MS(MAX(timeMs, 0))];
}

@end

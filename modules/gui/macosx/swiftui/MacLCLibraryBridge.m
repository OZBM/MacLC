/*****************************************************************************
 * MacLCLibraryBridge.m: the media library, for Swift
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

#import "swiftui/MacLCLibraryBridge.h"

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#include <vlc_common.h>
#include <vlc_media_library.h>

#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibraryModel.h"
#import "main/VLCMain.h"

static NSURL *URLFromMRL(NSString *MRL)
{
    return MRL.length > 0 ? [NSURL URLWithString:MRL] : nil;
}

@implementation MacLCBridgeLibraryMedia
- (instancetype)initWithItem:(VLCMediaLibraryMediaItem *)item artist:(NSString *)artist
{
    self = [super init];
    if (self) {
        _libraryID = item.libraryID;
        _title = [item.title copy] ?: @"";
        _subtitle = artist.length > 0 ? [artist copy] : nil;
        _URL = URLFromMRL(item.files.firstObject.MRL);
        _artworkURL = item.smallArtworkGenerated ? URLFromMRL(item.smallArtworkMRL) : nil;
        _isVideo = item.mediaType == VLC_ML_MEDIA_TYPE_VIDEO;
        _duration = item.duration > 0 ? item.duration * 1000 : 0;  // the library counts milliseconds
        _progress = item.progress;
        _playCount = item.playCount;
        _year = item.year;
        _trackNumber = item.trackNumber;
        _favorite = item.favorited;
    }
    return self;
}
@end

@implementation MacLCBridgeLibraryGroup
- (instancetype)initWithItem:(id<VLCMediaLibraryItemProtocol>)item kind:(MacLCBridgeGroupKind)kind
                    subtitle:(NSString *)subtitle count:(NSInteger)count duration:(int64_t)duration year:(NSInteger)year
{
    self = [super init];
    if (self) {
        _kind = kind;
        _libraryID = item.libraryID;
        _title = [item.displayString copy] ?: @"";
        _subtitle = subtitle.length > 0 ? [subtitle copy] : nil;
        _artworkURL = URLFromMRL(item.smallArtworkMRL);
        _itemCount = count;
        _duration = duration > 0 ? duration * 1000 : 0;
        _year = year;
    }
    return self;
}
@end

@implementation MacLCLibraryBridge
{
    NSMutableArray<id> *_observers;
    BOOL _changePending;
}

- (VLCLibraryModel *)model { return VLCMain.sharedInstance.libraryController.libraryModel; }
- (BOOL)available { return self.model != nil && getMediaLibrary() != NULL; }

- (instancetype)init
{
    self = [super init];
    if (self) {
        _observers = [NSMutableArray array];
        NSArray<NSString *> * const names = @[
            VLCLibraryModelArtistListReset, VLCLibraryModelAlbumListReset, VLCLibraryModelGenreListReset,
            VLCLibraryModelPlaylistAdded, VLCLibraryModelListOfMonitoredFoldersUpdated,
            VLCLibraryModelMediaItemThumbnailGenerated, VLCLibraryModelAllCachesDropped,
            VLCLibraryModelAudioMediaListReset, VLCLibraryModelVideoMediaListReset,
            VLCLibraryModelRecentsMediaListReset, VLCLibraryModelRecentAudioMediaListReset,
            VLCLibraryModelListOfShowsReset, VLCLibraryModelListOfGroupsReset,
            VLCLibraryModelAudioMediaItemDeleted, VLCLibraryModelVideoMediaItemDeleted,
            VLCLibraryModelAlbumDeleted, VLCLibraryModelArtistDeleted, VLCLibraryModelGenreDeleted,
            VLCLibraryModelGroupDeleted, VLCLibraryModelPlaylistDeleted, VLCLibraryModelShowDeleted,
            VLCLibraryModelAudioMediaItemUpdated, VLCLibraryModelVideoMediaItemUpdated,
            VLCLibraryModelAlbumUpdated, VLCLibraryModelArtistUpdated, VLCLibraryModelGenreUpdated,
            VLCLibraryModelGroupUpdated, VLCLibraryModelPlaylistUpdated, VLCLibraryModelShowUpdated,
            VLCLibraryModelDiscoveryStarted, VLCLibraryModelDiscoveryCompleted, VLCLibraryModelDiscoveryFailed,
        ];
        __weak typeof(self) weakSelf = self;
        for (NSString *name in names)
            [_observers addObject:[NSNotificationCenter.defaultCenter addObserverForName:name object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                    [weakSelf noteChange:note.name];
                }]];
    }
    return self;
}

- (void)dealloc
{
    for (id observer in _observers)
        [NSNotificationCenter.defaultCenter removeObserver:observer];
}

/* A scan posts thousands of updates; one callback per run loop turn. */
- (void)noteChange:(NSString *)name
{
    if ([name isEqualToString:VLCLibraryModelDiscoveryStarted])
        _scanning = YES;
    else if ([name isEqualToString:VLCLibraryModelDiscoveryCompleted] || [name isEqualToString:VLCLibraryModelDiscoveryFailed])
        _scanning = NO;
    if (_changePending)
        return;
    _changePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_changePending = NO;
        if (self.libraryDidChange)
            self.libraryDidChange();
    });
}

#pragma mark - Lists

- (NSArray<MacLCBridgeLibraryMedia *> *)media:(NSArray<VLCMediaLibraryMediaItem *> *)items
{
    NSDictionary<NSNumber *, NSString *> * const artists = self.model.artistDict;
    NSMutableArray<MacLCBridgeLibraryMedia *> * const result = [NSMutableArray arrayWithCapacity:items.count];
    for (VLCMediaLibraryMediaItem *item in items) {
        NSString * const artist = item.mediaType == VLC_ML_MEDIA_TYPE_AUDIO ? artists[@(item.artistID)] : nil;
        [result addObject:[[MacLCBridgeLibraryMedia alloc] initWithItem:item artist:artist]];
    }
    return result;
}

- (NSArray<MacLCBridgeLibraryMedia *> *)videos { return [self media:self.model.listOfVideoMedia ?: @[]]; }
- (NSArray<MacLCBridgeLibraryMedia *> *)songs { return [self media:self.model.listOfAudioMedia ?: @[]]; }
- (NSArray<MacLCBridgeLibraryMedia *> *)recentSongs { return [self media:self.model.listOfRecentAudioMedia ?: @[]]; }

- (NSArray<MacLCBridgeLibraryMedia *> *)recentVideos
{
    NSPredicate * const video = [NSPredicate predicateWithBlock:^BOOL(VLCMediaLibraryMediaItem *item, NSDictionary *bindings) {
        return item.mediaType == VLC_ML_MEDIA_TYPE_VIDEO;
    }];
    return [self media:[self.model.listOfRecentMedia ?: @[] filteredArrayUsingPredicate:video]];
}

- (NSArray<MacLCBridgeLibraryGroup *> *)shows
{
    NSMutableArray * const result = [NSMutableArray array];
    for (VLCMediaLibraryShow *show in self.model.listOfShows ?: @[])
        [result addObject:[[MacLCBridgeLibraryGroup alloc] initWithItem:show kind:MacLCBridgeGroupKindShow
            subtitle:show.seasonCount > 0 ? [NSString stringWithFormat:@"%u seasons", show.seasonCount] : nil
            count:show.episodeCount duration:0 year:show.releaseYear]];
    return result;
}

- (NSArray<MacLCBridgeLibraryGroup *> *)videoGroups
{
    NSMutableArray * const result = [NSMutableArray array];
    for (VLCMediaLibraryGroup *group in self.model.listOfGroups ?: @[])
        [result addObject:[[MacLCBridgeLibraryGroup alloc] initWithItem:group kind:MacLCBridgeGroupKindVideoGroup
            subtitle:nil count:(NSInteger)group.mediaItems.count duration:0 year:0]];
    return result;
}

- (NSArray<MacLCBridgeLibraryGroup *> *)albums
{
    NSMutableArray * const result = [NSMutableArray array];
    for (VLCMediaLibraryAlbum *album in self.model.listOfAlbums ?: @[])
        [result addObject:[[MacLCBridgeLibraryGroup alloc] initWithItem:album kind:MacLCBridgeGroupKindAlbum
            subtitle:album.artistName count:album.numberOfTracks duration:album.duration year:album.year]];
    return result;
}

- (NSArray<MacLCBridgeLibraryGroup *> *)artists
{
    NSMutableArray * const result = [NSMutableArray array];
    for (VLCMediaLibraryArtist *artist in self.model.listOfArtists ?: @[])
        [result addObject:[[MacLCBridgeLibraryGroup alloc] initWithItem:artist kind:MacLCBridgeGroupKindArtist
            subtitle:nil count:artist.numberOfTracks duration:0 year:0]];
    return result;
}

- (NSArray<MacLCBridgeLibraryGroup *> *)genres
{
    NSMutableArray * const result = [NSMutableArray array];
    for (VLCMediaLibraryGenre *genre in self.model.listOfGenres ?: @[])
        [result addObject:[[MacLCBridgeLibraryGroup alloc] initWithItem:genre kind:MacLCBridgeGroupKindGenre
            subtitle:nil count:genre.numberOfTracks duration:0 year:0]];
    return result;
}

- (NSArray<MacLCBridgeLibraryGroup *> *)playlists
{
    NSMutableArray * const result = [NSMutableArray array];
    for (VLCMediaLibraryPlaylist *playlist in [self.model listOfPlaylistsOfType:VLC_ML_PLAYLIST_TYPE_ALL] ?: @[])
        [result addObject:[[MacLCBridgeLibraryGroup alloc] initWithItem:playlist kind:MacLCBridgeGroupKindPlaylist
            subtitle:nil count:playlist.numberOfMedia duration:playlist.duration year:0]];
    return result;
}

- (NSArray<NSURL *> *)folders
{
    NSMutableArray<NSURL *> * const result = [NSMutableArray array];
    for (VLCMediaLibraryEntryPoint *entryPoint in self.model.listOfMonitoredFolders ?: @[]) {
        NSURL * const URL = URLFromMRL(entryPoint.MRL);
        if (URL != nil)
            [result addObject:URL];
    }
    return result;
}

- (NSArray<MacLCBridgeLibraryMedia *> *)itemsInGroupOfKind:(MacLCBridgeGroupKind)kind libraryID:(int64_t)libraryID
{
    id<VLCMediaLibraryItemProtocol> group = nil;
    switch (kind) {
        case MacLCBridgeGroupKindAlbum: group = [VLCMediaLibraryAlbum albumWithID:libraryID]; break;
        case MacLCBridgeGroupKindArtist: group = [VLCMediaLibraryArtist artistWithID:libraryID]; break;
        case MacLCBridgeGroupKindGenre: group = [VLCMediaLibraryGenre genreWithID:libraryID]; break;
        case MacLCBridgeGroupKindShow: group = [VLCMediaLibraryShow showWithLibraryId:libraryID]; break;
        case MacLCBridgeGroupKindPlaylist: group = [VLCMediaLibraryPlaylist playlistForLibraryID:libraryID]; break;
        case MacLCBridgeGroupKindVideoGroup: group = [VLCMediaLibraryGroup groupWithID:libraryID]; break;
    }
    return group ? [self media:group.mediaItems ?: @[]] : @[];
}

#pragma mark - Actions

- (void)reloadFolders
{
    for (NSURL *URL in self.folders)
        [VLCMain.sharedInstance.libraryController reloadFolderWithFileURL:URL];
}

- (void)addFolder:(NSURL *)URL { [VLCMain.sharedInstance.libraryController addFolderWithFileURL:URL]; }
- (void)removeFolder:(NSURL *)URL { [VLCMain.sharedInstance.libraryController removeFolderWithFileURL:URL]; }

- (void)setFavorite:(BOOL)favorite forMedia:(int64_t)libraryID
{
    [[VLCMediaLibraryMediaItem mediaItemForLibraryID:libraryID] setFavorite:favorite];
}

- (void)trashMedia:(NSArray<NSNumber *> *)libraryIDs
{
    for (NSNumber *libraryID in libraryIDs) {
        VLCMediaLibraryMediaItem * const item = [VLCMediaLibraryMediaItem mediaItemForLibraryID:libraryID.longLongValue];
        if (item.isFileBacked)
            [item moveToTrash];
    }
}

- (void)setWatched:(BOOL)watched forMedia:(int64_t)libraryID
{
    vlc_medialibrary_t * const ml = getMediaLibrary();
    if (ml != NULL)
        vlc_ml_media_set_played(ml, libraryID, watched);
}

static int64_t *IDArray(NSArray<NSNumber *> *libraryIDs)
{
    int64_t * const ids = calloc(MAX(libraryIDs.count, 1u), sizeof(int64_t));
    if (ids != NULL)
        for (NSUInteger i = 0; i < libraryIDs.count; i++)
            ids[i] = libraryIDs[i].longLongValue;
    return ids;
}

- (void)createPlaylistNamed:(NSString *)name withMedia:(NSArray<NSNumber *> *)libraryIDs
{
    vlc_medialibrary_t * const ml = getMediaLibrary();
    if (ml == NULL || name.length == 0)
        return;
    vlc_ml_playlist_t * const playlist = vlc_ml_playlist_create(ml, name.UTF8String);
    if (playlist == NULL)
        return;
    if (libraryIDs.count > 0) {
        int64_t * const ids = IDArray(libraryIDs);
        if (ids != NULL)
            vlc_ml_playlist_append(ml, playlist->i_id, ids, libraryIDs.count);
        free(ids);
    }
    vlc_ml_playlist_release(playlist);
}

- (void)appendMedia:(NSArray<NSNumber *> *)libraryIDs toPlaylist:(int64_t)playlistID
{
    vlc_medialibrary_t * const ml = getMediaLibrary();
    if (ml == NULL || libraryIDs.count == 0)
        return;
    int64_t * const ids = IDArray(libraryIDs);
    if (ids != NULL)
        vlc_ml_playlist_append(ml, playlistID, ids, libraryIDs.count);
    free(ids);
}

- (void)renamePlaylist:(int64_t)playlistID to:(NSString *)name
{
    vlc_medialibrary_t * const ml = getMediaLibrary();
    if (ml != NULL && name.length > 0)
        vlc_ml_playlist_rename(ml, playlistID, name.UTF8String);
}

- (void)deletePlaylist:(int64_t)playlistID
{
    vlc_medialibrary_t * const ml = getMediaLibrary();
    if (ml != NULL)
        vlc_ml_playlist_delete(ml, playlistID);
}

@end

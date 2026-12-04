/*****************************************************************************
 * MacLCLibraryBridge.h: the media library, for Swift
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

/* VLCLibraryModel and the media library's playlist, favourite and folder
 * calls with Foundation types only (Swift imports this header without the
 * core's headers). MacLCPluginLibraryBackend reads it into LibraryStore. */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MacLCBridgeLibraryMedia : NSObject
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

typedef NS_ENUM(NSInteger, MacLCBridgeGroupKind) {
    MacLCBridgeGroupKindAlbum,
    MacLCBridgeGroupKindArtist,
    MacLCBridgeGroupKindGenre,
    MacLCBridgeGroupKindShow,
    MacLCBridgeGroupKindPlaylist,
    MacLCBridgeGroupKindVideoGroup,
};

@interface MacLCBridgeLibraryGroup : NSObject
@property (readonly) MacLCBridgeGroupKind kind;
@property (readonly) int64_t libraryID;
@property (readonly, copy) NSString *title;
@property (readonly, copy, nullable) NSString *subtitle;
@property (readonly, copy, nullable) NSURL *artworkURL;
@property (readonly) NSInteger itemCount;
/// Microseconds; 0 when unknown.
@property (readonly) int64_t duration;
@property (readonly) NSInteger year;
@end

@interface MacLCLibraryBridge : NSObject

/// NO when the media library is off in this build or these settings.
@property (readonly) BOOL available;
/// Called on the main thread after the library changed (coalesced).
@property (nonatomic, copy, nullable) void (^libraryDidChange)(void);
@property (readonly) BOOL scanning;

@property (readonly) NSArray<MacLCBridgeLibraryMedia *> *videos;
@property (readonly) NSArray<MacLCBridgeLibraryMedia *> *recentVideos;
@property (readonly) NSArray<MacLCBridgeLibraryMedia *> *songs;
@property (readonly) NSArray<MacLCBridgeLibraryMedia *> *recentSongs;
@property (readonly) NSArray<MacLCBridgeLibraryGroup *> *shows;
@property (readonly) NSArray<MacLCBridgeLibraryGroup *> *videoGroups;
@property (readonly) NSArray<MacLCBridgeLibraryGroup *> *albums;
@property (readonly) NSArray<MacLCBridgeLibraryGroup *> *artists;
@property (readonly) NSArray<MacLCBridgeLibraryGroup *> *genres;
@property (readonly) NSArray<MacLCBridgeLibraryGroup *> *playlists;
@property (readonly) NSArray<NSURL *> *folders;

- (NSArray<MacLCBridgeLibraryMedia *> *)itemsInGroupOfKind:(MacLCBridgeGroupKind)kind libraryID:(int64_t)libraryID
    NS_SWIFT_NAME(items(inGroupOf:libraryID:));

- (void)reloadFolders;
- (void)addFolder:(NSURL *)URL;
- (void)removeFolder:(NSURL *)URL;
- (void)setFavorite:(BOOL)favorite forMedia:(int64_t)libraryID;
/// Moves the files to the Trash (recoverable), as the library's own Delete does.
- (void)trashMedia:(NSArray<NSNumber *> *)libraryIDs;
- (void)setWatched:(BOOL)watched forMedia:(int64_t)libraryID;
- (void)createPlaylistNamed:(NSString *)name withMedia:(NSArray<NSNumber *> *)libraryIDs;
- (void)appendMedia:(NSArray<NSNumber *> *)libraryIDs toPlaylist:(int64_t)playlistID;
- (void)renamePlaylist:(int64_t)playlistID to:(NSString *)name;
- (void)deletePlaylist:(int64_t)playlistID;

@end

NS_ASSUME_NONNULL_END

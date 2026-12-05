/*****************************************************************************
 * MacLCWatchComponents.h: Watch image cache and facts formatting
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

#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Images

/// Cancels one image load; a cancelled load never calls its completion.
@interface MacLCWatchImageRequest : NSObject
- (void)cancel;
@end

/// Remote pictures (posters, backgrounds, logos, stills), downloaded with
/// NSURLSession, decoded and downsampled off the main thread
/// (CGImageSourceCreateThumbnailAtIndex) to the drawn size in pixels, kept in
/// an NSCache keyed by URL + pixel size (cost = bytes, limit 200 MB).
@interface MacLCWatchImageCache : NSObject
@property (class, readonly) MacLCWatchImageCache *sharedCache;
/// The cached image right away (completion not called), or nil and the
/// completion later on the main queue (image nil on failure).
/// pointSize: the size drawn, in points; scale: the backing scale factor.
- (nullable NSImage *)imageForURL:(NSURL *)url
                        pointSize:(NSSize)pointSize
                            scale:(CGFloat)scale
                          request:(MacLCWatchImageRequest * _Nullable * _Nullable)outRequest
                       completion:(void (^)(NSImage * _Nullable image))completion;
@end

/// "Movie · Drama · Crime · 2026 · ★ 7.8": type ("Movie", "TV Show", else the
/// capitalised type), the first two genres, releaseInfo, rating.
NSString *MacLCWatchFactsLine(NSString *type,
                              NSArray<NSString *> *genres,
                              NSString * _Nullable releaseInfo,
                              NSString * _Nullable imdbRating);

NS_ASSUME_NONNULL_END

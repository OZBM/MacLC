/*****************************************************************************
 * MacLCTimelinePreviews.h: timeline scrub thumbnail previews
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

#import <Cocoa/Cocoa.h>

#import <vlc_tick.h>

NS_ASSUME_NONNULL_BEGIN

@interface MacLCTimelinePreviews : NSObject

+ (instancetype)sharedPreviews;

+ (vlc_tick_t)stepForDuration:(vlc_tick_t)duration;
+ (int64_t)bucketForTime:(vlc_tick_t)time duration:(vlc_tick_t)duration;

- (nullable NSImage *)previewNearTime:(vlc_tick_t)time
                             duration:(vlc_tick_t)duration
                           completion:(void (^)(NSImage *image, vlc_tick_t time))completion;

@end

NS_ASSUME_NONNULL_END

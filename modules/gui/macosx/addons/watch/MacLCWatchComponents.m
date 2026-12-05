/*****************************************************************************
 * MacLCWatchComponents.m: Watch image cache and facts formatting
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

#import "addons/watch/MacLCWatchComponents.h"

#import <ImageIO/ImageIO.h>

#import <vlc_common.h>

#import "extensions/NSString+Helpers.h"

#pragma mark - Facts Line

NSString *MacLCWatchFactsLine(NSString *type,
                              NSArray<NSString *> *genres,
                              NSString * _Nullable releaseInfo,
                              NSString * _Nullable imdbRating)
{
    NSMutableArray<NSString *> * const parts = [NSMutableArray array];

    if (type.length > 0) {
        NSString * const lower = type.lowercaseString;
        if ([lower isEqualToString:@"movie"]) {
            [parts addObject:_NS("Movie")];
        } else if ([lower isEqualToString:@"series"]) {
            [parts addObject:_NS("TV Show")];
        } else {
            [parts addObject:type.capitalizedString];
        }
    }

    if (genres.count > 0 && genres[0].length > 0) {
        [parts addObject:genres[0]];
    }
    if (genres.count > 1 && genres[1].length > 0) {
        [parts addObject:genres[1]];
    }

    if (releaseInfo.length > 0) {
        [parts addObject:releaseInfo];
    }

    if (imdbRating.length > 0) {
        if ([imdbRating containsString:@"★"]) {
            [parts addObject:imdbRating];
        } else {
            [parts addObject:[NSString stringWithFormat:@"★ %@", imdbRating]];
        }
    }

    return [parts componentsJoinedByString:@" · "];
}

#pragma mark - Images

@interface MacLCWatchImageRequest ()
@property (atomic, getter=isCancelled) BOOL cancelled;
@property (nonatomic, strong, nullable) NSURLSessionTask *task;
@property (nonatomic, copy, nullable) void (^completion)(NSImage * _Nullable);
@end

@implementation MacLCWatchImageRequest

- (void)cancel
{
    @synchronized (self) {
        _cancelled = YES;
        [_task cancel];
        _task = nil;
        _completion = nil;
    }
}

@end

@interface MacLCWatchImageCache ()
{
    NSCache<NSString *, NSImage *> *_cache;
    NSURLSession *_session;
}
@end

@implementation MacLCWatchImageCache

+ (MacLCWatchImageCache *)sharedCache
{
    static MacLCWatchImageCache *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[self alloc] init];
    });
    return sharedInstance;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _cache = [[NSCache alloc] init];
        _cache.totalCostLimit = 200 * 1024 * 1024; // 200 MB
        NSURLSessionConfiguration * const config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;
        config.timeoutIntervalForRequest = 20.0;
        _session = [NSURLSession sessionWithConfiguration:config];
    }
    return self;
}

- (nullable NSImage *)imageForURL:(NSURL *)url
                        pointSize:(NSSize)pointSize
                            scale:(CGFloat)scale
                          request:(MacLCWatchImageRequest * _Nullable * _Nullable)outRequest
                       completion:(void (^)(NSImage * _Nullable image))completion
{
    if (url == nil) {
        if (outRequest != NULL) {
            *outRequest = nil;
        }
        return nil;
    }

    const CGFloat effectiveScale = scale > 0.0 ? scale : 2.0;
    const CGFloat pixelWidth = ceil(pointSize.width * effectiveScale);
    const CGFloat pixelHeight = ceil(pointSize.height * effectiveScale);
    NSString * const cacheKey = [NSString stringWithFormat:@"%@#%.0fx%.0f", url.absoluteString, pixelWidth, pixelHeight];

    NSImage * const cached = [_cache objectForKey:cacheKey];
    if (cached != nil) {
        if (outRequest != NULL) {
            *outRequest = nil;
        }
        return cached;
    }

    MacLCWatchImageRequest * const request = [[MacLCWatchImageRequest alloc] init];
    request.completion = completion;
    if (outRequest != NULL) {
        *outRequest = request;
    }

    void (^deliver)(NSImage * _Nullable) = ^(NSImage * _Nullable image) {
        dispatch_async(dispatch_get_main_queue(), ^{
            void (^comp)(NSImage *) = nil;
            @synchronized (request) {
                if (!request.isCancelled) {
                    comp = request.completion;
                    request.completion = nil;
                }
            }
            if (comp != nil) {
                comp(image);
            }
        });
    };

    void (^decodeBlock)(NSData * _Nullable) = ^(NSData * _Nullable data) {
        if (request.isCancelled) {
            return;
        }
        if (data == nil || data.length == 0) {
            deliver(nil);
            return;
        }

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (request.isCancelled) {
                return;
            }

            CGImageSourceRef const source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
            if (source == NULL) {
                deliver(nil);
                return;
            }

            const CGFloat maxPixelSize = MAX(pixelWidth, pixelHeight);
            CGImageRef cgImage = NULL;
            if (maxPixelSize > 0.0) {
                NSDictionary * const downsampleOptions = @{
                    (NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                    (NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
                    (NSString *)kCGImageSourceShouldCacheImmediately: @YES,
                    (NSString *)kCGImageSourceThumbnailMaxPixelSize: @(maxPixelSize),
                };
                cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)downsampleOptions);
            }
            if (cgImage == NULL) {
                NSDictionary * const fallbackOptions = @{
                    (NSString *)kCGImageSourceShouldCacheImmediately: @YES,
                };
                cgImage = CGImageSourceCreateImageAtIndex(source, 0, (__bridge CFDictionaryRef)fallbackOptions);
            }
            CFRelease(source);

            if (cgImage == NULL || request.isCancelled) {
                if (cgImage != NULL) {
                    CGImageRelease(cgImage);
                }
                deliver(nil);
                return;
            }

            const CGFloat cgWidth = (CGFloat)CGImageGetWidth(cgImage);
            const CGFloat cgHeight = (CGFloat)CGImageGetHeight(cgImage);
            const NSSize drawnSize = NSMakeSize(cgWidth / effectiveScale, cgHeight / effectiveScale);
            NSImage * const decoded = [[NSImage alloc] initWithCGImage:cgImage size:drawnSize];

            NSUInteger cost = (NSUInteger)(CGImageGetBytesPerRow(cgImage) * CGImageGetHeight(cgImage));
            if (cost == 0) {
                cost = (NSUInteger)(cgWidth * cgHeight * 4);
            }
            CGImageRelease(cgImage);

            [self->_cache setObject:decoded forKey:cacheKey cost:cost];
            deliver(decoded);
        });
    };

    if (url.isFileURL) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (request.isCancelled) {
                return;
            }
            NSData * const fileData = [NSData dataWithContentsOfURL:url options:0 error:nil];
            decodeBlock(fileData);
        });
    } else {
        NSURLSessionDataTask * const task = [_session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *__unused response, NSError *__unused error) {
            decodeBlock(data);
        }];
        @synchronized (request) {
            if (!request.isCancelled) {
                request.task = task;
                [task resume];
            }
        }
    }

    return nil;
}

@end

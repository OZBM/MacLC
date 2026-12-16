/*****************************************************************************
 * MacLCExtrasToolsBridge.m: open options, effects, logs, convert, errors and
 * HDR telemetry, for Swift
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

#import "swiftui/MacLCExtrasToolsBridge.h"

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#import <AVFoundation/AVFoundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>

#include <vlc_common.h>
#include <vlc_aout.h>
#include <vlc_configuration.h>
#include <vlc_dialog.h>
#include <vlc_es.h>
#include <vlc_input_item.h>
#include <vlc_messages.h>
#include <vlc_modules.h>
#include <vlc_player.h>
#include <vlc_url.h>
#include <vlc_variables.h>
#include <vlc_vout.h>

#import "coreinteraction/VLCVideoFilterHelper.h"
#import "extensions/NSString+Helpers.h"
#import "hdr/MacLCDisplayInfo.h"
#import "hdr/MacLCHDRController.h"
#import "hdr/MacLCHDRStreamInfo.h"
#import "hdr/MacLCHDRTypes.h"
#import "hdr/MacLCSDRToHDRState.h"
#import "library/VLCInputItem.h"
#import "main/VLCMain.h"
#import "playqueue/VLCPlayQueueController.h"
#import "playqueue/VLCPlayerController.h"
#import "settings/MacLCConfigSafe.h"
#import "sound/MacLCSoundMode.h"
#import "windows/VLCOpenInputMetadata.h"
#import "windows/video/VLCMainVideoViewController.h"
#import "windows/video/VLCVideoOutputProvider.h"
#import "windows/video/VLCVideoWindowCommon.h"
#import "windows/video/VLCVoutView.h"

static NSString * const kMacLCSoundModeEnabledDefaultsKey = @"MacLCSoundModeEnabled";
static NSString * const kMacLCSoundModePresetDefaultsKey = @"MacLCSoundModePreset";
static NSString * const kMacLCSoundModeIntensitiesDefaultsKey = @"MacLCSoundModeIntensities";
static NSString * const kMacLCSoundModeCustomBandsDefaultsKey = @"MacLCSoundModeCustomBands";
static NSString * const kMacLCAudioApplyOnStartupKey = @"AudioEffectApplyProfileOnStartup";
static NSString * const kMacLCVideoApplyOnStartupKey = @"VideoEffectApplyProfileOnStartup";

#pragma mark - Bridge Data Models

@implementation MacLCBridgeDiscSource
- (instancetype)initWithIdentifier:(NSString *)identifier
                             title:(NSString *)title
                              kind:(MacLCBridgeDiscKind)kind
                               URL:(NSURL *)URL
                        trackCount:(NSInteger)trackCount
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _title = [title copy] ?: @"";
        _kind = kind;
        _URL = [URL copy];
        _trackCount = trackCount;
    }
    return self;
}
@end

@implementation MacLCBridgeCaptureDevice
- (instancetype)initWithIdentifier:(NSString *)identifier
                              name:(NSString *)name
                              kind:(MacLCBridgeCaptureKind)kind
                               URL:(NSURL *)URL
{
    self = [super init];
    if (self) {
        _identifier = [identifier copy];
        _name = [name copy] ?: @"";
        _kind = kind;
        _URL = [URL copy];
    }
    return self;
}
@end

@implementation MacLCBridgeEffectValue
+ (instancetype)boolValue:(BOOL)value
{
    MacLCBridgeEffectValue *obj = [[self alloc] init];
    obj->_kind = MacLCBridgeEffectValueKindBool;
    obj->_boolValue = value;
    obj->_stringValue = @"";
    return obj;
}

+ (instancetype)intValue:(int64_t)value
{
    MacLCBridgeEffectValue *obj = [[self alloc] init];
    obj->_kind = MacLCBridgeEffectValueKindInt;
    obj->_intValue = value;
    obj->_stringValue = @"";
    return obj;
}

+ (instancetype)doubleValue:(double)value
{
    MacLCBridgeEffectValue *obj = [[self alloc] init];
    obj->_kind = MacLCBridgeEffectValueKindDouble;
    obj->_doubleValue = value;
    obj->_stringValue = @"";
    return obj;
}

+ (instancetype)stringValue:(NSString *)value
{
    MacLCBridgeEffectValue *obj = [[self alloc] init];
    obj->_kind = MacLCBridgeEffectValueKindString;
    obj->_stringValue = [value copy] ?: @"";
    return obj;
}
@end

@implementation MacLCBridgeLogEntry
- (instancetype)initWithTimestamp:(NSDate *)timestamp
                            level:(MacLCBridgeLogLevel)level
                        component:(NSString *)component
                          message:(NSString *)message
                     functionName:(nullable NSString *)functionName
                         location:(nullable NSString *)location
{
    self = [super init];
    if (self) {
        _timestamp = timestamp;
        _level = level;
        _component = [component copy] ?: @"main";
        _message = [message copy] ?: @"";
        _functionName = [functionName copy];
        _location = [location copy];
    }
    return self;
}
@end

@implementation MacLCBridgeHDRTelemetry
- (instancetype)initWithDisplayName:(NSString *)displayName
                        supportsHDR:(BOOL)supportsHDR
                    currentHeadroom:(double)currentHeadroom
                        maxHeadroom:(double)maxHeadroom
                       activeEngine:(NSString *)activeEngine
                     playbackStatus:(NSString *)playbackStatus
{
    self = [super init];
    if (self) {
        _displayName = [displayName copy] ?: @"Connected Display";
        _supportsHDR = supportsHDR;
        _currentHeadroom = currentHeadroom;
        _maxHeadroom = maxHeadroom;
        _activeEngine = [activeEngine copy] ?: @"Native";
        _playbackStatus = [playbackStatus copy] ?: @"No video currently playing";
    }
    return self;
}
@end

#pragma mark - Conversion Job Context

@interface MacLCConvertJob : NSObject
@property (nonatomic, weak) MacLCExtrasToolsBridge *bridge;
@property (nonatomic) NSUInteger jobID;
@property (nonatomic, nullable) NSURL *outputURL;
@property (nonatomic, copy) NSString *profileName;
@property (nonatomic) vlc_player_t *player;
@property (nonatomic) vlc_player_listener_id *listener;
@property (nonatomic) BOOL sawActive;
@property (nonatomic) BOOL hadError;
@property (nonatomic) BOOL cancelled;
@property (nonatomic) BOOL finished;
@end

@implementation MacLCConvertJob
@end

#pragma mark - Helpers

static BOOL MacLCFilterListContains(const char * _Nullable list, const char *name)
{
    if (list == NULL || *list == '\0' || name == NULL || *name == '\0')
        return NO;
    NSString * const raw = [NSString stringWithUTF8String:list];
    NSString * const needle = [NSString stringWithUTF8String:name];
    if (raw == nil || needle == nil)
        return NO;
    for (NSString *token in [raw componentsSeparatedByString:@":"]) {
        if ([token isEqualToString:needle])
            return YES;
    }
    return NO;
}

static const char * _Nullable MacLCVideoFilterTypeForModule(const char *psz_name)
{
    module_t *p_obj = module_find(psz_name);
    if (p_obj == NULL)
        return NULL;
    if (module_provides(p_obj, "video splitter"))
        return "video-splitter";
    if (module_provides(p_obj, "video filter"))
        return "video-filter";
    if (module_provides(p_obj, "sub source"))
        return "sub-source";
    if (module_provides(p_obj, "sub filter"))
        return "sub-filter";
    return NULL;
}

static NSURL * _Nullable MacLCURLWithSchemeAndPath(NSString *scheme, NSString *path)
{
    if (path.length == 0)
        return nil;
    NSString * const raw = [NSString stringWithFormat:@"%@://%@", scheme, path];
    NSURL *url = [NSURL URLWithString:raw];
    if (url != nil)
        return url;
    NSString * const encoded = [path stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    return encoded ? [NSURL URLWithString:[NSString stringWithFormat:@"%@://%@", scheme, encoded]] : nil;
}

static NSArray<AVCaptureDevice *> *MacLCCaptureDevicesForMediaType(AVMediaType mediaType)
{
    NSArray<AVCaptureDeviceType> * const types = @[
        AVCaptureDeviceTypeBuiltInWideAngleCamera,
        AVCaptureDeviceTypeExternal,
        AVCaptureDeviceTypeMicrophone,
        AVCaptureDeviceTypeContinuityCamera,
        AVCaptureDeviceTypeDeskViewCamera,
    ];
    AVCaptureDeviceDiscoverySession * const session =
        [AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:types
                                                               mediaType:nil
                                                                position:AVCaptureDevicePositionUnspecified];
    NSPredicate * const predicate = [NSPredicate predicateWithBlock:^BOOL(AVCaptureDevice *device, NSDictionary * __unused bindings) {
        return [device hasMediaType:mediaType] || [device hasMediaType:AVMediaTypeMuxed];
    }];
    return [session.devices filteredArrayUsingPredicate:predicate];
}

static MacLCBridgeLogLevel MacLCMapLogLevel(int vlcType)
{
    switch (vlcType) {
        case VLC_MSG_ERR:  return MacLCBridgeLogLevelError;
        case VLC_MSG_WARN: return MacLCBridgeLogLevelWarning;
        case VLC_MSG_INFO: return MacLCBridgeLogLevelInfo;
        default:           return MacLCBridgeLogLevelDebug;
    }
}

#pragma mark - Bridge Implementation

@interface MacLCExtrasToolsBridge ()
- (void)enqueueLogEntry:(MacLCBridgeLogEntry *)entry;
- (void)handleCoreErrorWithTitle:(NSString *)title message:(NSString *)message;
- (void)handleConvertJob:(MacLCConvertJob *)job stateChanged:(enum vlc_player_state)state;
- (void)handleConvertJob:(MacLCConvertJob *)job errorChanged:(enum vlc_player_error)error;
- (void)handleConvertJob:(MacLCConvertJob *)job positionChanged:(double)position;
@end

static void MacLCBridgeLogCallback(void *data, int type, const vlc_log_t *item, const char *format, va_list ap)
{
    @autoreleasepool {
        if (data == NULL || item == NULL)
            return;
        char *msg = NULL;
        if (vasprintf(&msg, format, ap) == -1 || msg == NULL)
            return;

        NSString * const rawMessage = [NSString stringWithUTF8String:msg] ?: @"";
        free(msg);
        NSString * const cleanMessage = VLCSubstituteBrandNames(rawMessage) ?: rawMessage;
        NSString * const component = item->psz_module ? ([NSString stringWithUTF8String:item->psz_module] ?: @"main") : @"main";
        NSString * const functionName = item->func ? [NSString stringWithUTF8String:item->func] : nil;
        NSString * const location = item->file ? [NSString stringWithFormat:@"%s:%i", item->file, item->line] : nil;

        MacLCBridgeLogEntry * const entry =
            [[MacLCBridgeLogEntry alloc] initWithTimestamp:[NSDate date]
                                                     level:MacLCMapLogLevel(type)
                                                 component:component
                                                   message:cleanMessage
                                              functionName:functionName
                                                  location:location];
        MacLCExtrasToolsBridge * const bridge = (__bridge MacLCExtrasToolsBridge *)data;
        [bridge enqueueLogEntry:entry];
    }
}

static const struct vlc_logger_operations kMacLCBridgeLogOps = {
    MacLCBridgeLogCallback,
    NULL,
};

static void MacLCBridgeErrorCallback(void *data, const char *psz_title, const char *psz_text)
{
    @autoreleasepool {
        if (data == NULL)
            return;
        MacLCExtrasToolsBridge * const bridge = (__bridge MacLCExtrasToolsBridge *)data;
        NSString * const title = VLCSubstituteBrandNames(toNSStr(psz_title)) ?: @"Playback error";
        NSString * const message = VLCSubstituteBrandNames(toNSStr(psz_text)) ?: @"";
        dispatch_async(dispatch_get_main_queue(), ^{
            [bridge handleCoreErrorWithTitle:title message:message];
        });
    }
}

static void MacLCConvertOnStateChanged(vlc_player_t * __unused player, enum vlc_player_state newState, void *data)
{
    @autoreleasepool {
        MacLCConvertJob * const job = (__bridge MacLCConvertJob *)data;
        dispatch_async(dispatch_get_main_queue(), ^{
            [job.bridge handleConvertJob:job stateChanged:newState];
        });
    }
}

static void MacLCConvertOnErrorChanged(vlc_player_t * __unused player, enum vlc_player_error error, void *data)
{
    @autoreleasepool {
        MacLCConvertJob * const job = (__bridge MacLCConvertJob *)data;
        dispatch_async(dispatch_get_main_queue(), ^{
            [job.bridge handleConvertJob:job errorChanged:error];
        });
    }
}

static void MacLCConvertOnPositionChanged(vlc_player_t * __unused player, vlc_tick_t __unused newTime, double newPos, void *data)
{
    @autoreleasepool {
        MacLCConvertJob * const job = (__bridge MacLCConvertJob *)data;
        dispatch_async(dispatch_get_main_queue(), ^{
            [job.bridge handleConvertJob:job positionChanged:newPos];
        });
    }
}

static const struct vlc_player_cbs kMacLCConvertPlayerCallbacks = {
    .on_state_changed = MacLCConvertOnStateChanged,
    .on_error_changed = MacLCConvertOnErrorChanged,
    .on_position_changed = MacLCConvertOnPositionChanged,
};

@implementation MacLCExtrasToolsBridge
{
    NSMutableArray<id> *_observers;
    NSMutableArray<id> *_workspaceObservers;

    // Logging
    NSMutableArray<MacLCBridgeLogEntry *> *_logBuffer;
    NSTimer *_logFlushTimer;
    BOOL _isLogging;

    // Errors
    BOOL _observingErrors;

    // Effects & HDR coalescing
    BOOL _effectsChangePending;
    BOOL _hdrChangePending;
    BOOL _terminating;

    // Disc scan
    dispatch_queue_t _deviceScanQueue;
    NSUInteger _deviceScanGeneration;

    // Convert & Save
    dispatch_queue_t _convertTeardownQueue;
    MacLCConvertJob *_activeConvertJob;
    NSUInteger _nextConvertJobID;
}

- (VLCPlayQueueController *)playQueue { return VLCMain.sharedInstance.playQueueController; }
- (VLCPlayerController *)player { return self.playQueue.playerController; }

- (instancetype)init
{
    self = [super init];
    if (self) {
        _observers = [NSMutableArray array];
        _workspaceObservers = [NSMutableArray array];
        _logBuffer = [NSMutableArray arrayWithCapacity:128];
        _deviceScanQueue = dispatch_queue_create("studio.hazen.maclc.device-scan", DISPATCH_QUEUE_SERIAL);
        _convertTeardownQueue = dispatch_queue_create("studio.hazen.maclc.convert-teardown", DISPATCH_QUEUE_SERIAL);

        NSNotificationCenter * const center = NSNotificationCenter.defaultCenter;
        __weak typeof(self) weakSelf = self;

        [_observers addObject:[center addObserverForName:NSApplicationWillTerminateNotification
                                                  object:nil
                                                   queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification * __unused note) {
            [weakSelf shutdownForTermination];
        }]];

        NSArray<NSString *> * const effectNotifications = @[
            VLCPlayerCurrentMediaItemChanged,
            VLCPlayerSubtitlesFPSChanged,
            VLCPlayerListOfVideoOutputThreadsChanged,
            MacLCSoundModeDidChangeNotification,
        ];
        for (NSString *name in effectNotifications) {
            [_observers addObject:[center addObserverForName:name
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification * __unused note) {
                [weakSelf scheduleEffectsChange];
            }]];
        }

        NSArray<NSString *> * const hdrNotifications = @[
            MacLCHDRStateDidChangeNotification,
            MacLCSDRToHDRStateDidChangeNotification,
            NSApplicationDidChangeScreenParametersNotification,
            NSWindowDidChangeScreenNotification,
            VLCPlayerCurrentMediaItemChanged,
            VLCPlayerStateChanged,
            VLCPlayerListOfVideoOutputThreadsChanged,
        ];
        for (NSString *name in hdrNotifications) {
            [_observers addObject:[center addObserverForName:name
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification * __unused note) {
                [weakSelf scheduleHDRChange];
            }]];
        }

        NSNotificationCenter * const wsCenter = NSWorkspace.sharedWorkspace.notificationCenter;
        for (NSString *name in @[NSWorkspaceDidMountNotification, NSWorkspaceDidUnmountNotification]) {
            [_workspaceObservers addObject:[wsCenter addObserverForName:name
                                                                 object:nil
                                                                  queue:NSOperationQueue.mainQueue
                                                             usingBlock:^(NSNotification * __unused note) {
                [weakSelf refreshDevices];
            }]];
        }
    }
    return self;
}

- (void)dealloc
{
    for (id obs in _observers)
        [NSNotificationCenter.defaultCenter removeObserver:obs];
    for (id obs in _workspaceObservers)
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:obs];
    [self shutdownForTermination];
}

- (void)shutdownForTermination
{
    _terminating = YES;
    for (id obs in _observers)
        [NSNotificationCenter.defaultCenter removeObserver:obs];
    [_observers removeAllObjects];
    for (id obs in _workspaceObservers)
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:obs];
    [_workspaceObservers removeAllObjects];
    [self stopLogging];
    [self unregisterErrorCallback];
    if (_activeConvertJob != nil) {
        MacLCConvertJob * const job = _activeConvertJob;
        job.cancelled = YES;
        job.finished = YES;
        _activeConvertJob = nil;
        [self tearDownConvertJob:job];
    }
}

#pragma mark - Open Media (Devices & Options)

- (void)refreshDevices
{
    NSArray<MacLCBridgeCaptureDevice *> * const captureDevices = [self enumerateCaptureDevices];
    const NSUInteger generation = ++_deviceScanGeneration;

    __weak typeof(self) weakSelf = self;
    dispatch_async(_deviceScanQueue, ^{
        NSArray<MacLCBridgeDiscSource *> * const discs = [self scanMountedOpticalDiscs];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(self) strongSelf = weakSelf;
            if (strongSelf == nil || strongSelf->_deviceScanGeneration != generation)
                return;
            if (strongSelf.devicesDidChange)
                strongSelf.devicesDidChange(discs, captureDevices);
        });
    });
}

- (NSArray<MacLCBridgeCaptureDevice *> *)enumerateCaptureDevices
{
    NSMutableArray<MacLCBridgeCaptureDevice *> * const result = [NSMutableArray array];

    for (AVCaptureDevice *device in MacLCCaptureDevicesForMediaType(AVMediaTypeVideo)) {
        NSString * const uid = [device.uniqueID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSURL * const url = MacLCURLWithSchemeAndPath(@"avcapture", uid);
        if (uid.length == 0 || url == nil)
            continue;
        [result addObject:[[MacLCBridgeCaptureDevice alloc] initWithIdentifier:uid
                                                                          name:device.localizedName
                                                                          kind:MacLCBridgeCaptureKindVideo
                                                                           URL:url]];
    }

    for (AVCaptureDevice *device in MacLCCaptureDevicesForMediaType(AVMediaTypeAudio)) {
        NSString * const uid = [device.uniqueID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSURL * const url = MacLCURLWithSchemeAndPath(@"avaudiocapture", uid);
        if (uid.length == 0 || url == nil)
            continue;
        [result addObject:[[MacLCBridgeCaptureDevice alloc] initWithIdentifier:uid
                                                                          name:device.localizedName
                                                                          kind:MacLCBridgeCaptureKindAudio
                                                                           URL:url]];
    }

    uint32_t displayCount = 0;
    if (CGGetOnlineDisplayList(0, NULL, &displayCount) == kCGErrorSuccess && displayCount > 0) {
        CGDirectDisplayID * const ids = calloc(displayCount, sizeof(CGDirectDisplayID));
        if (ids != NULL) {
            if (CGGetOnlineDisplayList(displayCount, ids, &displayCount) == kCGErrorSuccess) {
                NSURL * const screenURL = [NSURL URLWithString:@"screen://"];
                for (uint32_t i = 0; i < displayCount; i++) {
                    const CGRect bounds = CGDisplayBounds(ids[i]);
                    NSString * const name = [NSString stringWithFormat:@"Screen %u (%d×%d)",
                                             i + 1, (int)bounds.size.width, (int)bounds.size.height];
                    NSString * const identifier = [NSString stringWithFormat:@"screen-%u", ids[i]];
                    if (screenURL != nil) {
                        [result addObject:[[MacLCBridgeCaptureDevice alloc] initWithIdentifier:identifier
                                                                                          name:name
                                                                                          kind:MacLCBridgeCaptureKindScreen
                                                                                           URL:screenURL]];
                    }
                }
            }
            free(ids);
        }
    }

    return result;
}

- (NSArray<MacLCBridgeDiscSource *> *)scanMountedOpticalDiscs
{
    NSFileManager * const fm = NSFileManager.defaultManager;
    NSArray<NSURL *> * const mountURLs =
        [fm mountedVolumeURLsIncludingResourceValuesForKeys:@[NSURLVolumeIsRemovableKey]
                                                    options:NSVolumeEnumerationSkipHiddenVolumes];
    NSMutableArray<MacLCBridgeDiscSource *> * const discs = [NSMutableArray array];

    for (NSURL *mountURL in mountURLs) {
        NSNumber *isRemovable = nil;
        if (![mountURL getResourceValue:&isRemovable forKey:NSURLVolumeIsRemovableKey error:nil] || !isRemovable.boolValue)
            continue;

        NSString *path = mountURL.path;
        if (path.length == 0)
            continue;

        NSString * const type = getVolumeTypeFromMountPath(path);
        if ([type isEqualToString:kVLCMediaUnknown])
            continue;

        if ([type isEqualToString:kVLCMediaBDMVFolder] && [path.lastPathComponent isEqualToString:@"BDMV"]) {
            path = path.stringByDeletingLastPathComponent;
        }

        NSString *devicePath = nil;
        if ([type isEqualToString:kVLCMediaVideoTSFolder] ||
            [type isEqualToString:kVLCMediaBD] ||
            [type isEqualToString:kVLCMediaBDMVFolder]) {
            devicePath = path;
        } else {
            devicePath = getBSDNodeFromMountPath(path);
        }
        if (devicePath.length == 0)
            devicePath = path;

        MacLCBridgeDiscKind kind = MacLCBridgeDiscKindDVD;
        NSURL *discURL = nil;
        NSInteger trackCount = -1;

        if ([type isEqualToString:kVLCMediaDVD] || [type isEqualToString:kVLCMediaVideoTSFolder]) {
            kind = MacLCBridgeDiscKindDVD;
            discURL = MacLCURLWithSchemeAndPath(@"dvdnav", devicePath);
        } else if ([type isEqualToString:kVLCMediaAudioDVD]) {
            kind = MacLCBridgeDiscKindDVD;
            discURL = MacLCURLWithSchemeAndPath(@"dvda", devicePath);
        } else if ([type isEqualToString:kVLCMediaAudioCD]) {
            kind = MacLCBridgeDiscKindAudioCD;
            const NSInteger subpaths = (NSInteger)[fm subpathsOfDirectoryAtPath:path error:NULL].count;
            trackCount = MAX(0, subpaths - 1);
            discURL = MacLCURLWithSchemeAndPath(@"cdda", devicePath);
        } else if ([type isEqualToString:kVLCMediaVCD]) {
            kind = MacLCBridgeDiscKindVCD;
            discURL = MacLCURLWithSchemeAndPath(@"vcd", [NSString stringWithFormat:@"%@#0:0", devicePath]);
        } else if ([type isEqualToString:kVLCMediaSVCD]) {
            kind = MacLCBridgeDiscKindVCD;
            discURL = MacLCURLWithSchemeAndPath(@"vcd", [NSString stringWithFormat:@"%@@0:0", devicePath]);
        } else if ([type isEqualToString:kVLCMediaBD] || [type isEqualToString:kVLCMediaBDMVFolder]) {
            kind = MacLCBridgeDiscKindBluray;
            discURL = MacLCURLWithSchemeAndPath(@"bluray", path);
        }

        if (discURL == nil)
            continue;

        NSString * const title = [fm displayNameAtPath:path] ?: path.lastPathComponent;
        [discs addObject:[[MacLCBridgeDiscSource alloc] initWithIdentifier:devicePath
                                                                     title:title
                                                                      kind:kind
                                                                       URL:discURL
                                                                trackCount:trackCount]];
    }

    return discs;
}

- (void)prepareOpenMediaForURLs:(NSArray<NSURL *> *)URLs
                         titles:(NSArray<NSString *> *)titles
                        options:(NSArray<NSString *> *)playbackOptions
                    treatAsPipe:(BOOL)treatAsPipe
              overrideSubTiming:(BOOL)overrideSubTiming
                       subDelay:(double)subDelaySeconds
                         subFPS:(double)subFPS
{
    if (URLs.count == 0)
        return;

    NSMutableArray<VLCOpenInputMetadata *> * const items = [NSMutableArray arrayWithCapacity:URLs.count];
    [URLs enumerateObjectsUsingBlock:^(NSURL *URL, NSUInteger i, BOOL * __unused stop) {
        NSString *mrl = URL.absoluteString;
        if (treatAsPipe && URL.isFileURL) {
            char *psz_uri = vlc_path2uri(URL.path.UTF8String, "stream");
            if (psz_uri != NULL) {
                mrl = [NSString stringWithUTF8String:psz_uri] ?: mrl;
                free(psz_uri);
            } else if ([mrl hasPrefix:@"file://"]) {
                mrl = [@"stream://" stringByAppendingString:[mrl substringFromIndex:7]];
            }
        }
        VLCOpenInputMetadata * const meta = [[VLCOpenInputMetadata alloc] init];
        meta.MRLString = mrl;
        if (i < titles.count && titles[i].length > 0)
            meta.itemName = titles[i];
        if (playbackOptions.count > 0)
            meta.playbackOptions = playbackOptions;
        [items addObject:meta];
    }];

    VLCPlayQueueController * const queue = self.playQueue;
    [queue clearPlayQueue];
    [queue addPlayQueueItems:items atPosition:(size_t)-1 startPlayback:NO];
    [queue playItemAtIndex:0];

    if (overrideSubTiming) {
        VLCPlayerController * const player = self.player;
        player.subtitlesDelay = vlc_tick_from_sec(subDelaySeconds);
        if (subFPS > 0)
            player.subtitlesFPS = (float)subFPS;
    }
}

#pragma mark - Effects (Live Audio, Video, Sync & Sound Mode)

- (void)scheduleEffectsChange
{
    if (_terminating || _effectsChangePending || getIntf() == NULL)
        return;
    _effectsChangePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_effectsChangePending = NO;
        if (self->_terminating || getIntf() == NULL)
            return;
        if (self.effectsDidChange)
            self.effectsDidChange();
    });
}

+ (NSSet<NSString *> *)audioFilterNames
{
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[
            @"compressor", @"spatializer", @"headphone", @"normvol", @"karaoke",
            @"scaletempo", @"stereo_widen", @"scaletempo_pitch", @"stereo_pan",
        ]];
    });
    return set;
}

+ (NSSet<NSString *> *)audioFloatOptionNames
{
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[
            @"compressor-rms-peak", @"compressor-attack", @"compressor-release",
            @"compressor-threshold", @"compressor-ratio", @"compressor-knee",
            @"compressor-makeup-gain",
            @"spatializer-roomsize", @"spatializer-width", @"spatializer-wet",
            @"spatializer-dry", @"spatializer-damp",
            @"norm-max-level", @"pitch-shift", @"pan-control",
            @"maclc-dialogue-amount",
        ]];
    });
    return set;
}

+ (NSSet<NSString *> *)videoFilterNames
{
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[
            @"sharpen", @"gradfun", @"grain", @"transform", @"magnify", @"puzzle",
            @"colorthres", @"sepia", @"gradient", @"extract", @"invert", @"posterize",
            @"motionblur", @"motiondetect", @"ripple", @"wave", @"psychedelic",
            @"anaglyph", @"marq", @"logo", @"subsdelay", @"clone", @"wall",
        ]];
    });
    return set;
}

+ (NSDictionary<NSString *, NSString *> *)videoPropertyToFilterMap
{
    static NSDictionary<NSString *, NSString *> *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            @"brightness-threshold": @"adjust",
            @"sharpen-sigma": @"sharpen",
            @"gradfun-radius": @"gradfun",
            @"grain-variance": @"grain",
            @"transform-type": @"transform",
            @"puzzle-rows": @"puzzle",
            @"puzzle-cols": @"puzzle",
            @"clone-count": @"clone",
            @"wall-rows": @"wall",
            @"wall-cols": @"wall",
            @"colorthres-color": @"colorthres",
            @"colorthres-saturationthres": @"colorthres",
            @"colorthres-similaritythres": @"colorthres",
            @"sepia-intensity": @"sepia",
            @"gradient-mode": @"gradient",
            @"gradient-color": @"gradient",
            @"gradient-cartoon": @"gradient",
            @"extract-component": @"extract",
            @"posterize-level": @"posterize",
            @"blur-factor": @"motionblur",
            @"marq-marquee": @"marq",
            @"marq-position": @"marq",
            @"logo-file": @"logo",
            @"logo-position": @"logo",
            @"logo-opacity": @"logo",
        };
    });
    return map;
}

+ (NSSet<NSString *> *)cropOptionNames
{
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[@"crop-top", @"crop-bottom", @"crop-left", @"crop-right"]];
    });
    return set;
}

- (nullable MacLCBridgeEffectValue *)effectOptionForName:(NSString *)name
{
    if (_terminating || getIntf() == NULL || name.length == 0)
        return nil;

    NSUserDefaults * const defaults = NSUserDefaults.standardUserDefaults;

    // Startup profile flags
    if ([name isEqualToString:@"audio-effect-apply-on-startup"])
        return [MacLCBridgeEffectValue boolValue:[defaults boolForKey:kMacLCAudioApplyOnStartupKey]];
    if ([name isEqualToString:@"video-effect-apply-on-startup"])
        return [MacLCBridgeEffectValue boolValue:[defaults boolForKey:kMacLCVideoApplyOnStartupKey]];

    // Sound Mode (persisted in UserDefaults in the same format as MacLCSoundMode)
    if ([name isEqualToString:@"sound-mode-enabled"])
        return [MacLCBridgeEffectValue boolValue:[defaults boolForKey:kMacLCSoundModeEnabledDefaultsKey]];
    if ([name isEqualToString:@"sound-mode-preset"]) {
        NSString * const preset = [defaults stringForKey:kMacLCSoundModePresetDefaultsKey];
        return preset.length > 0 ? [MacLCBridgeEffectValue stringValue:preset] : nil;
    }
    if ([name isEqualToString:@"sound-mode-intensity"]) {
        NSString * const preset = [defaults stringForKey:kMacLCSoundModePresetDefaultsKey] ?: @"voice";
        NSDictionary * const intensities = [defaults dictionaryForKey:kMacLCSoundModeIntensitiesDefaultsKey];
        NSNumber * const val = intensities[preset];
        return val != nil ? [MacLCBridgeEffectValue doubleValue:val.doubleValue] : nil;
    }
    if ([name isEqualToString:@"sound-mode-custom-bands"]) {
        NSArray * const saved = [defaults arrayForKey:kMacLCSoundModeCustomBandsDefaultsKey];
        if (saved.count == 10) {
            NSMutableArray<NSString *> * const parts = [NSMutableArray arrayWithCapacity:10];
            for (id item in saved) {
                const float v = [item respondsToSelector:@selector(floatValue)] ? [item floatValue] : 0.0f;
                [parts addObject:[NSString stringWithFormat:@"%.1f", v]];
            }
            return [MacLCBridgeEffectValue stringValue:[parts componentsJoinedByString:@" "]];
        }
        return nil;
    }

    // Track synchronization
    if ([name isEqualToString:@"sub-fps"]) {
        const float fps = self.player.subtitlesFPS;
        return [MacLCBridgeEffectValue doubleValue:(fps > 0.0f ? (double)fps : 1.0)];
    }
    if ([name isEqualToString:@"subsdelay-factor"]) {
        vout_thread_t * const vout = self.player.mainVideoOutputThread;
        if (vout != NULL) {
            var_Create(vout, "subsdelay-factor", VLC_VAR_FLOAT | VLC_VAR_DOINHERIT);
            const float factor = var_GetFloat(vout, "subsdelay-factor");
            vout_Release(vout);
            return [MacLCBridgeEffectValue doubleValue:(double)factor];
        }
        if (MacLCConfigExists("subsdelay-factor"))
            return [MacLCBridgeEffectValue doubleValue:(double)MacLCConfigGetFloat("subsdelay-factor", 0.0f)];
        return nil;
    }

    const char * const cName = name.UTF8String;

    // Audio filter toggles
    if ([[self.class audioFilterNames] containsObject:name]) {
        audio_output_t * const aout = self.player.mainAudioOutput;
        char *psz_filters = NULL;
        if (aout != NULL) {
            psz_filters = var_InheritString(aout, "audio-filter");
            aout_Release(aout);
        } else {
            psz_filters = MacLCConfigGetPsz("audio-filter");
        }
        const BOOL enabled = MacLCFilterListContains(psz_filters, cName);
        free(psz_filters);
        return [MacLCBridgeEffectValue boolValue:enabled];
    }

    // Equalizer boolean options
    if ([name isEqualToString:@"equalizer-2pass"] || [name isEqualToString:@"equalizer-vlcfreqs"]) {
        const BOOL fallback = [name isEqualToString:@"equalizer-vlcfreqs"];
        audio_output_t * const aout = self.player.mainAudioOutput;
        if (aout != NULL) {
            const BOOL val = var_CreateGetBool(aout, cName);
            aout_Release(aout);
            return [MacLCBridgeEffectValue boolValue:val];
        }
        if (MacLCConfigExists(cName))
            return [MacLCBridgeEffectValue boolValue:(MacLCConfigGetInt(cName, fallback ? 1 : 0) != 0)];
        return nil;
    }

    // Audio float parameters (compressor, spatializer, normvol, pitch, pan, dialogue)
    if ([[self.class audioFloatOptionNames] containsObject:name]) {
        audio_output_t * const aout = self.player.mainAudioOutput;
        if (aout != NULL) {
            if (var_Type(aout, cName) != 0 || MacLCConfigExists(cName)) {
                const float val = var_CreateGetFloat(aout, cName);
                aout_Release(aout);
                return [MacLCBridgeEffectValue doubleValue:(double)val];
            }
            aout_Release(aout);
            return nil;
        }
        if (MacLCConfigExists(cName))
            return [MacLCBridgeEffectValue doubleValue:(double)MacLCConfigGetFloat(cName, 0.0f)];
        return nil;
    }

    // Crop
    if ([[self.class cropOptionNames] containsObject:name]) {
        vout_thread_t * const vout = self.player.mainVideoOutputThread;
        if (vout != NULL) {
            const int64_t val = var_GetInteger(vout, cName);
            vout_Release(vout);
            return [MacLCBridgeEffectValue intValue:val];
        }
        return nil;
    }

    // Video filter toggles
    if ([[self.class videoFilterNames] containsObject:name]) {
        const char * const filterType = MacLCVideoFilterTypeForModule(cName);
        if (filterType == NULL)
            return nil;
        vout_thread_t * const vout = self.player.mainVideoOutputThread;
        char *psz_filters = NULL;
        if (vout != NULL) {
            psz_filters = var_InheritString(vout, filterType);
            vout_Release(vout);
        } else {
            psz_filters = MacLCConfigGetPsz(filterType);
        }
        const BOOL enabled = MacLCFilterListContains(psz_filters, cName);
        free(psz_filters);
        return [MacLCBridgeEffectValue boolValue:enabled];
    }

    // Video filter properties
    if ([self.class videoPropertyToFilterMap][name] != nil) {
        vout_thread_t * const vout = self.player.mainVideoOutputThread;
        int varType = 0;
        if (vout != NULL)
            varType = var_Type(vout, cName);
        if (varType == 0 && MacLCConfigExists(cName))
            varType = config_GetType(cName);
        varType &= VLC_VAR_CLASS;

        if (vout != NULL && varType != 0) {
            vlc_value_t val;
            if (var_Create(vout, cName, varType | VLC_VAR_DOINHERIT) == VLC_SUCCESS &&
                var_GetChecked(vout, cName, varType, &val) == VLC_SUCCESS) {
                vout_Release(vout);
                switch (varType) {
                    case VLC_VAR_BOOL:
                        return [MacLCBridgeEffectValue boolValue:val.b_bool];
                    case VLC_VAR_INTEGER:
                        return [MacLCBridgeEffectValue intValue:val.i_int];
                    case VLC_VAR_FLOAT:
                        return [MacLCBridgeEffectValue doubleValue:(double)val.f_float];
                    case VLC_VAR_STRING: {
                        NSString * const str = val.psz_string ? ([NSString stringWithUTF8String:val.psz_string] ?: @"") : @"";
                        free(val.psz_string);
                        return [MacLCBridgeEffectValue stringValue:str];
                    }
                    default:
                        return nil;
                }
            }
            vout_Release(vout);
            return nil;
        }
        if (vout != NULL)
            vout_Release(vout);

        if (MacLCConfigExists(cName)) {
            switch (varType) {
                case VLC_VAR_BOOL:
                    return [MacLCBridgeEffectValue boolValue:(MacLCConfigGetInt(cName, 0) != 0)];
                case VLC_VAR_INTEGER:
                    return [MacLCBridgeEffectValue intValue:MacLCConfigGetInt(cName, 0)];
                case VLC_VAR_FLOAT:
                    return [MacLCBridgeEffectValue doubleValue:(double)MacLCConfigGetFloat(cName, 0.0f)];
                case VLC_VAR_STRING: {
                    char *psz = MacLCConfigGetPsz(cName);
                    NSString * const str = psz ? ([NSString stringWithUTF8String:psz] ?: @"") : @"";
                    free(psz);
                    return [MacLCBridgeEffectValue stringValue:str];
                }
                default:
                    return nil;
            }
        }
    }

    return nil;
}

- (void)setVideoFilterPropertyValue:(vlc_value_t)value expectedType:(int)expectedType forName:(NSString *)name
{
    NSString * const filterName = [self.class videoPropertyToFilterMap][name];
    if (filterName == nil)
        return;

    const char * const cName = name.UTF8String;
    vout_thread_t * const vout = self.player.mainVideoOutputThread;
    if (vout == NULL)
        return;

    int varType = var_Type(vout, cName);
    if (varType == 0 && MacLCConfigExists(cName))
        varType = config_GetType(cName);
    varType &= VLC_VAR_CLASS;
    if (varType == 0)
        varType = expectedType;

    vlc_value_t coerced = value;
    if (varType == VLC_VAR_BOOL && expectedType == VLC_VAR_INTEGER)
        coerced.b_bool = value.i_int != 0;
    else if (varType == VLC_VAR_INTEGER && expectedType == VLC_VAR_BOOL)
        coerced.i_int = value.b_bool ? 1 : 0;
    else if (varType == VLC_VAR_FLOAT && expectedType == VLC_VAR_INTEGER)
        coerced.f_float = (float)value.i_int;
    else if (varType == VLC_VAR_INTEGER && expectedType == VLC_VAR_FLOAT)
        coerced.i_int = (int64_t)llround(value.f_float);

    if (varType == VLC_VAR_BOOL || varType == VLC_VAR_INTEGER ||
        varType == VLC_VAR_FLOAT || varType == VLC_VAR_STRING) {
        var_Create(vout, cName, varType | VLC_VAR_DOINHERIT);
        var_SetChecked(vout, cName, varType, coerced);
    }
    vout_Release(vout);
}

- (void)setEffectBool:(BOOL)value forName:(NSString *)name
{
    if (name.length == 0)
        return;

    NSUserDefaults * const defaults = NSUserDefaults.standardUserDefaults;

    if ([name isEqualToString:@"audio-effect-apply-on-startup"]) {
        [defaults setBool:value forKey:kMacLCAudioApplyOnStartupKey];
        return;
    }
    if ([name isEqualToString:@"video-effect-apply-on-startup"]) {
        [defaults setBool:value forKey:kMacLCVideoApplyOnStartupKey];
        return;
    }
    if ([name isEqualToString:@"sound-mode-enabled"]) {
        [defaults setBool:value forKey:kMacLCSoundModeEnabledDefaultsKey];
        return;
    }

    const char * const cName = name.UTF8String;

    if ([[self.class audioFilterNames] containsObject:name]) {
        [self.player enableAudioFilterWithName:name state:value];
        return;
    }

    if ([name isEqualToString:@"equalizer-2pass"] || [name isEqualToString:@"equalizer-vlcfreqs"]) {
        audio_output_t * const aout = self.player.mainAudioOutput;
        if (aout != NULL) {
            var_Create(aout, cName, VLC_VAR_BOOL | VLC_VAR_DOINHERIT);
            const bool previous = var_GetBool(aout, cName);
            var_SetBool(aout, cName, value ? true : false);
            if ([name isEqualToString:@"equalizer-vlcfreqs"] && previous != (bool)value) {
                char *psz_filters = var_GetString(aout, "audio-filter");
                const BOOL eqActive = MacLCFilterListContains(psz_filters, "equalizer");
                if (eqActive && psz_filters != NULL) {
                    var_SetString(aout, "audio-filter", psz_filters);
                }
                free(psz_filters);
            }
            aout_Release(aout);
        }
        return;
    }

    if ([[self.class videoFilterNames] containsObject:name]) {
        [VLCVideoFilterHelper setVideoFilter:cName on:value];
        return;
    }

    if ([self.class videoPropertyToFilterMap][name] != nil) {
        vlc_value_t val = { .b_bool = value ? true : false };
        [self setVideoFilterPropertyValue:val expectedType:VLC_VAR_BOOL forName:name];
    }
}

- (void)setEffectInt:(int64_t)value forName:(NSString *)name
{
    if (name.length == 0)
        return;

    if ([[self.class cropOptionNames] containsObject:name]) {
        VLCPlayerController * const player = self.player;
        vout_thread_t * const vout = player.mainVideoOutputThread;
        if (vout != NULL) {
            NSString * const copiedName = [name copy];
            [player performVideoOutputRequest:^{
                var_SetInteger(vout, copiedName.UTF8String, value);
            } cleanup:^{
                vout_Release(vout);
            }];
        }
        return;
    }

    if ([self.class videoPropertyToFilterMap][name] != nil) {
        vlc_value_t val = { .i_int = value };
        [self setVideoFilterPropertyValue:val expectedType:VLC_VAR_INTEGER forName:name];
        return;
    }

    if ([[self.class audioFloatOptionNames] containsObject:name]) {
        [self setEffectDouble:(double)value forName:name];
    }
}

- (void)setEffectDouble:(double)value forName:(NSString *)name
{
    if (name.length == 0)
        return;

    if ([name isEqualToString:@"sound-mode-intensity"]) {
        NSUserDefaults * const defaults = NSUserDefaults.standardUserDefaults;
        NSString * const preset = [defaults stringForKey:kMacLCSoundModePresetDefaultsKey] ?: @"voice";
        NSMutableDictionary *intensities = [[defaults dictionaryForKey:kMacLCSoundModeIntensitiesDefaultsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
        intensities[preset] = @(MAX(0.0, MIN(1.0, value)));
        [defaults setObject:intensities forKey:kMacLCSoundModeIntensitiesDefaultsKey];
        return;
    }

    if ([name isEqualToString:@"sub-fps"]) {
        self.player.subtitlesFPS = (float)value;
        return;
    }

    if ([name isEqualToString:@"subsdelay-factor"]) {
        NSArray<NSValue *> * const vouts = self.player.allVideoOutputThreads;
        for (NSValue *ptr in vouts) {
            vout_thread_t * const vout = ptr.pointerValue;
            if (vout == NULL)
                continue;
            var_Create(vout, "subsdelay-factor", VLC_VAR_FLOAT | VLC_VAR_DOINHERIT);
            var_SetFloat(vout, "subsdelay-factor", (float)value);
            vout_Release(vout);
        }
        return;
    }

    const char * const cName = name.UTF8String;

    if ([[self.class audioFloatOptionNames] containsObject:name]) {
        audio_output_t * const aout = self.player.mainAudioOutput;
        if (aout != NULL) {
            var_Create(aout, cName, VLC_VAR_FLOAT | VLC_VAR_DOINHERIT);
            var_SetFloat(aout, cName, (float)value);
            aout_Release(aout);
        }
        if ([name isEqualToString:@"maclc-dialogue-amount"]) {
            [self.player enableAudioFilterWithName:@"maclc_dialogue" state:(value > 0.001)];
        }
        return;
    }

    if ([self.class videoPropertyToFilterMap][name] != nil) {
        vlc_value_t val = { .f_float = (float)value };
        [self setVideoFilterPropertyValue:val expectedType:VLC_VAR_FLOAT forName:name];
    }
}

- (void)setEffectString:(NSString *)value forName:(NSString *)name
{
    if (name.length == 0)
        return;

    NSUserDefaults * const defaults = NSUserDefaults.standardUserDefaults;

    if ([name isEqualToString:@"sound-mode-preset"]) {
        [defaults setObject:value forKey:kMacLCSoundModePresetDefaultsKey];
        return;
    }
    if ([name isEqualToString:@"sound-mode-custom-bands"]) {
        NSArray<NSString *> * const parts = [value componentsSeparatedByString:@" "];
        if (parts.count == 10) {
            NSMutableArray<NSNumber *> * const bands = [NSMutableArray arrayWithCapacity:10];
            for (NSString *part in parts) {
                const float clamped = fmaxf(-20.0f, fminf(20.0f, part.floatValue));
                [bands addObject:@(clamped)];
            }
            [defaults setObject:bands forKey:kMacLCSoundModeCustomBandsDefaultsKey];
        }
        return;
    }

    if ([self.class videoPropertyToFilterMap][name] != nil) {
        vlc_value_t val = { .psz_string = (char *)value.UTF8String };
        [self setVideoFilterPropertyValue:val expectedType:VLC_VAR_STRING forName:name];
    }
}

#pragma mark - Messages (Core Logging)

- (void)enqueueLogEntry:(MacLCBridgeLogEntry *)entry
{
    if (entry == nil)
        return;
    @synchronized (_logBuffer) {
        [_logBuffer addObject:entry];
        if (_logBuffer.count > 10000) {
            [_logBuffer removeObjectsInRange:NSMakeRange(0, _logBuffer.count - 10000)];
        }
    }
}

- (void)flushLogBuffer
{
    NSArray<MacLCBridgeLogEntry *> *batch = nil;
    @synchronized (_logBuffer) {
        if (_logBuffer.count > 0) {
            batch = [_logBuffer copy];
            [_logBuffer removeAllObjects];
        }
    }
    if (batch.count > 0 && self.didReceiveLogEntries) {
        self.didReceiveLogEntries(batch);
    }
}

- (void)startLogging
{
    if (_isLogging)
        return;
    intf_thread_t * const intf = getIntf();
    if (intf == NULL)
        return;

    _isLogging = YES;
    vlc_LogSet(vlc_object_instance(intf), &kMacLCBridgeLogOps, (__bridge void *)self);
    __weak typeof(self) weakSelf = self;
    _logFlushTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer * __unused timer) {
        [weakSelf flushLogBuffer];
    }];
}

- (void)stopLogging
{
    if (!_isLogging)
        return;
    _isLogging = NO;
    [_logFlushTimer invalidate];
    _logFlushTimer = nil;

    intf_thread_t * const intf = getIntf();
    if (intf != NULL) {
        vlc_LogSet(vlc_object_instance(intf), NULL, NULL);
    }
    @synchronized (_logBuffer) {
        [_logBuffer removeAllObjects];
    }
}

- (void)refreshMessages
{
    [self flushLogBuffer];
}

- (void)clearMessages
{
    intf_thread_t * const intf = getIntf();
    const BOOL wasLogging = _isLogging;
    if (wasLogging && intf != NULL) {
        vlc_LogSet(vlc_object_instance(intf), NULL, NULL);
    }
    @synchronized (_logBuffer) {
        [_logBuffer removeAllObjects];
    }
    if (wasLogging && intf != NULL) {
        vlc_LogSet(vlc_object_instance(intf), &kMacLCBridgeLogOps, (__bridge void *)self);
    }
}

#pragma mark - Errors

- (void)startObservingErrors
{
    if (_observingErrors)
        return;
    intf_thread_t * const intf = getIntf();
    if (intf == NULL)
        return;
    _observingErrors = YES;
    vlc_dialog_provider_set_error_callback(intf, MacLCBridgeErrorCallback, (__bridge void *)self);
}

- (void)unregisterErrorCallback
{
    if (!_observingErrors)
        return;
    _observingErrors = NO;
    intf_thread_t * const intf = getIntf();
    if (intf != NULL) {
        vlc_dialog_provider_set_error_callback(intf, NULL, NULL);
    }
}

- (void)handleCoreErrorWithTitle:(NSString *)title message:(NSString *)message
{
    if (self.didReceiveError) {
        self.didReceiveError(title, message, NO);
    }
}

#pragma mark - Convert & Save

- (void)tearDownConvertJob:(MacLCConvertJob *)job
{
    if (job == nil || job.player == NULL)
        return;

    vlc_player_t * const player = job.player;
    vlc_player_listener_id * const listener = job.listener;
    job.player = NULL;
    job.listener = NULL;

    dispatch_async(_convertTeardownQueue, ^{
        vlc_player_Lock(player);
        if (listener != NULL)
            vlc_player_RemoveListener(player, listener);
        vlc_player_Stop(player);
        vlc_player_Unlock(player);
        vlc_player_Delete(player);
        // Keep job alive until vlc_player_Delete completes so no listener
        // callback can see a freed context pointer.
        (void)job;
    });
}

- (void)startConversionWithSourceURL:(NSURL *)sourceURL
                             options:(NSArray<NSString *> *)options
                           outputURL:(nullable NSURL *)outputURL
                         profileName:(NSString *)profileName
{
    intf_thread_t * const intf = getIntf();
    if (intf == NULL) {
        if (self.conversionFailed)
            self.conversionFailed(@"Playback engine is not ready.");
        return;
    }

    if (_activeConvertJob != nil) {
        MacLCConvertJob * const previous = _activeConvertJob;
        previous.cancelled = YES;
        previous.finished = YES;
        _activeConvertJob = nil;
        [self tearDownConvertJob:previous];
    }

    vlc_player_t * const player = vlc_player_New(VLC_OBJECT(intf), VLC_PLAYER_LOCK_NORMAL);
    if (player == NULL) {
        if (self.conversionFailed)
            self.conversionFailed(@"Could not create conversion session.");
        return;
    }

    NSString *uriString = sourceURL.absoluteString;
    if (sourceURL.isFileURL && sourceURL.path.length > 0) {
        char *psz_uri = vlc_path2uri(sourceURL.path.UTF8String, "file");
        if (psz_uri != NULL) {
            uriString = [NSString stringWithUTF8String:psz_uri] ?: uriString;
            free(psz_uri);
        }
    }
    input_item_t * const item = input_item_New(uriString.UTF8String, sourceURL.lastPathComponent.UTF8String);
    if (item == NULL) {
        dispatch_async(_convertTeardownQueue, ^{
            vlc_player_Delete(player);
        });
        if (self.conversionFailed)
            self.conversionFailed(@"Could not open the source file.");
        return;
    }

    for (NSString *option in options) {
        input_item_AddOption(item, option.UTF8String, VLC_INPUT_OPTION_TRUSTED);
    }

    MacLCConvertJob * const job = [[MacLCConvertJob alloc] init];
    job.bridge = self;
    job.jobID = ++_nextConvertJobID;
    job.outputURL = outputURL;
    job.profileName = profileName ?: @"";
    job.player = player;

    vlc_player_Lock(player);
    job.listener = vlc_player_AddListener(player, &kMacLCConvertPlayerCallbacks, (__bridge void *)job);
    const int setRet = vlc_player_SetCurrentMedia(player, item);
    int startRet = VLC_EGENERIC;
    if (setRet == VLC_SUCCESS) {
        startRet = vlc_player_Start(player);
    }
    vlc_player_Unlock(player);
    input_item_Release(item);

    if (setRet != VLC_SUCCESS || startRet != VLC_SUCCESS) {
        job.finished = YES;
        [self tearDownConvertJob:job];
        if (self.conversionFailed)
            self.conversionFailed(@"Could not start conversion.");
        return;
    }

    _activeConvertJob = job;
    if (self.conversionProgress) {
        NSString * const status = [NSString stringWithFormat:@"Preparing %@…", sourceURL.lastPathComponent];
        self.conversionProgress(0.0, status);
    }
}

- (void)cancelConversion
{
    MacLCConvertJob * const job = _activeConvertJob;
    if (job == nil)
        return;
    job.cancelled = YES;
    job.finished = YES;
    _activeConvertJob = nil;
    [self tearDownConvertJob:job];
    if (self.conversionCancelled)
        self.conversionCancelled();
}

- (void)handleConvertJob:(MacLCConvertJob *)job stateChanged:(enum vlc_player_state)state
{
    if (job != _activeConvertJob || job.finished || job.cancelled)
        return;

    if (state == VLC_PLAYER_STATE_STARTED || state == VLC_PLAYER_STATE_PLAYING) {
        const BOOL firstActive = !job.sawActive;
        job.sawActive = YES;
        if (firstActive && self.conversionProgress) {
            NSString * const status = job.profileName.length > 0
                ? [NSString stringWithFormat:@"Converting with %@…", job.profileName]
                : @"Converting…";
            self.conversionProgress(0.0, status);
        }
        return;
    }

    if (state == VLC_PLAYER_STATE_STOPPED && (job.sawActive || job.hadError)) {
        job.finished = YES;
        _activeConvertJob = nil;
        NSURL * const outputURL = job.outputURL;
        const BOOL hadError = job.hadError;
        [self tearDownConvertJob:job];

        if (hadError) {
            if (self.conversionFailed)
                self.conversionFailed(@"Conversion failed.");
        } else {
            if (self.conversionCompleted)
                self.conversionCompleted(outputURL);
        }
    }
}

- (void)handleConvertJob:(MacLCConvertJob *)job errorChanged:(enum vlc_player_error)error
{
    if (job != _activeConvertJob || job.finished || job.cancelled)
        return;
    if (error != VLC_PLAYER_ERROR_NONE) {
        job.hadError = YES;
    }
}

- (void)handleConvertJob:(MacLCConvertJob *)job positionChanged:(double)position
{
    if (job != _activeConvertJob || job.finished || job.cancelled)
        return;
    if (position < 0.0)
        return;
    const double clamped = fmin(fmax(position, 0.0), 1.0);
    if (self.conversionProgress) {
        NSString * const status = job.profileName.length > 0
            ? [NSString stringWithFormat:@"Converting with %@…", job.profileName]
            : @"Converting…";
        self.conversionProgress(clamped, status);
    }
}

#pragma mark - HDR Telemetry

- (void)scheduleHDRChange
{
    if (_terminating || _hdrChangePending || getIntf() == NULL)
        return;
    _hdrChangePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_hdrChangePending = NO;
        if (self->_terminating || getIntf() == NULL)
            return;
        if (self.hdrTelemetryDidChange)
            self.hdrTelemetryDidChange([self currentHDRTelemetry]);
    });
}

- (MacLCBridgeHDRTelemetry *)currentHDRTelemetry
{
    MacLCHDRController * const hdr = [MacLCHDRController sharedController];
    MacLCDisplayInfo * const display = hdr.display ?: [MacLCDisplayInfo displayInfoForScreen:NSScreen.mainScreen];

    NSString * const displayName = display.localizedName.length > 0 ? display.localizedName : @"Connected Display";
    const BOOL supportsHDR = display.supportsHDR;
    const double currentHeadroom = (double)display.currentHeadroom;
    const double maxHeadroom = (double)display.potentialHeadroom;

    // Active video engine
    NSString *activeEngine = nil;
    VLCVideoOutputProvider * const voutProvider = VLCMain.sharedInstance.voutProvider;
    NSDictionary * const windows = voutProvider.voutWindows;
    for (VLCVideoWindowCommon *win in windows.allValues) {
        NSView * const voutView = win.videoViewController.voutView;
        for (NSView *sub in voutView.subviews) {
            if ([sub.layer isKindOfClass:CAMetalLayer.class] ||
                [NSStringFromClass(sub.class) containsString:@"MacLCMetal"]) {
                activeEngine = @"Metal";
                break;
            }
            if ([sub.layer isKindOfClass:AVSampleBufferDisplayLayer.class] ||
                [NSStringFromClass(sub.class) containsString:@"SampleBuffer"]) {
                activeEngine = @"Native (Core Media)";
                break;
            }
            Class openGLLayerClass = NSClassFromString(@"CAOpenGLLayer");
            if ((openGLLayerClass != Nil && [sub.layer isKindOfClass:openGLLayerClass]) ||
                [NSStringFromClass(sub.class) containsString:@"VideoLayer"]) {
                activeEngine = @"OpenGL (Legacy)";
                break;
            }
        }
        if (activeEngine != nil)
            break;
    }

    if (activeEngine == nil) {
        const BOOL forceLegacy = MacLCConfigGetInt("force-darwin-legacy-display", 0) != 0;
        char *psz_vout = MacLCConfigGetPsz("vout");
        NSString * const configuredVout = psz_vout ? [NSString stringWithUTF8String:psz_vout] : nil;
        free(psz_vout);

        if (forceLegacy || [configuredVout isEqualToString:@"caopengllayer"]) {
            activeEngine = @"OpenGL (Legacy), when a video plays";
        } else if ([configuredVout isEqualToString:@"maclc_metal"] || [configuredVout isEqualToString:@"metal"]) {
            activeEngine = @"Metal, when a video plays";
        } else {
            activeEngine = @"Native, when a video plays";
        }
    }

    // Current stream transfer & tone-mapping status
    NSString *playbackStatus = @"No video currently playing";
    VLCPlayerController * const player = self.player;
    const enum vlc_player_state state = player.playerState;
    if (state == VLC_PLAYER_STATE_PLAYING || state == VLC_PLAYER_STATE_PAUSED) {
        NSString *transferStr = @"SDR";
        BOOL isHDR = NO;

        MacLCHDRStreamInfo * const stream = hdr.stream;
        if (stream != nil) {
            if (stream.doviHasRPU) {
                transferStr = @"Dolby Vision";
                isHDR = YES;
            } else if (stream.hdr10PlusSeen) {
                transferStr = @"HDR10+";
                isHDR = YES;
            } else if (stream.transfer == TRANSFER_FUNC_SMPTE_ST2084) {
                transferStr = @"HDR10 (PQ)";
                isHDR = YES;
            } else if (stream.transfer == TRANSFER_FUNC_HLG) {
                transferStr = @"HLG";
                isHDR = YES;
            }
        } else {
            VLCInputItem * const item = player.currentMedia;
            input_item_t * const p_input = item.vlcInputItem;
            if (p_input != NULL) {
                vlc_mutex_lock(&p_input->lock);
                const struct input_item_es *item_es;
                vlc_vector_foreach_ref(item_es, &p_input->es_vec) {
                    if (item_es->es.i_cat != VIDEO_ES)
                        continue;
                    const video_format_t * const fmt = &item_es->es.video;
                    if (fmt->dovi.rpu_present) {
                        transferStr = @"Dolby Vision";
                        isHDR = YES;
                    } else if (fmt->transfer == TRANSFER_FUNC_SMPTE_ST2084) {
                        transferStr = @"HDR10 (PQ)";
                        isHDR = YES;
                    } else if (fmt->transfer == TRANSFER_FUNC_HLG) {
                        transferStr = @"HLG";
                        isHDR = YES;
                    }
                    break;
                }
                vlc_mutex_unlock(&p_input->lock);
            }
        }

        const int64_t hdrMode = MacLCConfigGetInt("macosx-hdr-mode", 0);
        NSString *toneMapStr = nil;
        if (isHDR) {
            if (hdrMode == 2) {
                toneMapStr = @"Tone-mapping active (forced SDR conversion)";
            } else if (hdrMode == 3) {
                toneMapStr = @"No tone-mapping (HDR disabled, clipped to SDR)";
            } else if (!supportsHDR) {
                toneMapStr = @"Tone-mapping active (automatic hardware tone-mapping for SDR display)";
            } else {
                toneMapStr = @"Native EDR passthrough (no SDR tone-mapping)";
            }
        } else if ([MacLCSDRToHDRState sharedState].enabled && supportsHDR) {
            toneMapStr = @"SDR to HDR expansion active";
        } else {
            toneMapStr = @"None (standard dynamic range content)";
        }

        playbackStatus = [NSString stringWithFormat:@"%@ • %@", transferStr, toneMapStr];
    }

    return [[MacLCBridgeHDRTelemetry alloc] initWithDisplayName:displayName
                                                    supportsHDR:supportsHDR
                                                currentHeadroom:currentHeadroom
                                                    maxHeadroom:maxHeadroom
                                                   activeEngine:activeEngine
                                                 playbackStatus:playbackStatus];
}

- (void)refreshHDRTelemetry
{
    [[MacLCHDRController sharedController] refresh];
    if (self.hdrTelemetryDidChange) {
        self.hdrTelemetryDidChange([self currentHDRTelemetry]);
    }
}

@end

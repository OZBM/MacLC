/*****************************************************************************
 * MacLCExtrasToolsBridge.h: open options, effects, logs, convert, errors and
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

/* Foundation-only bridge for the tools half of MacLCPluginExtrasBackend
 * (MacLCPluginExtrasTools.swift), because Swift cannot import libvlccore
 * headers directly. */

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MacLCBridgeDiscKind) {
    MacLCBridgeDiscKindDVD = 0,
    MacLCBridgeDiscKindAudioCD = 1,
    MacLCBridgeDiscKindVCD = 2,
    MacLCBridgeDiscKindBluray = 3,
};

typedef NS_ENUM(NSInteger, MacLCBridgeCaptureKind) {
    MacLCBridgeCaptureKindVideo = 0,
    MacLCBridgeCaptureKindAudio = 1,
    MacLCBridgeCaptureKindScreen = 2,
};

typedef NS_ENUM(NSInteger, MacLCBridgeLogLevel) {
    MacLCBridgeLogLevelError = 0,
    MacLCBridgeLogLevelWarning = 1,
    MacLCBridgeLogLevelInfo = 2,
    MacLCBridgeLogLevelDebug = 3,
};

typedef NS_ENUM(NSInteger, MacLCBridgeEffectValueKind) {
    MacLCBridgeEffectValueKindBool = 0,
    MacLCBridgeEffectValueKindInt = 1,
    MacLCBridgeEffectValueKindDouble = 2,
    MacLCBridgeEffectValueKindString = 3,
};

@interface MacLCBridgeDiscSource : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *title;
@property (readonly) MacLCBridgeDiscKind kind;
@property (readonly, copy) NSURL *URL;
/// -1 when unknown.
@property (readonly) NSInteger trackCount;
@end

@interface MacLCBridgeCaptureDevice : NSObject
@property (readonly, copy) NSString *identifier;
@property (readonly, copy) NSString *name;
@property (readonly) MacLCBridgeCaptureKind kind;
@property (readonly, copy) NSURL *URL;
@end

@interface MacLCBridgeEffectValue : NSObject
@property (readonly) MacLCBridgeEffectValueKind kind;
@property (readonly) BOOL boolValue;
@property (readonly) int64_t intValue;
@property (readonly) double doubleValue;
@property (readonly, copy) NSString *stringValue;
@end

@interface MacLCBridgeLogEntry : NSObject
@property (readonly, strong) NSDate *timestamp;
@property (readonly) MacLCBridgeLogLevel level;
@property (readonly, copy) NSString *component;
@property (readonly, copy) NSString *message;
@property (readonly, copy, nullable) NSString *functionName;
@property (readonly, copy, nullable) NSString *location;
@end

@interface MacLCBridgeHDRTelemetry : NSObject
@property (readonly, copy) NSString *displayName;
@property (readonly) BOOL supportsHDR;
@property (readonly) double currentHeadroom;
@property (readonly) double maxHeadroom;
@property (readonly, copy) NSString *activeEngine;
@property (readonly, copy) NSString *playbackStatus;
@end

@interface MacLCExtrasToolsBridge : NSObject

/// All callbacks are invoked on the main thread.
@property (nonatomic, copy, nullable) void (^devicesDidChange)(NSArray<MacLCBridgeDiscSource *> *discs,
                                                             NSArray<MacLCBridgeCaptureDevice *> *captureDevices);
@property (nonatomic, copy, nullable) void (^effectsDidChange)(void);
@property (nonatomic, copy, nullable) void (^didReceiveLogEntries)(NSArray<MacLCBridgeLogEntry *> *entries);
@property (nonatomic, copy, nullable) void (^didReceiveError)(NSString *title, NSString *message, BOOL isWarning);
@property (nonatomic, copy, nullable) void (^conversionProgress)(double progress, NSString *status);
@property (nonatomic, copy, nullable) void (^conversionCompleted)(NSURL * _Nullable outputURL);
@property (nonatomic, copy, nullable) void (^conversionFailed)(NSString *message);
@property (nonatomic, copy, nullable) void (^conversionCancelled)(void);
@property (nonatomic, copy, nullable) void (^hdrTelemetryDidChange)(MacLCBridgeHDRTelemetry *telemetry);

// Open media
- (void)refreshDevices;
- (void)prepareOpenMediaForURLs:(NSArray<NSURL *> *)URLs
                         titles:(NSArray<NSString *> *)titles
                        options:(NSArray<NSString *> *)playbackOptions
                    treatAsPipe:(BOOL)treatAsPipe
              overrideSubTiming:(BOOL)overrideSubTiming
                       subDelay:(double)subDelaySeconds
                         subFPS:(double)subFPS;

// Effects
- (nullable MacLCBridgeEffectValue *)effectOptionForName:(NSString *)name;
- (void)setEffectBool:(BOOL)value forName:(NSString *)name;
- (void)setEffectInt:(int64_t)value forName:(NSString *)name;
- (void)setEffectDouble:(double)value forName:(NSString *)name;
- (void)setEffectString:(NSString *)value forName:(NSString *)name;

// Messages
- (void)startLogging;
- (void)stopLogging;
- (void)refreshMessages;
- (void)clearMessages;

// Errors
- (void)startObservingErrors;

// Convert & Save
- (void)startConversionWithSourceURL:(NSURL *)sourceURL
                             options:(NSArray<NSString *> *)options
                           outputURL:(nullable NSURL *)outputURL
                         profileName:(NSString *)profileName;
- (void)cancelConversion;

// HDR Telemetry
- (MacLCBridgeHDRTelemetry *)currentHDRTelemetry;
- (void)refreshHDRTelemetry;

@end

NS_ASSUME_NONNULL_END

/*****************************************************************************
 * MacLCDisplayInfo.m: Display EDR and power capabilities
 *****************************************************************************
 * Copyright (C) 2026 Hazen Studio
 *
 * Authors: MacLC Video Engineering Team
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

#import "MacLCDisplayInfo.h"

#import <AppKit/NSScreen.h>
#import <IOKit/ps/IOPowerSources.h>
#include <math.h>

#include "../../video_output/apple/maclc_hdr_vars.h"

@implementation MacLCDisplayInfo

+ (instancetype)displayInfoForScreen:(nullable NSScreen *)screen
{
    NSString *localizedName = @"Display";
    CGFloat potentialHeadroom = 1.0;
    CGFloat currentHeadroom = 1.0;
    CGFloat referenceHeadroom = 0.0;

    if (screen != nil) {
        if (@available(macOS 10.15, *)) {
            /* A display keeps its name; asking for it costs an IOKit lookup. */
            static NSMutableDictionary<NSNumber *, NSString *> *names;
            NSNumber * const displayID = screen.deviceDescription[@"NSScreenNumber"];
            NSString *name = displayID ? names[displayID] : nil;
            if (name == nil && [screen respondsToSelector:@selector(localizedName)]) {
                name = screen.localizedName;
                if (displayID != nil && name.length > 0) {
                    if (names == nil)
                        names = [NSMutableDictionary dictionary];
                    names[displayID] = name;
                }
            }
            if (name.length > 0) {
                localizedName = name;
            }
            if ([screen respondsToSelector:@selector(maximumPotentialExtendedDynamicRangeColorComponentValue)]) {
                potentialHeadroom = screen.maximumPotentialExtendedDynamicRangeColorComponentValue;
            }
            if ([screen respondsToSelector:@selector(maximumReferenceExtendedDynamicRangeColorComponentValue)]) {
                referenceHeadroom = screen.maximumReferenceExtendedDynamicRangeColorComponentValue;
            }
        }
        if (@available(macOS 10.11, *)) {
            if ([screen respondsToSelector:@selector(maximumExtendedDynamicRangeColorComponentValue)]) {
                currentHeadroom = screen.maximumExtendedDynamicRangeColorComponentValue;
            }
        }
    }

    /* An IPC to powerd: asked again at most every two seconds (the HDR
     * controller refreshes on every player event). Main thread only. */
    static BOOL onBattery = NO;
    static CFAbsoluteTime powerCheckedAt = 0.0;
    const CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - powerCheckedAt >= 2.0) {
        powerCheckedAt = now;
        onBattery = NO;
        CFTypeRef powerInfo = IOPSCopyPowerSourcesInfo();
        if (powerInfo != NULL) {
            CFStringRef powerSourceType = IOPSGetProvidingPowerSourceType(powerInfo);
            if (powerSourceType != NULL) {
                onBattery = (CFStringCompare(powerSourceType, CFSTR(kIOPMBatteryPowerKey), 0) == kCFCompareEqualTo);
            }
            CFRelease(powerInfo);
        }
    }

    BOOL lowPowerMode = NO;
    if (@available(macOS 12.0, *)) {
        lowPowerMode = [NSProcessInfo processInfo].isLowPowerModeEnabled;
    }

    return [[self alloc] initWithLocalizedName:localizedName
                             potentialHeadroom:potentialHeadroom
                               currentHeadroom:currentHeadroom
                             referenceHeadroom:referenceHeadroom
                                     onBattery:onBattery
                                  lowPowerMode:lowPowerMode];
}

- (instancetype)initWithLocalizedName:(NSString *)localizedName
                    potentialHeadroom:(CGFloat)potentialHeadroom
                      currentHeadroom:(CGFloat)currentHeadroom
                    referenceHeadroom:(CGFloat)referenceHeadroom
                            onBattery:(BOOL)onBattery
                         lowPowerMode:(BOOL)lowPowerMode
{
    self = [super init];
    if (self) {
        _localizedName = [localizedName copy];
        _potentialHeadroom = potentialHeadroom;
        _currentHeadroom = currentHeadroom;
        _referenceHeadroom = referenceHeadroom;
        _onBattery = onBattery;
        _lowPowerMode = lowPowerMode;
    }
    return self;
}

- (BOOL)supportsHDR
{
    return self.potentialHeadroom > 1.0001;
}

- (BOOL)referenceModeActive
{
    return self.referenceHeadroom > 0.0;
}

/* Same rule as the video outputs: the headroom the screen gives now, or the
 * potential one while nothing on it asks for extended range yet. */
- (CGFloat)effectiveHeadroom
{
    if (self.currentHeadroom > 1.0)
        return self.currentHeadroom;
    return self.supportsHDR ? self.potentialHeadroom : 1.0;
}

- (CGFloat)contentPeakNits
{
    return maclc_hdr_peak_for_headroom((float)self.effectiveHeadroom);
}

- (NSUInteger)panelPeakNits
{
    if (!self.supportsHDR)
        return 0;
    return (NSUInteger)lround(self.potentialHeadroom * MACLC_HDR_REFERENCE_WHITE);
}

- (CGFloat)sdrWhiteNits
{
    if (!self.supportsHDR)
        return 0.0;
    return (CGFloat)self.panelPeakNits / self.effectiveHeadroom;
}

- (BOOL)isEqual:(id)object
{
    if (self == object) {
        return YES;
    }
    if (![object isKindOfClass:[MacLCDisplayInfo class]]) {
        return NO;
    }
    MacLCDisplayInfo *other = (MacLCDisplayInfo *)object;
    return [self.localizedName isEqualToString:other.localizedName] &&
           fabs(self.potentialHeadroom - other.potentialHeadroom) < 0.0001 &&
           fabs(self.currentHeadroom - other.currentHeadroom) < 0.0001 &&
           fabs(self.referenceHeadroom - other.referenceHeadroom) < 0.0001 &&
           self.onBattery == other.onBattery &&
           self.lowPowerMode == other.lowPowerMode;
}

- (NSUInteger)hash
{
    NSUInteger hash = self.localizedName.hash;
    hash = hash * 31 + (NSUInteger)(self.potentialHeadroom * 1000.0);
    hash = hash * 31 + (NSUInteger)(self.currentHeadroom * 1000.0);
    hash = hash * 31 + (NSUInteger)(self.referenceHeadroom * 1000.0);
    hash = hash * 31 + (self.onBattery ? 1 : 0);
    hash = hash * 31 + (self.lowPowerMode ? 1 : 0);
    return hash;
}

@end

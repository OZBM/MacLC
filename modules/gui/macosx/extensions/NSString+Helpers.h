/*****************************************************************************
 * NSString+Helpers.h: Category with helper functions for NSStrings
 *****************************************************************************
 * Copyright (C) 2002-2025 VLC authors and VideoLAN
 *
 * Authors: Jon Lech Johansen <jon-vl@nanocrew.net>
 *          Christophe Massiot <massiot@via.ecp.fr>
 *          Derk-Jan Hartman <hartman at videolan dot org>
 *          Felix Paul Kühne <fkuehne at videolan dot org>
 *          Marvin Scholz <epirat07@gmail.com>
 *          David Fuhrmann <dfuhrmann # videolan.org>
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
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <vlc_input.h>

NS_ASSUME_NONNULL_BEGIN

NSString *toNSStr(const char * _Nullable str);

/**
 * The title a window shows for a playing item: "title — now playing" when the
 * item carries a now-playing string, the title alone otherwise.
 *
 * Metadata an item does not carry comes back as an empty string and never as
 * nil (see toNSStr), so an empty now-playing string must not produce a
 * dangling separator. A nil or empty title gives an empty string back.
 */
NSString *MacLCComposedMediaTitle(NSString * _Nullable title,
                                  NSString * _Nullable nowPlaying);

/**
 * The studio that develops MacLC, and the site every outbound link in the
 * interface points to.
 */
extern NSString * const MacLCDeveloperName;
extern NSString * const MacLCWebsiteURLString;

/**
 * Substitutes VLC brand names with MacLC in user-visible localized strings.
 * Operates post-gettext translation to maintain localization integrity.
 *
 * Rules:
 * - Links to videolan.org or any of its subdomains -> MacLCWebsiteURLString
 * - "VLC media player" -> "MacLC"
 * - "VLC Media Player" -> "MacLC"
 * - Standalone "VLC" -> "MacLC"
 * - Standalone "VideoLAN" -> MacLCDeveloperName
 * Leaves every other URL, file paths, technical identifiers (VLC_*, VLC#, VLCKit, VLSub, libvlc, etc.),
 * e-mail addresses and lowercase vlc references alone.
 *
 * @param input The translated or original NSString.
 * @return The brand-substituted NSString.
 */
NSString * _Nullable VLCSubstituteBrandNames(NSString * _Nullable input);

// AppKit can load the bundled translations even in builds without gettext.
NSString *MacLCLocalizedString(const char * _Nullable key);
#define NSTR(s) MacLCLocalizedString(s)

/**
 * For marking translatable static strings (like `_()`)
 */
#define _NS(s) NSTR(s)

/**
 * Get a pluralized translation string
 */
NSString *MacLCLocalizedPlural(const char *key, const char *plural, unsigned long count);
#define _NPS(s, p, n) [NSString stringWithFormat:MacLCLocalizedPlural(s, p, n), (n)]

/**
 * Get a contextualized translation string
 *
 * Sometimes a translations needs to be unique to a specific context
 * even though it has the same ID (text) as a different translation.
 * In this case, this macro should be used with a unique translation
 * context as the first argument.
 */
NSString *MacLCAppKitTranslation(const char *key, const char *fallback);
#define _PNS(c, s) MacLCAppKitTranslation(c ": " s, vlc_pgettext(c, s))

extern NSString *const kVLCMediaAudioCD;
extern NSString *const kVLCMediaDVD;
extern NSString *const kVLCMediaAudioDVD;
extern NSString *const kVLCMediaVCD;
extern NSString *const kVLCMediaSVCD;
extern NSString *const kVLCMediaBD;
extern NSString *const kVLCMediaVideoTSFolder;
extern NSString *const kVLCMediaBDMVFolder;
extern NSString *const kVLCMediaUnknown;

/**
 * Takes the first value of an cocoa key string, and converts it to VLCs int representation.
 */
unsigned int CocoaKeyToVLC(unichar i_key);

/**
 * Fix certain settings strings before saving
 */
bool fixIntfSettings(void);

@interface NSString (Helpers)

/**
 Compares two strings by value, treating two nil strings as equal.
 */
+ (BOOL)equalOrBothNil:(nullable NSString *)firstString
                    to:(nullable NSString *)secondString;

/**
 Creates an NSString with the current time of the \c input_item_t

 This method allocates and initializes an NSString with the current
 elapsed or remaining time of the given input.

 \param the duration
 \param the current time
 \param negative   If YES, calculate remaining instead of elapsed time
 */
+ (instancetype)stringWithDuration:(vlc_tick_t)duration
                       currentTime:(vlc_tick_t)time
                          negative:(BOOL)negative;

/**
 Creates an NSString with the given time in seconds

 This method allocates and initializes an NSString with the given
 time formatted as playback time.

 \param time   Time in seconds
 */
+ (instancetype)stringWithTime:(long long int)time;

/**
 Creates an NSString with the given time in VLC ticks

 This method allocates and initializes an NSString with the given
 time formatted as displayable time

 \param time   Time in VLC ticks
 */
+ (instancetype)stringWithTimeFromTicks:(vlc_tick_t)time;

/**
 Creates an NSString with the given time in milliseconds

 This method allocates and initializes an NSString with the given
 time formatted as displayable time, returning an undefined time
 placeholder for non-positive values.

 \param time   Time in milliseconds
 */
+ (instancetype)stringWithTimeFromMilliseconds:(int64_t)time;

/**
 Returns a time in seconds from strings formatted with colons (aka ##, ##:##, ##:##:##)

 \param aString the string to parse
 */
+ (NSInteger)timeInSecondsFromStringWithColons:(NSString *)aString;

/**
 Creates an NSString from the given null-terminated C string
 buffer encoded as base64

 This method allocates and initializes an NSString with the
 provided C string encoded as base64.
 */
+ (nullable instancetype)base64StringWithCString:(nullable const char *)cstring;

/**
 Base64 encoded copy of the string

 Encode the string as Base64 string and return the result or
 nil on failure.
 */
- (nullable NSString *)base64EncodedString;

/**
 Base64 decoded copy of the string

 Decode the string as Base64 string and return the result or
 nil on failure.
 */
- (nullable NSString *)base64DecodedString;

/**
 Returns a copy of the receiver string, wrapped to the specified width

 This method returns a copy of the receiver string, wrapped to the given
 width in pixels.

 \param width Width in pixel
 */
- (NSString *)stringWrappedToWidth:(int)width;

/**
 Returns a new string with a trailing number in the format of  "ORIGINALSTRING (2)"

 If there is no existing trailing number in the string, a starting value of " (2)" will be appended.
 If there is an existing trailing number in the string, the number value will be incremented.
 */
- (NSString *)stringWithIncrementedTrailingNumber;

/**
 * Returns an array of file extensions from a semicolon-separated string of extensions,
 * stripping any leading "*." prefix.
 */
+ (NSArray<NSString *> *)extensionsArrayFromVLCStyleString:(nullable const char *)extensionsString;

/// UTTypes for file extensions, for NSSavePanel.allowedContentTypes.
+ (NSArray<UTType *> *)contentTypesFromExtensions:(NSArray<NSString *> *)extensions;

@end

/**
 Base64 decode the given NSString

 Decodes the given Base64 encoded NSString or returns and empty
 NSString in case of failure.

 \warning Compatibility function, do not use in new code!
 */
static inline NSString *B64DecNSStr(NSString * _Nullable s) {
    NSString *res = [s base64DecodedString];

    return (res == nil) ? @"" : res;
}

/**
 Base64 encode the given C String and free it

 Base64 encodes the given C string and frees it, returns and empty
 NSString in case of failure.
 The given string is freed regardless if an error occurred or not.

 \warning Compatibility function, do not use in new code!
 */
static inline NSString *B64EncAndFree(char * _Nullable cs) {
    NSString *res = [NSString base64StringWithCString:cs];
    free(cs);

    return (res == nil) ? @"" : res;
}

NSString * getVolumeTypeFromMountPath(NSString *mountPath);

NSString * getBSDNodeFromMountPath(NSString *mountPath);

/**
 * Converts VLC key string to a prettified version, for hotkey settings.
 * The returned string adapts similar how its done within the cocoa framework when setting this
 * key to menu items.
 */
NSString * OSXStringKeyToString(NSString *theString);

/**
 * Converts VLC key string to cocoa modifiers which can be used as setKeyEquivalent for menu items
 */
NSString * VLCKeyToString(char * _Nullable theChar);

/**
 * Converts VLC key to cocoa string which can be used as setKeyEquivalentModifierMask for menu items
 */
unsigned int VLCModifiersToCocoa(char * _Nullable theChar);

NS_ASSUME_NONNULL_END

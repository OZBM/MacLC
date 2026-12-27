/* Shared by the macOS launcher and the SwiftUI settings backend. */
#import <Foundation/Foundation.h>

// Read the per-app domain only. The global language list is not an override,
// and macOS can change or remove an override without updating "language".
static inline NSString * _Nullable MacLCInterfaceLanguage(void)
{
    NSString *identifier = NSBundle.mainBundle.bundleIdentifier;
    if (!identifier)
        return nil;
    NSDictionary *domain = [NSUserDefaults.standardUserDefaults persistentDomainForName:identifier];
    NSArray *languages = domain[@"AppleLanguages"];
    if (![languages isKindOfClass:NSArray.class] || ![languages.firstObject isKindOfClass:NSString.class])
        return nil;

    NSString *tag = languages.firstObject;
    NSLocale *locale = [NSLocale localeWithLocaleIdentifier:tag];
    NSString *code = locale.languageCode;
    if ([code isEqualToString:@"zh"]) {
        NSArray *scripts = [NSBundle preferredLocalizationsFromArray:@[@"zh-Hans", @"zh-Hant"]
                                                      forPreferences:@[tag]];
        return [scripts.firstObject isEqualToString:@"zh-Hant"] ? @"zh_TW" : @"zh_CN";
    }

    // Only these non-Chinese choices distinguish regions in MacLCSettingsCatalog.
    NSString *region = locale.countryCode;
    if ([code isEqualToString:@"pt"])
        return [region isEqualToString:@"PT"] ? @"pt_PT" : @"pt_BR";
    if ([code isEqualToString:@"en"] && [region isEqualToString:@"GB"])
        return @"en_GB";
    if ([code isEqualToString:@"es"] && [region isEqualToString:@"MX"])
        return @"es_MX";
    return code;
}

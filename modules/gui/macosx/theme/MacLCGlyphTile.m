/*****************************************************************************
 * MacLCGlyphTile.m: SF Symbols on coloured tiles, for the sidebar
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

#import "MacLCGlyphTile.h"

NSImage *MacLCGlyphTile(NSString *symbolName, NSColor *color, CGFloat side,
                        NSString *accessibilityLabel)
{
    static NSCache<NSString *, NSImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
    });

    NSString * const key = [NSString stringWithFormat:@"%@|%@|%g", symbolName, color, side];
    NSImage *tile = [cache objectForKey:key];
    if (tile != nil) {
        return tile;
    }

    NSImageSymbolConfiguration * const glyphStyle =
        [[NSImageSymbolConfiguration configurationWithPointSize:round(side * 0.56)
                                                         weight:NSFontWeightSemibold
                                                          scale:NSImageSymbolScaleMedium]
            configurationByApplyingConfiguration:
                [NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.whiteColor]]];
    NSImage * const glyph =
        [[NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil]
            imageWithSymbolConfiguration:glyphStyle];

    tile = [NSImage imageWithSize:NSMakeSize(side, side)
                          flipped:NO
                   drawingHandler:^BOOL(NSRect rect) {
        const CGFloat radius = round(side * 0.27);
        NSBezierPath * const shape =
            [NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
        /* Resolved here, in the appearance of the view drawing the tile. */
        NSColor * const base = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: color;
        NSGradient * const light =
            [[NSGradient alloc] initWithStartingColor:[base blendedColorWithFraction:0.12
                                                                             ofColor:NSColor.blackColor]
                                          endingColor:[base blendedColorWithFraction:0.18
                                                                             ofColor:NSColor.whiteColor]];
        [light drawInBezierPath:shape angle:90.0];

        if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast) {
            NSBezierPath * const edge =
                [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 0.5, 0.5)
                                                xRadius:radius - 0.5
                                                yRadius:radius - 0.5];
            edge.lineWidth = 1.0;
            [[NSColor colorWithWhite:0.0 alpha:0.4] setStroke];
            [edge stroke];
        }

        if (glyph != nil) {
            /* Wide symbols (film.stack, list.and.film) would touch the edges. */
            const NSSize natural = glyph.size;
            const CGFloat fit = MIN(1.0, side * 0.7 / MAX(natural.width, natural.height));
            const NSSize drawn = NSMakeSize(natural.width * fit, natural.height * fit);
            const NSRect glyphRect = NSMakeRect(NSMidX(rect) - drawn.width / 2.0,
                                                NSMidY(rect) - drawn.height / 2.0,
                                                drawn.width, drawn.height);
            [NSGraphicsContext saveGraphicsState];
            NSShadow * const lift = [[NSShadow alloc] init];
            lift.shadowColor = [NSColor colorWithWhite:0.0 alpha:0.22];
            lift.shadowOffset = NSMakeSize(0.0, -0.5);
            lift.shadowBlurRadius = 1.0;
            [lift set];
            [glyph drawInRect:glyphRect];
            [NSGraphicsContext restoreGraphicsState];
        }
        return YES;
    }];
    tile.accessibilityDescription = accessibilityLabel;
    [cache setObject:tile forKey:key];
    return tile;
}

CGFloat MacLCGlyphTileSideForRowSize(NSTableViewRowSizeStyle rowSize)
{
    switch (rowSize) {
        case NSTableViewRowSizeStyleSmall:
            return 18.0;
        case NSTableViewRowSizeStyleLarge:
            return 26.0;
        default:
            return 22.0;
    }
}

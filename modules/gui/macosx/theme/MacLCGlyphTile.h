/*****************************************************************************
 * MacLCGlyphTile.h: SF Symbols on coloured tiles, for the sidebar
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

NS_ASSUME_NONNULL_BEGIN

/// A white SF Symbol on a rounded square of one system colour, lit from the
/// top, the way System Settings draws its rows. `side` is in points. The
/// image draws itself on demand, so it follows the appearance (system colours
/// are brighter in Dark Mode), the backing scale and Increase Contrast; it is
/// not a template, so a source list shows it as it is instead of tinting it.
/// Cached per symbol, colour and side.
NSImage *MacLCGlyphTile(NSString *symbolName, NSColor *color, CGFloat side,
                        NSString * _Nullable accessibilityLabel);

/// The tile side that matches a sidebar's row size (System Settings ▸
/// Appearance ▸ Sidebar icon size): 18, 22 or 26 points.
CGFloat MacLCGlyphTileSideForRowSize(NSTableViewRowSizeStyle rowSize);

NS_ASSUME_NONNULL_END

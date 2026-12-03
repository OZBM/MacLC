/*****************************************************************************
 * MacLCLibrarySidebarViewController.m: the library window's source list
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

#import "medialib/shell/MacLCLibrarySidebarViewController.h"

#import "extensions/NSString+Helpers.h"

#import "library/VLCLibraryController.h"
#import "library/VLCLibraryDataTypes.h"
#import "library/VLCLibrarySegment.h"
#import "library/VLCLibrarySegmentBookmarkedLocation.h"
#import "library/VLCLibraryWindow.h"

#import "main/VLCMain.h"

#import "theme/MacLCDesign.h"

#import "MacLC-Swift.h"

#import "medialib/data/MacLCLibraryActions.h"
#import "medialib/data/MacLCLibraryStore.h"
#import "medialib/shell/MacLCLibraryFoldersController.h"
#import "medialib/shell/MacLCLibraryRouter.h"

// MARK: - Sidebar row model

/// A single row in the sidebar outline. Groups (Library, Playlists, Locations)
/// are flagged as headers.
@interface MacLCSidebarItem : NSObject
@property (copy) NSString *title;
/// The row's SF Symbol, outline style: the source list tints it with the
/// accent colour, as the macOS 26 sidebars of Finder and Music do.
@property (copy) NSString *symbol;
@property NSInteger segmentType;
@property BOOL isHeader;
@property (strong) NSMutableArray<MacLCSidebarItem *> *children;
/// For playlist rows, the underlying object to pass through the router.
@property (strong) VLCMediaLibraryPlaylist *playlist;
/// For bookmarked-folder rows, the underlying object.
@property (strong) VLCLibrarySegmentBookmarkedLocation *bookmark;
@end

@implementation MacLCSidebarItem
- (instancetype)init
{
    self = [super init];
    if (self) {
        _segmentType = VLCLibraryLowSentinelSegment;
        _children = [NSMutableArray array];
    }
    return self;
}
@end

static MacLCSidebarItem *MacLCSidebarRow(NSString *title, NSString *symbol,
                                         NSInteger segmentType)
{
    MacLCSidebarItem * const row = [[MacLCSidebarItem alloc] init];
    row.title = title;
    row.symbol = symbol;
    row.segmentType = segmentType;
    return row;
}

static MacLCSidebarItem *MacLCSidebarHeader(NSString *title, NSInteger segmentType)
{
    MacLCSidebarItem * const header = MacLCSidebarRow(title, nil, segmentType);
    header.isHeader = YES;
    return header;
}

static CGFloat MacLCSidebarSymbolSize(NSTableViewRowSizeStyle rowSize)
{
    switch (rowSize) {
        case NSTableViewRowSizeStyleSmall:
            return 12.0;
        case NSTableViewRowSizeStyleLarge:
            return 16.0;
        default:
            return 14.0;
    }
}

// MARK: - Private

static NSUserInterfaceItemIdentifier const kHeaderCellID = @"MacLCSidebarHeaderCell";
static NSUserInterfaceItemIdentifier const kRowCellID = @"MacLCSidebarRowCell";
static NSUserInterfaceItemIdentifier const kOutlineColumnID = @"MacLCSidebarOutlineColumn";

@interface MacLCLibrarySidebarViewController () <NSMenuDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate>
{
    NSScrollView *_scrollView;
    NSOutlineView *_outlineView;
    VLCLibraryWindow *__weak _libraryWindow;
    NSArray<MacLCSidebarItem *> *_rootItems;
    BOOL _updatingSelection;
    BOOL _observingWindow;
    NSProgressIndicator *_indexingSpinner;
}
@end

@implementation MacLCLibrarySidebarViewController

#pragma mark - Init

- (instancetype)initWithLibraryWindow:(VLCLibraryWindow *)libraryWindow
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _libraryWindow = libraryWindow;
    }
    return self;
}

#pragma mark - View lifecycle

- (void)loadView
{
    NSView * const container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 220, 400)];

    _outlineView = [[NSOutlineView alloc] initWithFrame:container.bounds];
    _outlineView.style = NSTableViewStyleSourceList;
    _outlineView.floatsGroupRows = NO;
    _outlineView.headerView = nil;
    _outlineView.rowSizeStyle = NSTableViewRowSizeStyleDefault;
    /* Empty when the screen shown has no row (the Playlists list). */
    _outlineView.allowsEmptySelection = YES;
    _outlineView.indentationPerLevel = 0;

    NSTableColumn * const column =
        [[NSTableColumn alloc] initWithIdentifier:kOutlineColumnID];
    column.resizingMask = NSTableColumnAutoresizingMask;
    [_outlineView addTableColumn:column];
    _outlineView.outlineTableColumn = column;
    /* The only column spans the sidebar, whatever its width. */
    _outlineView.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    _outlineView.autoresizingMask = NSViewWidthSizable;

    _outlineView.dataSource = self;
    _outlineView.delegate = self;
    /* The context menu is rebuilt for the clicked row each time it opens. */
    _outlineView.menu = [[NSMenu alloc] initWithTitle:@""];
    _outlineView.menu.delegate = self;

    _scrollView = [[NSScrollView alloc] initWithFrame:container.bounds];
    _scrollView.documentView = _outlineView;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.drawsBackground = NO;
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:_scrollView];

    /* A way to give that stays in sight without being a row: rows navigate,
     * this opens a sheet. A Liquid Glass capsule; only the heart is coloured,
     * the glass itself is never tinted. */
    NSButton * const supportButton =
        [NSButton buttonWithTitle:_NS("Support MacLC")
                            image:[[MacLCSupport sidebarSymbol] imageWithSymbolConfiguration:
                                      [NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.systemPinkColor]]]
                           target:self
                           action:@selector(showSupport:)];
    supportButton.bezelStyle = NSBezelStyleGlass;
    supportButton.controlSize = NSControlSizeLarge;
    supportButton.imagePosition = NSImageLeading;
    supportButton.imageHugsTitle = YES;
    supportButton.toolTip = _NS("Support MacLC with a gift through PayPal");
    supportButton.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:supportButton];

    [NSLayoutConstraint activateConstraints:@[
        [_scrollView.topAnchor constraintEqualToAnchor:container.topAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:supportButton.topAnchor
                                                 constant:-MacLCDesign.spacingS],
        [_scrollView.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [supportButton.leadingAnchor constraintEqualToAnchor:container.leadingAnchor
                                                    constant:MacLCDesign.spacingL],
        [supportButton.trailingAnchor constraintEqualToAnchor:container.trailingAnchor
                                                     constant:-MacLCDesign.spacingL],
        [supportButton.bottomAnchor constraintEqualToAnchor:container.bottomAnchor
                                                   constant:-MacLCDesign.spacingM],
    ]];

    self.view = container;
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    [self rebuildModel];
    /* The outline view asked for its rows when it got its data source, before
     * the model existed. */
    [_outlineView reloadData];

    // Expand all headers by default.
    for (MacLCSidebarItem * const item in _rootItems) {
        if (item.isHeader) {
            [_outlineView expandItem:item];
        }
    }

    NSNotificationCenter * const nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self
           selector:@selector(storeDidChange:)
               name:MacLCLibraryStoreDidChangeNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(storeIndexingDidChange:)
               name:MacLCLibraryStoreIndexingDidChangeNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(bookmarkedLocationsChanged:)
               name:VLCLibraryBookmarkedLocationsChanged
             object:nil];

    // Select the window's current segment, and follow it.
    [self selectRowForSegmentType:_libraryWindow.librarySegmentType];
    [_libraryWindow addObserver:self forKeyPath:@"librarySegmentType" options:0 context:nil];
    _observingWindow = YES;
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_observingWindow) {
        [_libraryWindow removeObserver:self forKeyPath:@"librarySegmentType"];
    }
}

- (void)viewDidLayout
{
    [super viewDidLayout];
    [_outlineView sizeLastColumnToFit];
}

#pragma mark - Model

- (void)rebuildModel
{
    NSMutableArray<MacLCSidebarItem *> * const items = [NSMutableArray array];

    BOOL const hasLibrary =
        VLCMain.sharedInstance.libraryController.shouldUseMediaLibrary;

    /* Watch: what the installed add-ons list (no media library needed). */
    MacLCSidebarItem * const watchHeader =
        MacLCSidebarHeader(_NS("Watch"), VLCLibraryWatchHomeSegmentType);
    [watchHeader.children addObjectsFromArray:@[
        MacLCSidebarRow(_NS("Home"), @"play.tv", VLCLibraryWatchHomeSegmentType),
        MacLCSidebarRow(_NS("Movies"), @"film.stack", VLCLibraryWatchMoviesSegmentType),
        MacLCSidebarRow(_NS("TV Shows"), @"tv", VLCLibraryWatchShowsSegmentType),
        MacLCSidebarRow(_NS("Favorites"), @"heart", VLCLibraryWatchFavoritesSegmentType),
        MacLCSidebarRow(_NS("History"), @"clock", VLCLibraryWatchHistorySegmentType),
        MacLCSidebarRow(_NS("Add-ons"), @"puzzlepiece.extension", VLCLibraryWatchAddonsSegmentType),
    ]];
    [items addObject:watchHeader];

    /* YouTube: its own group after Watch, as in the sections' file comment. */
    MacLCSidebarItem * const youTubeHeader =
        MacLCSidebarHeader(_NS("YouTube"), VLCLibraryYouTubeHomeSegmentType);
    [youTubeHeader.children addObjectsFromArray:@[
        MacLCSidebarRow(_NS("Home"), @"house", VLCLibraryYouTubeHomeSegmentType),
        MacLCSidebarRow(_NS("Subscriptions"), @"play.square.stack", VLCLibraryYouTubeSubscriptionsSegmentType),
        MacLCSidebarRow(_NS("History"), @"clock.arrow.circlepath", VLCLibraryYouTubeHistorySegmentType),
        MacLCSidebarRow(_NS("Watch Later"), @"clock", VLCLibraryYouTubeWatchLaterSegmentType),
        MacLCSidebarRow(_NS("Liked Videos"), @"hand.thumbsup", VLCLibraryYouTubeLikedSegmentType),
        MacLCSidebarRow(_NS("Playlists"), @"list.and.film", VLCLibraryYouTubePlaylistsSegmentType),
    ]];
    [items addObject:youTubeHeader];

    if (hasLibrary) {
        /* The library's own home, first of the Library group: "Home" is
         * Watch's. */
        MacLCSidebarItem * const libHeader =
            MacLCSidebarHeader(_NS("Library"), VLCLibraryHeaderSegmentType);
        [libHeader.children addObjectsFromArray:@[
            MacLCSidebarRow(_NS("Overview"), @"square.grid.2x2", VLCLibraryHomeSegmentType),
            MacLCSidebarRow(_NS("Videos"), @"film", VLCLibraryVideoSegmentType),
            MacLCSidebarRow(_NS("Shows"), @"tv", VLCLibraryShowsVideoSubSegmentType),
            MacLCSidebarRow(_NS("Artists"), @"music.mic", VLCLibraryArtistsMusicSubSegmentType),
            MacLCSidebarRow(_NS("Albums"), @"square.stack", VLCLibraryAlbumsMusicSubSegmentType),
            MacLCSidebarRow(_NS("Songs"), @"music.note", VLCLibrarySongsMusicSubSegmentType),
            MacLCSidebarRow(_NS("Genres"), @"guitars", VLCLibraryGenresMusicSubSegmentType),
            MacLCSidebarRow(_NS("Favorites"), @"star", VLCLibraryFavoritesSegmentType),
        ]];
        [items addObject:libHeader];

        MacLCSidebarItem * const playlistsHeader =
            MacLCSidebarHeader(_NS("Playlists"), VLCLibraryPlaylistsSegmentType);
        [playlistsHeader.children addObjectsFromArray:[self playlistRows]];
        [items addObject:playlistsHeader];
    }

    MacLCSidebarItem * const locationsHeader =
        MacLCSidebarHeader(_NS("Locations"), VLCLibraryBrowseSegmentType);
    [locationsHeader.children addObject:
        MacLCSidebarRow(_NS("Browse"), @"folder", VLCLibraryBrowseSegmentType)];

    // Bookmarked locations
    NSArray<NSString *> * const bookmarkMrls =
        [NSUserDefaults.standardUserDefaults stringArrayForKey:VLCLibraryBookmarkedLocationsKey];
    for (NSString * const mrl in bookmarkMrls) {
        /* Network locations and unparsable MRLs have no local path. */
        NSString * const path = [NSURL URLWithString:mrl].path;
        if (path.length == 0 || ![NSFileManager.defaultManager fileExistsAtPath:path]) {
            continue;
        }
        MacLCSidebarItem * const row =
            MacLCSidebarRow(mrl.lastPathComponent, @"folder",
                            VLCLibraryBrowseBookmarkedLocationSubSegmentType);
        row.bookmark = [[VLCLibrarySegmentBookmarkedLocation alloc]
            initWithSegmentType:VLCLibraryBrowseBookmarkedLocationSubSegmentType
                           name:mrl.lastPathComponent
                            mrl:mrl];
        [locationsHeader.children addObject:row];
    }
    [items addObject:locationsHeader];

    _rootItems = [items copy];
}

- (NSArray<MacLCSidebarItem *> *)playlistRows
{
    NSMutableArray<MacLCSidebarItem *> * const rows = [NSMutableArray array];
    for (VLCMediaLibraryPlaylist * const playlist in
         [MacLCLibraryStore.sharedStore itemsInCollection:MacLCLibraryCollectionPlaylists]) {
        MacLCSidebarItem * const row =
            MacLCSidebarRow(playlist.displayString, @"music.note.list",
                            VLCLibraryPlaylistsSegmentType);
        row.playlist = playlist;
        [rows addObject:row];
    }
    return rows;
}

#pragma mark - NSOutlineViewDataSource

- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
    if (item == nil) {
        return (NSInteger)_rootItems.count;
    }
    return (NSInteger)((MacLCSidebarItem *)item).children.count;
}

- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
    if (item == nil) {
        return _rootItems[index];
    }
    return ((MacLCSidebarItem *)item).children[index];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
    return ((MacLCSidebarItem *)item).isHeader;
}

#pragma mark - NSOutlineViewDelegate

- (BOOL)outlineView:(NSOutlineView *)outlineView isGroupItem:(id)item
{
    return ((MacLCSidebarItem *)item).isHeader;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldSelectItem:(id)item
{
    return !((MacLCSidebarItem *)item).isHeader;
}

- (NSView *)outlineView:(NSOutlineView *)outlineView
      viewForTableColumn:(NSTableColumn *)tableColumn
                    item:(id)item
{
    MacLCSidebarItem * const sidebarItem = (MacLCSidebarItem *)item;

    if (sidebarItem.isHeader) {
        NSTableCellView *cell =
            [outlineView makeViewWithIdentifier:kHeaderCellID owner:self];
        if (cell == nil) {
            cell = [[NSTableCellView alloc] init];
            cell.identifier = kHeaderCellID;

            NSTextField * const label = [NSTextField labelWithString:@""];
            label.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
            label.textColor = MacLCDesign.secondaryLabel;
            label.lineBreakMode = NSLineBreakByTruncatingTail;
            label.translatesAutoresizingMaskIntoConstraints = NO;
            [cell addSubview:label];
            cell.textField = label;

            [NSLayoutConstraint activateConstraints:@[
                [label.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor
                                                    constant:MacLCDesign.spacingXS],
                [label.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor
                                                     constant:-MacLCDesign.spacingXS],
                [label.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
            ]];
        }
        cell.textField.stringValue = sidebarItem.title;
        return cell;
    }

    NSTableCellView *cell =
        [outlineView makeViewWithIdentifier:kRowCellID owner:self];
    if (cell == nil) {
        cell = [[NSTableCellView alloc] init];
        cell.identifier = kRowCellID;

        /* A fixed column, so labels line up whatever the symbol's width. */
        NSImageView * const imageView = [[NSImageView alloc] init];
        imageView.translatesAutoresizingMaskIntoConstraints = NO;
        imageView.wantsLayer = YES;
        imageView.imageScaling = NSImageScaleNone;
        [cell addSubview:imageView];
        cell.imageView = imageView;

        NSTextField * const label = [NSTextField labelWithString:@""];
        label.font = [NSFont preferredFontForTextStyle:NSFontTextStyleBody
                                               options:@{}];
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.translatesAutoresizingMaskIntoConstraints = NO;
        [cell addSubview:label];
        cell.textField = label;

        [NSLayoutConstraint activateConstraints:@[
            [imageView.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor
                                                    constant:MacLCDesign.spacingXS],
            [imageView.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
            [imageView.widthAnchor constraintEqualToConstant:24.0],
            [label.leadingAnchor constraintEqualToAnchor:imageView.trailingAnchor
                                                constant:MacLCDesign.spacingS],
            [label.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor
                                                           constant:-MacLCDesign.spacingXS],
            [label.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
        ]];
    }

    /* Template image: the source list tints it with the accent colour and
     * draws it white on the selected row. Sized by the sidebar icon size
     * setting (System Settings > Appearance). */
    cell.imageView.image =
        [NSImage imageWithSystemSymbolName:sidebarItem.symbol accessibilityDescription:nil];
    cell.imageView.symbolConfiguration =
        [NSImageSymbolConfiguration configurationWithPointSize:MacLCSidebarSymbolSize(outlineView.effectiveRowSizeStyle)
                                                        weight:NSFontWeightRegular
                                                         scale:NSImageSymbolScaleMedium];
    cell.textField.stringValue = sidebarItem.title;

    return cell;
}

- (void)outlineViewSelectionDidChange:(NSNotification *)notification
{
    if (_updatingSelection) {
        return;
    }

    MacLCSidebarItem * const item =
        [_outlineView itemAtRow:_outlineView.selectedRow];
    if (item == nil || item.isHeader) {
        return;
    }

    /* The picked symbol settles from a slight press, like a button. */
    CALayer * const tileLayer =
        ((NSTableCellView *)[_outlineView viewAtColumn:0 row:_outlineView.selectedRow
                                       makeIfNecessary:NO]).imageView.layer;
    if (tileLayer != nil && !MacLCDesign.reducedMotion) {
        CASpringAnimation * const settle = [MacLCDesign emphasizedSpringForKeyPath:@"transform"];
        settle.fromValue = [NSValue valueWithCATransform3D:[MacLCDesign centeredScale:0.82 forLayer:tileLayer]];
        settle.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
        settle.duration = settle.settlingDuration;
        [tileLayer addAnimation:settle forKey:@"MacLCTileSettle"];
    }

    // Playlist rows go through the router.
    if (item.playlist != nil) {
        MacLCLibraryRouter * const router =
            [MacLCLibraryRouter routerForLibraryWindow:_libraryWindow];
        [router showPlaylist:item.playlist];
        return;
    }

    // Bookmarked-folder rows navigate to that folder in Browse.
    if (item.bookmark != nil) {
        _libraryWindow.librarySegmentType = VLCLibraryBrowseSegmentType;
        [_libraryWindow browseFolderByMrl:item.bookmark.mrl];
        return;
    }

    // Standard segment types.
    _libraryWindow.librarySegmentType = item.segmentType;
}

#pragma mark - Context menus

- (NSMenu *)outlineView:(NSOutlineView *)outlineView
   menuForItem:(id)item
{
    MacLCSidebarItem * const sidebarItem = (MacLCSidebarItem *)item;

    // Playlist rows: Play, Shuffle, Rename…, Delete Playlist…
    if (sidebarItem.playlist != nil) {
        NSMenu * const menu = [[NSMenu alloc] initWithTitle:@""];
        VLCMediaLibraryPlaylist * const playlist = sidebarItem.playlist;

        NSMenuItem * const playItem =
            [[NSMenuItem alloc] initWithTitle:_NS("Play")
                                      action:@selector(contextPlayPlaylist:)
                               keyEquivalent:@""];
        playItem.representedObject = playlist;
        playItem.target = self;
        [menu addItem:playItem];

        NSMenuItem * const shuffleItem =
            [[NSMenuItem alloc] initWithTitle:_NS("Shuffle")
                                      action:@selector(contextShufflePlaylist:)
                               keyEquivalent:@""];
        shuffleItem.representedObject = playlist;
        shuffleItem.target = self;
        [menu addItem:shuffleItem];

        [menu addItem:NSMenuItem.separatorItem];

        NSMenuItem * const renameItem =
            [[NSMenuItem alloc] initWithTitle:_NS("Rename\u2026")
                                      action:@selector(contextRenamePlaylist:)
                               keyEquivalent:@""];
        renameItem.representedObject = playlist;
        renameItem.target = self;
        [menu addItem:renameItem];

        NSMenuItem * const deleteItem =
            [[NSMenuItem alloc] initWithTitle:_NS("Delete Playlist\u2026")
                                      action:@selector(contextDeletePlaylist:)
                               keyEquivalent:@""];
        deleteItem.representedObject = playlist;
        deleteItem.target = self;
        [menu addItem:deleteItem];

        return menu;
    }

    // Library header: Library Folders…
    if (sidebarItem.isHeader &&
        sidebarItem.segmentType == VLCLibraryHeaderSegmentType) {
        NSMenu * const menu = [[NSMenu alloc] initWithTitle:@""];
        NSMenuItem * const foldersItem =
            [[NSMenuItem alloc] initWithTitle:_NS("Library Folders\u2026")
                                      action:@selector(contextShowLibraryFolders:)
                               keyEquivalent:@""];
        foldersItem.target = self;
        [menu addItem:foldersItem];
        return menu;
    }

    // Bookmarked folders: Remove from Sidebar
    if (sidebarItem.bookmark != nil) {
        NSMenu * const menu = [[NSMenu alloc] initWithTitle:@""];
        NSMenuItem * const removeItem =
            [[NSMenuItem alloc] initWithTitle:_NS("Remove from Sidebar")
                                      action:@selector(contextRemoveBookmark:)
                               keyEquivalent:@""];
        removeItem.representedObject = sidebarItem.bookmark;
        removeItem.target = self;
        [menu addItem:removeItem];
        return menu;
    }

    return nil;
}

- (void)contextPlayPlaylist:(NSMenuItem *)sender
{
    VLCMediaLibraryPlaylist * const playlist = sender.representedObject;
    [MacLCLibraryActions playItems:@[playlist] startingAt:0];
}

- (void)contextShufflePlaylist:(NSMenuItem *)sender
{
    VLCMediaLibraryPlaylist * const playlist = sender.representedObject;
    [MacLCLibraryActions shuffleItems:@[playlist]];
}

- (void)contextRenamePlaylist:(NSMenuItem *)sender
{
    VLCMediaLibraryPlaylist * const playlist = sender.representedObject;
    [MacLCLibraryActions renamePlaylist:playlist fromWindow:_libraryWindow];
}

- (void)contextDeletePlaylist:(NSMenuItem *)sender
{
    VLCMediaLibraryPlaylist * const playlist = sender.representedObject;
    [MacLCLibraryActions deletePlaylist:playlist fromWindow:_libraryWindow];
}

- (void)contextShowLibraryFolders:(NSMenuItem *)sender
{
    [MacLCLibraryFoldersController.sharedController beginSheetForWindow:_libraryWindow];
}

- (void)contextRemoveBookmark:(NSMenuItem *)sender
{
    VLCLibrarySegmentBookmarkedLocation * const bookmark = sender.representedObject;
    NSMutableArray<NSString *> * const locations =
        [[NSUserDefaults.standardUserDefaults
            stringArrayForKey:VLCLibraryBookmarkedLocationsKey] mutableCopy];
    [locations removeObject:bookmark.mrl];
    [NSUserDefaults.standardUserDefaults setObject:locations
                                            forKey:VLCLibraryBookmarkedLocationsKey];
    [NSNotificationCenter.defaultCenter
        postNotificationName:VLCLibraryBookmarkedLocationsChanged
                      object:nil];
}

#pragma mark - Right-click delivery

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    [menu removeAllItems];
    const NSInteger row = _outlineView.clickedRow;
    if (row < 0) {
        return;
    }
    NSMenu * const rowMenu = [self outlineView:_outlineView menuForItem:[_outlineView itemAtRow:row]];
    for (NSMenuItem * const item in rowMenu.itemArray.copy) {
        [rowMenu removeItem:item];
        [menu addItem:item];
    }
}

- (void)showSupport:(id)sender
{
    [MacLCSupport presentSheetIn:self.view.window completion:nil];
}

#pragma mark - selectSegment:

- (void)selectSegment:(NSInteger)segmentType
{
    [self selectRowForSegmentType:segmentType];
    /* Callers expect the old sidebar's behaviour: selecting navigates. */
    if (_libraryWindow.librarySegmentType != segmentType) {
        _libraryWindow.librarySegmentType = segmentType;
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
    [self selectRowForSegmentType:_libraryWindow.librarySegmentType];
}

/* Moves the selection to the segment's row without navigating. A playlist or
 * bookmark row stays selected when its segment is the one shown. */
- (void)selectRowForSegmentType:(NSInteger)segmentType
{
    const NSInteger selectedRow = _outlineView.selectedRow;
    if (selectedRow >= 0 &&
        ((MacLCSidebarItem *)[_outlineView itemAtRow:selectedRow]).segmentType == segmentType) {
        return;
    }

    _updatingSelection = YES;

    MacLCSidebarItem * const target = [self itemForSegmentType:segmentType];
    if (target != nil) {
        // Ensure the header is expanded.
        for (MacLCSidebarItem * const root in _rootItems) {
            if (root.isHeader && [root.children containsObject:target]) {
                [_outlineView expandItem:root];
                break;
            }
        }
        const NSInteger row = [_outlineView rowForItem:target];
        if (row >= 0) {
            [_outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:row]
                      byExtendingSelection:NO];
        }
    } else {
        [_outlineView deselectAll:nil];
    }

    _updatingSelection = NO;
}

- (MacLCSidebarItem *)itemForSegmentType:(NSInteger)segmentType
{
    for (MacLCSidebarItem * const root in _rootItems) {
        if (!root.isHeader && root.segmentType == segmentType) {
            return root;
        }
        for (MacLCSidebarItem * const child in root.children) {
            /* A playlist or bookmark row stands for one item, not for its
             * whole segment: only a click selects it. */
            if (child.segmentType == segmentType && child.playlist == nil && child.bookmark == nil) {
                return child;
            }
        }
    }
    return nil;
}

#pragma mark - Notifications

- (void)storeDidChange:(NSNotification *)notification
{
    NSSet<NSNumber *> * const changedCollections =
        notification.userInfo[MacLCLibraryStoreChangedCollectionsKey];
    if (changedCollections == nil ||
        [changedCollections containsObject:@(MacLCLibraryCollectionPlaylists)]) {
        [self reloadPlaylistRows];
    }
}

- (void)storeIndexingDidChange:(NSNotification *)notification
{
    [self updateIndexingUI];
}

- (void)bookmarkedLocationsChanged:(NSNotification *)notification
{
    [self reloadBookmarkRows];
}

- (void)reloadPlaylistRows
{
    MacLCSidebarItem *playlistsHeader = nil;
    for (MacLCSidebarItem * const root in _rootItems) {
        if (root.isHeader && root.segmentType == VLCLibraryPlaylistsSegmentType) {
            playlistsHeader = root;
            break;
        }
    }
    if (playlistsHeader == nil) {
        return;
    }

    [playlistsHeader.children removeAllObjects];
    [playlistsHeader.children addObjectsFromArray:[self playlistRows]];

    [_outlineView reloadItem:playlistsHeader reloadChildren:YES];
    [_outlineView expandItem:playlistsHeader];
}

- (void)reloadBookmarkRows
{
    // Rebuild the whole model and reload (bookmarks change rarely).
    NSInteger const selectedSegment =
        _libraryWindow.librarySegmentType;
    [self rebuildModel];
    [_outlineView reloadData];
    for (MacLCSidebarItem * const root in _rootItems) {
        if (root.isHeader) {
            [_outlineView expandItem:root];
        }
    }
    [self selectSegment:selectedSegment];
}

- (void)updateIndexingUI
{
    MacLCLibraryStore * const store = MacLCLibraryStore.sharedStore;
    if (store == nil) {
        return;
    }
    // Find the Library header and update its tooltip with indexing location.
    for (MacLCSidebarItem * const root in _rootItems) {
        if (root.isHeader && root.segmentType == VLCLibraryHeaderSegmentType) {
            const NSInteger row = [_outlineView rowForItem:root];
            if (row >= 0) {
                NSView * const cellView = [_outlineView viewAtColumn:0 row:row
                                                     makeIfNecessary:NO];
                if (store.isIndexing && store.indexingLocation.length > 0) {
                    cellView.toolTip = [NSString stringWithFormat:
                        _NS("Adding media from %@"), store.indexingLocation];
                } else {
                    cellView.toolTip = nil;
                }
            }
            break;
        }
    }
}

@end

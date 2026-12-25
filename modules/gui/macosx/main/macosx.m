/*****************************************************************************
 * macosx.m: Mac OS X module for vlc
 *****************************************************************************
 * Copyright (C) 2001-2014 VLC authors and VideoLAN
 *
 * Authors: Felix Paul Kühne <fkuehne at videolan dot org>
 *          David Fuhrmann <david dot fuhrmann at googlemail dot com>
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

/*****************************************************************************
 * Preamble
 *****************************************************************************/
#include <stdlib.h>                                      /* malloc(), free() */

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif

#define VLC_MODULE_LICENSE VLC_LICENSE_GPL_2_PLUS
#include <vlc_common.h>
#include <vlc_plugin.h>
#include <vlc_window.h>

/*****************************************************************************
 * External prototypes
 *****************************************************************************/
int  OpenIntf     (vlc_object_t *);
void CloseIntf    (vlc_object_t *);

int  WindowOpen   (vlc_window_t *);

/*****************************************************************************
 * Module descriptor
 *****************************************************************************/
#define VDEV_TEXT N_("Video device")
#define VDEV_LONGTEXT N_("Number of the screen to use by default to display " \
                         "videos in 'fullscreen'. The screen number correspondence can be found in "\
                         "the video device selection menu.")

#define OPAQUENESS_TEXT N_("Opaqueness")
#define OPAQUENESS_LONGTEXT N_("Set the transparency of the video output. 1 is non-transparent (default) " \
                                "0 is fully transparent.")

#define BLACK_TEXT N_("Black screens in fullscreen")
#define BLACK_LONGTEXT N_("In fullscreen mode, keep screen where there is no " \
                          "video displayed black")

#define AUTOPLAY_OSX_TEST N_("Auto-playback of new items")
#define AUTOPLAY_OSX_LONGTEXT N_("Start playback of new items immediately " \
                                 "once they were added.")

#define RECENT_ITEMS_TEXT N_("Keep Recent Items")
#define RECENT_ITEMS_LONGTEXT N_("By default, MacLC keeps a list of the last 10 items. " \
                                 "This feature can be disabled here.")

#define USE_APPLE_REMOTE_TEXT N_("Control playback with the Apple Remote")
#define USE_APPLE_REMOTE_LONGTEXT N_("By default, MacLC can be remotely controlled with the Apple Remote.")

#define USE_APPLE_REMOTE_VOLUME_TEXT N_("Control system volume with the Apple Remote")
#define USE_APPLE_REMOTE_VOLUME_LONGTEXT N_("By default, MacLC will control its own volume with the Apple Remote. However, you can choose to control the global system volume instead.")

#define DISPLAY_STATUS_ICONMENU_TEXT N_("Display MacLC status menu icon")
#define DISPLAY_STATUS_ICONMENU_LONGTEXT N_("By default, MacLC will show the statusbar icon menu. However, you can choose to disable it (restart required).")

#define USE_APPLE_REMOTE_PREVNEXT_TEXT N_("Control play queue items with the Apple Remote")
#define USE_APPLE_REMOTE_PREVNEXT_LONGTEXT N_("By default, MacLC will allow you to switch to the next or previous item with the Apple Remote. You can disable this behavior with this option.")

#define USE_MEDIAKEYS_TEXT N_("Control playback with media keys")
#define USE_MEDIAKEYS_LONGTEXT N_("By default, MacLC can be controlled using the media keys on modern Apple " \
                                  "keyboards.")

#define NATIVE_FULLSCREEN_MODE_ON_LION_TEXT N_("Use the native fullscreen mode")
#define NATIVE_FULLSCREEN_MODE_ON_LION_LONGTEXT N_("By default, MacLC uses the fullscreen mode known from previous Mac OS X releases. It can also use the native fullscreen mode on Mac OS X 10.7 and later.")

#define KEEPSIZE_TEXT N_("Resize interface to the native video size")
#define KEEPSIZE_LONGTEXT N_("You have two choices:\n" \
" - The interface will resize to the native video size\n" \
" - The video will fit to the interface size\n " \
"By default, interface resize to the native video size.")

#define PAUSE_MINIMIZED_TEXT N_("Pause the video playback when minimized")
#define PAUSE_MINIMIZED_LONGTEXT N_(\
"With this option enabled, the playback will be automatically paused when minimizing the window.")

#define ICONCHANGE_TEXT N_("Allow automatic icon changes")
#define ICONCHANGE_LONGTEXT N_("This option allows the interface to change its icon on various occasions.")

#define LOCK_ASPECT_RATIO_TEXT N_("Lock Aspect Ratio")

#define DIM_KEYBOARD_PLAYBACK_TEXT N_("Dim keyboard backlight during fullscreen playback")
#define DIM_KEYBOARD_PLAYBACK_LONGTEXT N_("Turn off the MacBook keyboard backlight while a video is playing in fullscreen. Automatic brightness adjustment should be disabled in System Preferences.")

#define ITUNES_TEXT N_("Control external music players")
#define ITUNES_LONGTEXT N_("MacLC will pause and resume supported music players on playback.")

#define AUTOLOAD_EXTENSIONS_TEXT N_("Automatically load extensions on startup")
#define AUTOLOAD_EXTENSIONS_LONGTEXT N_("Automatically load and enable MacLC extensions when the application starts.")

#define LOAD_FOLDER_FILES_TEXT N_("Add files in the same folder automatically")
#define LOAD_FOLDER_FILES_LONGTEXT N_("When a video or a song is opened from Finder, every media file sitting beside it in the same folder joins the queue in name order, starting with the file that was opened. Files in subfolders are left out.")

static const int itunes_list[] =
    { 0, 1, 2 };
static const char *const itunes_list_text[] = {
    N_("Do nothing"), N_("Pause iTunes / Spotify"), N_("Pause and resume iTunes / Spotify")
};

#define CONTINUE_PLAYBACK_TEXT N_("Continue playback where you left off")
#define CONTINUE_PLAYBACK_LONGTEXT N_("MacLC will store playback positions of the last 30 items you played. If you re-open one of those, playback will continue.")

static const int continue_playback_list[] =
{ 0, 1, 2 };
static const char *const continue_playback_list_text[] = {
    N_("Ask"), N_("Always"), N_("Never")
};

#define VOLUME_MAX_TEXT N_("Maximum Volume displayed")


vlc_module_begin()
    set_description(N_("Mac OS X interface"))
    set_capability("interface", 200)
    set_callbacks(OpenIntf, CloseIntf)
    set_subcategory(SUBCAT_INTERFACE_MAIN)
    cannot_unload_broken_library()

    set_section(N_("Appearance"), 0)
        add_bool("macosx-nativefullscreenmode", true, NATIVE_FULLSCREEN_MODE_ON_LION_TEXT, NATIVE_FULLSCREEN_MODE_ON_LION_LONGTEXT)
        add_bool("macosx-statusicon", true, DISPLAY_STATUS_ICONMENU_TEXT, DISPLAY_STATUS_ICONMENU_LONGTEXT)
        add_bool("macosx-icon-change", true, ICONCHANGE_TEXT, ICONCHANGE_LONGTEXT)
        add_integer_with_range("macosx-max-volume", 125, 60, 200, VOLUME_MAX_TEXT, NULL)
        add_obsolete_bool("macosx-large-text")  /* since 4.0.0 */

    set_section(N_("Behavior"), 0)
        add_bool("macosx-autoplay", true, AUTOPLAY_OSX_TEST, AUTOPLAY_OSX_LONGTEXT)
        add_bool("macosx-load-folder-files", true, LOAD_FOLDER_FILES_TEXT, LOAD_FOLDER_FILES_LONGTEXT)
        add_bool("macosx-recentitems", true, RECENT_ITEMS_TEXT, RECENT_ITEMS_LONGTEXT)
        add_bool("macosx-video-autoresize", true, KEEPSIZE_TEXT, KEEPSIZE_LONGTEXT)
        add_bool("macosx-pause-minimized", false, PAUSE_MINIMIZED_TEXT, PAUSE_MINIMIZED_LONGTEXT)
        add_bool("macosx-lock-aspect-ratio", true, LOCK_ASPECT_RATIO_TEXT, NULL)
        add_bool("macosx-dim-keyboard", false, DIM_KEYBOARD_PLAYBACK_TEXT, DIM_KEYBOARD_PLAYBACK_LONGTEXT)
        add_bool("macosx-autoload-extensions", true, AUTOLOAD_EXTENSIONS_TEXT, AUTOLOAD_EXTENSIONS_LONGTEXT)
        add_integer("macosx-control-itunes", 1, ITUNES_TEXT, ITUNES_LONGTEXT)
        change_integer_list(itunes_list, itunes_list_text)
        add_integer("macosx-continue-playback", 0, CONTINUE_PLAYBACK_TEXT, CONTINUE_PLAYBACK_LONGTEXT)
        change_integer_list(continue_playback_list, continue_playback_list_text)

    set_section(N_("Apple Remote and media keys"), 0)
        add_bool("macosx-appleremote", true, USE_APPLE_REMOTE_TEXT, USE_APPLE_REMOTE_LONGTEXT)
        add_bool("macosx-appleremote-sysvol", false, USE_APPLE_REMOTE_VOLUME_TEXT, USE_APPLE_REMOTE_VOLUME_LONGTEXT)
        add_bool("macosx-appleremote-prevnext", false, USE_APPLE_REMOTE_PREVNEXT_TEXT, USE_APPLE_REMOTE_PREVNEXT_LONGTEXT)
        add_bool("macosx-mediakeys", true, USE_MEDIAKEYS_TEXT, USE_MEDIAKEYS_LONGTEXT)

    add_obsolete_bool("macosx-show-sidebar") /* since 3.0.1 */
    add_obsolete_bool("macosx-interfacestyle") /* since 4.0.0 */
    add_obsolete_bool("macosx-show-playmode-buttons") /* since 4.0.0 */
    add_obsolete_bool("macosx-show-playback-buttons") /* since 4.0.0 */
    add_obsolete_bool("macosx-show-effects-button") /* since 4.0.0 */

#define HDR_MODE_TEXT N_("HDR Video Output Mode")
#define HDR_MODE_LONGTEXT N_( \
    "Controls how HDR video content is presented on macOS displays. " \
    "Auto: Uses native EDR on HDR/XDR displays and hardware tonemapping on SDR displays. " \
    "Force Native HDR: Always uses native EDR output. " \
    "Tone-map to SDR: Performs high quality tone mapping to SDR color space. " \
    "Disable HDR: Clamps and renders in standard SDR.")

#define EDR_HEADROOM_TEXT N_("EDR Headroom Scaling")
#define EDR_HEADROOM_LONGTEXT N_( \
    "Controls the extended dynamic range brightness scaling factor (0.0 for auto screen headroom).")

#define SDR_TO_HDR_TEXT N_("Play SDR video in HDR")
#define SDR_TO_HDR_LONGTEXT N_( \
    "Expands standard dynamic range video into the display's extended range, " \
    "on the GPU. Shadows and mid-tones are left as they are; only highlights " \
    "are lifted, up to the limit set below or the screen's own headroom, " \
    "whichever is lower. Has no effect on a display without extended range, " \
    "and none on video that is already HDR.")

#define SDR_TO_HDR_BOOST_TEXT N_("SDR to HDR highlight boost")
#define SDR_TO_HDR_BOOST_LONGTEXT N_( \
    "How much brighter than SDR white the brightest highlights are allowed to " \
    "become, as a multiple of SDR white (×100 = cd/m² in MacLC's HDR reference). " \
    "4 (400 cd/m²) is the default.")

#define SDR_TO_HDR_QUALITY_TEXT N_("SDR to HDR quality")
#define SDR_TO_HDR_QUALITY_LONGTEXT N_( \
    "Quality level for SDR to HDR expansion.")
static const char *const sdr_to_hdr_quality_list[] = {
    "auto", "fast", "balanced", "high", "maximum",
};
static const char *const sdr_to_hdr_quality_list_text[] = {
    N_("Automatic"), N_("Fast"), N_("Balanced"), N_("High"), N_("Maximum"),
};

#define SDR_TO_HDR_MIDTONES_TEXT N_("SDR to HDR mid-tones lift")
#define SDR_TO_HDR_MIDTONES_LONGTEXT N_( \
    "Lifting mid-tones brightens the whole picture the way HDR masters sit above SDR.")

#define SDR_TO_HDR_SATURATION_TEXT N_("SDR to HDR highlight colour")
#define SDR_TO_HDR_SATURATION_LONGTEXT N_( \
    "How colourful brightened highlights are.")

#define SDR_TO_HDR_DEBAND_TEXT N_("SDR to HDR smooth banding")
#define SDR_TO_HDR_DEBAND_LONGTEXT N_( \
    "Smooths banding in skies and gradients where highlights are brightened.")
static const char *const sdr_to_hdr_deband_list[] = {
    "off", "normal", "strong",
};
static const char *const sdr_to_hdr_deband_list_text[] = {
    N_("Off"), N_("Normal"), N_("Strong"),
};

#define SDR_TO_HDR_PROTECT_TEXT N_("Protect subtitles and logos")
#define SDR_TO_HDR_PROTECT_LONGTEXT N_( \
    "Keeps burnt-in subtitles and channel logos from getting brighter.")

static const int hdr_mode_list[] = { 0, 1, 2, 3 };
static const char *const hdr_mode_list_text[] = {
    N_("Auto (Native EDR on HDR screens, Tonemap on SDR)"),
    N_("Force Native EDR / HDR"),
    N_("Tone-map to SDR"),
    N_("Disable HDR"),
};

#define HDR_PRESENTATION_TEXT N_("HDR format")
#define HDR_PRESENTATION_LONGTEXT N_( \
    "Which of the formats an HDR video carries to show. Automatic lets MacLC " \
    "pick the best one for your display.")
static const char *const hdr_presentation_list[] = {
    "auto", "dolbyvision", "hdr10plus", "hdr10", "hlg", "sdr",
};
static const char *const hdr_presentation_list_text[] = {
    N_("Automatic"), N_("Dolby Vision"), N_("HDR10+"), N_("HDR10"),
    N_("HLG"), N_("SDR (tone-mapped)"),
};

#define HDR_PICTURE_TEXT N_("HDR picture")
#define HDR_PICTURE_LONGTEXT N_( \
    "How HDR video brighter than your display is fitted into it. Accurate " \
    "stays faithful to the master, Balanced keeps more highlight detail, " \
    "Bright lifts mid-tones at the cost of highlight detail and power.")
static const char *const hdr_picture_list[] = {
    "auto", "accurate", "balanced", "bright",
};
static const char *const hdr_picture_list_text[] = {
    N_("Automatic"), N_("Accurate"), N_("Balanced"), N_("Bright"),
};

#define HDR_HLG_TEXT N_("HLG brightness")
#define HDR_HLG_LONGTEXT N_( \
    "How HLG video is rendered. Like HDR10 renders it for a 1,000-nit " \
    "reference display, so its whites are as bright as those of HDR10 video " \
    "and highlights your display cannot reach are rolled off. Fitted to the " \
    "display renders it for your display's current brightness: calmer, and " \
    "close to how macOS itself shows HLG.")
static const char *const hdr_hlg_list[] = {
    "reference", "display",
};
static const char *const hdr_hlg_list_text[] = {
    N_("Like HDR10"), N_("Fitted to the display"),
};

#define HDR_CARD_TEXT N_("Show HDR options when a video opens")
#define HDR_CARD_LONGTEXT N_( \
    "Show a short card with the HDR format, MacLC's recommendation and the " \
    "choices available when an HDR video starts.")
static const int hdr_card_list[] = { 0, 1, 2 };
static const char *const hdr_card_list_text[] = {
    N_("Always"), N_("When the video offers a choice"), N_("Never"),
};

    set_section(N_("Video output"), 0)
        add_integer("macosx-vdev", 0, VDEV_TEXT, VDEV_LONGTEXT)
        add_float_with_range("macosx-opaqueness", 1, 0, 1, OPAQUENESS_TEXT, OPAQUENESS_LONGTEXT)
        add_bool("macosx-black", false, BLACK_TEXT, BLACK_LONGTEXT)
        add_integer("macosx-hdr-mode", 0, HDR_MODE_TEXT, HDR_MODE_LONGTEXT)
            change_integer_list(hdr_mode_list, hdr_mode_list_text)
        add_float("macosx-edr-headroom", 0.0f, EDR_HEADROOM_TEXT, EDR_HEADROOM_LONGTEXT)
        add_bool("macosx-sdr-to-hdr", false, SDR_TO_HDR_TEXT, SDR_TO_HDR_LONGTEXT)
        add_string("macosx-sdr-to-hdr-quality", "auto",
                   SDR_TO_HDR_QUALITY_TEXT, SDR_TO_HDR_QUALITY_LONGTEXT)
            change_string_list(sdr_to_hdr_quality_list, sdr_to_hdr_quality_list_text)
        add_float_with_range("macosx-sdr-to-hdr-boost", 4.0f, 1.0f, 16.0f,
                             SDR_TO_HDR_BOOST_TEXT, SDR_TO_HDR_BOOST_LONGTEXT)
        add_float_with_range("macosx-sdr-to-hdr-midtones", 0.0f, 0.0f, 1.0f,
                             SDR_TO_HDR_MIDTONES_TEXT, SDR_TO_HDR_MIDTONES_LONGTEXT)
        add_float_with_range("macosx-sdr-to-hdr-saturation", 1.0f, 0.5f, 1.5f,
                             SDR_TO_HDR_SATURATION_TEXT, SDR_TO_HDR_SATURATION_LONGTEXT)
        add_string("macosx-sdr-to-hdr-deband", "normal",
                   SDR_TO_HDR_DEBAND_TEXT, SDR_TO_HDR_DEBAND_LONGTEXT)
            change_string_list(sdr_to_hdr_deband_list, sdr_to_hdr_deband_list_text)
        add_bool("macosx-sdr-to-hdr-protect", true,
                 SDR_TO_HDR_PROTECT_TEXT, SDR_TO_HDR_PROTECT_LONGTEXT)
        add_string("maclc-hdr-presentation", "auto",
                   HDR_PRESENTATION_TEXT, HDR_PRESENTATION_LONGTEXT)
            change_string_list(hdr_presentation_list, hdr_presentation_list_text)
        add_string("maclc-hdr-picture", "auto",
                   HDR_PICTURE_TEXT, HDR_PICTURE_LONGTEXT)
            change_string_list(hdr_picture_list, hdr_picture_list_text)
        add_string("maclc-hdr-hlg", "reference",
                   HDR_HLG_TEXT, HDR_HLG_LONGTEXT)
            change_string_list(hdr_hlg_list, hdr_hlg_list_text)
        add_integer("maclc-hdr-card", 1, HDR_CARD_TEXT, HDR_CARD_LONGTEXT)
            change_integer_list(hdr_card_list, hdr_card_list_text)
        add_bool("maclc-hdr-dovi-hint", false,
                 N_("Video carries Dolby Vision"), NULL)
            change_private()
            change_volatile()
        add_float("maclc-hdr-display-peak", 0.0f,
                  N_("Display peak luminance assumed for HDR"), NULL)
            change_private()
            change_volatile()

    add_submodule()
        set_description("Mac OS X Video Output Provider")
        set_capability("vout window", 100)
        set_callback(WindowOpen)
vlc_module_end()

/* the following is fake code to make the pseudo VLC target for the macOS module compile and link */
#ifdef MACOS_PSEUDO_VLC
const char vlc_module_name[] = "macos-pseudo-vlc";

int main(int argc, char *argv[])
{
    return 0;
}
#endif

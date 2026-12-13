/*****************************************************************************
 * avsamplebuffer.h: Native multichannel output for AUHAL on macOS
 *****************************************************************************
 * SPDX-License-Identifier: LGPL-2.1-or-later
 *****************************************************************************/

#ifndef VLC_AUHAL_AVSAMPLEBUFFER_H
#define VLC_AUHAL_AVSAMPLEBUFFER_H

#include <CoreFoundation/CoreFoundation.h>

/* AUHAL keeps ownership of the selected device and of aout->sys while the
 * existing AVFoundation module owns an active multichannel stream. */
struct avs_stream {
    void *context;
    bool (*play)(void *, block_t *, vlc_tick_t);
    void (*pause)(void *, bool, vlc_tick_t);
    void (*flush)(void *);
    void (*volume)(void *, float);
    void (*mute)(void *, bool);
    void (*stop)(void *);
};

typedef int (*avs_open_cb)(struct avs_stream *, audio_output_t *,
                           audio_sample_format_t *, CFStringRef);

#endif

/*****************************************************************************
 * spatial_audio.h: Apple Spatial Mixer for multichannel PCM on macOS
 *****************************************************************************
 * SPDX-License-Identifier: LGPL-2.1-or-later
 *****************************************************************************/

#ifndef VLC_AUHAL_SPATIAL_AUDIO_H
#define VLC_AUHAL_SPATIAL_AUDIO_H

#include <stdbool.h>
#include <CoreAudio/CoreAudio.h>
#include <AudioToolbox/AudioToolbox.h>

typedef struct spatial_mixer spatial_mixer_t;

enum spatial_route {
    SPATIAL_OTHER,
    SPATIAL_SPEAKERS,
    SPATIAL_HEADPHONES,
    SPATIAL_AIRPODS,
};

enum spatial_route spatial_Classify(UInt32 transport, UInt32 source,
                                    UInt32 terminal, bool airpods);
enum spatial_route spatial_DeviceRoute(AudioDeviceID device);
enum spatial_route spatial_Select(const char *mode, enum spatial_route route,
                                  uint32_t input, uint32_t output);
OSStatus spatial_Open(spatial_mixer_t **, enum spatial_route, uint32_t layout,
                      unsigned rate, double *latency);
OSStatus spatial_Render(spatial_mixer_t *, float *samples, size_t frames);
void spatial_Reset(spatial_mixer_t *);
void spatial_Close(spatial_mixer_t *);

#endif

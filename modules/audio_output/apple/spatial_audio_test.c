/*****************************************************************************
 * spatial_audio_test.c: Silent, in-memory macOS spatial audio regression tests
 *****************************************************************************
 * SPDX-License-Identifier: LGPL-2.1-or-later
 *****************************************************************************/

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif
#undef NDEBUG
#include <assert.h>
#include <math.h>
#include <vlc_common.h>
#include <vlc_aout.h>
#include "spatial_audio.h"

static void CheckSelection(void)
{
    const UInt32 terminal = kAudioStreamTerminalTypeHeadphones;
    assert(spatial_Classify(kAudioDeviceTransportTypeBluetooth, 0, terminal, false) == SPATIAL_OTHER);
    assert(spatial_Classify(kAudioDeviceTransportTypeBluetoothLE, 0, terminal, false) == SPATIAL_OTHER);
    assert(spatial_Classify(kAudioDeviceTransportTypeBluetooth, 0, terminal, true) == SPATIAL_AIRPODS);
    assert(spatial_Classify(kAudioDeviceTransportTypeUSB, 0, terminal, false) == SPATIAL_HEADPHONES);

    const uint32_t stereo = AOUT_CHANS_STEREO, surround = AOUT_CHANS_5_1;
    assert(spatial_Select("auto", SPATIAL_SPEAKERS, surround, stereo) == SPATIAL_SPEAKERS);
    assert(spatial_Select("auto", SPATIAL_HEADPHONES, surround, stereo) == SPATIAL_HEADPHONES);
    assert(spatial_Select("auto", SPATIAL_AIRPODS, surround, stereo) == SPATIAL_AIRPODS);
    assert(spatial_Select("spatial", SPATIAL_AIRPODS, surround, stereo) == SPATIAL_HEADPHONES);
    assert(spatial_Select("stereo", SPATIAL_AIRPODS, surround, stereo) == SPATIAL_OTHER);
    assert(spatial_Select("auto", SPATIAL_OTHER, surround, stereo) == SPATIAL_OTHER);
    assert(spatial_Select("spatial", SPATIAL_OTHER, surround, stereo) == SPATIAL_HEADPHONES);
    assert(spatial_Select("spatial", SPATIAL_SPEAKERS, surround, stereo) == SPATIAL_SPEAKERS);
    assert(spatial_Select("stereo", SPATIAL_SPEAKERS, surround, stereo) == SPATIAL_OTHER);
    assert(spatial_Select("spatial", SPATIAL_SPEAKERS, stereo, stereo) == SPATIAL_OTHER);
    assert(spatial_Select("spatial", SPATIAL_HEADPHONES, surround, surround) == SPATIAL_OTHER);
    assert(spatial_Select("auto", SPATIAL_HEADPHONES, AOUT_CHANS_3_0, stereo) == SPATIAL_OTHER);
    assert(spatial_Select(NULL, SPATIAL_SPEAKERS, surround, stereo) == SPATIAL_OTHER);
}

static void CheckRender(enum spatial_route route, uint32_t layout, unsigned rate)
{
    const unsigned channels = vlc_popcount(layout);
    spatial_mixer_t *mixer;
    double latency;
    assert(spatial_Open(&mixer, route, layout, rate, &latency) == noErr);
    assert(mixer && isfinite(latency) && latency >= 0);

    /* Cross multiple render slices, including a short final slice. Inject an
     * impulse into each WG4 channel separately, including center and LFE. */
    enum { frames = 4095 };
    float pcm[frames * 8 + 1];
    for (unsigned ch = 0; ch < channels; ch++) {
        memset(pcm, 0, sizeof(pcm));
        pcm[1027 * channels + ch] = 0.25f;
        pcm[frames * channels] = 1;
        assert(spatial_Render(mixer, pcm, frames) == noErr);
        assert(pcm[frames * channels] == 1);

        double left = 0, right = 0;
        unsigned response = 0;
        for (unsigned i = 0; i < frames; i++) {
            float l = pcm[2 * i], r = pcm[2 * i + 1];
            assert(isfinite(l) && isfinite(r));
            left += l * l;
            right += r * r;
            if (fabsf(l) + fabsf(r) > 1.e-6f)
                response++;
        }
        assert(left + right > 0);
        if (ch < channels - 2) {
            /* A plain matrix downmix would leave a single impulse. */
            assert(response > 1);
            assert((ch % 2 == 0) ? left > right : right > left);
        } else
            assert(left > 0 && right > 0);

        spatial_Reset(mixer);
        memset(pcm, 0, sizeof(pcm));
        assert(spatial_Render(mixer, pcm, 257) == noErr);
        for (unsigned i = 0; i < 2 * 257; i++)
            assert(fabsf(pcm[i]) < 1.e-6f);
    }
    spatial_Close(mixer);
}

int main(void)
{
    CheckSelection();
    for (unsigned r = 0; r < 2; r++) {
        enum spatial_route route = r ? SPATIAL_HEADPHONES : SPATIAL_SPEAKERS;
        CheckRender(route, AOUT_CHANS_5_1, 48000);
        CheckRender(route, AOUT_CHANS_5_0_MIDDLE | AOUT_CHAN_LFE, 44100);
        CheckRender(route, AOUT_CHANS_7_1, 48000);
    }
    return 0;
}

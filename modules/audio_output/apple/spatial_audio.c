/*****************************************************************************
 * spatial_audio.c: Apple Spatial Mixer for multichannel PCM on macOS
 *****************************************************************************
 * SPDX-License-Identifier: LGPL-2.1-or-later
 *****************************************************************************/

#ifdef HAVE_CONFIG_H
# include "config.h"
#endif
#include <vlc_common.h>
#include <vlc_aout.h>
#include <IOKit/audio/IOAudioTypes.h>
#include "spatial_audio.h"

static UInt32 ReadProperty(AudioObjectID object, AudioObjectPropertySelector selector,
                           AudioObjectPropertyScope scope)
{
    AudioObjectPropertyAddress address = { selector, scope, kAudioObjectPropertyElementMain };
    UInt32 value, size = sizeof(value);
    return AudioObjectGetPropertyData(object, &address, 0, NULL, &size, &value)
           == noErr ? value : 0;
}

static bool IsAirPods(AudioDeviceID device, AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = { selector, kAudioObjectPropertyScopeGlobal,
                                           kAudioObjectPropertyElementMain };
    CFStringRef name;
    UInt32 size = sizeof(name);
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &name) != noErr || !name)
        return false;
    bool match = CFStringFind(name, CFSTR("AirPods"), kCFCompareCaseInsensitive).location
                 != kCFNotFound;
    CFRelease(name);
    return match;
}

static bool IsBluetooth(UInt32 transport)
{
    return transport == kAudioDeviceTransportTypeBluetooth ||
           transport == kAudioDeviceTransportTypeBluetoothLE;
}

enum spatial_route spatial_Classify(UInt32 transport, UInt32 source,
                                    UInt32 terminal, bool airpods)
{
    /* macOS also reports the headphones terminal for Bluetooth loudspeakers.
     * Only use a headphone renderer automatically with positive identification. */
    if (IsBluetooth(transport))
        return airpods ? SPATIAL_AIRPODS : SPATIAL_OTHER;
    if (source == kIOAudioOutputPortSubTypeInternalSpeaker)
        return SPATIAL_SPEAKERS;
    if (source == kIOAudioOutputPortSubTypeHeadphones ||
        terminal == kAudioStreamTerminalTypeHeadphones)
        return SPATIAL_HEADPHONES;
    return SPATIAL_OTHER;
}

enum spatial_route spatial_DeviceRoute(AudioDeviceID device)
{
    /* Use the selected HAL device, which can differ from the system default. */
    UInt32 transport = ReadProperty(device, kAudioDevicePropertyTransportType,
                                    kAudioObjectPropertyScopeGlobal);
    if (IsBluetooth(transport)) {
        bool airpods = IsAirPods(device, kAudioDevicePropertyModelUID) ||
                       IsAirPods(device, kAudioObjectPropertyName);
        return spatial_Classify(transport, 0, 0, airpods);
    }

    UInt32 source = ReadProperty(device, kAudioDevicePropertyDataSource,
                                 kAudioObjectPropertyScopeOutput);
    AudioStreamID stream = ReadProperty(device, kAudioDevicePropertyStreams,
                                        kAudioObjectPropertyScopeOutput);
    UInt32 terminal = stream ? ReadProperty(stream, kAudioStreamPropertyTerminalType,
                                             kAudioObjectPropertyScopeGlobal) : 0;
    return spatial_Classify(transport, source, terminal, false);
}

static AudioChannelLayoutTag LayoutTag(uint32_t layout)
{
    switch (layout) {
        case AOUT_CHANS_5_1:
        case AOUT_CHANS_5_0_MIDDLE | AOUT_CHAN_LFE:
            return kAudioChannelLayoutTag_MPEG_5_1_A;
        case AOUT_CHANS_7_1:
            return kAudioChannelLayoutTag_MPEG_7_1_C;
        default:
            return 0;
    }
}

enum spatial_route spatial_Select(const char *mode, enum spatial_route route,
                                  uint32_t input, uint32_t output)
{
    if (mode == NULL || !LayoutTag(input) || output != AOUT_CHANS_STEREO)
        return SPATIAL_OTHER;
    if (!strcmp(mode, "auto"))
        return route;
    if (!strcmp(mode, "spatial"))
        return route == SPATIAL_SPEAKERS ? SPATIAL_SPEAKERS : SPATIAL_HEADPHONES;
    return SPATIAL_OTHER;
}

enum { SLICE_FRAMES = 1024 };

struct spatial_mixer {
    AudioUnit unit;
    UInt32 channels;
    bool speakers;
    const float *input;
    UInt32 remaining;
    Float64 position;
    float stereo[2][SLICE_FRAMES];
};

/* VLC uses interleaved WG4 order. The mixer expects planar L R C LFE Ls Rs
 * [Rls Rrs]. Both 5.1 masks have just one surround pair, preceding C and LFE. */
static OSStatus PullInput(void *opaque, AudioUnitRenderActionFlags *flags,
                          const AudioTimeStamp *time, UInt32 bus, UInt32 frames,
                          AudioBufferList *buffers)
{
    VLC_UNUSED(flags); VLC_UNUSED(time); VLC_UNUSED(bus);
    spatial_mixer_t *m = opaque;
    if (frames > m->remaining || buffers->mNumberBuffers != m->channels)
        return kAudio_ParamError;

    const unsigned order[] = { 0, 1, m->channels - 2, m->channels - 1, 2, 3, 4, 5 };
    for (unsigned ch = 0; ch < m->channels; ch++) {
        AudioBuffer *buffer = &buffers->mBuffers[ch];
        if (!buffer->mData || buffer->mDataByteSize < frames * sizeof(float))
            return kAudio_ParamError;
        float *plane = buffer->mData;
        for (UInt32 i = 0; i < frames; i++)
            plane[i] = m->input[i * m->channels + order[ch]];
    }
    /* The built-in speaker renderer discards a dedicated LFE channel.
     * Fold it into both fronts at -6 dB each. Headphones handle LFE directly. */
    if (m->speakers) {
        float *left = buffers->mBuffers[0].mData;
        float *right = buffers->mBuffers[1].mData;
        float *lfe = buffers->mBuffers[3].mData;
        for (UInt32 i = 0; i < frames; i++) {
            left[i] += 0.5f * lfe[i];
            right[i] += 0.5f * lfe[i];
            lfe[i] = 0;
        }
    }
    m->input += frames * m->channels;
    m->remaining -= frames;
    return noErr;
}

static OSStatus SetFormat(AudioUnit unit, AudioUnitScope scope, unsigned rate,
                          AudioChannelLayoutTag tag)
{
    AudioStreamBasicDescription format = {
        .mSampleRate = rate,
        .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
        .mBytesPerPacket = sizeof(float), .mFramesPerPacket = 1,
        .mBytesPerFrame = sizeof(float), .mBitsPerChannel = 32,
        .mChannelsPerFrame = AudioChannelLayoutTag_GetNumberOfChannels(tag),
    };
    AudioChannelLayout layout = { .mChannelLayoutTag = tag };
    OSStatus err = AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat,
                                        scope, 0, &format, sizeof(format));
    if (err != noErr)
        return err;
    return AudioUnitSetProperty(unit, kAudioUnitProperty_AudioChannelLayout,
                                scope, 0, &layout, sizeof(layout));
}

static OSStatus SetUInt(AudioUnit unit, AudioUnitPropertyID key, AudioUnitScope scope,
                        UInt32 value)
{
    return AudioUnitSetProperty(unit, key, scope, 0, &value, sizeof(value));
}

OSStatus spatial_Open(spatial_mixer_t **out, enum spatial_route route, uint32_t layout,
                      unsigned rate, double *latency)
{
    *out = NULL;
    *latency = 0;
    AudioChannelLayoutTag tag = LayoutTag(layout);
    if (!tag || !rate || (route != SPATIAL_SPEAKERS && route != SPATIAL_HEADPHONES))
        return kAudio_ParamError;
    AudioComponentDescription desc = {
        .componentType = kAudioUnitType_Mixer,
        .componentSubType = kAudioUnitSubType_SpatialMixer,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
    };
    AudioComponent component = AudioComponentFindNext(NULL, &desc);
    if (!component)
        return kAudioUnitErr_FailedInitialization;
    spatial_mixer_t *m = calloc(1, sizeof(*m));
    if (!m)
        return kAudio_MemFullError;
    m->channels = AudioChannelLayoutTag_GetNumberOfChannels(tag);
    m->speakers = route == SPATIAL_SPEAKERS;
    OSStatus err = AudioComponentInstanceNew(component, &m->unit);
    if (err != noErr) {
        free(m);
        return err;
    }

    AudioUnit unit = m->unit;
    AURenderCallbackStruct callback = { PullInput, m };
    UInt32 output = m->speakers ? kSpatialMixerOutputType_BuiltInSpeakers
                                : kSpatialMixerOutputType_Headphones;
    const AudioUnitScope in = kAudioUnitScope_Input, global = kAudioUnitScope_Global;
    /* The default mixer mode bypasses spatialization for multichannel buses.
     * An ambience bed places each channel at its layout-defined position. */
    if ((err = SetUInt(unit, kAudioUnitProperty_ElementCount, in, 1)) ||
        (err = SetFormat(unit, kAudioUnitScope_Output, rate, kAudioChannelLayoutTag_Stereo)) ||
        (err = SetFormat(unit, in, rate, tag)) ||
        (err = SetUInt(unit, kAudioUnitProperty_SpatializationAlgorithm, in,
                       kSpatializationAlgorithm_UseOutputType)) ||
        (err = SetUInt(unit, kAudioUnitProperty_SpatialMixerSourceMode, in,
                       kSpatialMixerSourceMode_AmbienceBed)) ||
        (err = SetUInt(unit, kAudioUnitProperty_SpatialMixerOutputType, global, output)) ||
        (err = SetUInt(unit, kAudioUnitProperty_MaximumFramesPerSlice, global, SLICE_FRAMES)) ||
        (err = AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback,
                                    in, 0, &callback, sizeof(callback))) ||
        (err = AudioUnitInitialize(unit))) {
        AudioComponentInstanceDispose(unit);
        free(m);
        return err;
    }
    UInt32 size = sizeof(*latency);
    AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, global, 0, latency, &size);
    *out = m;
    return noErr;
}

OSStatus spatial_Render(spatial_mixer_t *m, float *samples, size_t frames)
{
    /* Both sides run at the same sample rate. Compact each slice in place
     * only after the mixer has consumed all its multichannel input. */
    m->input = samples;
    while (frames > 0) {
        UInt32 count = frames > SLICE_FRAMES ? SLICE_FRAMES : (UInt32)frames;
        m->remaining = count;
        AudioTimeStamp time = { .mSampleTime = m->position, .mFlags = kAudioTimeStampSampleTimeValid };
        AudioUnitRenderActionFlags flags = 0;
        struct { UInt32 count; AudioBuffer buffers[2]; } output = {
            2, { { 1, count * sizeof(float), m->stereo[0] },
                 { 1, count * sizeof(float), m->stereo[1] } }
        };
        OSStatus err = AudioUnitRender(m->unit, &flags, &time, 0, count, (AudioBufferList *)&output);
        if (err != noErr || m->remaining)
            return err != noErr ? err : kAudio_ParamError;
        /* Keep 3 dB of headroom for coincident channels. */
        const float gain = 0.70710678f;
        for (UInt32 i = 0; i < count; i++) {
            *samples++ = m->stereo[0][i] * gain;
            *samples++ = m->stereo[1][i] * gain;
        }
        m->position += count;
        frames -= count;
    }
    return noErr;
}

void spatial_Reset(spatial_mixer_t *m)
{
    AudioUnitReset(m->unit, kAudioUnitScope_Global, 0);
    m->position = 0;
}

void spatial_Close(spatial_mixer_t *m)
{
    AudioUnitUninitialize(m->unit);
    AudioComponentInstanceDispose(m->unit);
    free(m);
}

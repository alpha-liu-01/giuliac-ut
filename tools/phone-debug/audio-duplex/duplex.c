/*
 * UTDeck's port item P10 (docs/stage4-hardware.md, item 17): playback and recording in one Windows
 * process, as a game with voice chat does. Need for Speed Most Wanted played through DirectSound
 * (Wine's mixer: float32 stereo 48 kHz to PulseAudio) and recorded 11025 Hz mono the whole time; its
 * sound broke up while the recording ran.
 *
 *   duplex.exe SECONDS play|both|rec
 *
 * play: a quiet 440 Hz tone (5 % of full scale, about -26 dBFS) in a looping DirectSound buffer.
 * both: the same, and DirectSoundCapture recording 11025 Hz mono 16-bit into a looping buffer,
 *       read every 10 ms as a game would.
 * rec:  the recording only.
 * Built for x86-64 with UTDeck's llvm-mingw (its tools/ut-probe/win/build.sh fetches it):
 *   x86_64-w64-mingw32-clang -O2 -o duplex.exe duplex.c -ldsound -ldxguid -lole32
 * Run by duplex-test.sh. The system volume is not touched.
 */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <mmsystem.h>
#include <dsound.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    int seconds = argc > 1 ? atoi(argv[1]) : 10;
    int both = argc > 2 && (!strcmp(argv[2], "both") || !strcmp(argv[2], "rec"));
    int play = !(argc > 2 && !strcmp(argv[2], "rec"));
    if (seconds < 1 || seconds > 60) seconds = 10;

    IDirectSound8 *ds;
    HRESULT hr = DirectSoundCreate8(NULL, &ds, NULL);
    if (FAILED(hr)) { printf("DirectSoundCreate8 failed: 0x%08lx\n", hr); return 2; }
    IDirectSound8_SetCooperativeLevel(ds, GetDesktopWindow(), DSSCL_PRIORITY);

    WAVEFORMATEX f = { WAVE_FORMAT_PCM, 2, 48000, 48000 * 4, 4, 16, 0 };
    DSBUFFERDESC d = { sizeof(d), DSBCAPS_GLOBALFOCUS | DSBCAPS_GETCURRENTPOSITION2, 48000 * 4, 0, &f };
    IDirectSoundBuffer *buf;
    hr = IDirectSound8_CreateSoundBuffer(ds, &d, &buf, NULL);
    if (FAILED(hr)) { printf("CreateSoundBuffer failed: 0x%08lx\n", hr); return 2; }
    void *p1, *p2; DWORD n1, n2;
    IDirectSoundBuffer_Lock(buf, 0, 0, &p1, &n1, &p2, &n2, DSBLOCK_ENTIREBUFFER);
    short *s = p1;
    for (DWORD i = 0; i < n1 / 4; i++) {
        short v = (short)(1638 * sin(2 * M_PI * 440 * i / 48000.0));   /* 1 s holds 440 whole cycles */
        s[2 * i] = s[2 * i + 1] = v;
    }
    IDirectSoundBuffer_Unlock(buf, p1, n1, p2, n2);
    if (play) {
        IDirectSoundBuffer_Play(buf, 0, 0, DSBPLAY_LOOPING);
        printf("playing: DirectSound, 48000 Hz stereo, looping\n");
    }

    IDirectSoundCapture *dc = NULL;
    IDirectSoundCaptureBuffer *cb = NULL;
    if (both) {
        hr = DirectSoundCaptureCreate8(NULL, &dc, NULL);
        if (FAILED(hr)) { printf("DirectSoundCaptureCreate8 failed: 0x%08lx\n", hr); return 2; }
        WAVEFORMATEX cf = { WAVE_FORMAT_PCM, 1, 11025, 11025 * 2, 2, 16, 0 };
        DSCBUFFERDESC cd = { sizeof(cd), 0, 11025 * 2, 0, &cf, 0, NULL };
        hr = IDirectSoundCapture_CreateCaptureBuffer(dc, &cd, &cb, NULL);
        if (FAILED(hr)) { printf("CreateCaptureBuffer failed: 0x%08lx\n", hr); return 2; }
        IDirectSoundCaptureBuffer_Start(cb, DSCBSTART_LOOPING);
        printf("recording: DirectSoundCapture, 11025 Hz mono, looping\n");
    }

    DWORD start = GetTickCount(), read = 0, captured = 0;
    while (GetTickCount() - start < (DWORD)seconds * 1000) {
        Sleep(10);
        if (cb) {
            DWORD cap, rd;
            IDirectSoundCaptureBuffer_GetCurrentPosition(cb, &cap, &rd);
            DWORD len = (rd + 11025 * 2 - read) % (11025 * 2);
            if (len) {
                IDirectSoundCaptureBuffer_Lock(cb, read, len, &p1, &n1, &p2, &n2, 0);
                IDirectSoundCaptureBuffer_Unlock(cb, p1, n1, p2, n2);
                read = (read + len) % (11025 * 2);
                captured += len / 2;
            }
        }
    }
    if (cb) {
        IDirectSoundCaptureBuffer_Stop(cb);
        printf("recorded %lu frames in %d s (expected %d)\n", captured, seconds, 11025 * seconds);
    }
    IDirectSoundBuffer_Stop(buf);
    printf("done\n");
    return 0;
}

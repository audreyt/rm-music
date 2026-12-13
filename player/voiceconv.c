// voiceconv: S16_LE mono voice (HFP: 8, 16 or 32 kHz) on stdin -> S16_LE stereo 48 kHz on stdout,
// linearly interpolated and peak-normalized (gain capped so silence stays quiet).
//   voiceconv <input-rate> < voice.raw > note.pcm
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    int rate = argc > 1 ? atoi(argv[1]) : 8000;
    if (rate <= 0 || rate > 48000) {
        fprintf(stderr, "voiceconv: input rate must be 1..48000\n");
        return 2;
    }
    size_t cap = 1 << 20, n = 0;
    int16_t *in = malloc(cap * sizeof *in);
    size_t got;
    while (in && (got = fread(in + n, sizeof *in, cap - n, stdin)) > 0) {
        n += got;
        if (n == cap) in = realloc(in, (cap *= 2) * sizeof *in);
    }
    if (!in) return 1;

    int peak = 1;
    for (size_t i = 0; i < n; i++) {
        int a = abs(in[i]);
        if (a > peak) peak = a;
    }
    double gain = 23000.0 / peak;
    if (gain > 20.0) gain = 20.0;
    if (gain < 1.0) gain = 1.0;

    size_t out = n * (size_t)48000 / rate;
    int16_t frame[2];
    for (size_t j = 0; j < out; j++) {
        double pos = (double)j * rate / 48000;
        size_t i = (size_t)pos;
        int a = in[i], b = i + 1 < n ? in[i + 1] : in[i];
        double v = (a + (b - a) * (pos - i)) * gain;
        if (v > 32767) v = 32767;
        if (v < -32768) v = -32768;
        frame[0] = frame[1] = (int16_t)v;
        fwrite(frame, sizeof frame, 1, stdout);
    }
    free(in);
    return 0;
}

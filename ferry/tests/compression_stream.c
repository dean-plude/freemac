/* libcompression's streams (freemac 1.399): each algorithm encodes text fed in
 * small pieces into a small output buffer, and decodes it back the same way;
 * a buffer-encoded LZFSE stream ends without being told it is finished. */
#include <compression.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static size_t run(compression_stream_operation op, compression_algorithm a, const uint8_t *src, size_t n,
                  uint8_t *dst, size_t cap, int finalize_at_end, int *status)
{
    compression_stream s;
    if (compression_stream_init(&s, op, a) != COMPRESSION_STATUS_OK) {
        *status = 9;
        return 0;
    }
    size_t fed = 0, got = 0;
    uint8_t out[777];
    int r = COMPRESSION_STATUS_OK;
    for (int guard = 0; guard < 100000; guard++) {
        size_t piece = n - fed < 1000 ? n - fed : 1000;
        s.src_ptr = src + fed;
        s.src_size = piece;
        s.dst_ptr = out;
        s.dst_size = sizeof out;
        int last = fed + piece == n;
        r = compression_stream_process(&s, last && finalize_at_end ? COMPRESSION_STREAM_FINALIZE : 0);
        fed += piece - s.src_size;
        size_t made = sizeof out - s.dst_size;
        if (got + made > cap)
            break;
        memcpy(dst + got, out, made);
        got += made;
        if (r != COMPRESSION_STATUS_OK)
            break;
        if (last && !finalize_at_end && !made && !piece)
            break;    /* nothing more without being told it is finished */
    }
    compression_stream_destroy(&s);
    *status = r;
    return got;
}

int main(void)
{
    size_t n = 200000;
    uint8_t *text = malloc(n), *packed = malloc(2 * n + 4096), *back = malloc(n + 4096);
    for (size_t i = 0; i < n; i++)
        text[i] = "the quick brown fox jumps over the lazy dog, 0123456789\n"[i % 56] ^ (i / 5000 & 1);
    struct { const char *name; compression_algorithm a; } algs[] = {
        {"zlib", COMPRESSION_ZLIB}, {"lzma", COMPRESSION_LZMA}, {"lzfse", COMPRESSION_LZFSE}, {"lz4", COMPRESSION_LZ4}};
    for (int k = 0; k < 4; k++) {
        int st1, st2;
        size_t p = run(COMPRESSION_STREAM_ENCODE, algs[k].a, text, n, packed, 2 * n + 4096, 1, &st1);
        size_t b = run(COMPRESSION_STREAM_DECODE, algs[k].a, packed, p, back, n + 4096, 1, &st2);
        printf("%s: encoded ends %d, decoded ends %d, same text %d\n", algs[k].name, st1, st2,
               b == n && !memcmp(back, text, n));
    }
    size_t p = compression_encode_buffer(packed, 2 * n + 4096, text, n, NULL, COMPRESSION_LZFSE);
    int st;
    size_t b = run(COMPRESSION_STREAM_DECODE, COMPRESSION_LZFSE, packed, p, back, n + 4096, 0, &st);
    printf("lzfse from a buffer, unfinalized: ends %d, same text %d\n", st, b == n && !memcmp(back, text, n));
    p = compression_encode_buffer(packed, 2 * n + 4096, text, n, NULL, COMPRESSION_ZLIB);
    b = run(COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB, packed, p, back, n + 4096, 0, &st);
    printf("zlib from a buffer, unfinalized: ends %d, same text %d\n", st, b == n && !memcmp(back, text, n));
    compression_stream s;
    printf("brotli refused: %d\n", compression_stream_init(&s, COMPRESSION_STREAM_ENCODE, COMPRESSION_BROTLI));
    uint8_t junk[64] = "not compressed at all, just words in a row";
    b = run(COMPRESSION_STREAM_DECODE, COMPRESSION_LZMA, junk, sizeof junk, back, n, 1, &st);
    printf("damaged lzma input: %d\n", st);
    return 0;
}

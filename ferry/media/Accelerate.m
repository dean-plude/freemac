/* SPDX-License-Identifier: GPL-3.0-or-later
 * Accelerate.framework for Ferry (freemac 1.232): vImage's buffers, from
 * Apple's public documentation, drawn with Ferry's Core Graphics. Only the
 * calls in Accelerate/Accelerate.h are here. */
#import <Foundation/Foundation.h>
#include <Accelerate/Accelerate.h>
#include <stdlib.h>
#include <string.h>

vImage_Error vImageBuffer_Init(vImage_Buffer *buf, vImagePixelCount height, vImagePixelCount width,
                               uint32_t pixelBits, vImage_Flags flags)
{
    if (!buf || !pixelBits)
        return kvImageNullPointerArgument;
    size_t row = ((width * pixelBits + 7) / 8 + 63) / 64 * 64;
    if (flags & kvImageNoAllocate) {
        buf->height = height;
        buf->width = width;
        buf->rowBytes = row;
        return (vImage_Error)(row * height);
    }
    void *data = NULL;
    if (posix_memalign(&data, 64, row * height ? row * height : 64))
        return kvImageMemoryAllocationError;
    buf->data = data;
    buf->height = height;
    buf->width = width;
    buf->rowBytes = row;
    return kvImageNoError;
}

vImage_Error vImageCopyBuffer(const vImage_Buffer *src, const vImage_Buffer *dest, size_t pixelSize, vImage_Flags flags)
{
    if (!src || !dest || !src->data || !dest->data)
        return kvImageNullPointerArgument;
    if (src->width != dest->width || src->height != dest->height)
        return kvImageBufferSizeMismatch;
    size_t bytes = src->width * pixelSize;
    for (vImagePixelCount y = 0; y < src->height; y++)
        memmove((char *)dest->data + y * dest->rowBytes, (const char *)src->data + y * src->rowBytes, bytes);
    return kvImageNoError;
}

static CGColorSpaceRef space_of(const vImage_CGImageFormat *f)
{
    return f->colorSpace ? CGColorSpaceRetain(f->colorSpace) : CGColorSpaceCreateDeviceRGB();
}

vImage_Error vImageBuffer_InitWithCGImage(vImage_Buffer *buf, vImage_CGImageFormat *format,
                                          const CGFloat *backgroundColor, CGImageRef image, vImage_Flags flags)
{
    if (!buf || !format || !image)
        return kvImageNullPointerArgument;
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    if (!(flags & kvImageNoAllocate)) {
        vImage_Error e = vImageBuffer_Init(buf, h, w, format->bitsPerPixel, flags);
        if (e != kvImageNoError)
            return e;
    } else if (!buf->data) {
        return kvImageNullPointerArgument;
    }
    CGColorSpaceRef space = space_of(format);
    CGContextRef c = CGBitmapContextCreate(buf->data, buf->width, buf->height, format->bitsPerComponent,
                                           buf->rowBytes, space, format->bitmapInfo);
    CGColorSpaceRelease(space);
    if (!c)
        return kvImageInvalidImageFormat;
    if (flags & kvImageBackgroundColorFill && backgroundColor) {
        CGContextSetRGBFillColor(c, backgroundColor[0], backgroundColor[1], backgroundColor[2], 1);
        CGContextFillRect(c, CGRectMake(0, 0, buf->width, buf->height));
    } else {
        CGContextClearRect(c, CGRectMake(0, 0, buf->width, buf->height));
    }
    CGContextDrawImage(c, CGRectMake(0, 0, buf->width, buf->height), image);
    CGContextRelease(c);
    return kvImageNoError;
}

CGImageRef vImageCreateCGImageFromBuffer(const vImage_Buffer *buf, const vImage_CGImageFormat *format,
                                         void (*callback)(void *userData, void *buf_data), void *userData,
                                         vImage_Flags flags, vImage_Error *error)
{
    if (!buf || !format || !buf->data) {
        if (error) *error = kvImageNullPointerArgument;
        return NULL;
    }
    CGColorSpaceRef space = space_of(format);
    CGContextRef c = CGBitmapContextCreate(buf->data, buf->width, buf->height, format->bitsPerComponent,
                                           buf->rowBytes, space, format->bitmapInfo);
    CGColorSpaceRelease(space);
    CGImageRef image = c ? CGBitmapContextCreateImage(c) : NULL;
    if (c)
        CGContextRelease(c);
    if (error) *error = image ? kvImageNoError : kvImageInvalidImageFormat;
    /* the picture holds its own copy, so the buffer is the caller's again */
    if (image && callback)
        callback(userData, buf->data);
    return image;
}

/* ---- vDSP (freemac 1.265, Ferry 0.88.0; first seen in Obsidian, whose
 * Chromium uses it for audio). From Apple's public documentation of each
 * call: strides count elements, and vDSP_vsub's first vector is the one
 * subtracted. The real FFT keeps vDSP's packing and scaling: forward, the
 * spectrum comes out doubled, the DC term in realp[0] and the Nyquist term
 * in imagp[0]; inverse undoes the packing without dividing, so a forward
 * then inverse pass gives back 2N times the input, as on a Mac. */
#include <math.h>

void vDSP_vadd(const float *A, vDSP_Stride IA, const float *B, vDSP_Stride IB, float *C, vDSP_Stride IC, vDSP_Length N)
{
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] + B[n * IB];
}

void vDSP_vsub(const float *B, vDSP_Stride IB, const float *A, vDSP_Stride IA, float *C, vDSP_Stride IC, vDSP_Length N)
{
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] - B[n * IB];
}

void vDSP_vmul(const float *A, vDSP_Stride IA, const float *B, vDSP_Stride IB, float *C, vDSP_Stride IC, vDSP_Length N)
{
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] * B[n * IB];
}

void vDSP_vsmul(const float *A, vDSP_Stride IA, const float *B, float *C, vDSP_Stride IC, vDSP_Length N)
{
    float b = *B;
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] * b;
}

void vDSP_vsadd(const float *A, vDSP_Stride IA, const float *B, float *C, vDSP_Stride IC, vDSP_Length N)
{
    float b = *B;
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] + b;
}

void vDSP_vsma(const float *A, vDSP_Stride IA, const float *B, const float *C, vDSP_Stride IC, float *D,
               vDSP_Stride ID, vDSP_Length N)
{
    float b = *B;
    for (vDSP_Length n = 0; n < N; n++)
        D[n * ID] = A[n * IA] * b + C[n * IC];
}

void vDSP_vclip(const float *A, vDSP_Stride IA, const float *B, const float *C, float *D, vDSP_Stride ID, vDSP_Length N)
{
    float lo = *B, hi = *C;
    for (vDSP_Length n = 0; n < N; n++) {
        float v = A[n * IA];
        D[n * ID] = v < lo ? lo : v > hi ? hi : v;
    }
}

void vDSP_maxmgv(const float *A, vDSP_Stride IA, float *C, vDSP_Length N)
{
    float m = 0;
    for (vDSP_Length n = 0; n < N; n++)
        if (fabsf(A[n * IA]) > m)
            m = fabsf(A[n * IA]);
    *C = m;
}

void vDSP_svesq(const float *A, vDSP_Stride IA, float *C, vDSP_Length N)
{
    float s = 0;
    for (vDSP_Length n = 0; n < N; n++)
        s += A[n * IA] * A[n * IA];
    *C = s;
}

/* correlation with a positive filter stride; convolution when F points at the
 * filter's last element and IF is negative */
void vDSP_conv(const float *A, vDSP_Stride IA, const float *F, vDSP_Stride IF, float *C, vDSP_Stride IC,
               vDSP_Length N, vDSP_Length P)
{
    for (vDSP_Length n = 0; n < N; n++) {
        float s = 0;
        for (vDSP_Length p = 0; p < P; p++)
            s += A[(n + p) * IA] * F[(vDSP_Stride)p * IF];
        C[n * IC] = s;
    }
}

/* a two-pole, two-zero filter: C holds N + 2 values, the first two given */
void vDSP_deq22D(const double *A, vDSP_Stride IA, const double *B, double *C, vDSP_Stride IC, vDSP_Length N)
{
    for (vDSP_Length n = 2; n < N + 2; n++)
        C[n * IC] = A[n * IA] * B[0] + A[(n - 1) * IA] * B[1] + A[(n - 2) * IA] * B[2] - C[(n - 1) * IC] * B[3] -
                    C[(n - 2) * IC] * B[4];
}

void vDSP_deq22(const float *A, vDSP_Stride IA, const float *B, float *C, vDSP_Stride IC, vDSP_Length N)
{
    for (vDSP_Length n = 2; n < N + 2; n++)
        C[n * IC] = A[n * IA] * B[0] + A[(n - 1) * IA] * B[1] + A[(n - 2) * IA] * B[2] - C[(n - 1) * IC] * B[3] -
                    C[(n - 2) * IC] * B[4];
}

/* interleaved to split complex: IC counts floats (2 for packed pairs) */
void vDSP_ctoz(const DSPComplex *C, vDSP_Stride IC, const DSPSplitComplex *Z, vDSP_Stride IZ, vDSP_Length N)
{
    const float *c = (const float *)C;
    for (vDSP_Length n = 0; n < N; n++) {
        Z->realp[n * IZ] = c[n * IC];
        Z->imagp[n * IZ] = c[n * IC + 1];
    }
}

void vDSP_ztoc(const DSPSplitComplex *Z, vDSP_Stride IZ, DSPComplex *C, vDSP_Stride IC, vDSP_Length N)
{
    float *c = (float *)C;
    for (vDSP_Length n = 0; n < N; n++) {
        c[n * IC] = Z->realp[n * IZ];
        c[n * IC + 1] = Z->imagp[n * IZ];
    }
}

/* C = A * B, or conj(A) * B when Conjugate is -1 */
void vDSP_zvmul(const DSPSplitComplex *A, vDSP_Stride IA, const DSPSplitComplex *B, vDSP_Stride IB,
                const DSPSplitComplex *C, vDSP_Stride IC, vDSP_Length N, int Conjugate)
{
    for (vDSP_Length n = 0; n < N; n++) {
        float ar = A->realp[n * IA], ai = A->imagp[n * IA];
        if (Conjugate == -1)
            ai = -ai;
        float br = B->realp[n * IB], bi = B->imagp[n * IB];
        C->realp[n * IC] = ar * br - ai * bi;
        C->imagp[n * IC] = ar * bi + ai * br;
    }
}

struct OpaqueFFTSetup {
    vDSP_Length log2n;
};

FFTSetup vDSP_create_fftsetup(vDSP_Length Log2n, FFTRadix Radix)
{
    (void)Radix;
    if (Log2n > 24)
        return NULL;
    FFTSetup s = malloc(sizeof *s);
    if (s)
        s->log2n = Log2n;
    return s;
}

void vDSP_destroy_fftsetup(FFTSetup setup) { free(setup); }

/* an in-place radix-2 FFT of n (a power of two) points; sign -1 forward.
 * The complex products are written out, as there is no compiler runtime here. */
static void fft_complex(double *xr, double *xi, size_t n, int sign)
{
    for (size_t i = 1, j = 0; i < n; i++) {
        size_t bit = n >> 1;
        for (; j & bit; bit >>= 1)
            j ^= bit;
        j ^= bit;
        if (i < j) {
            double t = xr[i]; xr[i] = xr[j]; xr[j] = t;
            t = xi[i]; xi[i] = xi[j]; xi[j] = t;
        }
    }
    for (size_t len = 2; len <= n; len <<= 1) {
        double a = sign * 2 * M_PI / (double)len;
        for (size_t k = 0; k < len / 2; k++) {
            double wr = cos(a * (double)k), wi = sin(a * (double)k);
            for (size_t i = k; i < n; i += len) {
                size_t m = i + len / 2;
                double vr = xr[m] * wr - xi[m] * wi, vi = xr[m] * wi + xi[m] * wr;
                xr[m] = xr[i] - vr;
                xi[m] = xi[i] - vi;
                xr[i] += vr;
                xi[i] += vi;
            }
        }
    }
}

void vDSP_fft_zrip(FFTSetup Setup, const DSPSplitComplex *C, vDSP_Stride IC, vDSP_Length Log2N, FFTDirection Direction)
{
    if (!Setup || Log2N > Setup->log2n || Log2N < 1)
        return;
    size_t n = (size_t)1 << Log2N, h = n / 2;
    double *xr = calloc(2 * n, sizeof *xr);
    if (!xr)
        return;
    double *xi = xr + n;
    float *re = C->realp, *im = C->imagp;
    if (Direction == kFFTDirection_Forward) {
        for (size_t k = 0; k < h; k++) {
            xr[2 * k] = re[k * IC];
            xr[2 * k + 1] = im[k * IC];
        }
        fft_complex(xr, xi, n, -1);
        re[0] = (float)(2 * xr[0]);
        im[0] = (float)(2 * xr[h]);
        for (size_t k = 1; k < h; k++) {
            re[k * IC] = (float)(2 * xr[k]);
            im[k * IC] = (float)(2 * xi[k]);
        }
    } else {
        xr[0] = re[0];
        xr[h] = im[0];
        for (size_t k = 1; k < h; k++) {
            xr[k] = re[k * IC];
            xi[k] = im[k * IC];
            xr[n - k] = xr[k];
            xi[n - k] = -xi[k];
        }
        fft_complex(xr, xi, n, +1);
        for (size_t k = 0; k < h; k++) {
            re[k * IC] = (float)xr[2 * k];
            im[k * IC] = (float)xr[2 * k + 1];
        }
    }
    free(xr);
}

/* Every pixel of the buffer set to one four-byte colour, in the buffer's own
 * channel order (freemac 1.NEXT). */
vImage_Error vImageBufferFill_ARGB8888(const vImage_Buffer *dest, const Pixel_8888 color, vImage_Flags flags)
{
    (void)flags;
    if (!dest || !dest->data || !color)
        return kvImageNullPointerArgument;
    for (vImagePixelCount y = 0; y < dest->height; y++) {
        uint8_t *row = (uint8_t *)dest->data + y * dest->rowBytes;
        for (vImagePixelCount x = 0; x < dest->width; x++)
            memcpy(row + x * 4, color, 4);
    }
    return kvImageNoError;
}

/* Each byte of an 8-bit plane looked up in a table of 256 floats. */
vImage_Error vImageLookupTable_Planar8toPlanarF(const vImage_Buffer *src, const vImage_Buffer *dest,
                                                const Pixel_F table[256], vImage_Flags flags)
{
    (void)flags;
    if (!src || !dest || !src->data || !dest->data || !table)
        return kvImageNullPointerArgument;
    if (src->width != dest->width || src->height != dest->height)
        return kvImageBufferSizeMismatch;
    for (vImagePixelCount y = 0; y < src->height; y++) {
        const uint8_t *in = (const uint8_t *)src->data + y * src->rowBytes;
        float *out = (float *)((uint8_t *)dest->data + y * dest->rowBytes);
        for (vImagePixelCount x = 0; x < src->width; x++)
            out[x] = table[in[x]];
    }
    return kvImageNoError;
}

/* ---- freemac 1.323: what Ollama's llama.cpp calls ---------------------------------------- */

/* C = A / B; vDSP names the divisor first */
void vDSP_vdiv(const float *B, vDSP_Stride IB, const float *A, vDSP_Stride IA, float *C, vDSP_Stride IC, vDSP_Length N)
{
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] / B[n * IB];
}

/* D = A * b + c */
void vDSP_vsmsa(const float *A, vDSP_Stride IA, const float *B, const float *C, float *D, vDSP_Stride ID, vDSP_Length N)
{
    float b = *B, c = *C;
    for (vDSP_Length n = 0; n < N; n++)
        D[n * ID] = A[n * IA] * b + c;
}

void vDSP_maxv(const float *A, vDSP_Stride IA, float *C, vDSP_Length N)
{
    float m = -INFINITY;
    for (vDSP_Length n = 0; n < N; n++)
        if (A[n * IA] > m)
            m = A[n * IA];
    *C = m;
}

void vDSP_sve(const float *A, vDSP_Stride IA, float *C, vDSP_Length N)
{
    double s = 0;
    for (vDSP_Length n = 0; n < N; n++)
        s += A[n * IA];
    *C = (float)s;
}

/* the mean of the squares */
void vDSP_measqv(const float *A, vDSP_Stride IA, float *C, vDSP_Length N)
{
    double s = 0;
    for (vDSP_Length n = 0; n < N; n++)
        s += (double)A[n * IA] * A[n * IA];
    *C = N ? (float)(s / N) : 0.0f;
}

/* cblas_sgemm: C = alpha * op(A) * op(B) + beta * C, written from the BLAS
 * reference's definition. Row-major is column-major transposed, so both are
 * done as column-major. The two loops that do the work, a scaled sum of
 * columns and four dot products at once, have a version for processors
 * with AVX2 and FMA, picked once. */
typedef float sgemm_v4 __attribute__((vector_size(16), aligned(4)));
typedef float sgemm_v8 __attribute__((vector_size(32), aligned(4)));

static void axpy_sse(long n, float s, const float *x, float *y)
{
    long i = 0;
    sgemm_v4 vs = {s, s, s, s};
    for (; i + 4 <= n; i += 4)
        *(sgemm_v4 *)(y + i) += vs * *(const sgemm_v4 *)(x + i);
    for (; i < n; i++)
        y[i] += s * x[i];
}

__attribute__((target("avx2,fma"))) static void axpy_avx2(long n, float s, const float *x, float *y)
{
    long i = 0;
    sgemm_v8 vs = {s, s, s, s, s, s, s, s};
    for (; i + 8 <= n; i += 8)
        *(sgemm_v8 *)(y + i) += vs * *(const sgemm_v8 *)(x + i);
    for (; i < n; i++)
        y[i] += s * x[i];
}

/* out[r] = the dot product of a[r] with b, for four columns a[0..3] */
static void dot4_sse(long n, const float *const a[4], const float *b, float out[4])
{
    sgemm_v4 s0 = {0}, s1 = {0}, s2 = {0}, s3 = {0};
    long i = 0;
    for (; i + 4 <= n; i += 4) {
        sgemm_v4 v = *(const sgemm_v4 *)(b + i);
        s0 += v * *(const sgemm_v4 *)(a[0] + i);
        s1 += v * *(const sgemm_v4 *)(a[1] + i);
        s2 += v * *(const sgemm_v4 *)(a[2] + i);
        s3 += v * *(const sgemm_v4 *)(a[3] + i);
    }
    float r[4] = {s0[0] + s0[1] + s0[2] + s0[3], s1[0] + s1[1] + s1[2] + s1[3], s2[0] + s2[1] + s2[2] + s2[3],
                  s3[0] + s3[1] + s3[2] + s3[3]};
    for (; i < n; i++)
        for (int k = 0; k < 4; k++)
            r[k] += a[k][i] * b[i];
    memcpy(out, r, sizeof r);
}

__attribute__((target("avx2,fma"))) static void dot4_avx2(long n, const float *const a[4], const float *b, float out[4])
{
    sgemm_v8 s0 = {0}, s1 = {0}, s2 = {0}, s3 = {0};
    long i = 0;
    for (; i + 8 <= n; i += 8) {
        sgemm_v8 v = *(const sgemm_v8 *)(b + i);
        s0 += v * *(const sgemm_v8 *)(a[0] + i);
        s1 += v * *(const sgemm_v8 *)(a[1] + i);
        s2 += v * *(const sgemm_v8 *)(a[2] + i);
        s3 += v * *(const sgemm_v8 *)(a[3] + i);
    }
    float r[4] = {0, 0, 0, 0};
    for (int k = 0; k < 8; k++) {
        r[0] += s0[k];
        r[1] += s1[k];
        r[2] += s2[k];
        r[3] += s3[k];
    }
    for (; i < n; i++)
        for (int k = 0; k < 4; k++)
            r[k] += a[k][i] * b[i];
    memcpy(out, r, sizeof r);
}

static int sgemm_avx2(void)
{
    static int known = -1;
    if (known < 0) {
        unsigned a, b, c, d;
        __asm__ volatile("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(1), "c"(0));
        int fma = (c >> 12) & 1, osxsave = (c >> 27) & 1, avx = (c >> 28) & 1;
        int ymm = 0;
        if (osxsave) {
            unsigned lo, hi;
            __asm__ volatile("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
            ymm = (lo & 6) == 6;
        }
        __asm__ volatile("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(7), "c"(0));
        known = fma && avx && ymm && ((b >> 5) & 1);
        if (getenv("FERRY_ACCELERATE_NO_AVX2")) /* to try the other loops on a PC that has AVX2 */
            known = 0;
    }
    return known;
}

static void sgemm_col(int ta, int tb, long M, long N, long K, float alpha, const float *A, long lda, const float *B,
                      long ldb, float beta, float *C, long ldc)
{
    if (M <= 0 || N <= 0)
        return;
    for (long j = 0; j < N; j++) {
        float *c = C + j * ldc;
        if (beta == 0.0f)
            memset(c, 0, M * sizeof(float));
        else if (beta != 1.0f)
            for (long i = 0; i < M; i++)
                c[i] *= beta;
    }
    if (K <= 0 || alpha == 0.0f)
        return;
    int fast = sgemm_avx2();
    if (!ta) {
        /* column j of C gains alpha * op(B)[p][j] times column p of A */
        for (long j = 0; j < N; j++)
            for (long p = 0; p < K; p++) {
                float s = alpha * (tb ? B[j + p * ldb] : B[p + j * ldb]);
                if (s != 0.0f)
                    (fast ? axpy_avx2 : axpy_sse)(M, s, A + p * lda, C + j * ldc);
            }
        return;
    }
    /* op(A) is A transposed: each C[i][j] is a dot product of column i of A
     * with column j of op(B), copied together when B is transposed */
    float *packed = tb ? malloc(K * sizeof(float)) : NULL;
    if (tb && !packed)
        return;
    for (long j = 0; j < N; j++) {
        const float *b = B + j * ldb;
        if (tb) {
            for (long p = 0; p < K; p++)
                packed[p] = B[j + p * ldb];
            b = packed;
        }
        float *c = C + j * ldc;
        long i = 0;
        for (; i + 4 <= M; i += 4) {
            const float *a[4] = {A + i * lda, A + (i + 1) * lda, A + (i + 2) * lda, A + (i + 3) * lda};
            float d[4];
            (fast ? dot4_avx2 : dot4_sse)(K, a, b, d);
            for (int k = 0; k < 4; k++)
                c[i + k] += alpha * d[k];
        }
        for (; i < M; i++) {
            const float *a[4] = {A + i * lda, A + i * lda, A + i * lda, A + i * lda};
            float d[4];
            dot4_sse(K, a, b, d);
            c[i] += alpha * d[0];
        }
    }
    free(packed);
}

static void sgemm(int order, int transA, int transB, long M, long N, long K, float alpha, const float *A, long lda,
                  const float *B, long ldb, float beta, float *C, long ldc)
{
    int ta = transA != CblasNoTrans, tb = transB != CblasNoTrans;
    if (order == CblasRowMajor) /* C' = op(B)' op(A)' */
        sgemm_col(tb, ta, N, M, K, alpha, B, ldb, A, lda, beta, C, ldc);
    else
        sgemm_col(ta, tb, M, N, K, alpha, A, lda, B, ldb, beta, C, ldc);
}

void cblas_sgemm(enum CBLAS_ORDER Order, enum CBLAS_TRANSPOSE TransA, enum CBLAS_TRANSPOSE TransB, int M, int N, int K,
                 float alpha, const float *A, int lda, const float *B, int ldb, float beta, float *C, int ldc)
{
    sgemm(Order, TransA, TransB, M, N, K, alpha, A, lda, B, ldb, beta, C, ldc);
}

/* the new LAPACK's names (macOS 13.3), with int and with long sizes */
void sgemm_newlapack(int Order, int TransA, int TransB, int M, int N, int K, float alpha, const float *A, int lda,
                     const float *B, int ldb, float beta, float *C, int ldc) __asm__("_cblas_sgemm$NEWLAPACK");
void sgemm_newlapack(int Order, int TransA, int TransB, int M, int N, int K, float alpha, const float *A, int lda,
                     const float *B, int ldb, float beta, float *C, int ldc)
{
    sgemm(Order, TransA, TransB, M, N, K, alpha, A, lda, B, ldb, beta, C, ldc);
}

void sgemm_ilp64(int Order, int TransA, int TransB, long M, long N, long K, float alpha, const float *A, long lda,
                 const float *B, long ldb, float beta, float *C, long ldc) __asm__("_cblas_sgemm$NEWLAPACK$ILP64");
void sgemm_ilp64(int Order, int TransA, int TransB, long M, long N, long K, float alpha, const float *A, long lda,
                 const float *B, long ldb, float beta, float *C, long ldc)
{
    sgemm(Order, TransA, TransB, M, N, K, alpha, A, lda, B, ldb, beta, C, ldc);
}

/* ---- more of vDSP (freemac 1.333, Ferry 0.151.0): the element-wise calls
 * Surge XT's JUCE DSP code uses, in single and double precision, and an
 * out-of-place complex FFT. From Apple's public documentation of each call:
 * vDSP_vsubD's first vector is the one subtracted, vDSP_vma is A*B+C, and
 * vDSP_fft_zop scales neither way, like the rest of vDSP's FFTs. */
#define VDSP_ELEMENTWISE(T, S)                                                                                     \
    void vDSP_vabs##S(const T *A, vDSP_Stride IA, T *C, vDSP_Stride IC, vDSP_Length N)                             \
    {                                                                                                              \
        for (vDSP_Length n = 0; n < N; n++)                                                                        \
            C[n * IC] = A[n * IA] < 0 ? -A[n * IA] : A[n * IA];                                                    \
    }                                                                                                              \
    void vDSP_vneg##S(const T *A, vDSP_Stride IA, T *C, vDSP_Stride IC, vDSP_Length N)                             \
    {                                                                                                              \
        for (vDSP_Length n = 0; n < N; n++)                                                                        \
            C[n * IC] = -A[n * IA];                                                                                \
    }                                                                                                              \
    void vDSP_vclr##S(T *C, vDSP_Stride IC, vDSP_Length N)                                                         \
    {                                                                                                              \
        for (vDSP_Length n = 0; n < N; n++)                                                                        \
            C[n * IC] = 0;                                                                                         \
    }                                                                                                              \
    void vDSP_vfill##S(const T *A, T *C, vDSP_Stride IC, vDSP_Length N)                                            \
    {                                                                                                              \
        T a = *A;                                                                                                  \
        for (vDSP_Length n = 0; n < N; n++)                                                                        \
            C[n * IC] = a;                                                                                         \
    }                                                                                                              \
    void vDSP_vma##S(const T *A, vDSP_Stride IA, const T *B, vDSP_Stride IB, const T *C, vDSP_Stride IC, T *D,     \
                     vDSP_Stride ID, vDSP_Length N)                                                                \
    {                                                                                                              \
        for (vDSP_Length n = 0; n < N; n++)                                                                        \
            D[n * ID] = A[n * IA] * B[n * IB] + C[n * IC];                                                         \
    }                                                                                                              \
    void vDSP_vmax##S(const T *A, vDSP_Stride IA, const T *B, vDSP_Stride IB, T *C, vDSP_Stride IC, vDSP_Length N) \
    {                                                                                                              \
        for (vDSP_Length n = 0; n < N; n++)                                                                        \
            C[n * IC] = A[n * IA] > B[n * IB] ? A[n * IA] : B[n * IB];                                             \
    }                                                                                                              \
    void vDSP_vmin##S(const T *A, vDSP_Stride IA, const T *B, vDSP_Stride IB, T *C, vDSP_Stride IC, vDSP_Length N) \
    {                                                                                                              \
        for (vDSP_Length n = 0; n < N; n++)                                                                        \
            C[n * IC] = A[n * IA] < B[n * IB] ? A[n * IA] : B[n * IB];                                             \
    }
VDSP_ELEMENTWISE(float, )
VDSP_ELEMENTWISE(double, D)
#undef VDSP_ELEMENTWISE

void vDSP_vaddD(const double *A, vDSP_Stride IA, const double *B, vDSP_Stride IB, double *C, vDSP_Stride IC,
                vDSP_Length N)
{
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] + B[n * IB];
}

void vDSP_vsubD(const double *B, vDSP_Stride IB, const double *A, vDSP_Stride IA, double *C, vDSP_Stride IC,
                vDSP_Length N)
{
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] - B[n * IB];
}

void vDSP_vmulD(const double *A, vDSP_Stride IA, const double *B, vDSP_Stride IB, double *C, vDSP_Stride IC,
                vDSP_Length N)
{
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] * B[n * IB];
}

void vDSP_vsaddD(const double *A, vDSP_Stride IA, const double *B, double *C, vDSP_Stride IC, vDSP_Length N)
{
    double b = *B;
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] + b;
}

void vDSP_vsmulD(const double *A, vDSP_Stride IA, const double *B, double *C, vDSP_Stride IC, vDSP_Length N)
{
    double b = *B;
    for (vDSP_Length n = 0; n < N; n++)
        C[n * IC] = A[n * IA] * b;
}

void vDSP_vsmaD(const double *A, vDSP_Stride IA, const double *B, const double *C, vDSP_Stride IC, double *D,
                vDSP_Stride ID, vDSP_Length N)
{
    double b = *B;
    for (vDSP_Length n = 0; n < N; n++)
        D[n * ID] = A[n * IA] * b + C[n * IC];
}

void vDSP_vclipD(const double *A, vDSP_Stride IA, const double *B, const double *C, double *D, vDSP_Stride ID,
                 vDSP_Length N)
{
    double lo = *B, hi = *C;
    for (vDSP_Length n = 0; n < N; n++) {
        double v = A[n * IA];
        D[n * ID] = v < lo ? lo : v > hi ? hi : v;
    }
}

void vDSP_fft_zop(FFTSetup Setup, const DSPSplitComplex *A, vDSP_Stride IA, const DSPSplitComplex *C,
                  vDSP_Stride IC, vDSP_Length Log2N, FFTDirection Direction)
{
    if (!Setup || Log2N > Setup->log2n)
        return;
    size_t n = (size_t)1 << Log2N;
    double *xr = calloc(2 * n, sizeof *xr);
    if (!xr)
        return;
    double *xi = xr + n;
    for (size_t k = 0; k < n; k++) {
        xr[k] = A->realp[k * IA];
        xi[k] = A->imagp[k * IA];
    }
    fft_complex(xr, xi, n, Direction == kFFTDirection_Forward ? -1 : 1);
    for (size_t k = 0; k < n; k++) {
        C->realp[k * IC] = (float)xr[k];
        C->imagp[k * IC] = (float)xi[k];
    }
    free(xr);
}

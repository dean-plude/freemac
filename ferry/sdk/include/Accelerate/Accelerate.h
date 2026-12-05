/* SPDX-License-Identifier: GPL-3.0-or-later
 * Accelerate: vImage's types, from Apple's public documentation, for the
 * programs (Qt) that describe pictures with them, and the few vImage calls
 * media/Accelerate.c makes. */
#ifndef FERRY_ACCELERATE_H
#define FERRY_ACCELERATE_H
#include <CoreGraphics/CoreGraphics.h>
#include <stddef.h>

typedef unsigned long vImagePixelCount;
typedef ssize_t vImage_Error;
typedef uint32_t vImage_Flags;

typedef struct vImage_Buffer {
    void *data;
    vImagePixelCount height;
    vImagePixelCount width;
    size_t rowBytes;
} vImage_Buffer;

typedef struct vImage_CGImageFormat {
    uint32_t bitsPerComponent;
    uint32_t bitsPerPixel;
    CGColorSpaceRef colorSpace;
    CGBitmapInfo bitmapInfo;
    uint32_t version;
    const CGFloat *decode;
    CGColorRenderingIntent renderingIntent;
} vImage_CGImageFormat;

enum {
    kvImageNoError = 0,
    kvImageRoiLargerThanInputBuffer = -21766,
    kvImageInvalidKernelSize = -21767,
    kvImageInvalidEdgeStyle = -21768,
    kvImageInvalidOffset_X = -21769,
    kvImageInvalidOffset_Y = -21770,
    kvImageMemoryAllocationError = -21771,
    kvImageNullPointerArgument = -21772,
    kvImageInvalidParameter = -21773,
    kvImageBufferSizeMismatch = -21774,
    kvImageUnknownFlagsBit = -21775,
    kvImageInternalError = -21776,
    kvImageInvalidRowBytes = -21777,
    kvImageInvalidImageFormat = -21778,
    kvImageColorSyncIsAbsent = -21779,
    kvImageOutOfPlaceOperationRequired = -21780,
    kvImageInvalidImageObject = -21781,
    kvImageInvalidCVImageFormat = -21782,
    kvImageUnsupportedConversion = -21783,
    kvImageCoreVideoIsAbsent = -21784,
};
enum {
    kvImageNoFlags = 0,
    kvImageLeaveAlphaUnchanged = 1,
    kvImageCopyInPlace = 2,
    kvImageBackgroundColorFill = 4,
    kvImageEdgeExtend = 8,
    kvImageDoNotTile = 16,
    kvImageHighQualityResampling = 32,
    kvImageTruncateKernel = 64,
    kvImageGetTempBufferSize = 128,
    kvImagePrintDiagnosticsToConsole = 256,
    kvImageNoAllocate = 512,
};

vImage_Error vImageBuffer_Init(vImage_Buffer *buf, vImagePixelCount height, vImagePixelCount width,
                               uint32_t pixelBits, vImage_Flags flags);
vImage_Error vImageBuffer_InitWithCGImage(vImage_Buffer *buf, vImage_CGImageFormat *format,
                                          const CGFloat *backgroundColor, CGImageRef image, vImage_Flags flags);
CGImageRef vImageCreateCGImageFromBuffer(const vImage_Buffer *buf, const vImage_CGImageFormat *format,
                                         void (*callback)(void *userData, void *buf_data), void *userData,
                                         vImage_Flags flags, vImage_Error *error);
/* (freemac 1.NEXT: Java's images) */
typedef uint8_t Pixel_8888[4];
typedef float Pixel_F;
vImage_Error vImageBufferFill_ARGB8888(const vImage_Buffer *dest, const Pixel_8888 color, vImage_Flags flags);
vImage_Error vImageLookupTable_Planar8toPlanarF(const vImage_Buffer *src, const vImage_Buffer *dest,
                                                const Pixel_F table[256], vImage_Flags flags);
vImage_Error vImageCopyBuffer(const vImage_Buffer *src, const vImage_Buffer *dest, size_t pixelSize, vImage_Flags flags);


/* ---- vDSP (freemac 1.265, Ferry 0.88.0): the calls in media/Accelerate.m ---------- */
typedef unsigned long vDSP_Length;
typedef long vDSP_Stride;
typedef struct DSPComplex { float real, imag; } DSPComplex;
typedef struct DSPSplitComplex { float *realp, *imagp; } DSPSplitComplex;
typedef struct OpaqueFFTSetup *FFTSetup;
typedef int FFTDirection;
typedef int FFTRadix;
enum { kFFTDirection_Forward = +1, kFFTDirection_Inverse = -1 };
enum { kFFTRadix2 = 0, kFFTRadix3 = 1, kFFTRadix5 = 2 };
enum { FFT_FORWARD = kFFTDirection_Forward, FFT_INVERSE = kFFTDirection_Inverse, FFT_RADIX2 = kFFTRadix2 };
void vDSP_vadd(const float *A, vDSP_Stride IA, const float *B, vDSP_Stride IB, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vsub(const float *B, vDSP_Stride IB, const float *A, vDSP_Stride IA, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vmul(const float *A, vDSP_Stride IA, const float *B, vDSP_Stride IB, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vsmul(const float *A, vDSP_Stride IA, const float *B, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vsadd(const float *A, vDSP_Stride IA, const float *B, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vsma(const float *A, vDSP_Stride IA, const float *B, const float *C, vDSP_Stride IC, float *D,
               vDSP_Stride ID, vDSP_Length N);
void vDSP_vclip(const float *A, vDSP_Stride IA, const float *B, const float *C, float *D, vDSP_Stride ID, vDSP_Length N);
/* freemac 1.323 (Ollama's llama.cpp): */
void vDSP_vdiv(const float *B, vDSP_Stride IB, const float *A, vDSP_Stride IA, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vsmsa(const float *A, vDSP_Stride IA, const float *B, const float *C, float *D, vDSP_Stride ID, vDSP_Length N);
void vDSP_maxv(const float *A, vDSP_Stride IA, float *C, vDSP_Length N);
void vDSP_sve(const float *A, vDSP_Stride IA, float *C, vDSP_Length N);
void vDSP_measqv(const float *A, vDSP_Stride IA, float *C, vDSP_Length N);

/* BLAS's single-precision matrix product (freemac 1.323). The plain name
 * takes int sizes; the NEWLAPACK$ILP64 one, as programs built for the new
 * LAPACK with 64-bit integers call it, takes long ones. */
enum CBLAS_ORDER { CblasRowMajor = 101, CblasColMajor = 102 };
enum CBLAS_TRANSPOSE { CblasNoTrans = 111, CblasTrans = 112, CblasConjTrans = 113 };
void cblas_sgemm(enum CBLAS_ORDER Order, enum CBLAS_TRANSPOSE TransA, enum CBLAS_TRANSPOSE TransB, int M, int N, int K,
                 float alpha, const float *A, int lda, const float *B, int ldb, float beta, float *C, int ldc);
void vDSP_maxmgv(const float *A, vDSP_Stride IA, float *C, vDSP_Length N);
void vDSP_svesq(const float *A, vDSP_Stride IA, float *C, vDSP_Length N);
void vDSP_conv(const float *A, vDSP_Stride IA, const float *F, vDSP_Stride IF, float *C, vDSP_Stride IC,
               vDSP_Length N, vDSP_Length P);
void vDSP_deq22(const float *A, vDSP_Stride IA, const float *B, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_deq22D(const double *A, vDSP_Stride IA, const double *B, double *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_ctoz(const DSPComplex *C, vDSP_Stride IC, const DSPSplitComplex *Z, vDSP_Stride IZ, vDSP_Length N);
void vDSP_ztoc(const DSPSplitComplex *Z, vDSP_Stride IZ, DSPComplex *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_zvmul(const DSPSplitComplex *A, vDSP_Stride IA, const DSPSplitComplex *B, vDSP_Stride IB,
                const DSPSplitComplex *C, vDSP_Stride IC, vDSP_Length N, int Conjugate);
FFTSetup vDSP_create_fftsetup(vDSP_Length Log2n, FFTRadix Radix);
void vDSP_destroy_fftsetup(FFTSetup setup);
void vDSP_fft_zrip(FFTSetup Setup, const DSPSplitComplex *C, vDSP_Stride IC, vDSP_Length Log2N, FFTDirection Direction);
/* more of vDSP (freemac 1.333, Ferry 0.151.0; Surge XT's JUCE DSP code) */
void vDSP_vabs(const float *A, vDSP_Stride IA, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vabsD(const double *A, vDSP_Stride IA, double *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vneg(const float *A, vDSP_Stride IA, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vnegD(const double *A, vDSP_Stride IA, double *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vclr(float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vclrD(double *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vfill(const float *A, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vfillD(const double *A, double *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vma(const float *A, vDSP_Stride IA, const float *B, vDSP_Stride IB, const float *C, vDSP_Stride IC,
              float *D, vDSP_Stride ID, vDSP_Length N);
void vDSP_vmaD(const double *A, vDSP_Stride IA, const double *B, vDSP_Stride IB, const double *C, vDSP_Stride IC,
               double *D, vDSP_Stride ID, vDSP_Length N);
void vDSP_vmax(const float *A, vDSP_Stride IA, const float *B, vDSP_Stride IB, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vmaxD(const double *A, vDSP_Stride IA, const double *B, vDSP_Stride IB, double *C, vDSP_Stride IC,
                vDSP_Length N);
void vDSP_vmin(const float *A, vDSP_Stride IA, const float *B, vDSP_Stride IB, float *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vminD(const double *A, vDSP_Stride IA, const double *B, vDSP_Stride IB, double *C, vDSP_Stride IC,
                vDSP_Length N);
void vDSP_vaddD(const double *A, vDSP_Stride IA, const double *B, vDSP_Stride IB, double *C, vDSP_Stride IC,
                vDSP_Length N);
void vDSP_vsubD(const double *B, vDSP_Stride IB, const double *A, vDSP_Stride IA, double *C, vDSP_Stride IC,
                vDSP_Length N);
void vDSP_vmulD(const double *A, vDSP_Stride IA, const double *B, vDSP_Stride IB, double *C, vDSP_Stride IC,
                vDSP_Length N);
void vDSP_vsaddD(const double *A, vDSP_Stride IA, const double *B, double *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vsmulD(const double *A, vDSP_Stride IA, const double *B, double *C, vDSP_Stride IC, vDSP_Length N);
void vDSP_vsmaD(const double *A, vDSP_Stride IA, const double *B, const double *C, vDSP_Stride IC, double *D,
                vDSP_Stride ID, vDSP_Length N);
void vDSP_vclipD(const double *A, vDSP_Stride IA, const double *B, const double *C, double *D, vDSP_Stride ID,
                 vDSP_Length N);
void vDSP_fft_zop(FFTSetup Setup, const DSPSplitComplex *A, vDSP_Stride IA, const DSPSplitComplex *C,
                  vDSP_Stride IC, vDSP_Length Log2N, FFTDirection Direction);

#endif

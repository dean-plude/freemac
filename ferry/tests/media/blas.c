/* Accelerate's matrix product and the vDSP sums llama.cpp calls (freemac
 * 1.323, for Ollama), checked against plain loops. Original freemac code. */
#include <Accelerate/Accelerate.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

/* the new LAPACK's names, as a program built for macOS 13.3 links them */
void sgemm_ilp64(int, int, int, long, long, long, float, const float *, long, const float *, long, float, float *,
                 long) __asm__("_cblas_sgemm$NEWLAPACK$ILP64");
void sgemm_new(int, int, int, int, int, int, float, const float *, int, const float *, int, float, float *,
               int) __asm__("_cblas_sgemm$NEWLAPACK");

static float at(int rowmajor, int trans, const float *X, int ld, int i, int j)
{
    /* element (i, j) of op(X) */
    if (trans) {
        int t = i;
        i = j;
        j = t;
    }
    return rowmajor ? X[i * ld + j] : X[i + j * ld];
}

static double worst;

static void check(int how, int rowmajor, int ta, int tb, int M, int N, int K, float alpha, float beta)
{
    int ra = ta ? K : M, ca = ta ? M : K, rb = tb ? N : K, cb = tb ? K : N;
    int lda = (rowmajor ? ca : ra) + 3, ldb = (rowmajor ? cb : rb) + 1, ldc = (rowmajor ? N : M) + 2;
    float *A = malloc(sizeof(float) * lda * (rowmajor ? ra : ca)), *B = malloc(sizeof(float) * ldb * (rowmajor ? rb : cb));
    float *C = malloc(sizeof(float) * ldc * (rowmajor ? M : N)), *D = malloc(sizeof(float) * ldc * (rowmajor ? M : N));
    unsigned seed = 7 + M * 31 + N * 17 + K;
    for (int i = 0; i < lda * (rowmajor ? ra : ca); i++)
        A[i] = (float)((seed = seed * 1103515245 + 12345) >> 16 & 1023) / 512 - 1;
    for (int i = 0; i < ldb * (rowmajor ? rb : cb); i++)
        B[i] = (float)((seed = seed * 1103515245 + 12345) >> 16 & 1023) / 512 - 1;
    for (int i = 0; i < ldc * (rowmajor ? M : N); i++)
        C[i] = D[i] = (float)((seed = seed * 1103515245 + 12345) >> 16 & 1023) / 512 - 1;
    for (int i = 0; i < M; i++)
        for (int j = 0; j < N; j++) {
            double s = 0;
            for (int p = 0; p < K; p++)
                s += (double)at(rowmajor, ta, A, lda, i, p) * at(rowmajor, tb, B, ldb, p, j);
            float *d = rowmajor ? &D[i * ldc + j] : &D[i + j * ldc];
            *d = (float)(alpha * s + (beta == 0 ? 0 : beta * *d));
        }
    int order = rowmajor ? CblasRowMajor : CblasColMajor, opa = ta ? CblasTrans : CblasNoTrans,
        opb = tb ? CblasTrans : CblasNoTrans;
    if (how == 0)
        cblas_sgemm(order, opa, opb, M, N, K, alpha, A, lda, B, ldb, beta, C, ldc);
    else if (how == 1)
        sgemm_new(order, opa, opb, M, N, K, alpha, A, lda, B, ldb, beta, C, ldc);
    else
        sgemm_ilp64(order, opa, opb, M, N, K, alpha, A, lda, B, ldb, beta, C, ldc);
    for (int i = 0; i < M; i++)
        for (int j = 0; j < N; j++) {
            int k = rowmajor ? i * ldc + j : i + j * ldc;
            double e = fabs(C[k] - D[k]);
            if (e > worst)
                worst = e;
        }
    free(A), free(B), free(C), free(D);
}

int main(void)
{
    static const int sizes[][3] = {{1, 1, 1}, {3, 5, 7}, {17, 9, 33}, {64, 8, 96}, {5, 40, 129}};
    int runs = 0;
    for (int how = 0; how < 3; how++)
        for (int rm = 0; rm < 2; rm++)
            for (int ta = 0; ta < 2; ta++)
                for (int tb = 0; tb < 2; tb++)
                    for (unsigned s = 0; s < sizeof sizes / sizeof sizes[0]; s++) {
                        check(how, rm, ta, tb, sizes[s][0], sizes[s][1], sizes[s][2], 1.0f, 0.0f);
                        check(how, rm, ta, tb, sizes[s][0], sizes[s][1], sizes[s][2], 0.5f, 2.0f);
                        runs += 2;
                    }
    printf("cblas_sgemm: %d products, all three names, both orders, all transposes, match: %s\n", runs,
           worst < 1e-4 ? "yes" : "no");

    /* llama.cpp's way, as Ollama calls it: x (rows of 4) times y transposed */
    float x[2 * 4] = {1, 2, 3, 4, 5, 6, 7, 8}, y[3 * 4] = {1, 0, 0, 0, 0, 1, 0, 1, 1, 1, 1, 1}, d[3 * 2];
    sgemm_ilp64(CblasRowMajor, CblasNoTrans, CblasTrans, 3, 2, 4, 1.0f, y, 4, x, 4, 0.0f, d, 2);
    printf("y times x transposed: %g %g / %g %g / %g %g\n", d[0], d[1], d[2], d[3], d[4], d[5]);

    float a[5] = {1, -2, 3, 8, 2}, b[5] = {2, 4, 1, 2, 4}, c[5], m;
    vDSP_vdiv(b, 1, a, 1, c, 1, 5);
    printf("vDSP_vdiv a/b: %g %g %g %g %g\n", c[0], c[1], c[2], c[3], c[4]);
    float k = 3, off = 1;
    vDSP_vsmsa(a, 1, &k, &off, c, 1, 5);
    printf("vDSP_vsmsa a*3+1: %g %g %g %g %g\n", c[0], c[1], c[2], c[3], c[4]);
    vDSP_maxv(a, 1, &m, 5);
    printf("vDSP_maxv: %g\n", m);
    vDSP_sve(a, 2, &m, 3);
    printf("vDSP_sve of every other: %g\n", m);
    vDSP_measqv(a, 1, &m, 5);
    printf("vDSP_measqv: %g\n", m);
    return 0;
}

/* What Hugin's helper tools ask of the system (freemac 1.386): the BLAS and
 * LAPACK of Accelerate's vecLib, which its optimizer calls by their Fortran
 * names with every value passed by address, and sysconf's answers about
 * threads, which the OpenMP runtime it brings asks before it starts one. */
#include <dlfcn.h>
#include <stdio.h>
#include <unistd.h>

#define VECLIB "/System/Library/Frameworks/Accelerate.framework/Versions/A/Frameworks/vecLib.framework/Versions/A/"

typedef void gemm_fn(const char *, const char *, const int *, const int *, const int *, const double *,
                     const double *, const int *, const double *, const int *, const double *, double *, const int *);
typedef void potrf_fn(const char *, const int *, double *, const int *, int *);

int main(void)
{
    void *blas = dlopen(VECLIB "libBLAS.dylib", RTLD_NOW);
    void *lapack = dlopen(VECLIB "libLAPACK.dylib", RTLD_NOW);
    printf("libBLAS opens: %d, libLAPACK opens: %d\n", blas != NULL, lapack != NULL);
    gemm_fn *dgemm = blas ? (gemm_fn *)dlsym(blas, "dgemm_") : NULL;
    potrf_fn *dpotrf = lapack ? (potrf_fn *)dlsym(lapack, "dpotrf_") : NULL;
    if (!dgemm || !dpotrf) {
        printf("calls missing\n");
        return 1;
    }
    /* column-major 2x2: A = [1 2; 3 4], B = [5 6; 7 8], C = A * B */
    double a[] = {1, 3, 2, 4}, b[] = {5, 7, 6, 8}, c[4] = {0}, one = 1, zero = 0;
    int n = 2, info = -1;
    dgemm("N", "N", &n, &n, &n, &one, a, &n, b, &n, &zero, c, &n);
    printf("A x B = [%g %g; %g %g]\n", c[0], c[2], c[1], c[3]);
    /* Cholesky of [4 2; 2 3]: L = [2 0; 1 sqrt(2)] */
    double s[] = {4, 2, 2, 3};
    dpotrf("L", &n, s, &n, &info);
    printf("Cholesky: info %d, L = [%g 0; %g %.4f]\n", info, s[0], s[1], s[3]);
    printf("thread stack min at least 8 KB: %d\n", sysconf(_SC_THREAD_STACK_MIN) >= 8192);
    return 0;
}

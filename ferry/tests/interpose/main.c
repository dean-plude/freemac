/* dyld interposing (freemac 1.441): a library's __interpose table takes
 * malloc and the rest for every image but its own, and for Ferry's side of
 * the process too, once the library's own initializers have run. */
#include <malloc/malloc.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int greedy_owns(const void *p);
int greedy_count(int which);
const void *greedy_zone(void);

static void *worker(void *arg)
{
    char *p = malloc(200);
    int ok = greedy_owns(p);
    char *s = strdup("from a thread");
    ok = ok && greedy_owns(s) && !strcmp(s, "from a thread");
    free(s);
    free(p);
    return (void *)(long)ok;
}

int main(void)
{
    printf("nothing was asked of the library before its initializer: %s\n", greedy_count(0) == 0 ? "yes" : "no");
    printf("the library's own malloc is the system's: %s\n", greedy_count(3) ? "yes" : "no");

    char *p = malloc(100);
    printf("malloc is the library's: %s\n", greedy_owns(p) ? "yes" : "no");
    strcpy(p, "kept");
    p = realloc(p, 5000);
    printf("realloc is the library's and keeps the bytes: %s\n", greedy_owns(p) && !strcmp(p, "kept") ? "yes" : "no");
    printf("malloc_size: %zu\n", malloc_size(p));
    int before = greedy_count(2);
    free(p);
    printf("free went to the library: %s\n", greedy_count(2) == before + 1 ? "yes" : "no");

    int *z = calloc(10, sizeof *z);
    printf("calloc is the library's and zeroed: %s\n", greedy_owns(z) && !z[0] && !z[9] ? "yes" : "no");
    free(z);
    void *v = valloc(100);
    printf("valloc is the library's and page aligned: %s\n", greedy_owns(v) && !((unsigned long)v & 4095) ? "yes" : "no");
    free(v);
    printf("malloc_default_zone is the library's: %s\n", (const void *)malloc_default_zone() == greedy_zone() ? "yes" : "no");

    /* blocks the C library makes for the program come from it too, and go back */
    char *s = strdup("a copy");
    printf("strdup's block is the library's: %s\n", greedy_owns(s) && !strcmp(s, "a copy") ? "yes" : "no");
    before = greedy_count(2);
    free(s);
    printf("and is freed there: %s\n", greedy_count(2) == before + 1 ? "yes" : "no");
    char *line = NULL;
    size_t cap = 0;
    FILE *f = fopen("/proc/self/comm", "r");
    if (f && getline(&line, &cap, f) > 0)
        printf("getline's block is the library's: %s\n", greedy_owns(line) ? "yes" : "no");
    else
        printf("getline's block is the library's: (no file)\n");
    if (f)
        fclose(f);
    free(line);
    void *a = NULL;
    printf("posix_memalign: %s\n", posix_memalign(&a, 256, 1000) == 0 && greedy_owns(a) && !((unsigned long)a & 255) ? "yes" : "no");
    free(a);

    pthread_t t[4];
    long ok = 1;
    for (int i = 0; i < 4; i++)
        pthread_create(&t[i], NULL, worker, NULL);
    for (int i = 0; i < 4; i++) {
        void *r;
        pthread_join(t[i], &r);
        ok = ok && (long)r;
    }
    printf("on four threads: %s\n", ok ? "yes" : "no");
    return 0;
}

/* Ferry test: a Mac program writing straight into stdout's buffer, as the
 * fmt library does on a Mac (UltiMaker Cura's CuraEngine, freemac 1.328).
 * fmt makes the stream set up its buffer with one putc_unlocked, takes the
 * byte back, then copies text into [_p, _bf._base + _bf._size) and moves _p
 * and _w itself, flushing at a newline when the stream is line-buffered. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* the start of a Mac FILE (BSD's struct __sFILE), as fmt reads it */
struct mac_sbuf {
    unsigned char *base;
    int size;
};
struct mac_file_start {
    unsigned char *p;
    int r, w;
    short flags, file;
    struct mac_sbuf bf;
    int lbfsize;
};
#define SLBF 0x0001
#define SNBF 0x0002

static void fmt_write(FILE *stream, const char *text)
{
    struct mac_file_start *f = (struct mac_file_start *)stream;
    if (!f->p) {
        putc_unlocked(0, stream);
        --f->p;
        ++f->w;
    }
    size_t n = strlen(text);
    size_t room = (size_t)(f->bf.base + f->bf.size - f->p);
    if (n > room)
        n = room;
    memcpy(f->p, text, n);
    f->p += n;
    f->w -= (int)n;
    if ((f->flags & SLBF) && memchr(text, '\n', n))
        fflush(stream);
}

int main(void)
{
    struct mac_file_start *out = (struct mac_file_start *)stdout;
    fmt_write(stdout, "first, written into the buffer\n");
    printf("buffer: %s, line-buffered: %s, unbuffered: %s\n", out->bf.base ? "yes" : "no",
           out->flags & SLBF ? "yes" : "no", out->flags & SNBF ? "yes" : "no");
    fmt_write(stdout, "second, ");
    printf("then printf");
    putchar(',');
    fmt_write(stdout, " then the buffer again\n");
    putc('a', stdout);
    fputc('b', stdout);
    putc_unlocked('c', stdout);
    puts(" from putc, fputc and putc_unlocked");
    fputs("fputs ", stdout);
    fmt_write(stdout, "and the buffer share a line\n");
    struct mac_file_start *err = (struct mac_file_start *)stderr;
    printf("stderr unbuffered: %s\n", err->flags & SNBF ? "yes" : "no");
    /* a file: the same buffer, written out before ftell and at fclose */
    char path[] = "/tmp/ferry_stdio_buffer_XXXXXX";
    int fd = mkstemp(path);
    FILE *f = fd >= 0 ? fdopen(fd, "w+") : NULL;
    if (!f)
        return 1;
    fmt_write(f, "in a file");
    putc('!', f);
    printf("ftell after 10 bytes: %ld\n", ftell(f));
    fclose(f);
    f = fopen(path, "r");
    char line[64] = "";
    fgets(line, sizeof line, f);
    fclose(f);
    remove(path);
    printf("the file holds: %s\n", line);
    /* setvbuf(_IONBF) after the buffer was made: bytes go straight out */
    setvbuf(stdout, NULL, _IONBF, 0);
    putchar('u');
    printf("nbuffered: %s\n", out->flags & SNBF ? "yes" : "no");
    /* last: no newline, written out at exit */
    setvbuf(stdout, NULL, _IOLBF, 0);
    fmt_write(stdout, "the last line has no newline");
    putc('.', stdout);
    return 0;
}

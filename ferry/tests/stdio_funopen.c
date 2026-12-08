/* Ferry test: funopen, a stream whose reads, writes, seeks and close are the
 * program's own functions (freemac 1.401). Apps use it to read and write
 * compressed files and memory buffers through stdio. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* a growable buffer the stream writes into and reads from */
struct mem {
    char data[256];
    int len, at, closed;
};

static int mem_read(void *c, char *buf, int n)
{
    struct mem *m = c;
    int left = m->len - m->at;
    if (n > left)
        n = left;
    memcpy(buf, m->data + m->at, n);
    m->at += n;
    return n;
}

static int mem_write(void *c, const char *buf, int n)
{
    struct mem *m = c;
    if (m->at + n > (int)sizeof m->data)
        return -1;
    memcpy(m->data + m->at, buf, n);
    m->at += n;
    if (m->at > m->len)
        m->len = m->at;
    return n;
}

static fpos_t mem_seek(void *c, fpos_t offset, int whence)
{
    struct mem *m = c;
    fpos_t to = whence == SEEK_SET ? offset : whence == SEEK_CUR ? m->at + offset : m->len + offset;
    if (to < 0 || to > m->len)
        return -1;
    m->at = (int)to;
    return to;
}

static int mem_close(void *c)
{
    ((struct mem *)c)->closed++;
    return 0;
}

/* reads that hand back letters one at a time, upper-cased */
static int upper_read(void *c, char *buf, int n)
{
    const char **s = c;
    if (!**s || n < 1)
        return 0;
    char ch = *(*s)++;
    buf[0] = ch >= 'a' && ch <= 'z' ? ch - 32 : ch;
    return 1;
}

int main(void)
{
    struct mem m = {0};
    FILE *f = funopen(&m, mem_read, mem_write, mem_seek, mem_close);
    printf("opened %s\n", f ? "yes" : "no");
    fprintf(f, "line %d\n", 1);
    fputs("second line\n", f);
    fflush(f);
    printf("written: %d bytes\n", m.len);
    printf("seek to start %d, at %ld\n", fseek(f, 0, SEEK_SET), ftell(f));
    char line[64];
    while (fgets(line, sizeof line, f))
        printf("read: %s", line);
    printf("at the end %s\n", feof(f) ? "yes" : "no");
    fseek(f, 5, SEEK_SET);
    printf("from 5: %c\n", fgetc(f));
    printf("close %d, closed %d\n", fclose(f), m.closed);

    const char *text = "shout";
    FILE *r = fropen(&text, upper_read);
    char word[16] = {0};
    printf("fropen read %d: %s\n", (int)fread(word, 1, sizeof word - 1, r), word);
    printf("seek on a stream with none: %d\n", fseek(r, 0, SEEK_SET));
    fclose(r);

    struct mem w = {0};
    FILE *wf = fwopen(&w, mem_write);
    fputs("only written", wf);
    fclose(wf);
    printf("fwopen wrote: %.*s\n", w.len, w.data);
    printf("neither read nor write: %s\n", funopen(&w, NULL, NULL, NULL, NULL) ? "a stream" : "none");
    return 0;
}

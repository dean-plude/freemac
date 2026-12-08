/* SPDX-License-Identifier: GPL-3.0-or-later
 * osascript, the Mac's tool for running AppleScript, for Mac programs that
 * start it (freemac 1.326). This system has no AppleScript, so when a Mac
 * program starts /usr/bin/osascript, Ferry runs this instead
 * (ferry --osascript ARGS). It understands the part of the language that
 * apps put in the scripts they run: Espanso adds itself to the PATH with
 * "do shell script ... with administrator privileges", installers and
 * Electron apps show a dialog or a notification, open an app or quit it,
 * press keys through System Events, read the clipboard or set the volume.
 * Written from Apple's AppleScript Language Guide and the osascript(1) man
 * page; our own code.
 *
 *   osascript -e STATEMENT [-e STATEMENT...] [ARG...]
 *   osascript FILE [ARG...]       (- reads the script from the input)
 *   -s h (the default) prints the result as text, -s s as source; -l
 *   AppleScript is the only language; -i is refused.
 *
 * The language: values (text, numbers, true and false, lists, records,
 * missing value), variables (set, copy, property, global and local),
 * operators (& + - * / div mod ^, comparisons, contains, starts with, ends
 * with, and, or, not), coercion with "as", tell blocks, if, repeat (times,
 * while, until, with a counter or over a list, exit repeat), try with on
 * error, error, return, handlers (on run argv, on NAME(PARAMS)), comments
 * and continuation lines. Text and lists: length, count, item, character,
 * paragraph, word, text items and AppleScript's text item delimiters,
 * quoted form, POSIX path, POSIX file, path to (home folder and the like).
 *
 * Commands: do shell script (administrator privileges through pkexec),
 * display dialog, display alert, choose from list, choose file and choose
 * folder (through freemac-script-dialog), display notification
 * (notify-send), beep, say, delay, log, open location, the clipboard and
 * set the clipboard to, get volume settings and set volume, current date,
 * system attribute; for an application: activate, launch, quit, open,
 * running, id, name, version; Finder's reveal and delete (to the Trash);
 * System Events' keystroke and key code (through freemac's Strata, for an
 * app allowed to control the computer), the frontmost process and whether
 * a process exists. The controls of other apps' windows and menus (menu
 * item 2 of menu 1, button "OK" of window 1) are read, and reaching one
 * fails, as clicking one does.
 */
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <setjmp.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#pragma GCC diagnostic ignored "-Wmissing-field-initializers"

int ferry_osascript(int argc, char **argv);
int ferry_open(int argc, char **argv);
int ferry_find_app(const char *name, const char *id, char *out, size_t size);

/* ---- text ---------------------------------------------------------- */

struct buf {
    char *s;
    size_t n, cap;
};

static void bput(struct buf *b, const char *s, size_t n)
{
    if (b->n + n + 1 > b->cap) {
        b->cap = (b->n + n + 1) * 2 + 64;
        b->s = realloc(b->s, b->cap);
        if (!b->s)
            abort();
    }
    memcpy(b->s + b->n, s, n);
    b->n += n;
    b->s[b->n] = 0;
}

static void bputs(struct buf *b, const char *s) { bput(b, s, strlen(s)); }

static void bprintf(struct buf *b, const char *fmt, ...)
{
    char tmp[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(tmp, sizeof tmp, fmt, ap);
    va_end(ap);
    bputs(b, tmp);
}

static char *bdone(struct buf *b)
{
    if (!b->s)
        bput(b, "", 0);
    return b->s;
}

static char *xstrdup(const char *s)
{
    char *d = strdup(s ? s : "");
    if (!d)
        abort();
    return d;
}

static char *xstrndup(const char *s, size_t n)
{
    char *d = strndup(s, n);
    if (!d)
        abort();
    return d;
}

static void *xcalloc(size_t n, size_t size)
{
    void *p = calloc(n ? n : 1, size);
    if (!p)
        abort();
    return p;
}

/* ---- values -------------------------------------------------------- */

enum vtype { V_NOTHING, V_TEXT, V_NUM, V_BOOL, V_LIST, V_REC, V_APP, V_FILE, V_PROC, V_MISSING, V_DATE };

typedef struct val {
    enum vtype t;
    char *s;           /* text; an app's name; a file's POSIX path; a process's name */
    char *id;          /* an application's bundle identifier, when named by one */
    double n;
    int isint, b;
    struct val **items;
    char **keys;       /* a record's labels */
    int count;
} val;

static val *mk(enum vtype t)
{
    val *v = xcalloc(1, sizeof *v);
    v->t = t;
    return v;
}

static val *mktext(const char *s)
{
    val *v = mk(V_TEXT);
    v->s = xstrdup(s);
    return v;
}

static val *mknum(double n)
{
    val *v = mk(V_NUM);
    v->n = n;
    v->isint = n == floor(n) && fabs(n) < 536870912.0;
    return v;
}

static val *mkreal(double n)
{
    val *v = mknum(n);
    v->isint = 0;
    return v;
}

static val *mkbool(int b)
{
    val *v = mk(V_BOOL);
    v->b = !!b;
    return v;
}

static val *nothing(void) { return mk(V_NOTHING); }

static void push_item(val *list, val *item)
{
    list->items = realloc(list->items, sizeof *list->items * (size_t)(list->count + 1));
    if (!list->items)
        abort();
    list->items[list->count++] = item;
}

static void rec_set(val *rec, const char *key, val *v)
{
    for (int i = 0; i < rec->count; i++)
        if (!strcasecmp(rec->keys[i], key)) {
            rec->items[i] = v;
            return;
        }
    rec->keys = realloc(rec->keys, sizeof *rec->keys * (size_t)(rec->count + 1));
    if (!rec->keys)
        abort();
    rec->keys[rec->count] = xstrdup(key);
    push_item(rec, v);
}

static val *rec_get(val *rec, const char *key)
{
    for (int i = 0; rec && rec->t == V_REC && i < rec->count; i++)
        if (!strcasecmp(rec->keys[i], key))
            return rec->items[i];
    return NULL;
}

/* ---- errors ---------------------------------------------------------- */

static jmp_buf *catcher;
static int err_num;
static char err_msg[1024];
static val *err_value;    /* an error's partial result, or the value "error" was given */

static int stmt_start, stmt_end;   /* the statement running, for the message */

__attribute__((noreturn, format(printf, 2, 3))) static void fail(int num, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(err_msg, sizeof err_msg, fmt, ap);
    va_end(ap);
    err_num = num;
    err_value = NULL;
    longjmp(*catcher, 1);
}

/* ---- tokens ---------------------------------------------------------- */

enum ttype { T_EOF, T_NL, T_WORD, T_STR, T_NUM, T_SYM };

struct tok {
    enum ttype t;
    char *s;
    double n;
    int isint;
    int at, end;    /* where it is in the source */
};

static struct tok *toks;
static int ntoks, pos;
static const char *source;
static int syntax_at, syntax_end;
static char syntax_msg[512];

static jmp_buf syntax_jmp;

__attribute__((noreturn, format(printf, 1, 2))) static void syntax(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(syntax_msg, sizeof syntax_msg, fmt, ap);
    va_end(ap);
    struct tok *t = &toks[pos < ntoks ? pos : ntoks - 1];
    syntax_at = t->at;
    syntax_end = t->end;
    longjmp(syntax_jmp, 1);
}

static void add_tok(enum ttype t, char *s, int at, int end)
{
    toks = realloc(toks, sizeof *toks * (size_t)(ntoks + 1));
    if (!toks)
        abort();
    toks[ntoks] = (struct tok){t, s, 0, 0, at, end};
    ntoks++;
}

static int is_word_start(unsigned char c) { return isalpha(c) || c == '_' || c >= 0x80; }

/* the UTF-8 punctuation AppleScript takes: ≠ ≤ ≥ ¬ “ ” « » */
static const char *utf8_sym(const char *p, int *len)
{
    static const struct { const char *in, *out; } syms[] = {
        {"\xe2\x89\xa0", "/="}, {"\xe2\x89\xa4", "<="}, {"\xe2\x89\xa5", ">="}, {"\xc3\xb7", "/"},
    };
    for (size_t i = 0; i < sizeof syms / sizeof syms[0]; i++)
        if (!strncmp(p, syms[i].in, strlen(syms[i].in))) {
            *len = (int)strlen(syms[i].in);
            return syms[i].out;
        }
    return NULL;
}

static void tokenize(const char *src)
{
    const char *p = src;
    ntoks = 0;
    while (*p) {
        int at = (int)(p - src);
        if (*p == ' ' || *p == '\t' || *p == '\f') {
            p++;
        } else if (!strncmp(p, "\xc2\xac", 2)) {    /* ¬ joins the next line to this one */
            p += 2;
            while (*p == ' ' || *p == '\t')
                p++;
            if (*p == '\r' && p[1] == '\n')
                p += 2;
            else if (*p == '\n' || *p == '\r')
                p++;
        } else if (*p == '\n' || *p == '\r') {
            p++;
            if (!ntoks || toks[ntoks - 1].t != T_NL)
                add_tok(T_NL, NULL, at, at + 1);
        } else if ((p[0] == '-' && p[1] == '-') || (*p == '#' && (p == src || p[-1] == '\n' || p[-1] == ' ' || p[-1] == '\t'))) {
            while (*p && *p != '\n' && *p != '\r')
                p++;
        } else if (p[0] == '(' && p[1] == '*') {
            int depth = 0;
            do {
                if (p[0] == '(' && p[1] == '*')
                    depth++, p += 2;
                else if (p[0] == '*' && p[1] == ')')
                    depth--, p += 2;
                else if (*p)
                    p++;
            } while (*p && depth > 0);
        } else if (*p == '"' || !strncmp(p, "\xe2\x80\x9c", 3)) {
            p += *p == '"' ? 1 : 3;
            struct buf b = {0};
            for (;;) {
                if (!*p) {
                    pos = ntoks;
                    add_tok(T_EOF, NULL, at, (int)(p - src));
                    pos = ntoks - 1;
                    syntax("Expected \"\"\" but found end of script.");
                }
                if (*p == '"' || !strncmp(p, "\xe2\x80\x9d", 3)) {
                    p += *p == '"' ? 1 : 3;
                    break;
                }
                if (*p == '\\' && p[1]) {
                    char c = p[1];
                    p += 2;
                    char out = c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c;
                    bput(&b, &out, 1);
                    continue;
                }
                bput(&b, p, 1);
                p++;
            }
            add_tok(T_STR, bdone(&b), at, (int)(p - src));
        } else if (*p == '|') {
            const char *e = strchr(p + 1, '|');
            if (!e)
                e = p + strlen(p);
            add_tok(T_WORD, xstrndup(p + 1, (size_t)(e - p - 1)), at, (int)(e - src) + 1);
            p = *e ? e + 1 : e;
        } else if (isdigit((unsigned char)*p) || (*p == '.' && isdigit((unsigned char)p[1]))) {
            char *e;
            double n = strtod(p, &e);
            const char *dot = memchr(p, '.', (size_t)(e - p));
            int isint = !dot && !memchr(p, 'e', (size_t)(e - p)) && !memchr(p, 'E', (size_t)(e - p));
            add_tok(T_NUM, xstrndup(p, (size_t)(e - p)), at, (int)(e - src));
            toks[ntoks - 1].n = n;
            toks[ntoks - 1].isint = isint;
            p = e;
        } else if (is_word_start((unsigned char)*p) && !utf8_sym(p, &(int){0}) && strncmp(p, "\xc2\xab", 2) &&
                   strncmp(p, "\xc2\xbb", 2)) {
            const char *e = p;
            while (*e && (isalnum((unsigned char)*e) || *e == '_' ||
                          ((unsigned char)*e >= 0x80 && !utf8_sym(e, &(int){0}) && strncmp(e, "\xc2\xac", 2))))
                e++;
            if (e == p)
                e++;
            if (*e == '\'' && e[1] == 's' && !isalnum((unsigned char)e[2])) {   /* AppleScript's, its */
                add_tok(T_WORD, xstrndup(p, (size_t)(e - p)), at, (int)(e - src));
                add_tok(T_WORD, xstrdup("'s"), (int)(e - src), (int)(e - src) + 2);
                p = e + 2;
                continue;
            }
            add_tok(T_WORD, xstrndup(p, (size_t)(e - p)), at, (int)(e - src));
            p = e;
        } else {
            int len = 1;
            const char *u = utf8_sym(p, &len);
            char two[3] = {p[0], p[1], 0};
            if (u) {
                add_tok(T_SYM, xstrdup(u), at, at + len);
                p += len;
            } else if (!strcmp(two, "<=") || !strcmp(two, ">=") || !strcmp(two, "/=") || !strcmp(two, "<>")) {
                add_tok(T_SYM, xstrdup(strcmp(two, "<>") ? two : "/="), at, at + 2);
                p += 2;
            } else if (!strncmp(p, "\xc2\xab", 2)) {    /* «class ...» raw codes: kept as one word */
                const char *e = strstr(p, "\xc2\xbb");
                e = e ? e + 2 : p + strlen(p);
                add_tok(T_WORD, xstrndup(p, (size_t)(e - p)), at, (int)(e - src));
                p = e;
            } else if (strchr("&(){},:=<>+-*/^", *p)) {
                add_tok(T_SYM, xstrndup(p, 1), at, at + 1);
                p++;
            } else {
                pos = ntoks;
                add_tok(T_EOF, NULL, at, at + 1);
                pos = ntoks - 1;
                syntax("Unknown token.");
            }
        }
    }
    add_tok(T_NL, NULL, (int)(p - src), (int)(p - src));
    add_tok(T_EOF, NULL, (int)(p - src), (int)(p - src));
}

/* ---- the parser, which runs what it reads while run is set ------------- */

static int run = 1;
enum { CTL_NONE, CTL_RETURN, CTL_EXIT };
static int ctl;
static val *return_value;

static struct tok *cur(void) { return &toks[pos]; }

static int is_word(int at, const char *w)
{
    return at < ntoks && toks[at].t == T_WORD && !strcasecmp(toks[at].s, w);
}

static int peek_word(const char *w) { return is_word(pos, w); }

static int is_sym(int at, const char *s) { return at < ntoks && toks[at].t == T_SYM && !strcmp(toks[at].s, s); }

static int peek_sym(const char *s) { return is_sym(pos, s); }

/* Whether the words of PHRASE come next, from token AT ("the" may come
 * before any of them). */
static int phrase_at(int at, const char *phrase, int *after)
{
    char words[256];
    snprintf(words, sizeof words, "%s", phrase);
    for (char *save, *w = strtok_r(words, " ", &save); w; w = strtok_r(NULL, " ", &save)) {
        if (is_word(at, "the") && strcasecmp(w, "the"))
            at++;
        if (!is_word(at, w))
            return 0;
        at++;
    }
    if (after)
        *after = at;
    return 1;
}

static int take(const char *phrase)
{
    int after;
    if (!phrase_at(pos, phrase, &after))
        return 0;
    pos = after;
    return 1;
}

static int accept_sym(const char *s)
{
    if (!peek_sym(s))
        return 0;
    pos++;
    return 1;
}

static void expect(const char *phrase)
{
    if (!take(phrase)) {
        if (cur()->t == T_EOF || cur()->t == T_NL)
            syntax("Expected \"%s\" but found end of line.", phrase);
        syntax("Expected \"%s\" but found \"%s\".", phrase, cur()->s ? cur()->s : "");
    }
}

static void expect_sym(const char *s)
{
    if (!accept_sym(s))
        syntax("Expected \"%s\" but found \"%s\".", s, cur()->s ? cur()->s : "end of line");
}

static void skip_newlines(void)
{
    while (cur()->t == T_NL)
        pos++;
}

static int at_line_end(void) { return cur()->t == T_NL || cur()->t == T_EOF; }

/* ---- variables --------------------------------------------------------- */

struct var {
    char *name;
    val *v;
};
static struct var *vars;
static int nvars;
static char *tid;    /* AppleScript's text item delimiters */

static val *var_get(const char *name)
{
    for (int i = nvars - 1; i >= 0; i--)
        if (!strcasecmp(vars[i].name, name))
            return vars[i].v;
    return NULL;
}

static void var_set(const char *name, val *v)
{
    for (int i = nvars - 1; i >= 0; i--)
        if (!strcasecmp(vars[i].name, name)) {
            vars[i].v = v;
            return;
        }
    vars = realloc(vars, sizeof *vars * (size_t)(nvars + 1));
    if (!vars)
        abort();
    vars[nvars].name = xstrdup(name);
    vars[nvars].v = v;
    nvars++;
}

static void var_local(const char *name, val *v)
{
    vars = realloc(vars, sizeof *vars * (size_t)(nvars + 1));
    if (!vars)
        abort();
    vars[nvars].name = xstrdup(name);
    vars[nvars].v = v;
    nvars++;
}

/* ---- handlers ---------------------------------------------------------- */

struct handler {
    char *name;
    char **params;
    int nparams;
    int body;    /* the token after the definition's line */
};
static struct handler *handlers;
static int nhandlers;

static struct handler *find_handler(const char *name)
{
    for (int i = 0; i < nhandlers; i++)
        if (!strcasecmp(handlers[i].name, name))
            return &handlers[i];
    return NULL;
}

/* ---- coercion and printing --------------------------------------------- */

static char *num_text(double n, int isint)
{
    char tmp[64];
    if (isint || (n == floor(n) && fabs(n) < 1e15 && isint))
        snprintf(tmp, sizeof tmp, "%.0f", n);
    else {
        snprintf(tmp, sizeof tmp, "%.15g", n);
        if (!strpbrk(tmp, ".eEn"))
            strcat(tmp, ".0");
    }
    return xstrdup(tmp);
}

static char *hfs_path(const char *posix)
{
    struct buf b = {0};
    bputs(&b, "Macintosh HD");
    for (const char *p = posix; *p; p++) {
        char c = *p == '/' ? ':' : *p == ':' ? '/' : *p;
        bput(&b, &c, 1);
    }
    return bdone(&b);
}

static char *date_text(time_t t)
{
    struct tm tm;
    localtime_r(&t, &tm);
    char tmp[128];
    strftime(tmp, sizeof tmp, "%A, %B %e, %Y at %l:%M:%S %p", &tm);
    struct buf b = {0};    /* no doubled spaces from %e and %l */
    for (char *p = tmp; *p; p++)
        if (!(*p == ' ' && (p[1] == ' ' || p == tmp)))
            bput(&b, p, 1);
    return bdone(&b);
}

static char *as_text(val *v);

static char *join(val *list, const char *sep, int as_source);
static char *source_form(val *v);

static char *as_text(val *v)
{
    switch (v->t) {
    case V_TEXT:
        return v->s;
    case V_NUM:
        return num_text(v->n, v->isint);
    case V_BOOL:
        return xstrdup(v->b ? "true" : "false");
    case V_LIST:
        return join(v, tid ? tid : "", 0);
    case V_FILE:
        return hfs_path(v->s);
    case V_APP:
    case V_PROC:
        return v->s;
    case V_DATE:
        return date_text((time_t)v->n);
    case V_MISSING:
        return xstrdup("missing value");
    case V_REC:
        fail(-1700, "Can't make %s into type text.", source_form(v));
    default:
        return xstrdup("");
    }
}

static char *join(val *list, const char *sep, int as_source)
{
    struct buf b = {0};
    for (int i = 0; i < list->count; i++) {
        if (i)
            bputs(&b, sep);
        bputs(&b, as_source ? source_form(list->items[i]) : as_text(list->items[i]));
    }
    return bdone(&b);
}

static char *quoted(const char *s)
{
    struct buf b = {0};
    bputs(&b, "\"");
    for (const char *p = s; *p; p++) {
        if (*p == '"' || *p == '\\')
            bput(&b, "\\", 1);
        if (*p == '\n')
            bputs(&b, "\\n");
        else if (*p == '\t')
            bputs(&b, "\\t");
        else if (*p == '\r')
            bputs(&b, "\\r");
        else
            bput(&b, p, 1);
    }
    bputs(&b, "\"");
    return bdone(&b);
}

static char *source_form(val *v)
{
    struct buf b = {0};
    switch (v->t) {
    case V_TEXT:
        return quoted(v->s);
    case V_LIST:
        bprintf(&b, "{%s}", join(v, ", ", 1));
        return bdone(&b);
    case V_REC:
        bputs(&b, "{");
        for (int i = 0; i < v->count; i++)
            bprintf(&b, "%s%s:%s", i ? ", " : "", v->keys[i], source_form(v->items[i]));
        bputs(&b, "}");
        return bdone(&b);
    case V_FILE:
        bprintf(&b, "%s %s", v->b ? "file" : "alias", quoted(hfs_path(v->s)));
        return bdone(&b);
    case V_APP:
        bprintf(&b, "application %s", quoted(v->s));
        return bdone(&b);
    case V_PROC:
        bprintf(&b, "application process %s of application \"System Events\"", quoted(v->s));
        return bdone(&b);
    case V_DATE:
        bprintf(&b, "date %s", quoted(date_text((time_t)v->n)));
        return bdone(&b);
    default:
        return as_text(v);
    }
}

/* How osascript prints a result with -s h: text as it is, lists and
 * records without braces. */
static char *human_form(val *v)
{
    struct buf b = {0};
    switch (v->t) {
    case V_LIST:
        for (int i = 0; i < v->count; i++)
            bprintf(&b, "%s%s", i ? ", " : "", human_form(v->items[i]));
        return bdone(&b);
    case V_REC:
        for (int i = 0; i < v->count; i++)
            bprintf(&b, "%s%s:%s", i ? ", " : "", v->keys[i], human_form(v->items[i]));
        return bdone(&b);
    case V_FILE:
        bprintf(&b, "%s %s", v->b ? "file" : "alias", hfs_path(v->s));
        return bdone(&b);
    case V_APP:
    case V_PROC:
        return source_form(v);
    case V_DATE:
        bprintf(&b, "date %s", date_text((time_t)v->n));
        return bdone(&b);
    default:
        return as_text(v);
    }
}

static double as_number(val *v)
{
    if (v->t == V_NUM)
        return v->n;
    if (v->t == V_BOOL)
        return v->b;
    if (v->t == V_LIST && v->count == 1)
        return as_number(v->items[0]);
    if (v->t == V_TEXT) {
        char *e;
        const char *s = v->s;
        while (isspace((unsigned char)*s))
            s++;
        double n = strtod(s, &e);
        while (isspace((unsigned char)*e))
            e++;
        if (e != s && !*e)
            return n;
    }
    fail(-1700, "Can't make %s into type number.", source_form(v));
}

static int as_bool(val *v)
{
    if (v->t == V_BOOL)
        return v->b;
    if (v->t == V_TEXT && (!strcasecmp(v->s, "true") || !strcasecmp(v->s, "yes")))
        return 1;
    if (v->t == V_TEXT && (!strcasecmp(v->s, "false") || !strcasecmp(v->s, "no")))
        return 0;
    if (v->t == V_NUM)
        return v->n != 0;
    fail(-1700, "Can't make %s into type boolean.", source_form(v));
}

static val *as_list(val *v)
{
    if (v->t == V_LIST)
        return v;
    val *l = mk(V_LIST);
    if (v->t == V_REC) {
        for (int i = 0; i < v->count; i++)
            push_item(l, v->items[i]);
        return l;
    }
    push_item(l, v);
    return l;
}

/* ---- text pieces ----------------------------------------------------- */

static int utf8_len(const char *s)
{
    int n = 0;
    for (; *s; s++)
        if (((unsigned char)*s & 0xc0) != 0x80)
            n++;
    return n;
}

static val *characters(const char *s)
{
    val *l = mk(V_LIST);
    for (const char *p = s; *p;) {
        const char *e = p + 1;
        while (*e && ((unsigned char)*e & 0xc0) == 0x80)
            e++;
        val *c = mk(V_TEXT);
        c->s = xstrndup(p, (size_t)(e - p));
        push_item(l, c);
        p = e;
    }
    return l;
}

static val *paragraphs(const char *s)
{
    val *l = mk(V_LIST);
    if (!*s)
        return l;
    const char *p = s;
    for (;;) {
        const char *e = p;
        while (*e && *e != '\n' && *e != '\r')
            e++;
        val *t = mk(V_TEXT);
        t->s = xstrndup(p, (size_t)(e - p));
        push_item(l, t);
        if (!*e)
            break;
        p = e + (e[0] == '\r' && e[1] == '\n' ? 2 : 1);
        if (!*p)
            break;
    }
    return l;
}

static val *words(const char *s)
{
    val *l = mk(V_LIST);
    for (const char *p = s; *p;) {
        while (*p && !(isalnum((unsigned char)*p) || (unsigned char)*p >= 0x80 || *p == '\''))
            p++;
        const char *e = p;
        while (*e && (isalnum((unsigned char)*e) || (unsigned char)*e >= 0x80 || *e == '\''))
            e++;
        if (e > p) {
            val *t = mk(V_TEXT);
            t->s = xstrndup(p, (size_t)(e - p));
            push_item(l, t);
        }
        p = e;
    }
    return l;
}

static val *text_items(const char *s)
{
    val *l = mk(V_LIST);
    const char *d = tid ? tid : "";
    if (!*d) {
        push_item(l, mktext(s));
        return l;
    }
    for (const char *p = s;;) {
        const char *e = strstr(p, d);
        val *t = mk(V_TEXT);
        t->s = e ? xstrndup(p, (size_t)(e - p)) : xstrdup(p);
        push_item(l, t);
        if (!e)
            break;
        p = e + strlen(d);
    }
    return l;
}

static val *element(val *list, int index, const char *kind)
{
    if (index < 0)
        index = list->count + index + 1;
    if (index < 1 || index > list->count)
        fail(-1728, "Can't get %s %d of %s.", kind, index, source_form(list));
    return list->items[index - 1];
}

/* ---- the system ------------------------------------------------------ */

/* Runs av, with input text (or none), gathering its output; its exit
 * status, or 127 when it couldn't start. */
static int run_program(char *const av[], const char *input, struct buf *out, struct buf *err)
{
    int inp[2] = {-1, -1}, outp[2], errp[2];
    if ((input && pipe(inp)) || pipe(outp) || pipe(errp))
        return 127;
    pid_t pid = fork();
    if (pid < 0)
        return 127;
    if (pid == 0) {
        if (input) {
            dup2(inp[0], 0);
            close(inp[1]);
        } else {
            int null = open("/dev/null", O_RDONLY);
            dup2(null, 0);
        }
        dup2(outp[1], 1);
        dup2(errp[1], 2);
        close(outp[0]);
        close(errp[0]);
        execvp(av[0], av);
        _exit(127);
    }
    if (input) {
        close(inp[0]);
        signal(SIGPIPE, SIG_IGN);
        if (write(inp[1], input, strlen(input)) < 0) {
            /* the program read none of it */
        }
        close(inp[1]);
    }
    close(outp[1]);
    close(errp[1]);
    char tmp[4096];
    int open_fds = 2;
    fd_set fds;
    while (open_fds) {
        FD_ZERO(&fds);
        if (outp[0] >= 0)
            FD_SET(outp[0], &fds);
        if (errp[0] >= 0)
            FD_SET(errp[0], &fds);
        if (select((outp[0] > errp[0] ? outp[0] : errp[0]) + 1, &fds, NULL, NULL, NULL) < 0) {
            if (errno == EINTR)
                continue;
            break;
        }
        int *fd[2] = {&outp[0], &errp[0]};
        struct buf *to[2] = {out, err};
        for (int i = 0; i < 2; i++)
            if (*fd[i] >= 0 && FD_ISSET(*fd[i], &fds)) {
                ssize_t n = read(*fd[i], tmp, sizeof tmp);
                if (n <= 0) {
                    close(*fd[i]);
                    *fd[i] = -1;
                    open_fds--;
                } else if (to[i]) {
                    bput(to[i], tmp, (size_t)n);
                }
            }
    }
    int status;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
        ;
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

static int have_program(const char *name)
{
    const char *path = getenv("PATH");
    if (strchr(name, '/'))
        return access(name, X_OK) == 0;
    char dirs[4096];
    snprintf(dirs, sizeof dirs, "%s", path && *path ? path : "/usr/bin:/bin");
    for (char *save, *d = strtok_r(dirs, ":", &save); d; d = strtok_r(NULL, ":", &save)) {
        char full[PATH_MAX];
        snprintf(full, sizeof full, "%s/%s", d, name);
        if (access(full, X_OK) == 0)
            return 1;
    }
    return 0;
}

static void start_detached(char *const av[])
{
    pid_t pid = fork();
    if (pid == 0) {
        setsid();
        int null = open("/dev/null", O_RDWR);
        dup2(null, 0);
        dup2(null, 1);
        dup2(null, 2);
        if (fork() == 0) {
            execvp(av[0], av);
            _exit(127);
        }
        _exit(0);
    }
    if (pid > 0)
        waitpid(pid, NULL, 0);
}

/* Who ran this script, as an app the user may allow or not: the Mac app
 * whose program started osascript, through Ferry. */
static int app_of_pid(pid_t pid, char *app, size_t size)
{
    char path[64], args[8192];
    snprintf(path, sizeof path, "/proc/%d/cmdline", (int)pid);
    int fd = open(path, O_RDONLY);
    if (fd < 0)
        return 0;
    ssize_t n = read(fd, args, sizeof args - 1);
    close(fd);
    if (n <= 0)
        return 0;
    args[n] = 0;
    for (char *a = args; a < args + n; a += strlen(a) + 1) {
        char *dot = strstr(a, ".app");
        while (dot && dot[4] && dot[4] != '/')
            dot = strstr(dot + 4, ".app");
        if (dot && a[0] == '/') {
            snprintf(app, size, "%.*s", (int)(dot + 4 - a), a);
            return 1;
        }
    }
    return 0;
}

/* A string from an app's Info.plist (in its XML form). */
static char *info_string(const char *app, const char *key)
{
    char path[PATH_MAX];
    snprintf(path, sizeof path, "%s/Contents/Info.plist", app);
    FILE *f = fopen(path, "rb");
    if (!f)
        return NULL;
    struct buf b = {0};
    char tmp[4096];
    size_t n;
    while ((n = fread(tmp, 1, sizeof tmp, f)) > 0 && b.n < (1 << 20))
        bput(&b, tmp, n);
    fclose(f);
    if (!b.s)
        return NULL;
    char want[256];
    snprintf(want, sizeof want, "<key>%s</key>", key);
    char *k = strstr(b.s, want);
    char *open_tag = k ? strstr(k, "<string>") : NULL;
    char *close_tag = open_tag ? strstr(open_tag, "</string>") : NULL;
    char *next_key = k ? strstr(k + strlen(want), "<key>") : NULL;
    if (!close_tag || (next_key && next_key < open_tag))
        return NULL;
    return xstrndup(open_tag + 8, (size_t)(close_tag - open_tag - 8));
}

static char *app_display_name(const char *app)
{
    char *name = info_string(app, "CFBundleDisplayName");
    if (!name || !*name)
        name = info_string(app, "CFBundleName");
    if (!name || !*name) {
        const char *slash = strrchr(app, '/');
        name = xstrdup(slash ? slash + 1 : app);
        size_t len = strlen(name);
        if (len > 4 && !strcasecmp(name + len - 4, ".app"))
            name[len - 4] = 0;
    }
    return name;
}

/* The answer the user gave about this app controlling the computer, kept
 * in ~/.config/freemac/window-control.json (Privacy & Security >
 * Accessibility): 1 allowed, 0 not, -1 not asked. */
static int control_allowed(const char *app_id)
{
    const char *config = getenv("XDG_CONFIG_HOME");
    const char *home = getenv("HOME");
    char path[PATH_MAX];
    if (config && *config)
        snprintf(path, sizeof path, "%s/freemac/window-control.json", config);
    else
        snprintf(path, sizeof path, "%s/.config/freemac/window-control.json", home ? home : "");
    FILE *f = fopen(path, "rb");
    if (!f)
        return -1;
    struct buf b = {0};
    char tmp[4096];
    size_t n;
    while ((n = fread(tmp, 1, sizeof tmp, f)) > 0)
        bput(&b, tmp, n);
    fclose(f);
    if (!b.s)
        return -1;
    char want[1024];
    snprintf(want, sizeof want, "\"%s\"", app_id);
    char *k = strstr(b.s, want);
    if (!k)
        return -1;
    char *allowed = strstr(k, "\"allowed\"");
    char *close = strchr(k, '}');
    if (!allowed || (close && close < allowed))
        return -1;
    allowed = strchr(allowed, ':');
    while (allowed && (*allowed == ':' || isspace((unsigned char)*allowed)))
        allowed++;
    return allowed && !strncmp(allowed, "true", 4) ? 1 : 0;
}

/* ---- Wayfire's IPC, with freemac's Strata ------------------------------ */

static char *wf_call(const char *method, const char *data_json)
{
    /* as AWayfire.m finds it: $FERRY_WAYFIRE_SOCKET (the tests' stand-in),
     * else Wayfire's own, with a Wayland display */
    char found[PATH_MAX];
    const char *path = getenv("FERRY_WAYFIRE_SOCKET");
    if (!path) {
        const char *display = getenv("WAYLAND_DISPLAY"), *named = getenv("WAYFIRE_SOCKET");
        const char *runtime = getenv("XDG_RUNTIME_DIR");
        struct stat st;
        path = NULL;
        if (display && *display && named && *named) {
            path = named;
        } else if (display && *display) {
            snprintf(found, sizeof found, "%s/wayfire.socket", runtime ? runtime : "");
            if (runtime && *runtime && stat(found, &st) == 0)
                path = found;
            else {
                snprintf(found, sizeof found, "/tmp/wayfire-%s.socket", display);
                path = stat(found, &st) == 0 ? found : NULL;
            }
        }
    }
    if (!path || !*path)
        return NULL;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    snprintf(addr.sun_path, sizeof addr.sun_path, "%s", path);
    if (fd < 0 || connect(fd, (struct sockaddr *)&addr, sizeof addr) < 0) {
        if (fd >= 0)
            close(fd);
        return NULL;
    }
    struct buf msg = {0};
    bprintf(&msg, "{\"method\": \"%s\", \"data\": %s}", method, data_json ? data_json : "{}");
    uint32_t len = (uint32_t)msg.n;
    unsigned char head[4] = {len & 0xff, (len >> 8) & 0xff, (len >> 16) & 0xff, (len >> 24) & 0xff};
    if (write(fd, head, 4) != 4 || write(fd, msg.s, msg.n) != (ssize_t)msg.n) {
        close(fd);
        return NULL;
    }
    free(msg.s);
    size_t got = 0;
    while (got < 4) {
        ssize_t n = read(fd, head + got, 4 - got);
        if (n <= 0) {
            close(fd);
            return NULL;
        }
        got += (size_t)n;
    }
    len = (uint32_t)head[0] | (uint32_t)head[1] << 8 | (uint32_t)head[2] << 16 | (uint32_t)head[3] << 24;
    if (len > (1u << 24)) {
        close(fd);
        return NULL;
    }
    char *reply = xcalloc(len + 1, 1);
    for (got = 0; got < len;) {
        ssize_t n = read(fd, reply + got, len - got);
        if (n <= 0)
            break;
        got += (size_t)n;
    }
    close(fd);
    return reply;
}

static int wf_ok(const char *reply) { return reply && !strstr(reply, "\"error\""); }

/* A whole number after "KEY": in JSON text, from P on. */
static long json_int_after(const char *p, const char *key, const char **after)
{
    char want[64];
    snprintf(want, sizeof want, "\"%s\"", key);
    const char *k = p ? strstr(p, want) : NULL;
    if (!k)
        return -1;
    const char *c = strchr(k + strlen(want), ':');
    if (!c)
        return -1;
    if (after)
        *after = c;
    return strtol(c + 1, NULL, 10);
}

/* ---- a small JSON reader, for freemac-script-dialog's answer ------------ */

static val *json_value(const char **pp);

static void json_ws(const char **pp)
{
    while (isspace((unsigned char)**pp))
        (*pp)++;
}

static char *json_string(const char **pp)
{
    struct buf b = {0};
    const char *p = *pp + 1;
    while (*p && *p != '"') {
        if (*p == '\\' && p[1]) {
            p++;
            char c = *p == 'n' ? '\n' : *p == 't' ? '\t' : *p == 'r' ? '\r' : *p;
            if (*p == 'u' && isxdigit((unsigned char)p[1])) {
                unsigned u = (unsigned)strtoul((char[]){p[1], p[2], p[3], p[4], 0}, NULL, 16);
                p += 4;
                char enc[4];
                int n = u < 0x80 ? (enc[0] = (char)u, 1)
                        : u < 0x800 ? (enc[0] = (char)(0xc0 | u >> 6), enc[1] = (char)(0x80 | (u & 0x3f)), 2)
                                    : (enc[0] = (char)(0xe0 | u >> 12), enc[1] = (char)(0x80 | ((u >> 6) & 0x3f)),
                                       enc[2] = (char)(0x80 | (u & 0x3f)), 3);
                bput(&b, enc, (size_t)n);
                p++;
                continue;
            }
            bput(&b, &c, 1);
            p++;
            continue;
        }
        bput(&b, p, 1);
        p++;
    }
    *pp = *p ? p + 1 : p;
    return bdone(&b);
}

static val *json_value(const char **pp)
{
    json_ws(pp);
    const char *p = *pp;
    if (*p == '"')
        return mktext(json_string(pp));
    if (*p == '{') {
        val *r = mk(V_REC);
        (*pp)++;
        for (;;) {
            json_ws(pp);
            if (**pp == '}') {
                (*pp)++;
                break;
            }
            if (**pp != '"')
                return r;
            char *key = json_string(pp);
            json_ws(pp);
            if (**pp == ':')
                (*pp)++;
            rec_set(r, key, json_value(pp));
            json_ws(pp);
            if (**pp == ',')
                (*pp)++;
        }
        return r;
    }
    if (*p == '[') {
        val *l = mk(V_LIST);
        (*pp)++;
        for (;;) {
            json_ws(pp);
            if (**pp == ']') {
                (*pp)++;
                break;
            }
            if (!**pp)
                return l;
            push_item(l, json_value(pp));
            json_ws(pp);
            if (**pp == ',')
                (*pp)++;
        }
        return l;
    }
    if (!strncmp(p, "true", 4) || !strncmp(p, "false", 5)) {
        *pp += *p == 't' ? 4 : 5;
        return mkbool(*p == 't');
    }
    if (!strncmp(p, "null", 4)) {
        *pp += 4;
        return mk(V_MISSING);
    }
    char *e;
    double n = strtod(p, &e);
    if (e == p) {
        (*pp)++;
        return mk(V_MISSING);
    }
    *pp = e;
    return mknum(n);
}

static char *json_quote(const char *s)
{
    struct buf b = {0};
    bputs(&b, "\"");
    for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
        if (*p == '"' || *p == '\\')
            bprintf(&b, "\\%c", *p);
        else if (*p == '\n')
            bputs(&b, "\\n");
        else if (*p == '\r')
            bputs(&b, "\\r");
        else if (*p == '\t')
            bputs(&b, "\\t");
        else if (*p < 0x20)
            bprintf(&b, "\\u%04x", *p);
        else
            bput(&b, (const char *)p, 1);
    }
    bputs(&b, "\"");
    return bdone(&b);
}

static char *json_of(val *v)
{
    struct buf b = {0};
    switch (v->t) {
    case V_LIST:
        bputs(&b, "[");
        for (int i = 0; i < v->count; i++)
            bprintf(&b, "%s%s", i ? ", " : "", json_of(v->items[i]));
        bputs(&b, "]");
        return bdone(&b);
    case V_NUM:
        return num_text(v->n, v->isint);
    case V_BOOL:
        return xstrdup(v->b ? "true" : "false");
    case V_NOTHING:
    case V_MISSING:
        return xstrdup("null");
    default:
        return json_quote(as_text(v));
    }
}

/* ---- commands ---------------------------------------------------------- */

/* The Mac app that ran this script: the nearest of osascript's parents
 * that is one (an app may run it through sh). */
static int script_app(char *app, size_t size)
{
    pid_t pid = getppid();
    for (int depth = 0; depth < 6 && pid > 1; depth++) {
        if (app_of_pid(pid, app, size))
            return 1;
        char path[64], stat[512];
        snprintf(path, sizeof path, "/proc/%d/stat", (int)pid);
        int fd = open(path, O_RDONLY);
        if (fd < 0)
            return 0;
        ssize_t n = read(fd, stat, sizeof stat - 1);
        close(fd);
        if (n <= 0)
            return 0;
        stat[n] = 0;
        char *paren = strrchr(stat, ')');    /* the name may hold spaces */
        int ppid = 0;
        if (!paren || sscanf(paren + 1, " %*c %d", &ppid) != 1)
            return 0;
        pid = (pid_t)ppid;
    }
    return 0;
}

static char *script_app_name(void)
{
    static char *name;
    if (!name) {
        char app[PATH_MAX];
        name = script_app(app, sizeof app) ? app_display_name(app) : xstrdup("osascript");
    }
    return name;
}

/* do shell script: sh -c, its output with the last line end taken off and
 * line ends made returns, as on a Mac; an error with its own message and
 * exit status when it fails. */
static val *do_shell_script(const char *command, int admin, int keep_line_ends, const char *prompt)
{
    struct buf out = {0}, err = {0};
    int rc;
    if (admin) {
        const char *pk = getenv("FERRY_OSA_ADMIN");
        char *av[] = {(char *)(pk && *pk ? pk : "pkexec"), "/bin/sh", "-c", (char *)command, NULL};
        (void)prompt;
        if (!have_program(av[0]))
            fail(-60007, "The administrator user name or password was incorrect.");
        rc = run_program(av, NULL, &out, &err);
        if (rc == 126 || rc == 127) {
            fail(-128, "User canceled.");
        }
    } else {
        char *av[] = {"/bin/sh", "-c", (char *)command, NULL};
        rc = run_program(av, NULL, &out, &err);
    }
    char *o = bdone(&out);
    size_t n = strlen(o);
    if (n && o[n - 1] == '\n')
        o[--n] = 0;
    if (!keep_line_ends)
        for (char *p = o; *p; p++)
            if (*p == '\n')
                *p = '\r';
    if (rc != 0) {
        char *e = bdone(&err);
        size_t m = strlen(e);
        while (m && (e[m - 1] == '\n' || e[m - 1] == '\r'))
            e[--m] = 0;
        if (!*e)
            snprintf(err_msg, sizeof err_msg, "The command exited with a non-zero status.");
        else
            snprintf(err_msg, sizeof err_msg, "%s", e);
        err_num = rc;
        err_value = mktext(o);
        longjmp(*catcher, 1);
    }
    return mktext(o);
}

/* freemac's own dialog (freemac-script-dialog): a JSON request on its
 * input, a JSON answer on its output. */
static val *dialog(const char *request)
{
    const char *helper = getenv("FERRY_OSA_DIALOG");
    if (!helper || !*helper)
        helper = "freemac-script-dialog";
    if (!have_program(helper))
        fail(-1708, "No user interaction allowed.");
    struct buf out = {0};
    char *av[] = {(char *)helper, NULL};
    int rc = run_program(av, request, &out, NULL);
    const char *p = bdone(&out);
    val *answer = rc == 0 ? json_value(&p) : NULL;
    if (!answer || answer->t != V_REC)
        fail(-1708, "No user interaction allowed.");
    val *cancelled = rec_get(answer, "cancelled");
    if (cancelled && cancelled->t == V_BOOL && cancelled->b)
        fail(-128, "User canceled.");
    return answer;
}

static void notify(const char *text, const char *title, const char *subtitle)
{
    char *name = script_app_name();
    struct buf body = {0};
    if (subtitle && *subtitle)
        bprintf(&body, "%s\n", subtitle);
    bputs(&body, text ? text : "");
    char app_arg[512];
    snprintf(app_arg, sizeof app_arg, "--app-name=%s", name);
    char *av[] = {"notify-send", app_arg, (char *)(title && *title ? title : name), bdone(&body), NULL};
    if (!have_program("notify-send"))
        return;
    run_program(av, NULL, NULL, NULL);
}

static void beep(int times)
{
    for (int i = 0; i < times; i++) {
        char *av[] = {"canberra-gtk-play", "-i", "bell", NULL};
        if (have_program(av[0]))
            run_program(av, NULL, NULL, NULL);
        else
            fputc('\a', stderr);
    }
}

static val *clipboard(void)
{
    struct buf out = {0};
    char *av[] = {"wl-paste", "--no-newline", NULL};
    if (!have_program(av[0]) || run_program(av, NULL, &out, NULL) != 0)
        return mktext("");
    return mktext(bdone(&out));
}

static void set_clipboard(const char *text)
{
    char *av[] = {"wl-copy", NULL};
    if (have_program(av[0]))
        run_program(av, text, NULL, NULL);
}

static int output_volume(int *muted)
{
    struct buf out = {0};
    char *av[] = {"wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@", NULL};
    *muted = 0;
    if (!have_program(av[0]) || run_program(av, NULL, &out, NULL) != 0)
        return 0;
    const char *s = bdone(&out);
    const char *n = strpbrk(s, "0123456789");
    *muted = strstr(s, "MUTED") != NULL;
    return n ? (int)lround(strtod(n, NULL) * 100) : 0;
}

static void set_output_volume(int percent, int mute)
{
    char amount[32];
    if (percent >= 0) {
        snprintf(amount, sizeof amount, "%d%%", percent < 0 ? 0 : percent > 100 ? 100 : percent);
        char *av[] = {"wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", amount, NULL};
        if (have_program(av[0]))
            run_program(av, NULL, NULL, NULL);
    }
    if (mute >= 0) {
        char *av[] = {"wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", mute ? "1" : "0", NULL};
        if (have_program(av[0]))
            run_program(av, NULL, NULL, NULL);
    }
}

static void say(const char *text)
{
    char *spd[] = {"spd-say", "--wait", (char *)text, NULL};
    char *espeak[] = {"espeak-ng", (char *)text, NULL};
    if (have_program(spd[0]))
        run_program(spd, NULL, NULL, NULL);
    else if (have_program(espeak[0]))
        run_program(espeak, NULL, NULL, NULL);
}

static void open_location(const char *url)
{
    char *av[] = {"--", (char *)url, NULL};
    ferry_open(2, av);
}

/* ---- applications -------------------------------------------------- */

static char *app_path(val *app)
{
    static char path[PATH_MAX];
    if (app->t != V_APP)
        return NULL;
    if (app->s && ferry_find_app(app->s, NULL, path, sizeof path))
        return path;
    if (app->id && ferry_find_app(NULL, app->id, path, sizeof path))
        return path;
    return NULL;
}

/* freemac's own apps and the Mac's names for them */
static const char *own_app(const char *name)
{
    static const struct { const char *mac, *freemac; } apps[] = {
        {"Finder", "freemac-drawer"},    {"TextEdit", "freemac-quill"},  {"Terminal", "freemac-seaside"},
        {"System Settings", "freemac-dials"}, {"System Preferences", "freemac-dials"}, {"Calendar", "freemac-tide"},
        {"Contacts", "freemac-crew"},     {"Reminders", "freemac-nudge"}, {"Notes", "freemac-jot"},
        {"Preview", "freemac-frame"},
    };
    for (size_t i = 0; i < sizeof apps / sizeof apps[0]; i++)
        if (!strcasecmp(name, apps[i].mac))
            return apps[i].freemac;
    return NULL;
}

/* The processes of an app: Ferry's processes running its program. */
static int app_pids(const char *app, pid_t *pids, int max)
{
    int n = 0;
    DIR *d = opendir("/proc");
    for (struct dirent *e; d && (e = readdir(d)) && n < max;) {
        if (!isdigit((unsigned char)e->d_name[0]))
            continue;
        pid_t pid = (pid_t)atoi(e->d_name);
        char found[PATH_MAX];
        if (pid != getpid() && app_of_pid(pid, found, sizeof found) && !strcmp(found, app))
            pids[n++] = pid;
    }
    if (d)
        closedir(d);
    return n;
}

static int is_running(val *app)
{
    char *path = app_path(app);
    pid_t pids[4];
    if (path)
        return app_pids(path, pids, 4) > 0;
    const char *own = app->s ? own_app(app->s) : NULL;
    if (own) {
        char *av[] = {"pgrep", "-f", (char *)own, NULL};
        return have_program("pgrep") && run_program(av, NULL, NULL, NULL) == 0;
    }
    return 0;
}

/* The windows and their processes, as Strata gives them ({"views": [{"id",
 * "pid"}]}): up to MAX of each; how many. */
static int view_pids(long *ids, long *pids, int max)
{
    char *reply = wf_call("strata/view-pids", NULL);
    int n = 0;
    for (const char *p = reply; p && n < max && (p = strstr(p, "\"id\""));) {
        const char *after;
        ids[n] = json_int_after(p, "id", &after);
        pids[n] = json_int_after(after, "pid", &after);
        if (ids[n] >= 0 && pids[n] > 0)
            n++;
        p = after;
    }
    free(reply);
    return n;
}

static long pid_of_view(long id)
{
    long ids[256], pids[256];
    int n = view_pids(ids, pids, 256);
    for (int i = 0; i < n; i++)
        if (ids[i] == id)
            return pids[i];
    return -1;
}

/* Brings a running app's window forward, through Wayfire. */
static int focus_pid(pid_t pid)
{
    long ids[256], pids[256];
    int n = view_pids(ids, pids, 256);
    for (int i = 0; i < n; i++)
        if (pids[i] == pid) {
            char data[64];
            snprintf(data, sizeof data, "{\"id\": %ld}", ids[i]);
            char *reply = wf_call("window-rules/focus-view", data);
            int ok = wf_ok(reply);
            free(reply);
            return ok;
        }
    return 0;
}

static void app_launch(val *app, int activate, char **files, int nfiles)
{
    char *path = app_path(app);
    if (!path) {
        const char *own = app->s ? own_app(app->s) : NULL;
        if (own) {
            char **av = xcalloc((size_t)nfiles + 2, sizeof *av);
            av[0] = (char *)own;
            for (int i = 0; i < nfiles; i++)
                av[i + 1] = files[i];
            start_detached(av);
            return;
        }
        fail(-1728, "Can't get application \"%s\".", app->s ? app->s : app->id);
    }
    pid_t pids[8];
    int n = app_pids(path, pids, 8);
    if (n && activate && !nfiles) {
        focus_pid(pids[0]);
        return;
    }
    if (n && !activate && !nfiles)
        return;    /* launch: already running */
    char **av = xcalloc((size_t)nfiles + 4, sizeof *av);
    int a = 0;
    av[a++] = "-a";
    av[a++] = path;
    for (int i = 0; i < nfiles; i++)
        av[a++] = files[i];
    ferry_open(a, av);
    if (n && activate)
        focus_pid(pids[0]);
}

static void app_quit(val *app)
{
    char *path = app_path(app);
    if (!path) {
        const char *own = app->s ? own_app(app->s) : NULL;
        if (own) {
            char *av[] = {"pkill", "-TERM", "-f", (char *)own, NULL};
            if (have_program("pkill"))
                run_program(av, NULL, NULL, NULL);
            return;
        }
        fail(-1728, "Can't get application \"%s\".", app->s ? app->s : app->id);
    }
    pid_t pids[16];
    int n = app_pids(path, pids, 16);
    for (int i = 0; i < n; i++)
        kill(pids[i], SIGTERM);
}

static val *app_property(val *app, const char *prop)
{
    if (!strcasecmp(prop, "running"))
        return mkbool(is_running(app));
    if (!strcasecmp(prop, "frontmost"))
        return mkbool(0);
    char *path = app_path(app);
    if (!strcasecmp(prop, "name"))
        return mktext(path ? app_display_name(path) : app->s ? app->s : "");
    if (!path)
        fail(-1728, "Can't get application \"%s\".", app->s ? app->s : app->id);
    if (!strcasecmp(prop, "id") || !strcasecmp(prop, "bundle identifier")) {
        char *id = info_string(path, "CFBundleIdentifier");
        return id ? mktext(id) : mk(V_MISSING);
    }
    if (!strcasecmp(prop, "version")) {
        char *v = info_string(path, "CFBundleShortVersionString");
        if (!v)
            v = info_string(path, "CFBundleVersion");
        return v ? mktext(v) : mk(V_MISSING);
    }
    fail(-1728, "Can't get %s of application \"%s\".", prop, app->s ? app->s : app->id);
}

/* ---- System Events ----------------------------------------------------- */

static val *process_of_pid(long pid, const char *fallback)
{
    char app[PATH_MAX];
    val *p = mk(V_PROC);
    if (pid > 0 && app_of_pid((pid_t)pid, app, sizeof app)) {
        p->s = app_display_name(app);
        return p;
    }
    if (pid > 0) {
        char path[64], comm[256] = "";
        snprintf(path, sizeof path, "/proc/%ld/comm", pid);
        FILE *f = fopen(path, "r");
        if (f) {
            if (fgets(comm, sizeof comm, f))
                comm[strcspn(comm, "\n")] = 0;
            fclose(f);
        }
        if (*comm) {
            p->s = xstrdup(comm);
            return p;
        }
    }
    p->s = xstrdup(fallback ? fallback : "");
    return p;
}

static val *front_process(void)
{
    char *reply = wf_call("window-rules/get-focused-view", NULL);
    const char *info = reply ? strstr(reply, "\"info\"") : NULL;
    if (!wf_ok(reply) || !info)
        fail(-1728, "Can't get application process 1 whose frontmost = true.");
    long id = json_int_after(info, "id", NULL);
    free(reply);
    return process_of_pid(pid_of_view(id), NULL);
}

static val *all_processes(void)
{
    val *l = mk(V_LIST);
    long ids[256], pids[256];
    int n = view_pids(ids, pids, 256);
    for (int k = 0; k < n; k++) {
        val *proc = process_of_pid(pids[k], NULL);
        int seen = 0;
        for (int i = 0; i < l->count; i++)
            seen |= !strcmp(l->items[i]->s, proc->s);
        if (!seen && *proc->s)
            push_item(l, proc);
    }
    return l;
}

/* Keys pressed through System Events: allowed only for an app the user
 * has let control the computer, as on a Mac. */
static void may_press_keys(void)
{
    char app[PATH_MAX];
    if (getenv("FERRY_OSA_TRUSTED"))
        return;
    if (!script_app(app, sizeof app))
        return;    /* run by the user, from a terminal or a script of their own */
    char *id = info_string(app, "CFBundleIdentifier");
    int answer = control_allowed(id ? id : app);
    if (answer == 1)
        return;
    const char *asker = getenv("FERRY_ACCESS_ASKER");
    if (!asker || !*asker)
        asker = "freemac-allow-control";
    if (answer < 0 && have_program(asker)) {    /* asks the user, once, as Ferry's apps do */
        char *av[] = {(char *)asker, "--app-id", id ? id : app, "--name", app_display_name(app), NULL};
        start_detached(av);
    }
    fail(1002, "System Events got an error: %s is not allowed to send keystrokes.", app_display_name(app));
}

/* Mac virtual key codes, as Events.h numbers them, to the keys Linux
 * numbers (input-event-codes.h). */
static int linux_key_of_mac(int mac)
{
    static const signed char ansi[128] = {
        30, 31, 32, 33, 35, 34, 44, 45, 46, 47, -1, 48, 16, 17, 18, 19, 21, 20, 2, 3, 4, 5, 7, 6, 13, 10, 8, 12, 9, 11,
        27, 24, 22, 26, 23, 25, 28, 38, 36, 40, 37, 39, 43, 51, 53, 49, 50, 52, 15, 57, 41, 14, -1, 1, 126, 125, 42,
        58, 56, 29, 54, 100, 97, -1, -1, 83, -1, 55, -1, 78, -1, 69, 115, 114, 113, 98, 96, -1, 74, -1, -1, 117, 82,
        79, 80, 81, 75, 76, 77, 71, -1, 72, 73, -1, -1, -1, 63, 64, 65, 61, 66, 67, -1, 87, -1, 99, -1, 70, -1, 68,
        -1, 88, -1, -1, 110, 102, 104, 111, 62, 107, 60, 109, 59, 105, 106, 108, 103, -1};
    return mac >= 0 && mac < 128 ? ansi[mac] : -1;
}

/* The key, and whether Shift, that type C on an English (US) keyboard. */
static int us_key(unsigned char c, int *shift)
{
    static const char plain[] = "asdfhgzxcv\0bqweryt123465=97-80]ou[ip\rlj'k;\\,/nm.\t `";
    static const char shifted_from[] = "!@#$%^&*()_+{}|:\"<>?~", shifted_to[] = "1234567890-=[]\\;',./`";
    *shift = 0;
    if (c == '\n')
        c = '\r';
    if (c >= 'A' && c <= 'Z') {
        c = (unsigned char)(c - 'A' + 'a');
        *shift = 1;
    } else if (c && strchr(shifted_from, c)) {
        c = (unsigned char)shifted_to[strchr(shifted_from, c) - shifted_from];
        *shift = 1;
    }
    for (int mac = 0; mac < (int)sizeof plain - 1; mac++)
        if (plain[mac] && (unsigned char)plain[mac] == c)
            return linux_key_of_mac(mac);
    return -1;
}

static void press_key(int key, const char *action)
{
    char data[96];
    snprintf(data, sizeof data, "{\"key\": %d, \"action\": \"%s\"}", key, action);
    char *reply = wf_call("strata/press-key", data);
    if (!wf_ok(reply)) {
        free(reply);
        free(wf_call("strata/release-keys", NULL));
        fail(1002, "System Events got an error: keys can't be pressed here (freemac's Strata isn't running).");
    }
    free(reply);
}

enum { MOD_CMD = 1, MOD_CTRL = 2, MOD_OPT = 4, MOD_SHIFT = 8, MOD_FN = 16 };

static void press_with(int mods, const int *keys, const int *shifts, int count)
{
    static const struct { int mask, key; } m[] = {
        {MOD_CMD, 125}, {MOD_CTRL, 29}, {MOD_OPT, 56}, {MOD_SHIFT, 42}};
    may_press_keys();
    for (size_t i = 0; i < 4; i++)
        if (mods & m[i].mask)
            press_key(m[i].key, "press");
    for (int i = 0; i < count; i++) {
        int shift = shifts && shifts[i] && !(mods & MOD_SHIFT);
        if (shift)
            press_key(42, "press");
        press_key(keys[i], "tap");
        if (shift)
            press_key(42, "release");
    }
    for (int i = 3; i >= 0; i--)
        if (mods & m[i].mask)
            press_key(m[i].key, "release");
}

/* ---- the expression parser -------------------------------------------- */

static val *expr(void);
static val *unary(void);
static void block(const char *const *enders);
static void statement(void);

static val *target_app;    /* the innermost tell's application */
static val *target_proc;   /* a process of System Events told to */

static int target_is(const char *name)
{
    return target_app && target_app->s && !strcasecmp(target_app->s, name);
}

/* a list of expressions in braces, or a record when they are labelled */
static val *list_or_record(void)
{
    expect_sym("{");
    val *l = mk(V_LIST);
    skip_newlines();
    if (accept_sym("}"))
        return l;
    for (;;) {
        skip_newlines();
        int label_end = pos;
        while (toks[label_end].t == T_WORD)
            label_end++;
        if (label_end > pos && is_sym(label_end, ":")) {
            struct buf key = {0};
            for (int i = pos; i < label_end; i++)
                bprintf(&key, "%s%s", i > pos ? " " : "", toks[i].s);
            pos = label_end + 1;
            if (l->t == V_LIST && l->count)
                syntax("Expected \"}\" but found \":\".");
            l->t = V_REC;
            rec_set(l, bdone(&key), expr());
        } else {
            if (l->t == V_REC)
                syntax("Expected a label.");
            push_item(l, expr());
        }
        skip_newlines();
        if (accept_sym("}"))
            return l;
        expect_sym(",");
    }
}

/* a path to one of the person's folders */
static val *path_to(void)
{
    const char *home = getenv("HOME");
    char path[PATH_MAX];
    static const struct { const char *name, *sub; } places[] = {
        {"home folder", ""},           {"desktop folder", "/Desktop"}, {"desktop", "/Desktop"},
        {"documents folder", "/Documents"}, {"downloads folder", "/Downloads"},
        {"music folder", "/Music"},     {"movies folder", "/Movies"},   {"pictures folder", "/Pictures"},
        {"library folder", "/Library"}, {"application support", "/Library/Application Support"},
        {"preferences folder", "/Library/Preferences"},
    };
    int domain_user = 1;
    for (size_t i = 0; i < sizeof places / sizeof places[0]; i++)
        if (take(places[i].name)) {
            if (take("from user domain"))
                domain_user = 1;
            snprintf(path, sizeof path, "%s%s/", home ? home : "", places[i].sub);
            val *f = mk(V_FILE);
            f->s = xstrdup(path);
            (void)domain_user;
            return f;
        }
    val *f = mk(V_FILE);
    if (take("applications folder")) {
        f->s = xstrdup("/Applications/");
    } else if (take("temporary items")) {
        const char *t = getenv("TMPDIR");
        snprintf(path, sizeof path, "%s/", t && *t ? t : "/tmp");
        f->s = xstrdup(path);
    } else if (take("startup disk")) {
        f->s = xstrdup("/");
    } else if (take("me") || take("current application")) {
        char app[PATH_MAX];
        f->s = script_app(app, sizeof app) ? xstrdup(app) : xstrdup("/usr/bin/osascript");
    } else if (peek_word("application") || peek_word("app")) {
        val *app = unary();
        char *p = run ? app_path(app) : "/";
        if (run && !p)
            fail(-1728, "Can't get application \"%s\".", app->s ? app->s : "");
        snprintf(path, sizeof path, "%s/", p ? p : "");
        f->s = xstrdup(path);
    } else {
        syntax("Expected a folder's name but found \"%s\".", cur()->s ? cur()->s : "end of line");
    }
    take("from user domain");
    return f;
}

static val *coerce(val *v, const char *type);

static int parse_modifiers(void)
{
    int mods = 0;
    val *list = NULL;
    int single = !peek_sym("{");
    if (!single) {
        expect_sym("{");
    }
    for (;;) {
        if (take("command down"))
            mods |= MOD_CMD;
        else if (take("control down"))
            mods |= MOD_CTRL;
        else if (take("option down"))
            mods |= MOD_OPT;
        else if (take("shift down"))
            mods |= MOD_SHIFT;
        else if (take("function down"))
            mods |= MOD_FN;
        else
            syntax("Expected a modifier (command down, option down, control down or shift down).");
        if (single || !accept_sym(","))
            break;
    }
    if (!single)
        expect_sym("}");
    (void)list;
    return mods;
}

/* Labelled parameters: the words of the label, and whether a value
 * follows (otherwise it is a "with"/"without" flag). */
struct param {
    const char *label;
    int value;
    val *v;
    int given;
};

static void params(struct param *ps, int n)
{
    for (;;) {
        int matched = 0;
        int with = peek_word("with"), without = peek_word("without");
        if (with || without) {
            int save = pos;
            pos++;
            for (;;) {
                int found = 0;
                for (int i = 0; i < n; i++)
                    if (!ps[i].value && take(ps[i].label)) {
                        ps[i].v = mkbool(with);
                        ps[i].given = 1;
                        found = 1;
                        break;
                    }
                if (!found)
                    break;
                matched = 1;
                if (!(accept_sym(",") || take("and")))
                    break;
            }
            if (!matched)
                pos = save;
        }
        if (!matched)
            for (int i = 0; i < n; i++)
                if (ps[i].value && take(ps[i].label)) {
                    ps[i].v = expr();
                    ps[i].given = 1;
                    matched = 1;
                    break;
                }
        if (!matched)
            return;
    }
}

static val *param(struct param *ps, int n, const char *label)
{
    for (int i = 0; i < n; i++)
        if (!strcmp(ps[i].label, label) && ps[i].given)
            return ps[i].v;
    return NULL;
}

static char *opt_text(struct param *ps, int n, const char *label)
{
    val *v = param(ps, n, label);
    return v ? as_text(v) : NULL;
}


static const char *icon_word(void)
{
    static const char *icons[] = {"stop", "note", "caution", "critical", "warning", "informational"};
    for (size_t i = 0; i < sizeof icons / sizeof icons[0]; i++)
        if (take(icons[i]))
            return icons[i];
    return NULL;
}

static val *cmd_display_dialog(void)
{
    val *text = expr();
    const char *icon = NULL;
    struct param ps[] = {{"default answer", 1}, {"hidden answer", 1}, {"hidden answer", 0},
                         {"buttons", 1},        {"default button", 1}, {"cancel button", 1},
                         {"with title", 1},     {"giving up after", 1}};
    for (;;) {
        params(ps, 8);
        if (take("with icon")) {
            icon = icon_word();
            if (!icon) {
                val *v = expr();
                icon = run ? as_text(v) : "note";
            }
            continue;
        }
        break;
    }
    if (!run)
        return nothing();
    val *buttons = param(ps, 8, "buttons");
    buttons = buttons ? as_list(buttons) : NULL;
    if (!buttons) {
        buttons = mk(V_LIST);
        push_item(buttons, mktext("Cancel"));
        push_item(buttons, mktext("OK"));
    }
    val *def = param(ps, 8, "default button"), *cancel = param(ps, 8, "cancel button");
    char *def_name = NULL, *cancel_name = NULL;
    if (def)
        def_name = def->t == V_NUM ? as_text(element(buttons, (int)def->n, "button")) : as_text(def);
    else if (!param(ps, 8, "buttons"))
        def_name = "OK";
    if (cancel)
        cancel_name = cancel->t == V_NUM ? as_text(element(buttons, (int)cancel->n, "button")) : as_text(cancel);
    else    /* a button named Cancel cancels, as on a Mac */
        for (int i = 0; i < buttons->count; i++)
            if (!strcmp(as_text(buttons->items[i]), "Cancel"))
                cancel_name = "Cancel";
    struct buf req = {0};
    val *answer = param(ps, 8, "default answer");
    val *hidden = NULL;
    for (int i = 1; i <= 2; i++)
        if (ps[i].given)
            hidden = ps[i].v;
    val *giving = param(ps, 8, "giving up after");
    bprintf(&req, "{\"kind\": \"dialog\", \"app\": %s, \"text\": %s, \"buttons\": %s", json_quote(script_app_name()),
            json_quote(as_text(text)), json_of(buttons));
    if (def_name)
        bprintf(&req, ", \"default\": %s", json_quote(def_name));
    if (cancel_name)
        bprintf(&req, ", \"cancel\": %s", json_quote(cancel_name));
    if (answer)
        bprintf(&req, ", \"answer\": %s", json_quote(as_text(answer)));
    if (hidden && as_bool(hidden))
        bputs(&req, ", \"hidden\": true");
    if (opt_text(ps, 8, "with title"))
        bprintf(&req, ", \"title\": %s", json_quote(opt_text(ps, 8, "with title")));
    if (icon)
        bprintf(&req, ", \"icon\": %s", json_quote(icon));
    if (giving)
        bprintf(&req, ", \"giving_up_after\": %g", as_number(giving));
    bputs(&req, "}");
    val *got = dialog(bdone(&req));
    val *r = mk(V_REC);
    val *button = rec_get(got, "button");
    rec_set(r, "button returned", button ? button : mktext(""));
    if (answer) {
        val *t = rec_get(got, "text");
        rec_set(r, "text returned", t ? t : mktext(""));
    }
    if (giving) {
        val *gave = rec_get(got, "gave_up");
        rec_set(r, "gave up", mkbool(gave && gave->t == V_BOOL && gave->b));
    }
    if (cancel_name && button && !strcmp(as_text(button), cancel_name))
        fail(-128, "User canceled.");
    return r;
}

static val *cmd_display_alert(void)
{
    val *text = expr();
    const char *as = NULL;
    struct param ps[] = {{"message", 1},      {"buttons", 1},        {"default button", 1},
                         {"cancel button", 1}, {"giving up after", 1}};
    for (;;) {
        params(ps, 5);
        if (take("as")) {
            as = icon_word();
            if (!as)
                syntax("Expected critical, warning or informational.");
            continue;
        }
        break;
    }
    if (!run)
        return nothing();
    val *buttons = param(ps, 5, "buttons");
    buttons = buttons ? as_list(buttons) : NULL;
    if (!buttons) {
        buttons = mk(V_LIST);
        push_item(buttons, mktext("OK"));
    }
    val *def = param(ps, 5, "default button"), *cancel = param(ps, 5, "cancel button");
    char *def_name = def ? (def->t == V_NUM ? as_text(element(buttons, (int)def->n, "button")) : as_text(def))
                         : as_text(buttons->items[buttons->count - 1]);
    char *cancel_name =
        cancel ? (cancel->t == V_NUM ? as_text(element(buttons, (int)cancel->n, "button")) : as_text(cancel)) : NULL;
    val *giving = param(ps, 5, "giving up after");
    struct buf req = {0};
    bprintf(&req, "{\"kind\": \"alert\", \"app\": %s, \"text\": %s, \"buttons\": %s, \"default\": %s",
            json_quote(script_app_name()), json_quote(as_text(text)), json_of(buttons), json_quote(def_name));
    if (opt_text(ps, 5, "message"))
        bprintf(&req, ", \"message\": %s", json_quote(opt_text(ps, 5, "message")));
    if (cancel_name)
        bprintf(&req, ", \"cancel\": %s", json_quote(cancel_name));
    if (as)
        bprintf(&req, ", \"icon\": %s", json_quote(as));
    if (giving)
        bprintf(&req, ", \"giving_up_after\": %g", as_number(giving));
    bputs(&req, "}");
    val *got = dialog(bdone(&req));
    val *r = mk(V_REC);
    val *button = rec_get(got, "button");
    rec_set(r, "button returned", button ? button : mktext(""));
    if (giving) {
        val *gave = rec_get(got, "gave_up");
        rec_set(r, "gave up", mkbool(gave && gave->t == V_BOOL && gave->b));
    }
    if (cancel_name && button && !strcmp(as_text(button), cancel_name))
        fail(-128, "User canceled.");
    return r;
}

static val *cmd_choose_from_list(void)
{
    val *items = expr();
    struct param ps[] = {{"with prompt", 1}, {"with title", 1},  {"default items", 1},
                         {"OK button name", 1}, {"cancel button name", 1},
                         {"multiple selections allowed", 1}, {"multiple selections allowed", 0},
                         {"empty selection allowed", 1}, {"empty selection allowed", 0}};
    params(ps, 9);
    if (!run)
        return nothing();
    items = as_list(items);
    int multiple = (ps[5].given && as_bool(ps[5].v)) || (ps[6].given && as_bool(ps[6].v));
    int empty = (ps[7].given && as_bool(ps[7].v)) || (ps[8].given && as_bool(ps[8].v));
    struct buf req = {0};
    bprintf(&req, "{\"kind\": \"list\", \"app\": %s, \"items\": %s, \"multiple\": %s, \"empty\": %s",
            json_quote(script_app_name()), json_of(items), multiple ? "true" : "false", empty ? "true" : "false");
    if (opt_text(ps, 9, "with prompt"))
        bprintf(&req, ", \"prompt\": %s", json_quote(opt_text(ps, 9, "with prompt")));
    if (opt_text(ps, 9, "with title"))
        bprintf(&req, ", \"title\": %s", json_quote(opt_text(ps, 9, "with title")));
    if (param(ps, 9, "default items"))
        bprintf(&req, ", \"default_items\": %s", json_of(as_list(param(ps, 9, "default items"))));
    if (opt_text(ps, 9, "OK button name"))
        bprintf(&req, ", \"ok\": %s", json_quote(opt_text(ps, 9, "OK button name")));
    if (opt_text(ps, 9, "cancel button name"))
        bprintf(&req, ", \"cancel\": %s", json_quote(opt_text(ps, 9, "cancel button name")));
    bputs(&req, "}");
    const char *helper = getenv("FERRY_OSA_DIALOG");
    (void)helper;
    val *got;
    /* a cancelled list answers false, not an error */
    jmp_buf here, *outer = catcher;
    catcher = &here;
    if (setjmp(here)) {
        catcher = outer;
        if (err_num == -128)
            return mkbool(0);
        longjmp(*catcher, 1);
    }
    got = dialog(bdone(&req));
    catcher = outer;
    val *chosen = rec_get(got, "items");
    if (!chosen || chosen->t != V_LIST)
        return mkbool(0);
    /* the items themselves, numbers kept numbers */
    val *out = mk(V_LIST);
    for (int i = 0; i < chosen->count; i++) {
        val *c = chosen->items[i];
        val *same = c;
        for (int j = 0; j < items->count; j++)
            if (!strcmp(as_text(items->items[j]), as_text(c))) {
                same = items->items[j];
                break;
            }
        push_item(out, same);
    }
    return out;
}

static val *cmd_choose_file(int folder)
{
    struct param ps[] = {{"with prompt", 1}, {"default location", 1}, {"of type", 1},
                         {"multiple selections allowed", 1}, {"multiple selections allowed", 0},
                         {"invisibles", 1}, {"invisibles", 0}, {"showing package contents", 1},
                         {"showing package contents", 0}, {"default name", 1}};
    /* "choose file name" asks where to save a new file, and answers a file
     * (not an alias, since it needn't be there yet) */
    int saving = !folder && take("name");
    params(ps, 10);
    if (!run)
        return nothing();
    int multiple = (ps[3].given && as_bool(ps[3].v)) || (ps[4].given && as_bool(ps[4].v));
    struct buf req = {0};
    bprintf(&req, "{\"kind\": \"%s\", \"app\": %s, \"multiple\": %s",
            folder ? "folder" : saving ? "save" : "file", json_quote(script_app_name()),
            multiple && !saving ? "true" : "false");
    if (opt_text(ps, 10, "with prompt"))
        bprintf(&req, ", \"prompt\": %s", json_quote(opt_text(ps, 10, "with prompt")));
    if (saving && opt_text(ps, 10, "default name"))
        bprintf(&req, ", \"name\": %s", json_quote(opt_text(ps, 10, "default name")));
    val *loc = param(ps, 10, "default location");
    if (loc)
        bprintf(&req, ", \"location\": %s", json_quote(loc->t == V_FILE ? loc->s : as_text(loc)));
    bputs(&req, "}");
    val *got = dialog(bdone(&req));
    val *paths = rec_get(got, "paths");
    if (!paths || paths->t != V_LIST || !paths->count)
        fail(-128, "User canceled.");
    val *out = mk(V_LIST);
    for (int i = 0; i < paths->count; i++) {
        val *f = mk(V_FILE);
        f->s = xstrdup(as_text(paths->items[i]));
        f->b = saving;
        if (folder && f->s[0] && f->s[strlen(f->s) - 1] != '/') {
            struct buf b = {0};
            bprintf(&b, "%s/", f->s);
            f->s = bdone(&b);
        }
        push_item(out, f);
    }
    return multiple && !saving ? out : out->items[0];
}

static val *cmd_do_shell_script(void)
{
    val *command = expr();
    struct param ps[] = {{"administrator privileges", 1}, {"administrator privileges", 0},
                         {"altering line endings", 1},    {"altering line endings", 0},
                         {"user name", 1},                {"password", 1},
                         {"with prompt", 1}};
    params(ps, 7);
    if (!run)
        return nothing();
    int admin = (ps[0].given && as_bool(ps[0].v)) || (ps[1].given && as_bool(ps[1].v));
    int altering = 1;
    if (ps[2].given)
        altering = as_bool(ps[2].v);
    if (ps[3].given)
        altering = as_bool(ps[3].v);
    /* System Events is part of this AppleScript, not a process of its own,
     * so a script that ends it to start it afresh has nothing to end, and
     * has done so (OpenBoard's, for the on-screen keyboard, freemac
     * 1.393); killall would fail, finding none */
    {
        const char *c = as_text(command);
        while (*c == ' ')
            c++;
        static const char *const ends[] = {"killall 'System Events'", "killall \"System Events\"",
                                           "killall System\\ Events", "pkill 'System Events'",
                                           "pkill \"System Events\"", "killall -9 'System Events'", NULL};
        for (int i = 0; ends[i]; i++) {
            size_t n = strlen(ends[i]);
            if (!strncmp(c, ends[i], n) && !c[n + strspn(c + n, " \n")])
                return mktext("");
        }
    }
    return do_shell_script(as_text(command), admin, !altering, opt_text(ps, 7, "with prompt"));
}

static val *cmd_keystroke(int by_code)
{
    val *what = expr();
    int mods = 0;
    if (take("using"))
        mods = parse_modifiers();
    if (!run)
        return nothing();
    if (by_code) {
        val *codes = as_list(what);
        int *keys = xcalloc((size_t)codes->count, sizeof *keys);
        for (int i = 0; i < codes->count; i++) {
            keys[i] = linux_key_of_mac((int)as_number(codes->items[i]));
            if (keys[i] < 0)
                fail(-1700, "System Events got an error: key code %d isn't a key here.",
                     (int)as_number(codes->items[i]));
        }
        press_with(mods, keys, NULL, codes->count);
        return nothing();
    }
    const char *text = as_text(what);
    int n = (int)strlen(text);
    int *keys = xcalloc((size_t)n + 1, sizeof *keys), *shifts = xcalloc((size_t)n + 1, sizeof *shifts);
    for (int i = 0; i < n; i++) {
        keys[i] = us_key((unsigned char)text[i], &shifts[i]);
        if (keys[i] < 0)
            fail(-1700, "System Events got an error: \"%s\" can't be typed with keys here.", text);
    }
    press_with(mods, keys, shifts, n);
    return nothing();
}

/* the application, file, alias or process a word names */
static val *object_ref(void)
{
    if (take("application id") || take("app id")) {
        val *id = unary();
        val *a = mk(V_APP);
        if (run) {
            a->id = xstrdup(as_text(id));
            char path[PATH_MAX];
            a->s = ferry_find_app(NULL, a->id, path, sizeof path) ? app_display_name(path) : xstrdup(a->id);
        }
        return a;
    }
    /* "application process X" is a process of System Events, below */
    if (phrase_at(pos, "application process", NULL) || phrase_at(pos, "application processes", NULL))
        return NULL;
    if (take("application") || take("app")) {
        if (peek_sym("(") || cur()->t == T_STR || cur()->t == T_WORD) {
            val *name = unary();
            val *a = mk(V_APP);
            if (run)
                a->s = xstrdup(as_text(name));
            return a;
        }
        return target_app ? target_app : mktext("osascript");
    }
    return NULL;
}

/* Whether a process, a file or a value is there. */
static val *exists(val *v)
{
    if (v->t == V_PROC) {
        val *all = all_processes();
        for (int i = 0; i < all->count; i++)
            if (!strcasecmp(all->items[i]->s, v->s))
                return mkbool(1);
        return mkbool(0);
    }
    if (v->t == V_FILE)
        return mkbool(access(v->s, F_OK) == 0);
    return mkbool(v->t != V_MISSING && v->t != V_NOTHING);
}

/* The controls of a process's windows and menus, as System Events names
 * them: "menu item 2 of menu 1 of menu bar item 1 of menu bar 2", "button
 * \"OK\" of window 1", "count menu items", "every UI element of group 1".
 * They are read so that a script which only reaches them on a path it
 * doesn't take still runs (OpenBoard hides the Mac's on-screen keyboard
 * as it quits, with a script that does so only while that keyboard is
 * running, freemac 1.393); reaching one fails, as clicking one does. */
static val *ui_element_ref(void)
{
    static const char *const classes[] = {
        "menu bar item", "menu bar", "menu item", "menu button", "menu", "window", "button", "checkbox",
        "radio button", "radio group", "pop up button", "combo box", "text field", "text area", "static text",
        "scroll area", "scroll bar", "group", "toolbar", "sheet", "slider", "tab group", "splitter group",
        "UI element", "row", "table", "outline", "image", "drawer", "list", NULL};
    int start = pos;
    int every = take("every");
    int ordinal = !every && (take("first") || take("last"));
    for (int c = 0; classes[c]; c++) {
        int after;
        char plural[64];
        snprintf(plural, sizeof plural, "%s%s", classes[c], !strcmp(classes[c], "checkbox") ? "es" : "s");
        int many = 0;
        if (phrase_at(pos, plural, &after))
            many = 1;
        else if (!phrase_at(pos, classes[c], &after))
            continue;
        /* one by number or name ("menu 1", "button \"OK\""), or every one
         * of something ("menu items of menu 1"); a word alone is a
         * variable's name, as it was before */
        int by_index = !many && !every && !ordinal && (toks[after].t == T_NUM || toks[after].t == T_STR);
        if (!(many || every || ordinal || by_index))
            continue;
        if (many && !every && !ordinal && !is_word(after, "of") && !is_word(pos - 1, "count") &&
            !is_word(pos - 1, "of") && !is_word(pos - 1, "get"))
            continue;
        pos = after;
        if (by_index)
            unary();
        if (take("of"))
            unary();
        if (run)
            fail(-1719, "System Events got an error: freemac can't reach the controls of other apps' windows from a "
                        "script.");
        return nothing();
    }
    pos = start;
    return NULL;
}

static val *property_of(const char *prop, val *obj);

/* first/last/every process ... [whose frontmost is true], [where background
 * only is false], [whose visible is true], [whose name is "X"]. Every
 * process System Events lists here has a window, so none is background
 * only and all are visible. */
static val *processes(int which)
{
    /* which: 1 first, -1 last, 0 every */
    enum { ALL, FRONT, NONE, NAMED } want = ALL;
    val *name = NULL;
    if (take("whose") || take("where")) {
        int prop = take("frontmost") ? 'f' : take("background only") ? 'b' : take("visible") ? 'v'
                 : take("name") ? 'n' : 0;
        if (!prop)
            syntax("Expected \"frontmost\", \"background only\", \"visible\" or \"name\".");
        if (!(take("is") || accept_sym("=")))
            syntax("Expected \"is\".");
        if (prop == 'n') {
            name = unary();
            want = NAMED;
        } else {
            int truth = take("true") ? 1 : take("false") ? 0 : -1;
            if (truth < 0)
                syntax("Expected \"true\" or \"false\".");
            if (prop == 'f')
                want = truth ? FRONT : ALL;   /* every process but the front one: near enough */
            else if (prop == 'b')
                want = truth ? NONE : ALL;
            else
                want = truth ? ALL : NONE;
        }
    }
    if (!run)
        return nothing();
    if (want == FRONT) {
        val *front = front_process();
        if (which)
            return front;
        val *l = mk(V_LIST);
        push_item(l, front);
        return l;
    }
    val *all = want == NONE ? mk(V_LIST) : all_processes();
    if (want == NAMED) {
        const char *n = as_text(name);
        val *l = mk(V_LIST);
        for (int i = 0; i < all->count; i++)
            if (!strcasecmp(all->items[i]->s, n))
                push_item(l, all->items[i]);
        all = l;
    }
    if (!which)
        return all;
    return element(all, which, "process");
}

/* the language's own words, which a property's name doesn't take in */
static int reserved(const char *w)
{
    static const char *const words[] = {
        "is", "isn't", "contains", "contain", "and", "or", "not", "then", "to", "as", "from", "by", "in", "with",
        "without", "using", "else", "starts", "ends", "begins", "does", "doesn't", "equals", "mod", "div", "thru",
        "through", "given", "into", "at", "whose", "where", "times", "if", "set", "tell", "return", "repeat", "end",
        "try", "error", "on", "copy", NULL};
    for (int i = 0; words[i]; i++)
        if (!strcasecmp(w, words[i]))
            return 1;
    return 0;
}

static val *primary(void)
{
    struct tok *t = cur();
    if (t->t == T_STR) {
        pos++;
        return mktext(t->s);
    }
    if (t->t == T_NUM) {
        pos++;
        val *v = mknum(t->n);
        v->isint = t->isint;
        return v;
    }
    if (accept_sym("(")) {
        skip_newlines();
        val *v = expr();
        skip_newlines();
        expect_sym(")");
        return v;
    }
    if (peek_sym("{"))
        return list_or_record();
    if (accept_sym("-")) {
        val *v = unary();
        return run ? mknum(-as_number(v)) : v;
    }
    if (accept_sym("+"))
        return unary();
    if (t->t != T_WORD) {
        if (t->t == T_NL || t->t == T_EOF)
            syntax("Expected expression but found end of line.");
        syntax("Expected expression but found \"%s\".", t->s);
    }

    if (peek_word("the") && toks[pos + 1].t == T_WORD)
        t = &toks[++pos];
    if (take("me"))
        return nothing();
    if (take("count") || take("number of")) {
        take("of");
        take("every item of");
        val *v = unary();
        if (!run)
            return nothing();
        return mknum(v->t == V_LIST || v->t == V_REC ? v->count : utf8_len(as_text(v)));
    }
    {   /* a range: text 1 thru 5 of x, items 2 thru -1 of y */
        static const char *const kinds[] = {"text", "characters", "character", "items", "item", "words", "paragraphs", NULL};
        for (int k = 0; kinds[k]; k++) {
            int save = pos;
            if (!take(kinds[k]))
                continue;
            if (!(cur()->t == T_NUM || peek_sym("-") || peek_sym("("))) {
                pos = save;
                break;
            }
            val *from = unary();
            if (!(take("thru") || take("through"))) {
                pos = save;
                break;
            }
            val *to = unary();
            expect("of");
            val *of = unary();
            if (!run)
                return nothing();
            int item = !strcmp(kinds[k], "items") || !strcmp(kinds[k], "item");
            val *l = item ? as_list(of)
                     : !strcmp(kinds[k], "words")      ? words(as_text(of))
                     : !strcmp(kinds[k], "paragraphs") ? paragraphs(as_text(of))
                                                       : characters(as_text(of));
            int a = (int)as_number(from), b = (int)as_number(to);
            if (a < 0)
                a = l->count + a + 1;
            if (b < 0)
                b = l->count + b + 1;
            if (a > b) {
                int swap = a;
                a = b;
                b = swap;
            }
            if (a < 1 || b > l->count)
                fail(-1728, "Can't get %s %d thru %d of %s.", kinds[k], (int)as_number(from), (int)as_number(to),
                     source_form(of));
            val *out = mk(V_LIST);
            for (int i = a; i <= b; i++)
                push_item(out, l->items[i - 1]);
            if (!strcmp(kinds[k], "text")) {
                struct buf b2 = {0};
                for (int i = 0; i < out->count; i++)
                    bputs(&b2, as_text(out->items[i]));
                return mktext(b2.s ? bdone(&b2) : "");
            }
            return out;
        }
    }

    /* "my handler(...)", "my" and "its" are no more than a way to say it */
    if (take("my") || take("its"))
        return primary();
    if (take("a reference to"))
        return unary();
    if (take("true"))
        return mkbool(1);
    if (take("false"))
        return mkbool(0);
    if (take("missing value"))
        return mk(V_MISSING);
    if (take("result")) {
        val *r = var_get("result");
        return r ? r : nothing();
    }
    if (take("return"))
        return mktext("\r");
    if (take("linefeed"))
        return mktext("\n");
    if (take("tab"))
        return mktext("\t");
    if (take("space"))
        return mktext(" ");
    if (take("quote"))
        return mktext("\"");
    if (take("pi"))
        return mkreal(M_PI);
    if (take("the clipboard") || take("clipboard"))
        return run ? clipboard() : nothing();
    if (take("current date")) {
        val *d = mk(V_DATE);
        d->n = (double)time(NULL);
        return d;
    }
    if (take("AppleScript 's text item delimiters") || take("AppleScript's text item delimiters") ||
        take("text item delimiters") || take("AppleScript 's text item delimiters"))
        return mktext(tid ? tid : "");
    if (take("AppleScript 's version") || take("version of AppleScript"))
        return mktext("2.8");
    if (take("get volume settings")) {
        if (!run)
            return nothing();
        int muted;
        int v = output_volume(&muted);
        val *r = mk(V_REC);
        rec_set(r, "output volume", mknum(v));
        rec_set(r, "input volume", mknum(50));
        rec_set(r, "alert volume", mknum(100));
        rec_set(r, "output muted", mkbool(muted));
        return r;
    }
    if (take("system attribute")) {
        val *name = unary();
        if (!run)
            return nothing();
        const char *v = getenv(as_text(name));
        return mktext(v ? v : "");
    }
    if (take("get")) {
        return expr();
    }
    if (take("path to"))
        return path_to();
    if (take("POSIX file")) {
        val *p = unary();
        if (!run)
            return nothing();
        val *f = mk(V_FILE);
        f->s = xstrdup(as_text(p));
        return f;
    }
    if (take("file") || take("alias") || take("folder")) {
        val *p = unary();
        if (!run)
            return nothing();
        val *f = mk(V_FILE);
        const char *s = as_text(p);
        if (p->t == V_FILE) {
            f->s = p->s;
        } else if (s[0] == '/') {
            f->s = xstrdup(s);
        } else {    /* an HFS path: "Macintosh HD:Users:..." */
            struct buf b = {0};
            const char *colon = strchr(s, ':');
            for (const char *c = colon ? colon : s; *c; c++)
                bput(&b, *c == ':' ? "/" : *c == '/' ? ":" : c, 1);
            f->s = b.s ? bdone(&b) : xstrdup("/");
        }
        return f;
    }
    if (take("ASCII character")) {
        val *n = unary();
        if (!run)
            return nothing();
        char c[2] = {(char)(int)as_number(n), 0};
        return mktext(c);
    }
    if (take("ASCII number")) {
        val *s = unary();
        return run ? mknum((unsigned char)as_text(s)[0]) : nothing();
    }
    if (take("offset of")) {
        val *needle = unary();
        expect("in");
        val *hay = unary();
        if (!run)
            return nothing();
        const char *h = as_text(hay), *f = strstr(h, as_text(needle));
        if (!f)
            return mknum(0);
        char *prefix = xstrndup(h, (size_t)(f - h));
        return mknum(utf8_len(prefix) + 1);
    }
    if (take("round")) {
        val *n = unary();
        take("rounding as taught in school");
        return run ? mknum(round(as_number(n))) : nothing();
    }
    if (take("random number")) {
        double lo = 0, hi = 1;
        int whole = 0;
        if (cur()->t == T_NUM || peek_sym("(") || peek_sym("-")) {
            val *upto = unary();
            if (run)
                hi = as_number(upto), whole = upto->isint;
        }
        if (take("from")) {
            val *a = unary();
            expect("to");
            val *b = unary();
            if (run) {
                lo = as_number(a);
                hi = as_number(b);
                whole = a->isint && b->isint;
            }
        }
        if (!run)
            return nothing();
        srand((unsigned)time(NULL) ^ (unsigned)getpid());
        double r = lo + (hi - lo) * (rand() / (double)RAND_MAX);
        return whole ? mknum(floor(lo + (hi - lo + 1) * (rand() / ((double)RAND_MAX + 1)))) : mkreal(r);
    }

    /* commands that are values too */
    if (take("do shell script"))
        return cmd_do_shell_script();
    if (take("display dialog"))
        return cmd_display_dialog();
    if (take("display alert"))
        return cmd_display_alert();
    if (take("choose from list"))
        return cmd_choose_from_list();
    if (take("choose folder"))
        return cmd_choose_file(1);
    if (take("choose file"))
        return cmd_choose_file(0);
    if (take("display notification")) {
        val *text = peek_word("with") ? mktext("") : expr();
        struct param ps[] = {{"with title", 1}, {"subtitle", 1}, {"sound name", 1}};
        params(ps, 3);
        if (run)
            notify(as_text(text), opt_text(ps, 3, "with title"), opt_text(ps, 3, "subtitle"));
        return nothing();
    }
    if (take("keystroke"))
        return cmd_keystroke(0);
    if (take("key code"))
        return cmd_keystroke(1);

    /* an application, a file or a process */
    val *obj = object_ref();
    if (obj) {
        if (take("is running") || take("is not running") || take("isn't running")) {
            int negate = is_word(pos - 2, "not") || is_word(pos - 2, "isn't");
            return run ? mkbool(is_running(obj) != negate) : nothing();
        }
        return obj;
    }
    if (take("current application")) {
        val *a = mk(V_APP);
        a->s = xstrdup(script_app_name());
        return a;
    }
    if (take("first application process") || take("first process"))
        return processes(1);
    if (take("last application process") || take("last process"))
        return processes(-1);
    if (take("every application process") || take("every process") || take("application processes") ||
        take("processes"))
        return processes(0);
    if (take("application process") || take("process")) {
        if (cur()->t == T_NUM) {
            int n = (int)cur()->n;
            pos++;
            return run ? element(all_processes(), n, "process") : nothing();
        }
        val *name = unary();
        /* "application process \"X\" exists", as "exists application
         * process \"X\"" (OpenBoard's script for the on-screen keyboard,
         * freemac 1.393) */
        int asks = take("exists");
        if (!run)
            return nothing();
        val *p = mk(V_PROC);
        p->s = xstrdup(as_text(name));
        return asks ? exists(p) : p;
    }
    {
        val *ui = ui_element_ref();
        if (ui)
            return ui;
    }
    if (take("exists")) {
        val *v = unary();
        if (!run)
            return nothing();
        return exists(v);
    }

    /* element and property access: "item 2 of x", "name of x" */
    static const char *const elements[] = {"item", "character", "paragraph", "word", "text item", NULL};
    for (int e = 0; elements[e]; e++) {
        int after;
        int which = 0;
        if (phrase_at(pos, elements[e], &after) && (toks[after].t == T_NUM || is_sym(after, "-") || is_sym(after, "("))) {
            pos = after;
            val *n = unary();
            expect("of");
            val *of = unary();
            if (!run)
                return nothing();
            which = (int)as_number(n);
            val *l = !strcmp(elements[e], "item")        ? as_list(of)
                     : !strcmp(elements[e], "character") ? characters(as_text(of))
                     : !strcmp(elements[e], "paragraph") ? paragraphs(as_text(of))
                     : !strcmp(elements[e], "word")      ? words(as_text(of))
                                                         : text_items(as_text(of));
            return element(l, which, elements[e]);
        }
        static const char *const ordinals[] = {"first", "second", "third", "last", "some", NULL};
        for (int o = 0; ordinals[o]; o++) {
            char phrase[64];
            snprintf(phrase, sizeof phrase, "%s %s", ordinals[o], elements[e]);
            if (take(phrase)) {
                expect("of");
                val *of = unary();
                if (!run)
                    return nothing();
                val *l = !strcmp(elements[e], "item")        ? as_list(of)
                         : !strcmp(elements[e], "character") ? characters(as_text(of))
                         : !strcmp(elements[e], "paragraph") ? paragraphs(as_text(of))
                         : !strcmp(elements[e], "word")      ? words(as_text(of))
                                                             : text_items(as_text(of));
                int idx = o == 3 ? -1 : o == 4 ? (l->count ? 1 + rand() % l->count : 1) : o + 1;
                return element(l, idx, elements[e]);
            }
        }
    }
    if (take("quoted form of")) {
        val *v = unary();
        if (!run)
            return nothing();
        const char *s = v->t == V_FILE ? v->s : as_text(v);
        struct buf b = {0};
        bputs(&b, "'");
        for (const char *p = s; *p; p++)
            if (*p == '\'')
                bputs(&b, "'\\''");
            else
                bput(&b, p, 1);
        bputs(&b, "'");
        return mktext(bdone(&b));
    }
    if (take("POSIX path of")) {
        val *v = unary();
        if (!run)
            return nothing();
        if (v->t == V_FILE)
            return mktext(v->s);
        const char *s = as_text(v);
        if (s[0] == '/')
            return mktext(s);
        struct buf b = {0};
        const char *colon = strchr(s, ':');
        for (const char *c = colon ? colon : s; *c; c++)
            bput(&b, *c == ':' ? "/" : *c == '/' ? ":" : c, 1);
        return mktext(b.s ? bdone(&b) : "/");
    }

    /* a property: the words up to "of" */
    int end = pos;
    while (toks[end].t == T_WORD && !is_word(end, "of") && !reserved(toks[end].s) && end - pos < 4)
        end++;
    if (end > pos && is_word(end, "of")) {
        struct buf name = {0};
        for (int i = pos; i < end; i++)
            if (strcasecmp(toks[i].s, "the") || i + 1 == end)
                bprintf(&name, "%s%s", name.n ? " " : "", toks[i].s);
        pos = end + 1;
        val *of = unary();
        return run ? property_of(bdone(&name), of) : nothing();
    }

    /* a handler call: NAME(ARGS) */
    if (is_sym(pos + 1, "(")) {
        char *name = t->s;
        pos += 2;
        val *args = mk(V_LIST);
        skip_newlines();
        if (!accept_sym(")")) {
            for (;;) {
                push_item(args, expr());
                skip_newlines();
                if (accept_sym(")"))
                    break;
                expect_sym(",");
            }
        }
        if (!run)
            return nothing();
        struct handler *h = find_handler(name);
        if (!h)
            fail(-1708, "«script» doesn't understand the “%s” message.", name);
        int save_pos = pos, save_vars = nvars, save_ctl = ctl;
        val *save_target = target_app, *save_return = return_value;
        jmp_buf here, *outer = catcher;
        catcher = &here;
        if (setjmp(here)) {
            catcher = outer;
            ctl = save_ctl;
            nvars = save_vars;
            pos = save_pos;
            target_app = save_target;
            return_value = save_return;
            run = 1;
            longjmp(*catcher, 1);
        }
        for (int i = 0; i < h->nparams; i++)
            var_local(h->params[i], i < args->count ? args->items[i] : nothing());
        pos = h->body;
        return_value = NULL;
        const char *enders[] = {"end", NULL};
        block(enders);
        catcher = outer;
        val *r = ctl == CTL_RETURN && return_value ? return_value : var_get("result");
        return_value = save_return;
        ctl = save_ctl;
        nvars = save_vars;
        pos = save_pos;
        target_app = save_target;
        return r ? r : nothing();
    }

    /* a variable */
    pos++;
    if (!run)
        return nothing();
    val *v = var_get(t->s);
    if (!v) {
        /* inside a tell, an application's own word: "running", "name" */
        if (target_app && (!strcasecmp(t->s, "running") || !strcasecmp(t->s, "name") || !strcasecmp(t->s, "version") ||
                           !strcasecmp(t->s, "id") || !strcasecmp(t->s, "frontmost")))
            return app_property(target_app, t->s);
        fail(-2753, "The variable %s is not defined.", t->s);
    }
    return v;
}

static val *property_of(const char *prop, val *of)
{
    if (!strcasecmp(prop, "length") || !strcasecmp(prop, "count") || !strcasecmp(prop, "number")) {
        if (of->t == V_LIST || of->t == V_REC)
            return mknum(of->count);
        return mknum(utf8_len(as_text(of)));
    }
    if (!strcasecmp(prop, "class"))
        return mktext(of->t == V_TEXT ? "text" : of->t == V_NUM ? (of->isint ? "integer" : "real")
                      : of->t == V_BOOL ? "boolean" : of->t == V_LIST ? "list" : of->t == V_REC ? "record"
                      : of->t == V_FILE ? (of->b ? "file" : "alias") : of->t == V_APP ? "application" : "class");
    if (!strcasecmp(prop, "characters"))
        return characters(as_text(of));
    if (!strcasecmp(prop, "paragraphs"))
        return paragraphs(as_text(of));
    if (!strcasecmp(prop, "words"))
        return words(as_text(of));
    if (!strcasecmp(prop, "text items"))
        return text_items(as_text(of));
    if (!strcasecmp(prop, "items") || !strcasecmp(prop, "every item"))
        return as_list(of);
    if (!strcasecmp(prop, "rest")) {
        val *l = as_list(of), *r = mk(V_LIST);
        for (int i = 1; i < l->count; i++)
            push_item(r, l->items[i]);
        return r;
    }
    if (!strcasecmp(prop, "reverse")) {
        val *l = as_list(of), *r = mk(V_LIST);
        for (int i = l->count - 1; i >= 0; i--)
            push_item(r, l->items[i]);
        return r;
    }
    if (!strcasecmp(prop, "contents"))
        return of;
    if (of->t == V_REC) {
        val *v = rec_get(of, prop);
        if (!v)
            fail(-1728, "Can't get %s of %s.", prop, source_form(of));
        return v;
    }
    if (of->t == V_APP)
        return app_property(of, prop);
    if (of->t == V_PROC) {
        if (!strcasecmp(prop, "name") || !strcasecmp(prop, "short name") || !strcasecmp(prop, "displayed name"))
            return mktext(of->s);
        if (!strcasecmp(prop, "frontmost")) {
            val *front = front_process();
            return mkbool(!strcasecmp(front->s, of->s));
        }
        if (!strcasecmp(prop, "bundle identifier")) {
            /* a program that isn't an app has none */
            val *app = mk(V_APP);
            app->s = of->s;
            if (!app_path(app))
                return mk(V_MISSING);
            return app_property(app, "id");
        }
        if (!strcasecmp(prop, "background only"))
            return mkbool(0);
        if (!strcasecmp(prop, "visible"))
            return mkbool(1);
    }
    if (of->t == V_LIST) {    /* name of every process */
        val *l = mk(V_LIST);
        for (int i = 0; i < of->count; i++)
            push_item(l, property_of(prop, of->items[i]));
        return l;
    }
    if (of->t == V_FILE) {
        if (!strcasecmp(prop, "name")) {
            char *s = xstrdup(of->s);
            size_t n = strlen(s);
            if (n > 1 && s[n - 1] == '/')
                s[n - 1] = 0;
            char *slash = strrchr(s, '/');
            return mktext(slash ? slash + 1 : s);
        }
        if (!strcasecmp(prop, "POSIX path"))
            return mktext(of->s);
    }
    if (of->t == V_DATE) {
        time_t t = (time_t)of->n;
        struct tm tm;
        localtime_r(&t, &tm);
        static const char *months[] = {"January", "February", "March",     "April",   "May",      "June",
                                       "July",    "August",   "September", "October", "November", "December"};
        static const char *days[] = {"Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"};
        if (!strcasecmp(prop, "year"))
            return mknum(tm.tm_year + 1900);
        if (!strcasecmp(prop, "month"))
            return mktext(months[tm.tm_mon]);
        if (!strcasecmp(prop, "day"))
            return mknum(tm.tm_mday);
        if (!strcasecmp(prop, "weekday"))
            return mktext(days[tm.tm_wday]);
        if (!strcasecmp(prop, "hours"))
            return mknum(tm.tm_hour);
        if (!strcasecmp(prop, "minutes"))
            return mknum(tm.tm_min);
        if (!strcasecmp(prop, "seconds"))
            return mknum(tm.tm_sec);
        if (!strcasecmp(prop, "time"))
            return mknum(tm.tm_hour * 3600 + tm.tm_min * 60 + tm.tm_sec);
        if (!strcasecmp(prop, "date string")) {
            char tmp[128];
            strftime(tmp, sizeof tmp, "%A, %B %e, %Y", &tm);
            return mktext(tmp);
        }
        if (!strcasecmp(prop, "time string")) {
            char tmp[64];
            strftime(tmp, sizeof tmp, "%l:%M:%S %p", &tm);
            return mktext(tmp[0] == ' ' ? tmp + 1 : tmp);
        }
    }
    fail(-1728, "Can't get %s of %s.", prop, source_form(of));
}

static val *coerce(val *v, const char *type)
{
    if (!strcasecmp(type, "text") || !strcasecmp(type, "string") || !strcasecmp(type, "Unicode text") ||
        !strcasecmp(type, "«class utf8»"))
        return mktext(as_text(v));
    if (!strcasecmp(type, "integer"))
        return mknum(round(as_number(v)));
    if (!strcasecmp(type, "number") || !strcasecmp(type, "real")) {
        double n = as_number(v);
        return !strcasecmp(type, "real") ? mkreal(n) : mknum(n);
    }
    if (!strcasecmp(type, "boolean"))
        return mkbool(as_bool(v));
    if (!strcasecmp(type, "list"))
        return as_list(v);
    if (!strcasecmp(type, "alias") || !strcasecmp(type, "POSIX file") || !strcasecmp(type, "file") ||
        !strcasecmp(type, "«class furl»")) {
        if (v->t == V_FILE)
            return v;
        val *f = mk(V_FILE);
        const char *s = as_text(v);
        if (s[0] == '/') {
            f->s = xstrdup(s);
        } else {
            struct buf b = {0};
            const char *colon = strchr(s, ':');
            for (const char *c = colon ? colon : s; *c; c++)
                bput(&b, *c == ':' ? "/" : *c == '/' ? ":" : c, 1);
            f->s = b.s ? bdone(&b) : xstrdup("/");
        }
        return f;
    }
    if (!strcasecmp(type, "record") && v->t == V_REC)
        return v;
    fail(-1700, "Can't make %s into type %s.", source_form(v), type);
}

static val *unary(void)
{
    val *v = primary();
    while (take("as")) {
        struct buf type = {0};
        int n = 0;
        while (cur()->t == T_WORD && n < 3 &&
               (n == 0 || !strcasecmp(cur()->s, "text") || !strcasecmp(cur()->s, "file") ||
                !strcasecmp(cur()->s, "number"))) {
            bprintf(&type, "%s%s", n ? " " : "", cur()->s);
            pos++;
            n++;
        }
        if (!n)
            syntax("Expected class name but found \"%s\".", cur()->s ? cur()->s : "end of line");
        if (run)
            v = coerce(v, bdone(&type));
    }
    return v;
}

static val *power(void)
{
    val *v = unary();
    while (accept_sym("^")) {
        val *r = unary();
        if (run)
            v = mkreal(pow(as_number(v), as_number(r)));
    }
    return v;
}

static val *product(void)
{
    val *v = power();
    for (;;) {
        int op = accept_sym("*") ? '*' : accept_sym("/") ? '/' : take("div") ? 'd' : take("mod") ? 'm' : 0;
        if (!op)
            return v;
        val *r = power();
        if (!run)
            continue;
        double a = as_number(v), b = as_number(r);
        if ((op == '/' || op == 'd' || op == 'm') && b == 0)
            fail(-2701, "Can't divide %s by zero.", as_text(v));
        if (op == '*')
            v = v->isint && r->isint ? mknum(a * b) : mkreal(a * b);
        else if (op == '/')
            v = mkreal(a / b);
        else if (op == 'd')
            v = mknum(trunc(a / b));
        else
            v = v->isint && r->isint ? mknum(fmod(a, b)) : mkreal(fmod(a, b));
    }
}

static val *sum(void)
{
    val *v = product();
    for (;;) {
        int op = accept_sym("+") ? '+' : accept_sym("-") ? '-' : 0;
        if (!op)
            return v;
        val *r = product();
        if (!run)
            continue;
        double a = as_number(v), b = as_number(r);
        double n = op == '+' ? a + b : a - b;
        v = v->isint && r->isint ? mknum(n) : mkreal(n);
    }
}

static val *concat(void)
{
    val *v = sum();
    while (accept_sym("&")) {
        val *r = sum();
        if (!run)
            continue;
        if (v->t == V_LIST || (v->t != V_TEXT && v->t != V_REC && r->t == V_LIST)) {
            val *l = mk(V_LIST);
            val *a = as_list(v), *b = as_list(r);
            for (int i = 0; i < a->count; i++)
                push_item(l, a->items[i]);
            for (int i = 0; i < b->count; i++)
                push_item(l, b->items[i]);
            v = l;
        } else if (v->t == V_REC && r->t == V_REC) {
            val *rec = mk(V_REC);
            for (int i = 0; i < v->count; i++)
                rec_set(rec, v->keys[i], v->items[i]);
            for (int i = 0; i < r->count; i++)
                if (!rec_get(rec, r->keys[i]))
                    rec_set(rec, r->keys[i], r->items[i]);
            v = rec;
        } else {
            struct buf b = {0};
            bputs(&b, as_text(v));
            bputs(&b, r->t == V_REC ? source_form(r) : as_text(r));
            v = mktext(bdone(&b));
        }
    }
    return v;
}

static int values_equal(val *a, val *b)
{
    if ((a->t == V_NUM || a->t == V_BOOL) && a->t == b->t)
        return a->t == V_NUM ? a->n == b->n : a->b == b->b;
    if (a->t == V_LIST && b->t == V_LIST) {
        if (a->count != b->count)
            return 0;
        for (int i = 0; i < a->count; i++)
            if (!values_equal(a->items[i], b->items[i]))
                return 0;
        return 1;
    }
    if (a->t == V_REC && b->t == V_REC) {
        if (a->count != b->count)
            return 0;
        for (int i = 0; i < a->count; i++) {
            val *o = rec_get(b, a->keys[i]);
            if (!o || !values_equal(a->items[i], o))
                return 0;
        }
        return 1;
    }
    if (a->t == V_MISSING || b->t == V_MISSING)
        return a->t == b->t;
    if (a->t != b->t && !((a->t == V_TEXT || a->t == V_FILE || a->t == V_APP) &&
                          (b->t == V_TEXT || b->t == V_FILE || b->t == V_APP)))
        return 0;
    return !strcasecmp(as_text(a), as_text(b));    /* text compares without regard to case */
}

static int compare(val *a, val *b)
{
    if (a->t == V_NUM || b->t == V_NUM) {
        double x = as_number(a), y = as_number(b);
        return x < y ? -1 : x > y;
    }
    return strcasecmp(as_text(a), as_text(b));
}

static int contains(val *hay, val *needle)
{
    if (hay->t == V_LIST) {
        val *n = as_list(needle);
        for (int j = 0; j < n->count; j++) {
            int found = 0;
            for (int i = 0; i < hay->count && !found; i++)
                found = values_equal(hay->items[i], n->items[j]);
            if (!found)
                return 0;
        }
        return 1;
    }
    if (hay->t == V_REC && needle->t == V_REC) {
        for (int i = 0; i < needle->count; i++) {
            val *o = rec_get(hay, needle->keys[i]);
            if (!o || !values_equal(o, needle->items[i]))
                return 0;
        }
        return 1;
    }
    return strcasestr(as_text(hay), as_text(needle)) != NULL;
}

static val *comparison(void)
{
    val *v = concat();
    for (;;) {
        enum { EQ = 1, NE, LT, GT, LE, GE, CONTAINS, NOT_CONTAINS, STARTS, ENDS, IN, NOT_IN } op = 0;
        if (accept_sym("=") || take("is equal to") || take("equals") || take("is equal"))
            op = EQ;
        else if (accept_sym("/=") || take("is not equal to") || take("is not") || take("isn't") ||
                 take("does not equal") || take("doesn't equal"))
            op = NE;
        else if (accept_sym("<=") || take("is less than or equal to") || take("is less than or equal"))
            op = LE;
        else if (accept_sym(">=") || take("is greater than or equal to") || take("is greater than or equal"))
            op = GE;
        else if (accept_sym("<") || take("is less than") || take("comes before"))
            op = LT;
        else if (accept_sym(">") || take("is greater than") || take("comes after"))
            op = GT;
        else if (take("does not contain") || take("doesn't contain"))
            op = NOT_CONTAINS;
        else if (take("contains") || take("contain"))
            op = CONTAINS;
        else if (take("starts with") || take("begins with") || take("start with") || take("begin with"))
            op = STARTS;
        else if (take("ends with") || take("end with"))
            op = ENDS;
        else if (take("is not in") || take("is not contained by"))
            op = NOT_IN;
        else if (take("is in") || take("is contained by"))
            op = IN;
        else if (take("is"))
            op = EQ;
        if (!op)
            return v;
        val *r = concat();
        if (!run)
            continue;
        int b;
        switch (op) {
        case EQ: b = values_equal(v, r); break;
        case NE: b = !values_equal(v, r); break;
        case LT: b = compare(v, r) < 0; break;
        case GT: b = compare(v, r) > 0; break;
        case LE: b = compare(v, r) <= 0; break;
        case GE: b = compare(v, r) >= 0; break;
        case CONTAINS: b = contains(v, r); break;
        case NOT_CONTAINS: b = !contains(v, r); break;
        case IN: b = contains(r, v); break;
        case NOT_IN: b = !contains(r, v); break;
        case STARTS:
        case ENDS: {
            if (v->t == V_LIST) {
                val *first = v->count ? v->items[op == STARTS ? 0 : v->count - 1] : NULL;
                b = first && values_equal(first, r);
                break;
            }
            const char *s = as_text(v), *w = as_text(r);
            size_t ls = strlen(s), lw = strlen(w);
            b = lw <= ls && !strncasecmp(op == STARTS ? s : s + ls - lw, w, lw);
            break;
        }
        default: b = 0;
        }
        v = mkbool(b);
    }
}

static val *negation(void)
{
    if (take("not")) {
        val *v = negation();
        return run ? mkbool(!as_bool(v)) : v;
    }
    return comparison();
}

static val *conjunction(void)
{
    val *v = negation();
    while (take("and")) {
        if (run && !as_bool(v)) {    /* and stops at the first false */
            int save = run;
            run = 0;
            negation();
            run = save;
            v = mkbool(0);
            continue;
        }
        val *r = negation();
        if (run)
            v = mkbool(as_bool(r));
    }
    return v;
}

static val *expr(void)
{
    val *v = conjunction();
    while (take("or")) {
        if (run && as_bool(v)) {
            int save = run;
            run = 0;
            conjunction();
            run = save;
            v = mkbool(1);
            continue;
        }
        val *r = conjunction();
        if (run)
            v = mkbool(as_bool(r));
    }
    return v;
}

/* ---- statements -------------------------------------------------------- */

static int at_ender(const char *const *enders)
{
    for (int i = 0; enders[i]; i++)
        if (peek_word(enders[i]))
            return 1;
    return cur()->t == T_EOF;
}

/* Statements up to one of ENDERS (which isn't taken). While ctl is set
 * the rest is read without being run. */
static void block(const char *const *enders)
{
    int save_run = run;
    for (;;) {
        skip_newlines();
        if (at_ender(enders))
            break;
        if (ctl)
            run = 0;
        statement();
        if (!at_line_end() && !at_ender(enders))
            syntax("Expected end of line but found \"%s\".", cur()->s ? cur()->s : "");
    }
    run = save_run;
}

static void end_block(const char *what)
{
    expect("end");
    take(what);
}

/* the name a set or copy puts a value in */
static void assign(val *v)
{
    if (take("the clipboard") || take("clipboard")) {
        if (run)
            set_clipboard(as_text(v));
        return;
    }
    if (take("AppleScript 's text item delimiters") || take("text item delimiters")) {
        if (run) {
            val *d = v->t == V_LIST && v->count ? v->items[0] : v;
            tid = v->t == V_LIST && !v->count ? xstrdup("") : xstrdup(as_text(d));
        }
        return;
    }
    if (peek_sym("{")) {    /* set {a, b} to {1, 2} */
        pos++;
        val *l = run ? as_list(v) : NULL;
        int i = 0;
        for (;;) {
            if (cur()->t != T_WORD)
                syntax("Expected a variable name.");
            if (run)
                var_set(cur()->s, i < l->count ? l->items[i] : nothing());
            pos++;
            i++;
            if (accept_sym("}"))
                break;
            expect_sym(",");
        }
        return;
    }
    if (take("end of") || take("beginning of")) {    /* set end of myList to x */
        int at_end = is_word(pos - 2, "end");
        if (cur()->t != T_WORD)
            syntax("Expected a variable name.");
        char *list_name = cur()->s;
        pos++;
        if (!run)
            return;
        val *l = var_get(list_name);
        if (!l)
            fail(-2753, "The variable %s is not defined.", list_name);
        if (l->t != V_LIST) {
            l = as_list(l);
            var_set(list_name, l);
        }
        push_item(l, v);
        if (!at_end) {
            memmove(l->items + 1, l->items, sizeof *l->items * (size_t)(l->count - 1));
            l->items[0] = v;
        }
        return;
    }
    if (take("item")) {    /* set item 2 of myList to x */
        val *n = unary();
        expect("of");
        if (cur()->t != T_WORD)
            syntax("Expected a variable name.");
        char *list_name = cur()->s;
        pos++;
        if (!run)
            return;
        val *l = var_get(list_name);
        if (!l || l->t != V_LIST)
            fail(-10006, "Can't set item %d of %s.", (int)as_number(n), list_name);
        int i = (int)as_number(n);
        if (i < 0)
            i = l->count + i + 1;
        if (i < 1 || i > l->count)
            fail(-1728, "Can't set item %d of %s.", (int)as_number(n), list_name);
        l->items[i - 1] = v;
        return;
    }
    take("the");
    if (cur()->t != T_WORD)
        syntax("Expected a variable name but found \"%s\".", cur()->s ? cur()->s : "end of line");
    char *name = cur()->s;
    pos++;
    if (run)
        var_set(name, v);
}

static void stmt_set(void)
{
    /* set volume */
    if (take("volume")) {
        int percent = -1, mute = -1;
        if (take("output volume")) {
            val *v = expr();
            if (run)
                percent = (int)as_number(v);
        } else if (take("output muted")) {
            val *v = expr();
            if (run)
                mute = as_bool(v);
        } else if (take("with output muted")) {
            mute = 1;
        } else if (take("without output muted")) {
            mute = 0;
        } else {
            val *v = expr();    /* 0 to 7, the old way */
            if (run)
                percent = (int)lround(as_number(v) * 100 / 7);
        }
        struct param ps[] = {{"output volume", 1}, {"output muted", 1}, {"alert volume", 1}, {"input volume", 1},
                             {"output muted", 0}};
        params(ps, 5);
        if (run) {
            if (ps[0].given)
                percent = (int)as_number(ps[0].v);
            if (ps[1].given)
                mute = as_bool(ps[1].v);
            if (ps[4].given)
                mute = as_bool(ps[4].v);
            set_output_volume(percent, mute);
        }
        return;
    }
    /* set frontmost of process "X" to true */
    if (take("frontmost of")) {
        val *p = unary();
        expect("to");
        val *v = expr();
        if (run && as_bool(v)) {
            val *app = mk(V_APP);
            app->s = p->s;
            app_launch(app, 1, NULL, 0);
        }
        return;
    }
    if (take("visible of")) {    /* set visible of process "X" to false: nothing to hide it with yet */
        unary();
        expect("to");
        expr();
        return;
    }
    int target = pos;
    /* find "to" at this level */
    int depth = 0, at = pos;
    for (; toks[at].t != T_EOF && toks[at].t != T_NL; at++) {
        if (is_sym(at, "(") || is_sym(at, "{"))
            depth++;
        else if (is_sym(at, ")") || is_sym(at, "}"))
            depth--;
        else if (!depth && is_word(at, "to"))
            break;
    }
    if (!is_word(at, "to"))
        syntax("Expected \"to\" but found end of line.");
    pos = at + 1;
    val *v = expr();
    int end = pos;
    pos = target;
    assign(v);
    if (!is_word(pos, "to"))
        syntax("Can't set that.");
    pos = end;
    if (run)
        var_set("result", v);
}

static val *tell_target(void)
{
    val *v = unary();
    if (v->t == V_NOTHING)    /* tell me */
        return NULL;
    if (v->t == V_TEXT) {
        /* tell "Finder" is how some scripts write it */
        val *a = mk(V_APP);
        a->s = v->s;
        return a;
    }
    return v;
}

static void stmt_tell(void)
{
    val *save_app = target_app, *save_proc = target_proc;
    val *t = tell_target();
    if (t && t->t == V_APP)
        target_app = t;
    else if (t && t->t == V_PROC)
        target_proc = t;
    if (take("to")) {
        statement();
    } else {
        if (!at_line_end())
            syntax("Expected end of line but found \"%s\".", cur()->s ? cur()->s : "");
        const char *enders[] = {"end", NULL};
        block(enders);
        end_block("tell");
    }
    target_app = save_app;
    target_proc = save_proc;
}

static void stmt_if(void)
{
    val *c = expr();
    take("then");
    int taken = run && as_bool(c);
    int save = run;
    if (!at_line_end()) {    /* if x then statement */
        run = taken;
        statement();
        run = save;
        return;
    }
    const char *enders[] = {"else", "end", NULL};
    int done = taken;
    run = save && taken;
    block(enders);
    while (take("else")) {
        if (take("if")) {
            run = save && !done;
            val *c2 = expr();
            take("then");
            int ok = run && as_bool(c2);
            run = save && !done && ok;
            if (ok)
                done = 1;
            block(enders);
        } else {
            run = save && !done;
            done = 1;
            block(enders);
        }
    }
    run = save;
    end_block("if");
}

/* the body of a repeat, from BODY to its "end repeat"; where it ends */
static int run_body(int body)
{
    pos = body;
    const char *enders[] = {"end", NULL};
    block(enders);
    end_block("repeat");
    return pos;
}

static void stmt_repeat(void)
{
    enum { FOREVER, TIMES, WHILE, UNTIL, RANGE, EACH } kind = FOREVER;
    char *var = NULL;
    double from = 0, to = 0, step = 1;
    long times = 0;
    val *list = NULL;
    int cond = 0;
    if (take("while") || take("until")) {
        kind = is_word(pos - 1, "while") ? WHILE : UNTIL;
        cond = pos;
        expr();
    } else if (take("with")) {
        if (cur()->t != T_WORD)
            syntax("Expected a variable name but found \"%s\".", cur()->s ? cur()->s : "end of line");
        var = cur()->s;
        pos++;
        if (take("from")) {
            kind = RANGE;
            val *a = expr();
            expect("to");
            val *b = expr();
            val *c = take("by") ? expr() : NULL;
            if (run) {
                from = as_number(a);
                to = as_number(b);
                step = c ? as_number(c) : 1;
                if (step == 0)
                    fail(-1700, "A repeat can't count by 0.");
            }
        } else {
            expect("in");
            kind = EACH;
            val *l = expr();
            if (run)
                list = as_list(l);
        }
    } else if (!at_line_end() && !peek_word("forever")) {
        kind = TIMES;
        val *n = expr();
        expect("times");
        if (run)
            times = lround(as_number(n));
    }
    take("forever");
    if (!at_line_end())
        syntax("Expected end of line but found \"%s\".", cur()->s ? cur()->s : "");
    int body = pos;
    if (!run) {
        run_body(body);
        return;
    }
    int end = -1;
    for (long i = 0;; i++) {
        if (kind == TIMES && i >= times)
            break;
        if (kind == WHILE || kind == UNTIL) {
            pos = cond;
            int c = as_bool(expr());
            if (kind == WHILE ? !c : c)
                break;
        }
        if (kind == RANGE) {
            double n = from + (double)i * step;
            if (step > 0 ? n > to : n < to)
                break;
            var_set(var, mknum(n));
        }
        if (kind == EACH) {
            if (i >= list->count)
                break;
            var_set(var, list->items[i]);
        }
        end = run_body(body);
        if (ctl == CTL_EXIT) {
            ctl = CTL_NONE;
            break;
        }
        if (ctl == CTL_RETURN)
            break;
    }
    if (end < 0) {
        run = 0;
        end = run_body(body);
        run = 1;
    }
    pos = end;
}

static void stmt_try(void)
{
    const char *enders[] = {"on", "end", NULL};
    if (!at_line_end())
        syntax("Expected end of line but found \"%s\".", cur()->s ? cur()->s : "");
    int outer_run = run, body = pos, failed = 0;
    if (run) {
        jmp_buf here, *outer = catcher;
        int save_vars = nvars;
        val *save_app = target_app, *save_proc = target_proc;
        catcher = &here;
        if (setjmp(here))
            failed = 1;
        else
            block(enders);
        catcher = outer;
        if (failed) {    /* read the rest of the body without running it */
            if (nvars < save_vars)
                nvars = save_vars;
            target_app = save_app;
            target_proc = save_proc;
            run = 0;
            pos = body;
            block(enders);
            run = outer_run;
        }
    } else {
        block(enders);
    }
    if (take("on error")) {
        char *msg_var = NULL, *num_var = NULL, *partial_var = NULL;
        for (;;) {
            if (take("number")) {
                num_var = cur()->s;
            } else if (take("partial result")) {
                partial_var = cur()->s;
            } else if (take("from") || take("to")) {
                /* the object and the class: not kept */
            } else if (cur()->t == T_WORD && !msg_var) {
                msg_var = cur()->s;
            } else {
                break;
            }
            if (cur()->t != T_WORD)
                syntax("Expected a variable name.");
            pos++;
        }
        if (!at_line_end())
            syntax("Expected end of line but found \"%s\".", cur()->s ? cur()->s : "");
        run = outer_run && failed;
        if (run) {
            if (msg_var)
                var_set(msg_var, mktext(err_msg));
            if (num_var)
                var_set(num_var, mknum(err_num));
            if (partial_var)
                var_set(partial_var, err_value ? err_value : mk(V_MISSING));
        }
        const char *end_only[] = {"end", NULL};
        block(end_only);
        run = outer_run;
    }
    end_block("try");
}

static void stmt_error(void)
{
    val *msg = NULL, *num = NULL, *partial = NULL;
    if (!at_line_end() && !peek_word("number") && !peek_word("partial") && !peek_word("from"))
        msg = expr();
    for (;;) {
        if (take("number"))
            num = expr();
        else if (take("partial result"))
            partial = expr();
        else if (take("from") || take("to"))
            expr();
        else
            break;
    }
    if (!run)
        return;
    int n = num ? (int)as_number(num) : -2700;
    if (msg)
        snprintf(err_msg, sizeof err_msg, "%s", as_text(msg));
    else
        snprintf(err_msg, sizeof err_msg, "An error of type %d has occurred.", n);
    err_num = n;
    err_value = partial;
    longjmp(*catcher, 1);
}

/* the paths an open, reveal or delete names */
static char **paths_of(val *v, int *count)
{
    val *l = as_list(v);
    char **out = xcalloc((size_t)l->count + 1, sizeof *out);
    *count = 0;
    for (int i = 0; i < l->count; i++) {
        val *item = l->items[i];
        if (item->t == V_FILE)
            out[(*count)++] = item->s;
        else if (item->t == V_TEXT && (item->s[0] == '/' || strstr(item->s, "://")))
            out[(*count)++] = item->s;
        else if (item->t == V_TEXT)
            out[(*count)++] = coerce(item, "file")->s;
    }
    return out;
}

/* activate, launch, quit: of the application named, or the one told */
static val *app_operand(void)
{
    if (!at_line_end() && !peek_word("saving") && !peek_word("end")) {
        val *v = unary();
        if (!run)
            return NULL;
        if (v->t == V_TEXT) {
            val *a = mk(V_APP);
            a->s = v->s;
            return a;
        }
        if (v->t == V_APP)
            return v;
        if (v->t == V_PROC) {
            val *a = mk(V_APP);
            a->s = v->s;
            return a;
        }
        fail(-1708, "Can't do that to %s.", source_form(v));
    }
    if (!run)
        return NULL;
    if (target_proc) {
        val *a = mk(V_APP);
        a->s = target_proc->s;
        return a;
    }
    if (!target_app || !target_app->s)
        fail(-1708, "«script» doesn't understand the “activate” message.");
    return target_app;
}

static int modifier_key(void)
{
    if (take("command"))
        return 125;
    if (take("control"))
        return 29;
    if (take("option"))
        return 56;
    if (take("shift"))
        return 42;
    syntax("Expected command, control, option or shift.");
}

static void statement(void)
{
    stmt_start = cur()->at;
    stmt_end = cur()->end;
    for (int i = pos; toks[i].t != T_NL && toks[i].t != T_EOF; i++)
        stmt_end = toks[i].end;

    if (take("tell")) {
        stmt_tell();
    } else if (take("if")) {
        stmt_if();
    } else if (take("repeat")) {
        stmt_repeat();
    } else if (take("try")) {
        stmt_try();
    } else if (take("set")) {
        stmt_set();
    } else if (take("copy")) {
        val *v = expr();
        expect("to");
        assign(v);
        if (run)
            var_set("result", v);
    } else if (take("return")) {
        val *v = at_line_end() || peek_word("end") || peek_word("else") ? NULL : expr();
        if (run) {
            return_value = v ? v : nothing();
            ctl = CTL_RETURN;
        }
    } else if (take("error")) {
        stmt_error();
    } else if (take("exit")) {
        take("repeat");
        if (run)
            ctl = CTL_EXIT;
    } else if (peek_word("on") || peek_word("to")) {    /* a handler: kept apart, run when called */
        pos++;
        if (cur()->t != T_WORD)
            syntax("Expected a handler's name.");
        char *name = cur()->s;
        while (!at_line_end())
            pos++;
        int save = run;
        run = 0;
        const char *enders[] = {"end", NULL};
        block(enders);
        run = save;
        end_block(name);
    } else if (take("property")) {
        if (cur()->t != T_WORD)
            syntax("Expected a property's name.");
        char *name = cur()->s;
        pos++;
        if (!accept_sym(":"))
            expect("to");
        val *v = expr();
        if (run && !var_get(name))
            var_set(name, v);
    } else if (take("global") || take("local")) {
        while (cur()->t == T_WORD) {
            pos++;
            if (!accept_sym(","))
                break;
        }
    } else if (take("considering") || take("ignoring")) {
        while (!at_line_end())
            pos++;
        const char *enders[] = {"end", NULL};
        block(enders);
        if (!take("end considering"))
            expect("end ignoring");
    } else if (take("with timeout")) {
        take("of");
        expr();
        if (!take("seconds"))
            expect("second");
        const char *enders[] = {"end", NULL};
        block(enders);
        end_block("timeout");
    } else if (take("using terms from")) {
        unary();
        const char *enders[] = {"end", NULL};
        block(enders);
        end_block("using terms from");
    } else if (take("delay")) {
        val *v = at_line_end() ? mknum(1) : expr();
        if (run) {
            double s = as_number(v);
            if (s > 0) {
                struct timespec ts = {(time_t)s, (long)((s - floor(s)) * 1e9)};
                while (nanosleep(&ts, &ts) < 0 && errno == EINTR)
                    ;
            }
        }
    } else if (take("log")) {
        val *v = expr();
        if (run) {
            char *text = human_form(v);
            fprintf(stderr, "%s\n", text);
        }
    } else if (take("beep")) {
        val *v = at_line_end() ? NULL : expr();
        if (run)
            beep(v ? (int)as_number(v) : 1);
    } else if (take("say")) {
        val *v = expr();
        struct param ps[] = {{"using", 1},  {"speaking rate", 1}, {"pitch", 1}, {"modulation", 1},
                             {"volume", 1}, {"waiting until completion", 1}, {"stopping current speech", 1},
                             {"saving to", 1}, {"displaying", 1}};
        params(ps, 9);
        if (run)
            say(as_text(v));
    } else if (take("open location")) {
        val *v = expr();
        if (run)
            open_location(as_text(v));
    } else if (take("activate")) {
        val *app = app_operand();
        if (run)
            app_launch(app, 1, NULL, 0);
    } else if (take("launch") || take("run application") || take("run app")) {
        if (is_word(pos - 1, "application") || is_word(pos - 1, "app"))
            pos--;
        val *app = app_operand();
        if (run)
            app_launch(app, 0, NULL, 0);
    } else if (take("quit")) {
        val *app = app_operand();
        struct param ps[] = {{"saving", 1}};
        params(ps, 1);
        if (run)
            app_quit(app);
    } else if (take("open")) {
        val *v = expr();
        if (!run)
            return;
        if (v->t == V_APP) {
            app_launch(v, 1, NULL, 0);
        } else if (target_app && target_app->s && !target_is("Finder") && !target_is("System Events")) {
            int n;
            char **files = paths_of(v, &n);
            app_launch(target_app, 1, files, n);
        } else {
            int n;
            char **files = paths_of(v, &n);
            for (int i = 0; i < n; i++) {
                char *av[] = {"--", files[i], NULL};
                ferry_open(2, av);
            }
        }
    } else if (take("reveal")) {
        val *v = expr();
        if (run) {
            int n;
            char **files = paths_of(v, &n);
            for (int i = 0; i < n; i++) {
                char *av[] = {"-R", files[i], NULL};
                ferry_open(2, av);
            }
        }
    } else if (target_is("Finder") && take("delete")) {
        val *v = expr();
        if (run) {
            int n;
            char **files = paths_of(v, &n);
            for (int i = 0; i < n; i++) {
                char *av[] = {"gio", "trash", "--", files[i], NULL};
                struct buf err = {0};
                if (run_program(av, NULL, NULL, &err) != 0)
                    fail(-10000, "Finder got an error: Can't move %s to the Trash.", files[i]);
            }
        }
    } else if (take("key down") || take("key up")) {
        int down = is_word(pos - 1, "down");
        int keys[4], n = 0;
        if (accept_sym("{")) {
            do
                keys[n++] = modifier_key();
            while (n < 4 && accept_sym(","));
            expect_sym("}");
        } else {
            keys[n++] = modifier_key();
        }
        if (run) {
            may_press_keys();
            for (int i = 0; i < n; i++)
                press_key(keys[i], down ? "press" : "release");
        }
    } else if (take("click") || take("perform action")) {
        while (!at_line_end() && !peek_word("end"))
            pos++;
        if (run)
            fail(-1719, "System Events got an error: freemac can't press the buttons of other apps' windows from a "
                        "script.");
    } else {
        val *v = expr();
        if (run)
            var_set("result", v);
        return;
    }
}

/* The handlers, from a first reading: "on NAME(PARAMS)", "on run argv",
 * "to NAME(PARAMS)", each at the start of a line. */
static void find_handlers(void)
{
    nhandlers = 0;
    for (int i = 0; i < ntoks; i++) {
        if (!(i == 0 || toks[i - 1].t == T_NL))
            continue;
        if (!(is_word(i, "on") || is_word(i, "to")) || toks[i + 1].t != T_WORD || is_word(i + 1, "error"))
            continue;
        struct handler h = {xstrdup(toks[i + 1].s), NULL, 0, 0};
        int j = i + 2;
        int paren = is_sym(j, "(") || is_sym(j, "{");
        if (paren)
            j++;
        for (; toks[j].t != T_NL && toks[j].t != T_EOF; j++) {
            if (toks[j].t != T_WORD)
                continue;
            h.params = realloc(h.params, sizeof *h.params * (size_t)(h.nparams + 1));
            if (!h.params)
                abort();
            h.params[h.nparams++] = toks[j].s;
        }
        h.body = j;
        handlers = realloc(handlers, sizeof *handlers * (size_t)(nhandlers + 1));
        if (!handlers)
            abort();
        handlers[nhandlers++] = h;
    }
}

static char *read_all(FILE *f)
{
    struct buf b = {0};
    char tmp[8192];
    size_t n;
    while ((n = fread(tmp, 1, sizeof tmp, f)) > 0)
        bput(&b, tmp, n);
    return bdone(&b);
}

static int usage(void)
{
    fprintf(stderr, "usage: osascript [-l language] [-e script] [-i] [-s {ehso}] [programfile] [argument ...]\n");
    return 1;
}

int ferry_osascript(int argc, char **argv)
{
    struct buf script = {0};
    int have_e = 0;
    volatile int source_out = 0, errors_to_stdout = 0, check_only = 0;
    int i = 0;    /* ARGS, without a program name */
    for (; i < argc; i++) {
        char *a = argv[i];
        if (!strcmp(a, "--")) {
            i++;
            break;
        }
        if (a[0] != '-' || !a[1])
            break;
        if (!strcmp(a, "-e") && i + 1 < argc) {
            if (have_e)
                bputs(&script, "\n");
            bputs(&script, argv[++i]);
            have_e = 1;
        } else if (!strncmp(a, "-e", 2) && a[2]) {
            if (have_e)
                bputs(&script, "\n");
            bputs(&script, a + 2);
            have_e = 1;
        } else if (!strcmp(a, "-l") && i + 1 < argc) {
            const char *lang = argv[++i];
            if (strcasecmp(lang, "AppleScript")) {
                fprintf(stderr, "osascript: %s is not supported here; only AppleScript is.\n", lang);
                return 1;
            }
        } else if (!strcmp(a, "-s") && i + 1 < argc) {
            const char *flags = argv[++i];
            source_out = strchr(flags, 's') != NULL;
            errors_to_stdout = strchr(flags, 'o') != NULL;
        } else if (!strcmp(a, "--check")) {
            /* Ferry's own: read the script without running it, which is
             * how NSAppleScript compiles one */
            check_only = 1;
        } else if (!strcmp(a, "-i")) {
            fprintf(stderr, "osascript: interactive mode is not supported here.\n");
            return 1;
        } else {
            return usage();
        }
    }
    if (!have_e) {
        if (i >= argc && isatty(0))
            return usage();
        const char *file = i < argc ? argv[i++] : "-";
        FILE *f = strcmp(file, "-") ? fopen(file, "rb") : stdin;
        if (!f) {
            fprintf(stderr, "osascript: %s: %s\n", file, strerror(errno));
            return 1;
        }
        char *text = read_all(f);
        if (f != stdin)
            fclose(f);
        if (!strncmp(text, "FasdUAS", 7)) {
            fprintf(stderr, "osascript: %s is a compiled script, which this system can't read; give the script's "
                            "text instead.\n", file);
            return 1;
        }
        bputs(&script, text);
    }
    val *args = mk(V_LIST);
    for (; i < argc; i++)
        push_item(args, mktext(argv[i]));
    source = bdone(&script);
    FILE *errs = errors_to_stdout ? stdout : stderr;

    if (setjmp(syntax_jmp)) {
        fprintf(errs, "%d:%d: syntax error: %s (-2741)\n", syntax_at, syntax_end, syntax_msg);
        return 1;
    }
    tokenize(source);
    find_handlers();

    /* read it all once first, without running it, as AppleScript compiles
     * a script before it runs */
    jmp_buf top;
    catcher = &top;
    if (setjmp(top)) {
        fprintf(errs, "%d:%d: execution error: %s (%d)\n", stmt_start, stmt_end, err_msg, err_num);
        return 1;
    }
    run = 0;
    pos = 0;
    const char *none[] = {NULL};
    block(none);
    if (cur()->t != T_EOF)
        syntax("Expected end of script but found \"%s\".", cur()->s ? cur()->s : "");
    if (check_only)
        return 0;

    run = 1;
    ctl = CTL_NONE;
    pos = 0;
    block(none);
    val *result = ctl == CTL_RETURN && return_value ? return_value : var_get("result");
    struct handler *run_handler = find_handler("run");
    if (run_handler && ctl != CTL_RETURN) {
        ctl = CTL_NONE;
        return_value = NULL;
        var_set("result", nothing());
        if (run_handler->nparams)
            var_local(run_handler->params[0], args);
        pos = run_handler->body;
        const char *enders[] = {"end", NULL};
        block(enders);
        result = ctl == CTL_RETURN && return_value ? return_value : var_get("result");
    }
    fflush(stderr);
    if (result && result->t != V_NOTHING)
        printf("%s\n", source_out ? source_form(result) : human_form(result));
    fflush(stdout);
    return 0;
}

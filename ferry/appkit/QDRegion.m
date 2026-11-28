/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * QuickDraw's regions (freemac 1.NEXT): the old calls, still on a Mac, that
 * make and combine areas of rectangles. Eclipse's SWT toolkit, which DBeaver
 * draws with, works out each control's visible area with them. Written from
 * Apple's public QuickDraw documentation; no Apple code was read.
 *
 * A region here is a list of rectangles that don't overlap. Its handle is a
 * pointer to a pointer, as on a Mac, to a header whose first fields are the
 * region's size and bounding box, which some programs read themselves. */
#import "AInternal.h"
#include <stdlib.h>
#include <string.h>

typedef struct {
    short top, left, bottom, right;
} QDRect;

typedef struct {
    short v, h;
} QDPoint;

typedef struct {
    unsigned short rgnSize;  /* as on a Mac: 10 for a rectangle, more otherwise */
    QDRect rgnBBox;
    int count, capacity;
    QDRect *rects;
} QDRegion;

typedef QDRegion **RgnHandle;
typedef int (*RegionToRectsProc)(unsigned short message, RgnHandle rgn, const QDRect *rect, void *refCon);

enum { kQDRegionToRectsMsgInit = 1, kQDRegionToRectsMsgParse = 2, kQDRegionToRectsMsgTerminate = 3 };
enum { kQDParseRegionFromTop = 1, kQDParseRegionFromBottom = 2, kQDParseRegionFromLeft = 4, kQDParseRegionFromRight = 8 };

static int rect_empty(const QDRect *r) { return r->right <= r->left || r->bottom <= r->top; }

static void push(QDRegion *g, QDRect r)
{
    if (rect_empty(&r))
        return;
    if (g->count == g->capacity) {
        g->capacity = g->capacity ? g->capacity * 2 : 8;
        g->rects = realloc(g->rects, g->capacity * sizeof *g->rects);
    }
    g->rects[g->count++] = r;
}

/* rectangles side by side on the same rows, or one above the other in the
 * same columns, become one; then the size and bounds are set */
static void tidy(QDRegion *g)
{
    for (int merged = 1; merged;) {
        merged = 0;
        for (int i = 0; i < g->count; i++)
            for (int j = i + 1; j < g->count; j++) {
                QDRect *a = &g->rects[i], *b = &g->rects[j];
                int join = 0;
                if (a->top == b->top && a->bottom == b->bottom && (a->right == b->left || b->right == a->left)) {
                    a->left = a->left < b->left ? a->left : b->left;
                    a->right = a->right > b->right ? a->right : b->right;
                    join = 1;
                } else if (a->left == b->left && a->right == b->right && (a->bottom == b->top || b->bottom == a->top)) {
                    a->top = a->top < b->top ? a->top : b->top;
                    a->bottom = a->bottom > b->bottom ? a->bottom : b->bottom;
                    join = 1;
                }
                if (join) {
                    g->rects[j] = g->rects[--g->count];
                    merged = 1;
                    j--;
                }
            }
    }
    QDRect box = {0, 0, 0, 0};
    for (int i = 0; i < g->count; i++) {
        QDRect r = g->rects[i];
        if (i == 0)
            box = r;
        else {
            if (r.top < box.top) box.top = r.top;
            if (r.left < box.left) box.left = r.left;
            if (r.bottom > box.bottom) box.bottom = r.bottom;
            if (r.right > box.right) box.right = r.right;
        }
    }
    g->rgnBBox = box;
    g->rgnSize = g->count <= 1 ? 10 : (unsigned short)(10 + 8 * g->count);
}

/* the parts of r outside cut, at most four, pushed onto g */
static void push_minus(QDRegion *g, QDRect r, QDRect cut)
{
    if (cut.right <= r.left || cut.left >= r.right || cut.bottom <= r.top || cut.top >= r.bottom) {
        push(g, r);
        return;
    }
    if (cut.top > r.top)
        push(g, (QDRect){r.top, r.left, cut.top, r.right});
    if (cut.bottom < r.bottom)
        push(g, (QDRect){cut.bottom, r.left, r.bottom, r.right});
    short top = cut.top > r.top ? cut.top : r.top, bottom = cut.bottom < r.bottom ? cut.bottom : r.bottom;
    if (cut.left > r.left)
        push(g, (QDRect){top, r.left, bottom, cut.left});
    if (cut.right < r.right)
        push(g, (QDRect){top, cut.right, bottom, r.right});
}

/* a minus b, as a fresh list */
static QDRegion minus(const QDRegion *a, const QDRegion *b)
{
    QDRegion cur = {0};
    for (int i = 0; i < a->count; i++)
        push(&cur, a->rects[i]);
    for (int j = 0; j < b->count; j++) {
        QDRegion next = {0};
        for (int i = 0; i < cur.count; i++)
            push_minus(&next, cur.rects[i], b->rects[j]);
        free(cur.rects);
        cur = next;
    }
    return cur;
}

/* the list moves into dst, whose old list goes */
static void take(RgnHandle dst, QDRegion list)
{
    free((*dst)->rects);
    (*dst)->rects = list.rects;
    (*dst)->count = list.count;
    (*dst)->capacity = list.capacity;
    tidy(*dst);
}

RgnHandle NewRgn(void)
{
    RgnHandle h = malloc(sizeof *h);
    *h = calloc(1, sizeof **h);
    (*h)->rgnSize = 10;
    return h;
}

void DisposeRgn(RgnHandle rgn)
{
    if (!rgn)
        return;
    free((*rgn)->rects);
    free(*rgn);
    free(rgn);
}

void SetEmptyRgn(RgnHandle rgn)
{
    if (rgn)
        take(rgn, (QDRegion){0});
}

void SetRect(QDRect *r, short left, short top, short right, short bottom)
{
    if (r)
        *r = (QDRect){top, left, bottom, right};
}

void SetRectRgn(RgnHandle rgn, short left, short top, short right, short bottom)
{
    if (!rgn)
        return;
    QDRegion list = {0};
    push(&list, (QDRect){top, left, bottom, right});
    take(rgn, list);
}

void RectRgn(RgnHandle rgn, const QDRect *r)
{
    if (rgn && r)
        SetRectRgn(rgn, r->left, r->top, r->right, r->bottom);
}

void CopyRgn(RgnHandle src, RgnHandle dst)
{
    if (!src || !dst || src == dst)
        return;
    QDRegion list = {0};
    for (int i = 0; i < (*src)->count; i++)
        push(&list, (*src)->rects[i]);
    take(dst, list);
}

void OffsetRgn(RgnHandle rgn, short dh, short dv)
{
    if (!rgn)
        return;
    for (int i = 0; i < (*rgn)->count; i++) {
        QDRect *r = &(*rgn)->rects[i];
        r->left += dh, r->right += dh, r->top += dv, r->bottom += dv;
    }
    tidy(*rgn);
}

void SectRgn(RgnHandle a, RgnHandle b, RgnHandle dst)
{
    if (!a || !b || !dst)
        return;
    QDRegion list = {0};
    for (int i = 0; i < (*a)->count; i++)
        for (int j = 0; j < (*b)->count; j++) {
            QDRect x = (*a)->rects[i], y = (*b)->rects[j];
            push(&list, (QDRect){x.top > y.top ? x.top : y.top, x.left > y.left ? x.left : y.left,
                                 x.bottom < y.bottom ? x.bottom : y.bottom, x.right < y.right ? x.right : y.right});
        }
    take(dst, list);
}

void UnionRgn(RgnHandle a, RgnHandle b, RgnHandle dst)
{
    if (!a || !b || !dst)
        return;
    QDRegion list = minus(*b, *a);
    for (int i = 0; i < (*a)->count; i++)
        push(&list, (*a)->rects[i]);
    take(dst, list);
}

void DiffRgn(RgnHandle a, RgnHandle b, RgnHandle dst)
{
    if (!a || !b || !dst)
        return;
    take(dst, minus(*a, *b));
}

void XorRgn(RgnHandle a, RgnHandle b, RgnHandle dst)
{
    if (!a || !b || !dst)
        return;
    QDRegion ab = minus(*a, *b), ba = minus(*b, *a);
    for (int i = 0; i < ba.count; i++)
        push(&ab, ba.rects[i]);
    free(ba.rects);
    take(dst, ab);
}

unsigned char EmptyRgn(RgnHandle rgn) { return !rgn || (*rgn)->count == 0; }

unsigned char EqualRgn(RgnHandle a, RgnHandle b)
{
    if (!a || !b)
        return a == b;
    QDRegion x = minus(*a, *b), y = minus(*b, *a);
    int same = x.count == 0 && y.count == 0;
    free(x.rects);
    free(y.rects);
    return same;
}

unsigned char PtInRgn(QDPoint pt, RgnHandle rgn)
{
    if (!rgn)
        return 0;
    for (int i = 0; i < (*rgn)->count; i++) {
        QDRect r = (*rgn)->rects[i];
        if (pt.h >= r.left && pt.h < r.right && pt.v >= r.top && pt.v < r.bottom)
            return 1;
    }
    return 0;
}

/* whether the rectangle touches the region anywhere */
unsigned char RectInRgn(const QDRect *r, RgnHandle rgn)
{
    if (!r || !rgn)
        return 0;
    for (int i = 0; i < (*rgn)->count; i++) {
        QDRect x = (*rgn)->rects[i];
        if (r->left < x.right && r->right > x.left && r->top < x.bottom && r->bottom > x.top)
            return 1;
    }
    return 0;
}

QDRect *GetRegionBounds(RgnHandle rgn, QDRect *bounds)
{
    if (bounds)
        *bounds = rgn ? (*rgn)->rgnBBox : (QDRect){0, 0, 0, 0};
    return bounds;
}

unsigned char IsRegionRectangular(RgnHandle rgn) { return !rgn || (*rgn)->count <= 1; }

static int parse_direction;
static int by_direction(const void *pa, const void *pb)
{
    const QDRect *a = pa, *b = pb;
    int dv = parse_direction & kQDParseRegionFromBottom ? b->top - a->top : a->top - b->top;
    if (dv)
        return dv;
    return parse_direction & kQDParseRegionFromRight ? b->left - a->left : a->left - b->left;
}

/* each rectangle in turn, in the order asked for, between a first and a last
 * call of the program's function */
int QDRegionToRects(RgnHandle rgn, int direction, RegionToRectsProc proc, void *data)
{
    if (!rgn || !proc)
        return -50; /* paramErr */
    int n = (*rgn)->count;
    QDRect *sorted = malloc((n ? n : 1) * sizeof *sorted);
    memcpy(sorted, (*rgn)->rects, n * sizeof *sorted);
    parse_direction = direction;
    qsort(sorted, n, sizeof *sorted, by_direction);
    int err = proc(kQDRegionToRectsMsgInit, rgn, NULL, data);
    for (int i = 0; !err && i < n; i++)
        err = proc(kQDRegionToRectsMsgParse, rgn, &sorted[i], data);
    proc(kQDRegionToRectsMsgTerminate, rgn, NULL, data);
    free(sorted);
    return err;
}

/* Recording a region from drawing calls isn't done here: the region made is
 * empty. */
static RgnHandle recording;
void OpenRgn(void)
{
    AWarnOnce("OpenRgn (a region from drawing calls is made empty)");
    recording = NewRgn();
}
void CloseRgn(RgnHandle dst)
{
    if (dst)
        SetEmptyRgn(dst);
    DisposeRgn(recording);
    recording = NULL;
}

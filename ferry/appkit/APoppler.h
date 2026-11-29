/* SPDX-License-Identifier: GPL-3.0-or-later
 * The Poppler calls PDFKit makes (freemac 1.NEXT), from poppler-glib's
 * published API (24.02): a document's facts, outline, named destinations,
 * permissions and saving; a page's text and where each character sits, its
 * links, its annotations and finding text. Mac and Linux lay these structs
 * out alike. graphics/host.h has the document and page types and the calls
 * Core Graphics makes.
 *
 * Where things sit: a page's text layout gives each character's box with
 * the origin at the top left of the crop box; links, annotations, found text
 * and destinations use the PDF's own way, origin at the bottom left. */
#ifndef FERRY_APOPPLER_H
#define FERRY_APOPPLER_H
#include "gtk.h"
#include <time.h>

typedef struct { double x1, y1, x2, y2; } PopplerRectangle;
typedef struct { uint16_t red, green, blue; } PopplerColor;

typedef enum {
    POPPLER_DEST_UNKNOWN, POPPLER_DEST_XYZ, POPPLER_DEST_FIT, POPPLER_DEST_FITH, POPPLER_DEST_FITV,
    POPPLER_DEST_FITR, POPPLER_DEST_FITB, POPPLER_DEST_FITBH, POPPLER_DEST_FITBV, POPPLER_DEST_NAMED
} PopplerDestType;
typedef struct {
    PopplerDestType type;
    int page_num; /* from 1 */
    double left, bottom, right, top, zoom;
    char *named_dest;
    unsigned int change_left : 1, change_top : 1, change_zoom : 1;
} PopplerDest;

typedef enum {
    POPPLER_ACTION_UNKNOWN, POPPLER_ACTION_NONE, POPPLER_ACTION_GOTO_DEST, POPPLER_ACTION_GOTO_REMOTE,
    POPPLER_ACTION_LAUNCH, POPPLER_ACTION_URI, POPPLER_ACTION_NAMED, POPPLER_ACTION_MOVIE, POPPLER_ACTION_RENDITION,
    POPPLER_ACTION_OCG_STATE, POPPLER_ACTION_JAVASCRIPT, POPPLER_ACTION_RESET_FORM
} PopplerActionType;
typedef struct { PopplerActionType type; char *title; } PopplerActionAny;
typedef struct { PopplerActionType type; char *title; PopplerDest *dest; } PopplerActionGotoDest;
typedef struct { PopplerActionType type; char *title; char *file_name; PopplerDest *dest; } PopplerActionGotoRemote;
typedef struct { PopplerActionType type; char *title; char *uri; } PopplerActionUri;
typedef struct { PopplerActionType type; char *title; char *named_dest; } PopplerActionNamed;
typedef union {
    PopplerActionType type;
    PopplerActionAny any;
    PopplerActionGotoDest goto_dest;
    PopplerActionGotoRemote goto_remote;
    PopplerActionUri uri;
    PopplerActionNamed named;
} PopplerAction;

typedef struct { PopplerRectangle area; PopplerAction *action; } PopplerLinkMapping;
typedef struct _PopplerAnnot PopplerAnnot;
typedef struct { PopplerRectangle area; PopplerAnnot *annot; } PopplerAnnotMapping;
typedef struct _PopplerIndexIter PopplerIndexIter;

typedef enum {
    POPPLER_ANNOT_UNKNOWN, POPPLER_ANNOT_TEXT, POPPLER_ANNOT_LINK, POPPLER_ANNOT_FREE_TEXT, POPPLER_ANNOT_LINE,
    POPPLER_ANNOT_SQUARE, POPPLER_ANNOT_CIRCLE, POPPLER_ANNOT_POLYGON, POPPLER_ANNOT_POLY_LINE,
    POPPLER_ANNOT_HIGHLIGHT, POPPLER_ANNOT_UNDERLINE, POPPLER_ANNOT_SQUIGGLY, POPPLER_ANNOT_STRIKE_OUT,
    POPPLER_ANNOT_STAMP, POPPLER_ANNOT_CARET, POPPLER_ANNOT_INK, POPPLER_ANNOT_POPUP, POPPLER_ANNOT_FILE_ATTACHMENT,
    POPPLER_ANNOT_SOUND, POPPLER_ANNOT_MOVIE, POPPLER_ANNOT_WIDGET, POPPLER_ANNOT_SCREEN
} PopplerAnnotType;
enum { POPPLER_ANNOT_FLAG_HIDDEN = 1 << 1, POPPLER_ANNOT_FLAG_PRINT = 1 << 2 };

enum {
    POPPLER_PERMISSIONS_OK_TO_PRINT = 1 << 0, POPPLER_PERMISSIONS_OK_TO_MODIFY = 1 << 1,
    POPPLER_PERMISSIONS_OK_TO_COPY = 1 << 2, POPPLER_PERMISSIONS_OK_TO_ADD_NOTES = 1 << 3,
    POPPLER_PERMISSIONS_OK_TO_FILL_FORM = 1 << 4, POPPLER_PERMISSIONS_OK_TO_EXTRACT_CONTENTS = 1 << 5,
    POPPLER_PERMISSIONS_OK_TO_ASSEMBLE = 1 << 6, POPPLER_PERMISSIONS_OK_TO_PRINT_HIGH_RESOLUTION = 1 << 7
};
enum { POPPLER_FIND_DEFAULT = 0, POPPLER_FIND_CASE_SENSITIVE = 1 << 0, POPPLER_FIND_BACKWARDS = 1 << 1,
       POPPLER_FIND_WHOLE_WORDS_ONLY = 1 << 2, POPPLER_FIND_IGNORE_DIACRITICS = 1 << 3 };

char *poppler_document_get_title(PopplerDocument *document);
char *poppler_document_get_author(PopplerDocument *document);
char *poppler_document_get_subject(PopplerDocument *document);
char *poppler_document_get_keywords(PopplerDocument *document);
char *poppler_document_get_creator(PopplerDocument *document);
char *poppler_document_get_producer(PopplerDocument *document);
time_t poppler_document_get_creation_date(PopplerDocument *document);
time_t poppler_document_get_modification_date(PopplerDocument *document);
void poppler_document_get_pdf_version(PopplerDocument *document, unsigned int *major, unsigned int *minor);
unsigned int poppler_document_get_permissions(PopplerDocument *document);
int poppler_document_save(PopplerDocument *document, const char *uri, GError **error);
PopplerDest *poppler_document_find_dest(PopplerDocument *document, const char *link_name);
void poppler_dest_free(PopplerDest *dest);
void poppler_action_free(PopplerAction *action);

PopplerIndexIter *poppler_index_iter_new(PopplerDocument *document);
PopplerIndexIter *poppler_index_iter_get_child(PopplerIndexIter *parent);
int poppler_index_iter_is_open(PopplerIndexIter *iter);
PopplerAction *poppler_index_iter_get_action(PopplerIndexIter *iter);
int poppler_index_iter_next(PopplerIndexIter *iter);
void poppler_index_iter_free(PopplerIndexIter *iter);

char *poppler_page_get_label(PopplerPage *page);
int poppler_page_get_text_layout(PopplerPage *page, PopplerRectangle **rectangles, unsigned int *n_rectangles);
GList *poppler_page_find_text_with_options(PopplerPage *page, const char *text, unsigned int options);
void poppler_page_render_for_printing(PopplerPage *page, cairo_t *cairo);
GList *poppler_page_get_link_mapping(PopplerPage *page);
void poppler_page_free_link_mapping(GList *list);
GList *poppler_page_get_annot_mapping(PopplerPage *page);
void poppler_page_free_annot_mapping(GList *list);
void poppler_page_remove_annot(PopplerPage *page, PopplerAnnot *annot);

PopplerAnnotType poppler_annot_get_annot_type(PopplerAnnot *annot);
char *poppler_annot_get_contents(PopplerAnnot *annot);
char *poppler_annot_get_name(PopplerAnnot *annot);
char *poppler_annot_get_modified(PopplerAnnot *annot);
unsigned int poppler_annot_get_flags(PopplerAnnot *annot);
PopplerColor *poppler_annot_get_color(PopplerAnnot *annot);
char *poppler_annot_markup_get_label(PopplerAnnot *annot);

void g_list_free(GList *list);
#endif

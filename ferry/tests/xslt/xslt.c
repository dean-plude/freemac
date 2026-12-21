/* SPDX-License-Identifier: GPL-3.0-or-later */
/* libxslt and libexslt, which a Mac has in /usr/lib and Ferry serves with
 * this system's (freemac 1.443, for Inkscape's XSLT extensions): a
 * stylesheet parsed and applied to a document, with a parameter and an
 * EXSLT function, and the result saved to a string and to a file. The calls
 * are declared here as the libraries' documentation gives them. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct _xmlDoc *xmlDocPtr;
typedef struct _xsltStylesheet *xsltStylesheetPtr;
xmlDocPtr xmlReadMemory(const char *buffer, int size, const char *url, const char *encoding, int options);
void xmlFreeDoc(xmlDocPtr doc);
void xmlCleanupParser(void);
extern void (*xmlFree)(void *);
xsltStylesheetPtr xsltParseStylesheetDoc(xmlDocPtr doc);
xmlDocPtr xsltApplyStylesheet(xsltStylesheetPtr style, xmlDocPtr doc, const char **params);
int xsltSaveResultToString(unsigned char **out, int *len, xmlDocPtr result, xsltStylesheetPtr style);
int xsltSaveResultToFilename(const char *url, xmlDocPtr result, xsltStylesheetPtr style, int compression);
void xsltFreeStylesheet(xsltStylesheetPtr style);
void xsltCleanupGlobals(void);
void exsltRegisterAll(void);
extern const int xsltLibxsltVersion;

static const char sheet[] =
    "<xsl:stylesheet version='1.0' xmlns:xsl='http://www.w3.org/1999/XSL/Transform'"
    " xmlns:str='http://exslt.org/strings' xmlns:math='http://exslt.org/math' exclude-result-prefixes='str math'>"
    "<xsl:output method='xml' omit-xml-declaration='yes'/>"
    "<xsl:param name='owner'/>"
    "<xsl:template match='/drawing'>"
    "<svg owner='{$owner}' widest='{math:max(shape/@width)}'>"
    "<xsl:for-each select='shape'><xsl:sort select='@width' data-type='number'/>"
    "<xsl:element name='{@kind}'><xsl:attribute name='w'><xsl:value-of select='@width'/></xsl:attribute>"
    "<xsl:value-of select='str:padding(4, @kind)'/></xsl:element>"
    "</xsl:for-each></svg>"
    "</xsl:template></xsl:stylesheet>";
static const char drawing[] =
    "<drawing><shape kind='rect' width='40'/><shape kind='ellipse' width='25'/><shape kind='star' width='7'/></drawing>";

int main(void)
{
    printf("libxslt 1.1 or later: %s\n", xsltLibxsltVersion >= 10100 ? "yes" : "no");
    exsltRegisterAll();
    xmlDocPtr sheetDoc = xmlReadMemory(sheet, sizeof sheet - 1, "sheet.xsl", NULL, 0);
    xmlDocPtr doc = xmlReadMemory(drawing, sizeof drawing - 1, "drawing.xml", NULL, 0);
    printf("parsed: %s\n", sheetDoc && doc ? "yes" : "no");
    xsltStylesheetPtr style = xsltParseStylesheetDoc(sheetDoc); /* the stylesheet keeps sheetDoc */
    printf("stylesheet: %s\n", style ? "yes" : "no");
    const char *params[] = {"owner", "'Ferry'", NULL};
    xmlDocPtr result = xsltApplyStylesheet(style, doc, params);
    printf("applied: %s\n", result ? "yes" : "no");
    unsigned char *text = NULL;
    int len = 0;
    int r = xsltSaveResultToString(&text, &len, result, style);
    printf("to a string %d, %d bytes: %s", r, len, text ? (char *)text : "(none)\n");
    xmlFree(text);

    char path[] = "/tmp/ferry-xslt-XXXXXX";
    int fd = mkstemp(path);
    close(fd);
    r = xsltSaveResultToFilename(path, result, style, 0);
    char back[512] = "";
    FILE *f = fopen(path, "r");
    size_t n = f ? fread(back, 1, sizeof back - 1, f) : 0;
    if (f)
        fclose(f);
    unlink(path);
    printf("to a file: %s, %zu bytes, the same: %s\n", r >= 0 ? "written" : "failed", n,
           n == (size_t)len ? "yes" : "no");

    /* a stylesheet that isn't one is refused, not a crash */
    static const char wrong[] = "<notasheet/>";
    xmlDocPtr wrongDoc = xmlReadMemory(wrong, sizeof wrong - 1, "wrong.xsl", NULL, 0);
    xsltStylesheetPtr none = xsltParseStylesheetDoc(wrongDoc);
    printf("not a stylesheet: %s\n", none ? "taken" : "refused");
    if (none)
        xsltFreeStylesheet(none);
    else
        xmlFreeDoc(wrongDoc);

    xmlFreeDoc(result);
    xmlFreeDoc(doc);
    xsltFreeStylesheet(style);
    xsltCleanupGlobals();
    xmlCleanupParser();
    printf("done\n");
    return 0;
}

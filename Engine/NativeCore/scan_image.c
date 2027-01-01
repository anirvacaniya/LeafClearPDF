#include "scan_image.h"
#include <math.h>
#include <string.h>

// Recognize one opaque, axis-aligned JPEG covering the visible page. Anything
// that might paint on top (other than invisible OCR) falls back to PDF drawing.
typedef struct {
    CGAffineTransform matrix;
    CGPDFReal alpha;
    CGPDFInteger text;
} Paint;
typedef struct {
    Paint state, stack[64];
    int depth;
    CGRect visible, placement;
    bool invalid, rectangle;
    CGPDFStreamRef image;
} Scan;
static void reject(CGPDFScannerRef scanner, void *info) {
    (void)scanner;
    ((Scan *)info)->invalid = true;
}
static void push(CGPDFScannerRef scanner, void *info) {
    (void)scanner;
    Scan *p = info;
    if (p->depth == 64) p->invalid = true;
    else p->stack[p->depth++] = p->state;
}
static void pop(CGPDFScannerRef scanner, void *info) {
    (void)scanner;
    Scan *p = info;
    if (!p->depth) p->invalid = true;
    else p->state = p->stack[--p->depth];
}
static void concat(CGPDFScannerRef scanner, void *info) {
    Scan *p = info;
    CGPDFReal a[6];
    for (int i=5; i>=0; --i) {
        if (!CGPDFScannerPopNumber(scanner, &a[i]) || !isfinite(a[i])) { p->invalid=true; return; }
    }
    CGAffineTransform t=CGAffineTransformMake(a[0],a[1],a[2],a[3],a[4],a[5]);
    p->state.matrix=CGAffineTransformConcat(t,p->state.matrix);
}
static void rect(CGPDFScannerRef scanner, void *info) {
    Scan *p = info;
    if (p->image) return;
    CGPDFReal a[4];
    for (int i=3; i>=0; --i) {
        if (!CGPDFScannerPopNumber(scanner, &a[i])) { p->invalid=true; return; }
    }
    CGAffineTransform m=p->state.matrix;
    if (p->rectangle || m.b || m.c ||
        !CGRectContainsRect(CGRectApplyAffineTransform(CGRectMake(a[0],a[1],a[2],a[3]),m),p->visible)) p->invalid=true;
    p->rectangle=true;
}
static void clip(CGPDFScannerRef scanner, void *info) {
    (void)scanner;
    Scan *p = info;
    if (!p->image && !p->rectangle) p->invalid=true;
}
static void endPath(CGPDFScannerRef scanner, void *info) {
    (void)scanner;
    ((Scan *)info)->rectangle=false;
}
static void textMode(CGPDFScannerRef scanner, void *info) {
    Scan *p = info;
    if (!CGPDFScannerPopInteger(scanner,&p->state.text) || p->state.text>3) p->invalid=true;
}
static void text(CGPDFScannerRef scanner, void *info) {
    (void)scanner;
    Scan *p = info;
    if (p->state.text!=3 && !(p->state.text==0 && p->state.alpha==0)) p->invalid=true;
}
static CGPDFObjectRef resource(CGPDFScannerRef scanner, const char *type) {
    const char *name=NULL;
    if (!CGPDFScannerPopName(scanner,&name) || !name) return NULL;
    return CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner),type,name);
}
static void graphicsState(CGPDFScannerRef scanner, void *info) {
    Scan *p = info;
    CGPDFObjectRef obj=resource(scanner,"ExtGState"), other=NULL;
    CGPDFDictionaryRef gs=NULL;
    if (!p->image || !obj || !CGPDFObjectGetValue(obj,kCGPDFObjectTypeDictionary,&gs) ||
        CGPDFDictionaryGetObject(gs,"SMask",&other) ||
        !CGPDFDictionaryGetNumber(gs,"ca",&p->state.alpha)) p->invalid=true;
}
static void draw(CGPDFScannerRef scanner, void *info) {
    Scan *p = info;
    CGAffineTransform m=p->state.matrix;
    CGPDFObjectRef obj=resource(scanner,"XObject");
    if (p->image || p->state.alpha!=1 || m.b || m.c || !(m.a>0 && m.d>0) || !obj ||
        !CGPDFObjectGetValue(obj,kCGPDFObjectTypeStream,&p->image)) { p->invalid=true; return; }
    p->placement=CGRectMake(m.tx,m.ty,m.a,m.d);
    if (!CGRectContainsRect(CGRectInset(p->placement,-0.001,-0.001),p->visible)) p->invalid=true;
}
static bool matches(CGPDFDictionaryRef d,const char *key,const char *value) {
    const char *n=NULL;
    return CGPDFDictionaryGetName(d,key,&n) && n && !strcmp(n,value);
}
static bool simpleColor(CGPDFDictionaryRef d) {
    if (matches(d,"ColorSpace","DeviceRGB") || matches(d,"ColorSpace","DeviceGray")) return true;
    CGPDFArrayRef array=NULL;
    const char *name=NULL;
    CGPDFStreamRef profile=NULL;
    CGPDFInteger n=0;
    return CGPDFDictionaryGetArray(d,"ColorSpace",&array) && CGPDFArrayGetName(array,0,&name)
        && !strcmp(name,"ICCBased") && CGPDFArrayGetStream(array,1,&profile)
        && CGPDFDictionaryGetInteger(CGPDFStreamGetDictionary(profile),"N",&n) && (n==1 || n==3);
}
CGImageRef lc_copy_page_scan(CGPDFPageRef page) {
    CGPDFDictionaryRef dict=CGPDFPageGetDictionary(page);
    CGPDFObjectRef other=NULL;
    if (!dict || CGPDFDictionaryGetObject(dict,"Annots",&other)) return NULL;
    if (CGPDFPageGetRotationAngle(page) % 90) return NULL;
    Scan p={.state={.matrix=CGAffineTransformIdentity,.alpha=1},.visible=CGPDFPageGetBoxRect(page,kCGPDFCropBox)};
    CGPDFOperatorTableRef ops=CGPDFOperatorTableCreate();
    CGPDFContentStreamRef cs=CGPDFContentStreamCreateWithPage(page);
    if (!ops || !cs) {
        if (ops) CGPDFOperatorTableRelease(ops);
        if (cs) CGPDFContentStreamRelease(cs);
        return NULL;
    }
    const char *unsupported[]={"m","l","c","v","y","h","S","s","f","F","f*","B","B*","b","b*","sh","BI","ID","EI","BDC","BMC",NULL};
    for (int i=0;unsupported[i];i++) CGPDFOperatorTableSetCallback(ops,unsupported[i],reject);
    CGPDFOperatorTableSetCallback(ops,"q",push);
    CGPDFOperatorTableSetCallback(ops,"Q",pop);
    CGPDFOperatorTableSetCallback(ops,"cm",concat);
    CGPDFOperatorTableSetCallback(ops,"re",rect);
    CGPDFOperatorTableSetCallback(ops,"W",clip);
    CGPDFOperatorTableSetCallback(ops,"W*",clip);
    CGPDFOperatorTableSetCallback(ops,"n",endPath);
    CGPDFOperatorTableSetCallback(ops,"Tr",textMode);
    CGPDFOperatorTableSetCallback(ops,"gs",graphicsState);
    CGPDFOperatorTableSetCallback(ops,"Tj",text);
    CGPDFOperatorTableSetCallback(ops,"TJ",text);
    CGPDFOperatorTableSetCallback(ops,"'",text);
    CGPDFOperatorTableSetCallback(ops,"\"",text);
    CGPDFOperatorTableSetCallback(ops,"Do",draw);
    CGPDFScannerRef scanner=CGPDFScannerCreate(cs,ops,&p);
    bool ok=scanner && CGPDFScannerScan(scanner);
    if (scanner) CGPDFScannerRelease(scanner);
    CGPDFOperatorTableRelease(ops);
    CGImageRef result=NULL;
    if (!ok || p.invalid || p.depth || !p.image) goto done;
    CGPDFDictionaryRef d=CGPDFStreamGetDictionary(p.image);
    CGPDFInteger bits=0,w=0,h=0;
    if (!d || !matches(d,"Subtype","Image") || !matches(d,"Filter","DCTDecode") ||
        !CGPDFDictionaryGetInteger(d,"BitsPerComponent",&bits) || bits!=8 ||
        !CGPDFDictionaryGetInteger(d,"Width",&w) || !CGPDFDictionaryGetInteger(d,"Height",&h) ||
        w<=0 || h<=0 || w>36000000/h || !simpleColor(d)) goto done;
    const char *excluded[]={"Mask","SMask","Decode","OC","ImageMask","DecodeParms",NULL};
    for(int i=0;excluded[i];++i) if(CGPDFDictionaryGetObject(d,excluded[i],&other)) goto done;
    CGPDFDataFormat fmt;
    CFDataRef bytes=CGPDFStreamCopyData(p.image,&fmt);
    if (!bytes) goto done;
    if (fmt==CGPDFDataFormatJPEGEncoded) {
        CGDataProviderRef provider=CGDataProviderCreateWithCFData(bytes);
        CGImageRef im=provider ? CGImageCreateWithJPEGDataProvider(provider,NULL,true,kCGRenderingIntentDefault) : NULL;
        if (provider) CGDataProviderRelease(provider);
        if (im && CGImageGetWidth(im)==(size_t)w && CGImageGetHeight(im)==(size_t)h) {
            const CGRect b=p.visible, m=p.placement;
            double dx=w/m.size.width, dy=h/m.size.height;
            double x=round((CGRectGetMinX(b)-CGRectGetMinX(m))*dx);
            double y=round((CGRectGetMaxY(m)-CGRectGetMaxY(b))*dy);
            double right=round((CGRectGetMaxX(b)-CGRectGetMinX(m))*dx);
            double bottom=round((CGRectGetMaxY(m)-CGRectGetMinY(b))*dy);
            if (right>x && bottom>y) result=CGImageCreateWithImageInRect(im,CGRectMake(x,y,right-x,bottom-y));
        }
        if (im) CGImageRelease(im);
    }
    CFRelease(bytes);
done:
    CGPDFContentStreamRelease(cs);
    return result;
}

#ifdef LC_TURBOJPEG
#include <turbojpeg.h>
#endif

CFDataRef lc_copy_jpeg(const uint8_t *rgba, int width, int height, int quality) {
#ifdef LC_TURBOJPEG
    if (!rgba || width<=0 || height<=0) return NULL;
    tjhandle codec=tj3Init(TJINIT_COMPRESS);
    if (!codec) return NULL;
    unsigned char *out=NULL;
    size_t length=0;
    CFDataRef result=NULL;
    if (tj3Set(codec,TJPARAM_QUALITY,quality)==0 &&
        tj3Set(codec,TJPARAM_SUBSAMP,quality==100 ? TJSAMP_444 : TJSAMP_420)==0 &&
        tj3Set(codec,TJPARAM_OPTIMIZE,1)==0 &&
        tj3Compress8(codec,rgba,width,0,height,TJPF_RGBA,&out,&length)==0 && length>0) {
        result=CFDataCreate(kCFAllocatorDefault,out,length);
    }
    tj3Free(out);
    tj3Destroy(codec);
    return result;
#else
    (void)rgba; (void)width; (void)height; (void)quality;
    return NULL;
#endif
}

// Hyrule Unbound experimental controller-only add-on, MIT.
// Targets the MIT DmGamepad view from NicholasDominici/oot-ios c742f96615d9.
// No game binaries, game resources, file I/O, networking or save access.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

enum { PadA=0, PadB=1, PadX=2, PadY=3, PadL=6, PadR=7, PadZL=8, PadZR=9 };
static CGPoint (*oldDrop)(id,SEL,int), (*oldFace)(id,SEL,int), (*oldClick)(id,SEL,int);
static CGPoint (*oldStick)(id,SEL), (*oldDpad)(id,SEL), (*oldCenter)(id,SEL);
static void (*oldLayout)(id,SEL);
static BOOL installed=NO;

static CGRect safeRect(id view) {
    return ((CGRect(*)(id,SEL))objc_msgSend)(view,sel_registerName("safe"));
}
static CGFloat metric(id view, const char *name) {
    return ((CGFloat(*)(id,SEL))objc_msgSend)(view,sel_registerName(name));
}
static BOOL active(id view) {
    const char *skin=getenv("DM_DS_SKIN");
    if (!skin || strcmp(skin,"0")) return NO; // Never overlay an existing image skin.
    CGRect r=safeRect(view);
    return !CGRectIsNull(r) && !CGRectIsEmpty(r) && r.size.width>=420 &&
           r.size.height>=240 && r.size.width/r.size.height>=1.25;
}
static CGPoint at(CGRect r, CGFloat x, CGFloat y, CGFloat margin) {
    CGFloat m=MIN(margin,MIN(r.size.width,r.size.height)*.45);
    return CGPointMake(CGRectGetMinX(r)+MAX(m,MIN(r.size.width-m,x*r.size.width)),
                       CGRectGetMinY(r)+MAX(m,MIN(r.size.height-m,y*r.size.height)));
}
static CGPoint drop(id v,SEL s,int b) {
    if (!active(v)) return oldDrop(v,s,b);
    CGRect r=safeRect(v); CGFloat m=38*metric(v,"u");
    switch(b) {
        case PadL:return at(r,.73,.24,m);
        case PadR:return at(r,.91,.24,m);
        case PadZL:return at(r,.73,.44,m);
        case PadZR:return at(r,.57,.42,m);
        default:return oldDrop(v,s,b);
    }
}
static CGPoint click(id v,SEL s,int b) {
    if(!active(v)) return oldClick(v,s,b);
    return at(safeRect(v), b==5?.88:.15,.09,24*metric(v,"u"));
}
static CGPoint stick(id v,SEL s) {
    if(!active(v)) return oldStick(v,s);
    CGFloat radius=((CGFloat(*)(id,SEL,int))objc_msgSend)(v,sel_registerName("stickR:"),0);
    return at(safeRect(v),.23,.76,radius+4);
}
static CGPoint dpad(id v,SEL s) {
    if(!active(v)) return oldDpad(v,s);
    return at(safeRect(v),.23,.31,metric(v,"dpadR")+6);
}
static CGPoint center(id v,SEL s) {
    if(!active(v)) return oldCenter(v,s);
    return at(safeRect(v),.82,.75,metric(v,"faceGap")+metric(v,"faceR")+6);
}
static CGPoint face(id v,SEL s,int b) {
    if(!active(v)) return oldFace(v,s,b);
    CGPoint c=center(v,sel_registerName("faceCenter")); CGFloat gap=metric(v,"faceGap");
    switch(b){
        case PadA: c.x-=gap;break; case PadY:c.x+=gap;break;
        case PadX:c.y-=gap;break;case PadB:c.y+=gap;break;default:return oldFace(v,s,b);
    }
    return c;
}
static NSString *symbol(NSString *letter) {
    NSDictionary *symbols=@{@"A":@"arrow.trianglehead.clockwise.rotate.90",
      @"B":@"arrow.uturn.backward",@"X":@"chevron.up.chevron.up",@"Y":@"bolt.fill",
      @"L":@"l.button.roundedbottom.horizontal",@"R":@"shield.lefthalf.filled",
      @"ZL":@"sparkles",@"ZR":@"scope"};
    return symbols[letter];
}
// Generic platform SF symbols; the sword action uses an original simple blade glyph.
static UIImage *symbolImage(NSString *letter) {
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(48,48)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        if([letter isEqual:@"Y"]){
            CGContextRef c=ctx.CGContext; CGContextSetStrokeColorWithColor(c,UIColor.whiteColor.CGColor);
            CGContextSetFillColorWithColor(c,UIColor.whiteColor.CGColor);
            CGContextSetLineWidth(c,4); CGContextSetLineCap(c,kCGLineCapRound);
            CGContextMoveToPoint(c,10,38);CGContextAddLineToPoint(c,35,13);CGContextStrokePath(c);
            CGContextMoveToPoint(c,25,10);CGContextAddLineToPoint(c,39,6);CGContextAddLineToPoint(c,35,20);CGContextClosePath(c);CGContextFillPath(c);
            CGContextMoveToPoint(c,10,24);CGContextAddLineToPoint(c,24,38);CGContextStrokePath(c);
            return;
        }
        UIImage *img=[UIImage systemImageNamed:symbol(letter)];
        if(!img) img=[UIImage systemImageNamed:@"circle"];
        img=[img imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        [img drawInRect:CGRectMake(5,5,38,38)];
    }];
}
static void collectLabels(CALayer *l,NSMutableArray<CATextLayer*> *out,int depth) {
    if(depth>5) return;
    if([l isKindOfClass:CATextLayer.class] && [((CATextLayer *)l).string isKindOfClass:NSString.class]) [out addObject:(CATextLayer *)l];
    for(CALayer *child in [l.sublayers copy]) collectLabels(child,out,depth+1);
}
static void decorate(UIView *v) {
    BOOL enabled=active(v);
    NSMutableArray<CATextLayer*> *labels=[NSMutableArray array];
    collectLabels(v.layer,labels,0);
    CGFloat u=enabled?metric(v,"u"):1;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(CATextLayer *label in labels) {
        NSString *letter=(NSString*)label.string;
        if(!symbol(letter) || ![label.superlayer isKindOfClass:CAShapeLayer.class]) continue;
        CAShapeLayer *key=(CAShapeLayer*)label.superlayer;
        CALayer *icon=nil;
        for(CALayer *l in key.sublayers) if([l.name isEqual:@"HUActionIcon"]) {icon=l;break;}
        if(!enabled){[icon removeFromSuperlayer];continue;}
        CGPoint c=CGPointMake(CGRectGetMidX(label.frame),CGRectGetMidY(label.frame));
        if(!icon) {
            icon=[CALayer layer];icon.name=@"HUActionIcon";
            icon.contents=(__bridge id)symbolImage(letter).CGImage;
            icon.contentsGravity=kCAGravityResizeAspect;
            [key insertSublayer:icon below:label];
        }
        CGFloat size=26*u;
        if([letter isEqual:@"Y"]) {
            size=33*u;
            CGFloat r=metric(v,"faceR")*1.15;
            CGPathRef p=CGPathCreateWithEllipseInRect(CGRectMake(c.x-r,c.y-r,2*r,2*r),NULL);
            key.path=p;key.shadowPath=p;CGPathRelease(p);
        }
        icon.frame=CGRectMake(c.x-size/2,c.y-size*.65,size,size);
        label.fontSize=10*u;
        label.frame=CGRectMake(c.x-15*u,c.y+11*u,30*u,14*u);
    }
    [CATransaction commit];
}
static void layout(id v,SEL s){oldLayout(v,s);decorate(v);}

static BOOL signature(Class c,const char *name,const char *ret,unsigned argc) {
    Method m=class_getInstanceMethod(c,sel_registerName(name));if(!m || method_getNumberOfArguments(m)!=argc)return NO;
    char *actual=method_copyReturnType(m);
    BOOL okay=actual && strcmp(actual,ret)==0;free(actual);return okay;
}
static void install(unsigned retries) {
    if(installed)return;
    Class c=NSClassFromString(@"DmGamepad");
    if(!c){if(retries)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{install(retries-1);});return;}
    const char *points[]={"dropCenter:","facePos:","clickCenter:","stickHome","dpadCenter","faceCenter"};
    for(int i=0;i<6;i++)if(!signature(c,points[i],@encode(CGPoint),i<3?3:2))return;
    if(!signature(c,"safe",@encode(CGRect),2) || !signature(c,"layoutSubviews",@encode(void),2)) return;
    const char *sizes[]={"u","faceR","faceGap","dpadR","stickR:"};
    for(int i=0;i<5;i++)if(!signature(c,sizes[i],@encode(CGFloat),i==4?3:2))return;
#define HOOK(name,fn,old) do { Method m=class_getInstanceMethod(c,sel_registerName(name)); old=(__typeof__(old))method_getImplementation(m); method_setImplementation(m,(IMP)fn); } while(0)
    HOOK("dropCenter:",drop,oldDrop);HOOK("facePos:",face,oldFace);HOOK("clickCenter:",click,oldClick);
    HOOK("stickHome",stick,oldStick);HOOK("dpadCenter",dpad,oldDpad);HOOK("faceCenter",center,oldCenter);
    HOOK("layoutSubviews",layout,oldLayout);
#undef HOOK
    installed=YES;
    NSLog(@"[Hyrule Unbound] experimental DmGamepad layout loaded; requires DM_DS_SKIN=0");
}
__attribute__((constructor)) static void start(void){dispatch_async(dispatch_get_main_queue(),^{install(120);});}

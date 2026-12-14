// Hyrule Unbound controller editor, MIT. Targets MIT DmGamepad c742f96615d9.
// No game assets, game executable changes, networking or save access.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

enum { PadA=0,PadB,PadX,PadY,PadLS,PadRS,PadL,PadR,PadZL,PadZR,PadPlus,PadMinus,PadLeft,PadUp,PadRight,PadDown,PadStick,PadDpad,PadCamera,PadCombo,PadCount,PadSprint };
typedef struct { CGRect game,controls; BOOL separated,topSafeOnly,customPicture,folded; CGFloat foldTop; } HULayout;
static CGPoint (*oldDrop)(id,SEL,int),(*oldFace)(id,SEL,int),(*oldClick)(id,SEL,int),(*oldMobileCenter)(id,SEL,int);
static CGPoint (*oldStick)(id,SEL),(*oldDpad)(id,SEL),(*oldCenter)(id,SEL);
static CGRect (*oldPill)(id,SEL,int);
static CGFloat (*oldDropR)(id,SEL,int),(*oldStickR)(id,SEL,int),(*oldDpadR)(id,SEL),(*oldKnobR)(id,SEL),(*oldMobileRadius)(id,SEL,int);
static CGFloat (*oldDistance)(id,SEL,int,CGPoint);
static int (*oldBtnAt)(id,SEL,CGPoint);
static void (*oldLayout)(id,SEL),(*oldArrange)(id,SEL,HULayout);
static BOOL installed=NO;
static char poseKey,editorKey,guideKey,holdKey,inputKey;
static BOOL inputHooksReady=NO;
static Ivar ownerIvar,padOffIvar;
static void (*oldRecompute)(id,SEL),(*oldReset)(id,SEL);
static void (*oldBegan)(id,SEL,NSSet*,UIEvent*),(*oldMoved)(id,SEL,NSSet*,UIEvent*),(*oldEnded)(id,SEL,NSSet*,UIEvent*),(*oldCancelled)(id,SEL,NSSet*,UIEvent*);
static void (*oldRefresh)(id,SEL);
static Ivar buttonBitsIvar,faceBitsIvar;
static NSString *const prefsKey=@"HUControls.Editor.v2";
static NSDictionary *allPrefs;
static CGRect safeRect(id v){return ((CGRect(*)(id,SEL))objc_msgSend)(v,sel_registerName("safe"));}
static CGFloat metric(id v,const char *n){return ((CGFloat(*)(id,SEL))objc_msgSend)(v,sel_registerName(n));}
static int layoutMode(id v){return ((int(*)(id,SEL))objc_msgSend)(v,sel_registerName("padLayout"));}
static void resetPad(id v){((void(*)(id,SEL))objc_msgSend)(v,sel_registerName("reset"));}
static CGFloat clamp(CGFloat v,CGFloat lo,CGFloat hi){return isfinite(v)?MIN(hi,MAX(lo,v)):lo;}
static NSString *pose(id v){
    NSString *p=objc_getAssociatedObject(v,&poseKey);
    if(p)return p;
    UIView *view=v; CGRect b=view.bounds;
    return b.size.width>=600&&b.size.width<760&&b.size.height>=430&&b.size.height<520?@"Folded":(b.size.height>b.size.width?@"Split / portrait":@"Unfolded");
}
static void arrange(id v,SEL s,HULayout l){
    NSString *p=l.folded?@"Folded":l.separated?@"Split / portrait":@"Unfolded";
    objc_setAssociatedObject(v,&poseKey,p,OBJC_ASSOCIATION_COPY_NONATOMIC);
    oldArrange(v,s,l);
}
static BOOL active(id v){
    const char *skin=getenv("DM_DS_SKIN");
    if(!skin||strcmp(skin,"0"))return NO;
    CGRect r=safeRect(v);
    return !CGRectIsNull(r)&&!CGRectIsEmpty(r)&&r.size.width>=320&&r.size.height>=220&&r.size.width/r.size.height>=1.10;
}
static NSString *keyFor(int b){return [NSString stringWithFormat:@"%d",b];}
static NSString *controlName(int b){
    static NSArray *names; if(!names)names=@[@"A",@"B",@"X",@"Y",@"L3",@"R3",@"L",@"R",@"ZL",@"ZR",@"+",@"−",@"←",@"↑",@"→",@"↓",@"Move",@"D-pad",@"Camera guide",@"Shield combo"];
    return b>=0&&b<PadCount?names[b]:@"?";
}
static NSArray<NSNumber *> *editableButtons(void){return @[@(PadStick),@(PadCamera),@(PadCombo),@(PadDpad),@0,@1,@2,@3,@6,@7,@8,@9,@10,@11,@4,@5];}
static NSDictionary *posePrefs(id v){
    if(!allPrefs){id raw=[NSUserDefaults.standardUserDefaults objectForKey:prefsKey];allPrefs=[raw isKindOfClass:NSDictionary.class]?raw:@{};}
    id d=allPrefs[pose(v)]; return [d isKindOfClass:NSDictionary.class]?d:@{};
}
static void setPosePrefs(NSString *p,NSDictionary *d){
    NSMutableDictionary *next=[allPrefs?:@{} mutableCopy];next[p]=d?:@{};allPrefs=[next copy];
    [NSUserDefaults.standardUserDefaults setObject:allPrefs forKey:prefsKey];
}
static NSDictionary *item(NSDictionary *p,int b){id d=p[keyFor(b)];return [d isKindOfClass:NSDictionary.class]?d:@{};}
static CGFloat val(NSDictionary *p,int b,NSString *k,CGFloat fallback,CGFloat lo,CGFloat hi){
    id n=item(p,b)[k];return [n isKindOfClass:NSNumber.class]?clamp([n doubleValue],lo,hi):fallback;
}
static CGFloat scaleFor(NSDictionary *p,int b){return val(p,b,@"s",1,.6,1.45);}
static CGFloat iconScaleFor(NSDictionary *p,int b){return val(p,b,@"i",1,.5,1.5);}
static BOOL guideEnabled(NSDictionary *p){return val(p,PadCamera,@"g",0,0,1)>.5;}
static CGFloat opacityFor(NSDictionary *p,int b){return val(p,b,@"o",.95,.2,1);}
static CGPoint normDefault(id v,int b){
    CGRect r=safeRect(v);CGFloat u=metric(v,"u"),g=metric(v,"faceGap");
    CGFloat cx=clamp(.82, (g+27*u+6)/r.size.width,1-(g+27*u+6)/r.size.width);
    CGFloat cy=clamp(.75, (g+27*u+6)/r.size.height,1-(g+27*u+6)/r.size.height);
    switch(b){
        case PadStick:return CGPointMake(.23,.76);
        case PadCamera:return CGPointMake(.60,.25);
        case PadCombo:return CGPointMake(.57,.65);
        case PadDpad:return CGPointMake(.23,.31);
        case PadL:return CGPointMake(.73,.24);
        case PadR:return CGPointMake(.91,.24);
        case PadZL:return CGPointMake(.73,.44);
        case PadZR:return CGPointMake(.57,.42);
        case PadLS:return CGPointMake(.15,.09);
        case PadRS:return CGPointMake(.88,.09);
        case PadA:return CGPointMake(cx-g/r.size.width,cy);
        case PadB:return CGPointMake(cx,cy+g/r.size.height);
        case PadX:return CGPointMake(cx,cy-g/r.size.height);
        case PadY:return CGPointMake(cx+g/r.size.width,cy);
        case PadPlus:case PadMinus:{
            CGRect old=oldPill(v,sel_registerName("pillRect:"),b);
            return CGPointMake((CGRectGetMidX(old)-r.origin.x)/r.size.width,(CGRectGetMidY(old)-r.origin.y)/r.size.height);
        }
        default:return CGPointMake(.5,.5);
    }
}
static CGFloat baseRadius(id v,int b){
    CGFloat u=metric(v,"u");
    if(b==PadStick)return oldStickR(v,sel_registerName("stickR:"),0);
    if(b==PadCamera||b==PadCombo)return MIN(safeRect(v).size.width,safeRect(v).size.height)*(b==PadCombo?.058:.053);
    if(b==PadDpad)return oldDpadR(v,sel_registerName("dpadR"));
    if(layoutMode(v)==3&&oldMobileRadius&&b>=0&&b<=PadMinus)return oldMobileRadius(v,sel_registerName("mobileRadius:"),b);
    if(b==PadL||b==PadR||b==PadZL||b==PadZR)return oldDropR(v,sel_registerName("dropR:"),b);
    if(b==PadLS||b==PadRS)return 17*u;
    if(b==PadPlus||b==PadMinus)return 29*u;
    return metric(v,"faceR")*(b==PadY?1.15:1);
}
static CGFloat radius(id v,int b,NSDictionary *p){return baseRadius(v,b)*scaleFor(p,b);}
static CGPoint normalized(id v,int b,NSDictionary *p){
    CGPoint d=normDefault(v,b);CGRect r=safeRect(v);
    CGFloat rad=radius(v,b,p)+3;
    if(b>=PadL&&b<=PadZR&&layoutMode(v)!=3)rad*=1.45;
    CGFloat mx=MIN(.45,rad/MAX(1,r.size.width)),my=MIN(.45,rad/MAX(1,r.size.height));
    return CGPointMake(clamp(val(p,b,@"x",d.x,0,1),mx,1-mx),clamp(val(p,b,@"y",d.y,0,1),my,1-my));
}
static CGPoint coord(id v,int b){CGRect r=safeRect(v);CGPoint n=normalized(v,b,posePrefs(v));return CGPointMake(r.origin.x+n.x*r.size.width,r.origin.y+n.y*r.size.height);}
// Newer MIT DmGamepad versions render Mobile through a separate pair of geometry methods.
static CGPoint mobileCenter(id v,SEL s,int b){
    if(!active(v))return oldMobileCenter(v,s,b);
    if(b>=PadA&&b<=PadMinus)return coord(v,b);
    if(b>=PadLeft&&b<=PadDown){
        CGPoint p=oldMobileCenter(v,s,b), d=oldDpad(v,sel_registerName("dpadCenter")), c=coord(v,PadDpad);
        CGFloat k=scaleFor(posePrefs(v),PadDpad);
        return CGPointMake(c.x+(p.x-d.x)*k,c.y+(p.y-d.y)*k);
    }
    return oldMobileCenter(v,s,b);
}
static CGFloat mobileRadius(id v,SEL s,int b){
    CGFloat r=oldMobileRadius(v,s,b);
    if(!active(v))return r;
    return r*scaleFor(posePrefs(v),b>=PadLeft&&b<=PadDown?PadDpad:b);
}
static CGPoint drop(id v,SEL s,int b){return active(v)?coord(v,b):oldDrop(v,s,b);}
static CGPoint click(id v,SEL s,int b){return active(v)?coord(v,b):oldClick(v,s,b);}
static CGPoint stick(id v,SEL s){return active(v)?coord(v,PadStick):oldStick(v,s);}
static CGPoint dpad(id v,SEL s){return active(v)?coord(v,PadDpad):oldDpad(v,s);}
static CGPoint face(id v,SEL s,int b){return active(v)?coord(v,b):oldFace(v,s,b);}
// In independent-button mode, the original diamond capture region must not claim empty screen space.
static CGPoint center(id v,SEL s){return active(v)?CGPointMake(-100000,-100000):oldCenter(v,s);}
static CGRect pill(id v,SEL s,int b){
    CGRect r=oldPill(v,s,b);if(!active(v))return r;
    CGPoint c=coord(v,b);CGFloat k=scaleFor(posePrefs(v),b);
    return CGRectMake(c.x-r.size.width*k/2,c.y-r.size.height*k/2,r.size.width*k,r.size.height*k);
}
static CGFloat dropR(id v,SEL s,int b){CGFloat r=oldDropR(v,s,b);return active(v)?r*scaleFor(posePrefs(v),b):r;}
static CGFloat stickR(id v,SEL s,int b){CGFloat r=oldStickR(v,s,b);return active(v)&&b==0?r*scaleFor(posePrefs(v),PadStick):r;}
static CGFloat knobR(id v,SEL s){CGFloat r=oldKnobR(v,s);return active(v)?r*scaleFor(posePrefs(v),PadStick):r;}
static CGFloat dpadR(id v,SEL s){CGFloat r=oldDpadR(v,s);return active(v)?r*scaleFor(posePrefs(v),PadDpad):r;}
static CGFloat distanceFor(id v,SEL s,int b,CGPoint p){
    if(!active(v)||b<0||b>PadMinus)return oldDistance(v,s,b,p);
    CGPoint c=coord(v,b);CGFloat r=radius(v,b,posePrefs(v));
    if(layoutMode(v)==3&&oldMobileRadius)return hypot(p.x-c.x,p.y-c.y)/MAX(22,r*1.25);
    if(b==PadPlus||b==PadMinus){CGRect q=pill(v,sel_registerName("pillRect:"),b);return MAX(fabs(p.x-c.x)/MAX(22,q.size.width/2+5),fabs(p.y-c.y)/MAX(18,q.size.height/2+5));}
    return hypot(p.x-c.x,p.y-c.y)/MAX(22,r*1.25);
}
static int btnAt(id v,SEL s,CGPoint p){
    if(!active(v))return oldBtnAt(v,s,p);
    int mode=layoutMode(v);if(mode==2)return -1;
    int best=-1;CGFloat bd=1;
    for(int b=PadA;b<=PadMinus;b++){
        if((b==PadLS||b==PadRS)&&mode!=1)continue;
        CGFloat d=distanceFor(v,sel_registerName("buttonDistance:point:"),b,p);
        if(d<=bd){best=b;bd=d;}
    }
    return best;
}
// Original action glyphs, based on the approved preview; SF Symbols only for
// unchanged directional/menu/map keys. PadSprint is a visual-only held-A variant.
static NSString *symbol(int b) {
    switch(b){
        case PadA:case PadB:case PadX:case PadY:case PadL:case PadR:case PadZL:case PadZR:
        case PadRS:case PadStick:case PadCamera:case PadCombo:case PadSprint:return @"action";
        case PadPlus:return @"line.3.horizontal";
        case PadMinus:return @"map";
        case PadLeft:return @"arrowtriangle.left.fill";
        case PadUp:return @"arrowtriangle.up.fill";
        case PadRight:return @"arrowtriangle.right.fill";
        case PadDown:return @"arrowtriangle.down.fill";
        default:return nil;
    }
}
static CGFloat glyphFraction(int b){
    switch(b){
        case PadY:return .43;
        case PadA:return .41;
        case PadB:case PadX:return .40;
        case PadZL:return .43;
        case PadZR:return .49;
        case PadR:case PadL:return .47;
        case PadStick:return .40;
        case PadCamera:case PadRS:return .44;
        case PadCombo:return .48;
        case PadSprint:return .45;
        case PadPlus:return .36;
        case PadMinus:return .41;
        case PadLeft:case PadUp:case PadRight:case PadDown:return .35;
        default:return .40;
    }
}
static CGFloat glyphRadiusExtent(id v,int b,CGFloat r){
    if(layoutMode(v)!=3&&(b==PadPlus||b==PadMinus))
        return MIN(r,CGRectGetHeight(pill(v,sel_registerName("pillRect:"),b))*.5);
    return r;
}
static CGRect centeredGlyphFrame(CGPoint c,CGFloat r,int b,CGFloat iconScale){
    CGFloat size=MAX(2,2*r*glyphFraction(b)*clamp(iconScale,.5,1.5));
    return CGRectMake(c.x-size*.5,c.y-size*.5,size,size);
}
// Trim transparent margin exactly once, preserving anti-aliasing with a small pixel
// gutter. Cropping the same normalized bitmap that was scanned avoids orientation
// mismatches between CoreGraphics pixel rows and image coordinates.
static UIImage *tightGlyph(UIImage *img){
    CGImageRef cg=img.CGImage;if(!cg)return img;
    size_t w=CGImageGetWidth(cg),h=CGImageGetHeight(cg);
    if(!w||!h||w>512||h>512)return img;
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(NULL,w,h,8,w*4,cs,kCGBitmapByteOrder32Big|kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);if(!ctx)return img;
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),cg);
    const unsigned char *pixels=CGBitmapContextGetData(ctx);
    size_t xmin=w,ymin=h,xmax=0,ymax=0;BOOL found=NO;
    if(pixels)for(size_t y=0;y<h;y++)for(size_t x=0;x<w;x++){
        if(pixels[4*(y*w+x)+3]<24)continue;
        found=YES;xmin=MIN(xmin,x);xmax=MAX(xmax,x);ymin=MIN(ymin,y);ymax=MAX(ymax,y);
    }
    UIImage *result=img;
    if(found){
        xmin=xmin>1?xmin-1:0;ymin=ymin>1?ymin-1:0;
        xmax=MIN(w-1,xmax+1);ymax=MIN(h-1,ymax+1);
        CGImageRef bitmap=CGBitmapContextCreateImage(ctx);
        if(bitmap){
            CGImageRef crop=CGImageCreateWithImageInRect(bitmap,CGRectMake(xmin,ymin,xmax-xmin+1,ymax-ymin+1));
            if(crop){result=[UIImage imageWithCGImage:crop scale:img.scale orientation:UIImageOrientationUp];CGImageRelease(crop);}
            CGImageRelease(bitmap);
        }
    }
    CGContextRelease(ctx);return result;
}
static void drawActionGlyph(CGContextRef g,int b){
    CGContextSetStrokeColorWithColor(g,UIColor.whiteColor.CGColor);
    CGContextSetFillColorWithColor(g,UIColor.whiteColor.CGColor);
    CGContextSetLineWidth(g,3.8);CGContextSetLineCap(g,kCGLineCapRound);CGContextSetLineJoin(g,kCGLineJoinRound);
    switch(b){
    case PadY:
        CGContextTranslateCTM(g,48,48);CGContextRotateCTM(g,M_PI_4);
        CGContextBeginPath(g);CGContextMoveToPoint(g,0,-27);CGContextAddLineToPoint(g,5.5,-18);CGContextAddLineToPoint(g,5.5,7);CGContextAddLineToPoint(g,-5.5,7);CGContextAddLineToPoint(g,-5.5,-18);CGContextClosePath(g);CGContextFillPath(g);
        CGContextFillRect(g,CGRectMake(-13,7,26,5));CGContextFillRect(g,CGRectMake(-3,12,6,12));
        CGContextFillEllipseInRect(g,CGRectMake(-3.5,20.5,7,7));break;
    case PadStick: 
        CGContextBeginPath(g);CGContextMoveToPoint(g,48,27);CGContextAddLineToPoint(g,48,69);CGContextMoveToPoint(g,27,48);CGContextAddLineToPoint(g,69,48);CGContextMoveToPoint(g,41,34);CGContextAddLineToPoint(g,48,27);CGContextAddLineToPoint(g,55,34);CGContextMoveToPoint(g,41,62);CGContextAddLineToPoint(g,48,69);CGContextAddLineToPoint(g,55,62);CGContextMoveToPoint(g,34,41);CGContextAddLineToPoint(g,27,48);CGContextAddLineToPoint(g,34,55);CGContextMoveToPoint(g,62,41);CGContextAddLineToPoint(g,69,48);CGContextAddLineToPoint(g,62,55);CGContextStrokePath(g);
        break;
    case PadCamera: 
        {CGPathRef p=CGPathCreateWithRoundedRect(CGRectMake(35,40,26,18),3,3,NULL);CGContextAddPath(g,p);CGContextStrokePath(g);CGPathRelease(p);}
        CGContextStrokeEllipseInRect(g,CGRectMake(43,44,10,10));
        CGContextBeginPath(g);CGContextMoveToPoint(g,24,40);CGContextAddCurveToPoint(g,28,22,57,18,70,36);CGContextAddLineToPoint(g,63,33);CGContextMoveToPoint(g,70,36);CGContextAddLineToPoint(g,72,27);CGContextMoveToPoint(g,72,57);CGContextAddCurveToPoint(g,68,75,39,79,26,61);CGContextAddLineToPoint(g,24,70);CGContextMoveToPoint(g,26,61);CGContextAddLineToPoint(g,33,64);CGContextStrokePath(g);
        break;
    case PadRS: 
        {CGPathRef p=CGPathCreateWithRoundedRect(CGRectMake(36,36,24,24),4,4,NULL);CGContextAddPath(g,p);CGContextStrokePath(g);CGPathRelease(p);}
        CGContextStrokeEllipseInRect(g,CGRectMake(43,43,10,10));
        CGContextBeginPath(g);CGContextMoveToPoint(g,48,24);CGContextAddLineToPoint(g,48,32);CGContextMoveToPoint(g,48,64);CGContextAddLineToPoint(g,48,72);CGContextMoveToPoint(g,24,48);CGContextAddLineToPoint(g,32,48);CGContextMoveToPoint(g,64,48);CGContextAddLineToPoint(g,72,48);CGContextStrokePath(g);
        break;
    case PadX: 
        CGContextBeginPath(g);CGContextMoveToPoint(g,48,25);CGContextAddLineToPoint(g,48,55);CGContextMoveToPoint(g,34,39);CGContextAddLineToPoint(g,48,25);CGContextAddLineToPoint(g,62,39);CGContextMoveToPoint(g,33,69);CGContextAddLineToPoint(g,63,69);CGContextStrokePath(g);
        break;
    case PadA: 
        CGContextBeginPath(g);CGContextMoveToPoint(g,42,53);CGContextAddLineToPoint(g,42,32);CGContextAddQuadCurveToPoint(g,42,26,47,26);CGContextAddQuadCurveToPoint(g,52,26,52,32);CGContextAddLineToPoint(g,52,43);CGContextAddQuadCurveToPoint(g,66,41,66,53);CGContextAddLineToPoint(g,66,59);CGContextAddQuadCurveToPoint(g,66,70,55,70);CGContextAddLineToPoint(g,44,70);CGContextAddLineToPoint(g,30,54);CGContextAddQuadCurveToPoint(g,27,49,32,47);CGContextClosePath(g);CGContextStrokePath(g);
        CGContextBeginPath(g);CGContextMoveToPoint(g,33,29);CGContextAddLineToPoint(g,29,24);CGContextMoveToPoint(g,60,29);CGContextAddLineToPoint(g,64,24);CGContextStrokePath(g);
        break;
    case PadSprint: 
        CGContextFillEllipseInRect(g,CGRectMake(51,23,12,12));
        CGContextBeginPath(g);CGContextMoveToPoint(g,53,40);CGContextAddLineToPoint(g,43,50);CGContextAddLineToPoint(g,55,57);CGContextAddLineToPoint(g,43,73);CGContextMoveToPoint(g,43,50);CGContextAddLineToPoint(g,30,62);CGContextAddLineToPoint(g,21,62);CGContextMoveToPoint(g,53,40);CGContextAddLineToPoint(g,66,46);CGContextAddLineToPoint(g,72,36);CGContextMoveToPoint(g,52,40);CGContextAddLineToPoint(g,39,37);CGContextAddLineToPoint(g,31,45);CGContextStrokePath(g);
        break;
    case PadB: 
        CGContextBeginPath(g);CGContextMoveToPoint(g,48,25);CGContextAddLineToPoint(g,48,52);CGContextMoveToPoint(g,38,42);CGContextAddLineToPoint(g,48,52);CGContextAddLineToPoint(g,58,42);CGContextMoveToPoint(g,28,52);CGContextAddLineToPoint(g,28,66);CGContextAddQuadCurveToPoint(g,28,69,32,69);CGContextAddLineToPoint(g,64,69);CGContextAddQuadCurveToPoint(g,68,69,68,66);CGContextAddLineToPoint(g,68,52);CGContextStrokePath(g);
        break;
    case PadCombo:
        CGContextBeginPath(g);CGContextMoveToPoint(g,43,22);CGContextAddLineToPoint(g,63,29);CGContextAddLineToPoint(g,63,48);
        CGContextAddQuadCurveToPoint(g,63,60,43,70);CGContextAddQuadCurveToPoint(g,23,60,23,48);CGContextAddLineToPoint(g,23,29);CGContextClosePath(g);CGContextStrokePath(g);
        CGContextBeginPath(g);CGContextMoveToPoint(g,28,73);CGContextAddLineToPoint(g,70,31);CGContextMoveToPoint(g,62,31);CGContextAddLineToPoint(g,70,31);CGContextAddLineToPoint(g,70,39);
        CGContextMoveToPoint(g,30,60);CGContextAddLineToPoint(g,41,71);CGContextStrokePath(g);break;
    case PadZL: 
        CGContextBeginPath(g);CGContextMoveToPoint(g,48,25);CGContextAddLineToPoint(g,66,32);CGContextAddLineToPoint(g,66,48);CGContextAddQuadCurveToPoint(g,66,61,48,71);CGContextAddQuadCurveToPoint(g,30,61,30,48);CGContextAddLineToPoint(g,30,32);CGContextClosePath(g);CGContextStrokePath(g);
        CGContextStrokeEllipseInRect(g,CGRectMake(40,38,16,16));
        CGContextBeginPath(g);CGContextMoveToPoint(g,48,34);CGContextAddLineToPoint(g,48,40);CGContextMoveToPoint(g,48,52);CGContextAddLineToPoint(g,48,58);CGContextMoveToPoint(g,36,46);CGContextAddLineToPoint(g,42,46);CGContextMoveToPoint(g,54,46);CGContextAddLineToPoint(g,60,46);CGContextStrokePath(g);
        break;
    case PadZR: 
        CGContextBeginPath(g);CGContextMoveToPoint(g,49,24);CGContextAddQuadCurveToPoint(g,52,43,71,47);CGContextAddQuadCurveToPoint(g,52,51,49,70);CGContextAddQuadCurveToPoint(g,45,51,26,47);CGContextAddQuadCurveToPoint(g,45,43,49,24);CGContextClosePath(g);CGContextFillPath(g);
        CGContextBeginPath(g);CGContextMoveToPoint(g,29,23);CGContextAddQuadCurveToPoint(g,31,31,39,33);CGContextAddQuadCurveToPoint(g,31,35,29,43);CGContextAddQuadCurveToPoint(g,27,35,19,33);CGContextAddQuadCurveToPoint(g,27,31,29,23);CGContextClosePath(g);CGContextFillPath(g);
        CGContextBeginPath(g);CGContextMoveToPoint(g,67,21);CGContextAddLineToPoint(g,70,28);CGContextAddLineToPoint(g,77,30);CGContextAddLineToPoint(g,70,33);CGContextAddLineToPoint(g,67,40);CGContextAddLineToPoint(g,64,33);CGContextAddLineToPoint(g,57,30);CGContextAddLineToPoint(g,64,28);CGContextClosePath(g);CGContextFillPath(g);
        break;
    case PadL: case PadR:
        {CGPathRef p=CGPathCreateWithRoundedRect(CGRectMake(21,39,14,18),3,3,NULL);CGContextAddPath(g,p);CGContextStrokePath(g);CGPathRelease(p);}
        {CGPathRef p=CGPathCreateWithRoundedRect(CGRectMake(42,35,13,26),3,3,NULL);CGContextAddPath(g,p);CGContextFillPath(g);CGPathRelease(p);}
        {CGPathRef p=CGPathCreateWithRoundedRect(CGRectMake(62,39,14,18),3,3,NULL);CGContextAddPath(g,p);CGContextStrokePath(g);CGPathRelease(p);}
        break;
    default:break;
    }
}
static UIImage *symbolImage(int b) {
    static NSMutableDictionary<NSNumber*,UIImage*> *cache;
    if(!cache)cache=[NSMutableDictionary dictionary];
    UIImage *cached=cache[@(b)];if(cached)return cached;
    NSString *name=symbol(b);if(!name)return nil;
    BOOL action=[name isEqualToString:@"action"];
    UIImage *system=action?nil:[UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:50 weight:UIImageSymbolWeightSemibold]];
    if(!system&&!action)return nil;
    UIImage *rendered=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(96,96)] imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        if(action){CGContextScaleCTM(ctx.CGContext,.96,.96);drawActionGlyph(ctx.CGContext,b);return;}
        UIImage *white=[system imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        CGFloat f=MIN(76/MAX(1,white.size.width),76/MAX(1,white.size.height));
        CGSize z=CGSizeMake(white.size.width*f,white.size.height*f);
        [white drawInRect:CGRectMake((96-z.width)/2,(96-z.height)/2,z.width,z.height)];
    }];
    if(rendered){rendered=tightGlyph(rendered);cache[@(b)]=rendered;}
    return rendered;
}
static void collectLabels(CALayer *l,NSMutableArray<CATextLayer*> *out,int depth) {
    if(depth>5) return;
    if([l isKindOfClass:CATextLayer.class] && [((CATextLayer *)l).string isKindOfClass:NSString.class]) [out addObject:(CATextLayer *)l];
    for(CALayer *child in [l.sublayers copy]) collectLabels(child,out,depth+1);
}
static int idForLetter(NSString *s){for(int b=0;b<=PadMinus;b++)if([s isEqual:controlName(b)])return b;return -1;}
static void circle(CAShapeLayer *l,CGPoint c,CGFloat r){
    CGPathRef p=CGPathCreateWithEllipseInRect(CGRectMake(c.x-r,c.y-r,2*r,2*r),NULL);
    l.path=p;l.shadowPath=p;CGPathRelease(p);
}
static CALayer *iconLayer(CAShapeLayer *key,int b){
    for(CALayer *l in key.sublayers)if([l.name isEqualToString:@"HUActionIcon"])return l;
    UIImage *img=symbolImage(b);if(!img)return nil;
    CALayer *icon=[CALayer layer];icon.name=@"HUActionIcon";icon.contents=(__bridge id)img.CGImage;
    icon.contentsScale=img.scale;icon.contentsGravity=kCAGravityResizeAspect;
    [key addSublayer:icon];return icon;
}
static void removeIcon(CAShapeLayer *key){
    for(CALayer *l in [key.sublayers copy])if([l.name isEqualToString:@"HUActionIcon"])[l removeFromSuperlayer];
}
// Supported DmGamepad versions (c742f96615d9 and the checked mobile source)
// use _owner: NSMapTable<UITouch *, NSNumber *> with C_BTN=4 and key << 8.
// In recompute the C_BTN branch never sends a touch message to the key.
// Temporary non-touch tokens are inserted only during recompute, then removed;
// normal touches, keyboard, controller, sticks and gameplay mappings are preserved.
typedef NS_ENUM(NSInteger, HUComboMode){HUComboOff=0,HUComboJump,HUComboAttack,HUComboChord,HUComboSequence};
static NSString *const zlLockPref=@"HUControls.Input.v7.ZLToggle";
static NSString *const comboPref=@"HUControls.Input.v7.Combo";
static BOOL lockEnabled(void){id n=[NSUserDefaults.standardUserDefaults objectForKey:zlLockPref];return n?[n boolValue]:YES;}
static HUComboMode comboMode(void){NSInteger m=[NSUserDefaults.standardUserDefaults integerForKey:comboPref];return m>=HUComboOff&&m<=HUComboSequence?(HUComboMode)m:HUComboOff;}
static NSArray<NSString*> *comboNames(void){return @[@"Off",@"ZL + X (shield jump)",@"ZL + Y (shield attack)",@"ZL + X + Y (together)",@"ZL + X, then Y (experimental)"];}
@interface HUInputState : NSObject
@property(nonatomic,weak) UIView *pad;
@property(nonatomic,strong) NSMutableSet<UITouch*> *managed;
@property(nonatomic,strong) UITouch *zlTouch;
@property(nonatomic) NSTimeInterval zlDown;
@property(nonatomic) BOOL locked,momentary,unlockedOnDown;
@property(nonatomic) uint64_t comboMask;
@property(nonatomic) NSUInteger sequence;
@property(nonatomic,strong) NSArray<NSObject*> *tokens;
@property(nonatomic,strong) UIButton *comboButton;
@property(nonatomic,weak) CAShapeLayer *zlShape;
@property(nonatomic,strong) UIColor *normalStroke;
@property(nonatomic) CGFloat normalWidth;
@property(nonatomic) BOOL visualLocked;
@property(nonatomic,strong) id resignObserver,windowObserver;
@end
@implementation HUInputState
- (void)dealloc{if(_resignObserver)[NSNotificationCenter.defaultCenter removeObserver:_resignObserver];if(_windowObserver)[NSNotificationCenter.defaultCenter removeObserver:_windowObserver];}
@end
static void updateZLVisual(HUInputState *h){
    CAShapeLayer *shape=h.zlShape;if(!shape)return;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    if(h.locked){
        shape.strokeColor=[UIColor colorWithRed:.32 green:.88 blue:.65 alpha:1].CGColor;
        shape.lineWidth=2.5;h.visualLocked=YES;
    }else if(h.visualLocked){shape.strokeColor=h.normalStroke.CGColor;shape.lineWidth=h.normalWidth;h.visualLocked=NO;}
    [CATransaction commit];
}
static HUInputState *inputState(UIView *v,BOOL create){
    HUInputState *h=objc_getAssociatedObject(v,&inputKey);
    if(!h&&create){
        h=[HUInputState new];h.pad=v;h.managed=[NSMutableSet set];
        NSMutableArray *tokens=[NSMutableArray array];for(int b=0;b<=PadMinus;b++)[tokens addObject:[NSObject new]];h.tokens=tokens;
        objc_setAssociatedObject(v,&inputKey,h,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weak=v;
        h.resignObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
            (void)note;UIView *pad=weak;if(pad)resetPad(pad);
        }];
        h.windowObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidResignKeyNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){UIView *pad=weak;if(pad&&note.object==pad.window)resetPad(pad);}];
    }
    return h;
}
static BOOL padOff(id v){
    if(!padOffIvar)return NO;
    BOOL b=NO;const unsigned char *obj=(const unsigned char *)(__bridge void *)v;memcpy(&b,obj+ivar_getOffset(padOffIvar),sizeof(b));return b;
}
static NSMapTable *nativeOwner(id v){
    if(!ownerIvar)return nil;id map=object_getIvar(v,ownerIvar);return [map isKindOfClass:NSMapTable.class]?map:nil;
}
static BOOL inputActive(UIView *v){
    return inputHooksReady&&v.window&&active(v)&&layoutMode(v)!=2&&!padOff(v)&&!objc_getAssociatedObject(v,&editorKey)&&nativeOwner(v)!=nil;
}
static void updateComboVisual(HUInputState *h){
    UIButton *button=h.comboButton;if(!button)return;
    button.layer.borderColor=(h.comboMask?[UIColor colorWithRed:.32 green:.88 blue:.65 alpha:1]:[UIColor colorWithWhite:.8 alpha:.66]).CGColor;
    button.layer.borderWidth=h.comboMask?2.5:1.5;
}
static void clearInput(HUInputState *h){
    if(!h)return;h.locked=NO;h.momentary=NO;h.unlockedOnDown=NO;h.zlTouch=nil;[h.managed removeAllObjects];h.comboMask=0;h.sequence++;
    updateZLVisual(h);updateComboVisual(h);
}
static void recomputeHook(id v,SEL s){
    HUInputState *h=inputState(v,NO);
    uint64_t mask=h.comboMask;if(h.locked||h.momentary)mask|=1ull<<PadZL;
    if(!mask||!inputActive(v)){oldRecompute(v,s);return;}
    NSMapTable *owner=nativeOwner(v);if(!owner){oldRecompute(v,s);return;}
    // Exact native C_BTN encoding for the two source variants audited above.
    NSMutableArray *added=[NSMutableArray arrayWithCapacity:3];
    for(int b=0;b<=PadMinus;b++)if(mask&(1ull<<b)){
        NSObject *token=h.tokens[b];[owner setObject:@(4ull|((uint64_t)b<<8)) forKey:token];[added addObject:token];
    }
    @try{oldRecompute(v,s);}@finally{for(id token in added)[owner removeObjectForKey:token];}
}
static void resetHook(id v,SEL s){clearInput(inputState(v,NO));oldReset(v,s);}
static void inputBegan(id v,SEL s,NSSet *ts,UIEvent *e){
    if(!inputActive(v)){oldBegan(v,s,ts,e);return;}
    HUInputState *h=inputState(v,YES);NSMutableSet *native=[ts mutableCopy];
    for(UITouch *t in ts){
        CGPoint p=[t locationInView:v];
        if(!CGRectContainsPoint(safeRect(v),p)||btnAt(v,sel_registerName("btnAt:"),p)!=PadZL)continue;
        [native removeObject:t];[h.managed addObject:t];
        if(h.zlTouch)continue;
        h.zlTouch=t;h.zlDown=t.timestamp;h.unlockedOnDown=h.locked;
        if(h.locked){h.locked=NO;h.momentary=NO;}else h.momentary=YES;
    }
    oldBegan(v,s,native,e);updateZLVisual(h);
}
static void inputMoved(id v,SEL s,NSSet *ts,UIEvent *e){
    HUInputState *h=inputState(v,NO);if(!h.managed.count){oldMoved(v,s,ts,e);return;}
    NSMutableSet *native=[ts mutableCopy];[native minusSet:h.managed];oldMoved(v,s,native,e);
}
static void inputEnd(id v,SEL s,NSSet *ts,UIEvent *e,BOOL cancelled){
    HUInputState *h=inputState(v,NO);NSMutableSet *native=[ts mutableCopy];
    if(h.managed.count)for(UITouch *t in ts){
        if(![h.managed containsObject:t])continue;
        [native removeObject:t];[h.managed removeObject:t];
        if(t==h.zlTouch){
            if(!cancelled&&inputActive(v)&&!h.unlockedOnDown&&lockEnabled()&&t.timestamp-h.zlDown<.30)h.locked=YES;
            h.momentary=NO;h.zlTouch=nil;h.unlockedOnDown=NO;
            if(cancelled)h.locked=NO;
        }
    }
    if(cancelled)oldCancelled(v,s,native,e);else oldEnded(v,s,native,e);
    updateZLVisual(h);
}
static void inputEnded(id v,SEL s,NSSet *ts,UIEvent *e){inputEnd(v,s,ts,e,NO);}
static void inputCancelled(id v,SEL s,NSSet *ts,UIEvent *e){inputEnd(v,s,ts,e,YES);}
static void republish(UIView *v){if(oldRecompute)recomputeHook(v,sel_registerName("recompute"));}
static void startCombo(UIView *v){
    if(!inputActive(v)||comboMode()==HUComboOff)return;
    HUInputState *h=inputState(v,YES);HUComboMode mode=comboMode();NSUInteger serial=++h.sequence;
    const uint64_t zl=1ull<<PadZL,x=1ull<<PadX,y=1ull<<PadY;
    h.comboMask=zl|(mode==HUComboAttack?y:mode==HUComboChord?(x|y):x);
    republish(v);updateComboVisual(h);
    if(mode==HUComboSequence){
        // Optional bounded one-shot timing experiment: 140ms jump, then 160ms attack.
        __weak UIView *weak=v;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.14*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIView *p=weak;HUInputState *a=p?inputState(p,NO):nil;if(!a||a.sequence!=serial||!inputActive(p))return;
            a.comboMask=zl|y;republish(p);updateComboVisual(a);
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.30*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIView *p=weak;HUInputState *a=p?inputState(p,NO):nil;if(!a||a.sequence!=serial)return;
            a.comboMask=0;republish(p);updateComboVisual(a);
        });
    }
}
static void stopCombo(UIView *v,BOOL cancelled){
    HUInputState *h=inputState(v,NO);if(!h)return;
    if(!cancelled&&comboMode()==HUComboSequence)return;
    h.sequence++;h.comboMask=0;republish(v);updateComboVisual(h);
}
static void layoutCombo(UIView *v){
    HUInputState *h=inputState(v,inputHooksReady);if(!h)return;
    BOOL enabled=inputActive(v)&&comboMode()!=HUComboOff;
    if(!enabled){if(h.comboMask){h.sequence++;h.comboMask=0;republish(v);}h.comboButton.hidden=YES;return;}
    if(!h.comboButton){
        UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];button.exclusiveTouch=NO;
        button.multipleTouchEnabled=NO;button.backgroundColor=[UIColor colorWithWhite:.08 alpha:.74];
        UIImageView *iv=[[UIImageView alloc]initWithImage:symbolImage(PadCombo)];iv.tag=701;iv.contentMode=UIViewContentModeScaleAspectFit;iv.userInteractionEnabled=NO;[button addSubview:iv];
        UILabel *badge=[UILabel new];badge.tag=702;badge.text=@"Combo";badge.textColor=UIColor.whiteColor;badge.font=[UIFont systemFontOfSize:7 weight:UIFontWeightSemibold];badge.textAlignment=NSTextAlignmentCenter;badge.userInteractionEnabled=NO;badge.layer.borderWidth=.7;badge.layer.borderColor=[UIColor colorWithWhite:.8 alpha:.75].CGColor;badge.backgroundColor=[UIColor colorWithWhite:.07 alpha:.9];badge.clipsToBounds=YES;[button addSubview:badge];
        __weak UIView *weak=v;
        [button addAction:[UIAction actionWithHandler:^(UIAction *a){(void)a;UIView *p=weak;if(p)startCombo(p);}] forControlEvents:UIControlEventTouchDown];
        [button addAction:[UIAction actionWithHandler:^(UIAction *a){(void)a;UIView *p=weak;if(p)stopCombo(p,NO);}] forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside];
        [button addAction:[UIAction actionWithHandler:^(UIAction *a){(void)a;UIView *p=weak;if(p)stopCombo(p,YES);}] forControlEvents:UIControlEventTouchCancel];
        [v addSubview:button];h.comboButton=button;
    }
    UIButton *button=h.comboButton;button.hidden=NO;button.accessibilityLabel=comboNames()[comboMode()];
    NSDictionary *p=posePrefs(v);CGFloat r=radius(v,PadCombo,p);CGPoint c=coord(v,PadCombo);
    button.bounds=CGRectMake(0,0,2*r,2*r);button.center=c;button.layer.cornerRadius=r;button.alpha=opacityFor(p,PadCombo);
    [button viewWithTag:701].frame=centeredGlyphFrame(CGPointMake(r,r),r,PadCombo,iconScaleFor(p,PadCombo));
    UILabel *badge=(UILabel*)[button viewWithTag:702];CGFloat fs=MAX(6,r*.25),w=fs*3.6,ht=fs*1.45;
    badge.font=[UIFont systemFontOfSize:fs weight:UIFontWeightSemibold];badge.frame=CGRectMake(r*1.68-w/2,r*1.74-ht/2,w,ht);badge.layer.cornerRadius=ht*.24;
    updateComboVisual(h);
}
// A's sprint animation is cosmetic: observe the existing native held-button
// state only when the expected ivar is present; never modify game input.
@interface HUHoldState : NSObject
@property(nonatomic,weak) CALayer *icon;
@property(nonatomic) BOOL pressed;
@property(nonatomic) BOOL sprint;
@property(nonatomic) NSUInteger serial;
@end
@implementation HUHoldState
@end
static HUHoldState *holdState(UIView *v){
    HUHoldState *h=objc_getAssociatedObject(v,&holdKey);
    if(!h){h=[HUHoldState new];objc_setAssociatedObject(v,&holdKey,h,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    return h;
}
static void setAImage(HUHoldState *h,BOOL sprint){
    UIImage *img=symbolImage(sprint?PadSprint:PadA);if(!img||!h.icon)return;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    h.icon.contents=(__bridge id)img.CGImage;h.icon.contentsScale=img.scale;[CATransaction commit];
}
static uint64_t readBits(id v,Ivar field){
    if(!field)return 0;
    uint64_t value=0;const unsigned char *obj=(const unsigned char *)(__bridge void *)v;
    memcpy(&value,obj+ivar_getOffset(field),sizeof(value));return value;
}
static void refreshHook(id v,SEL s){
    oldRefresh(v,s);
    updateZLVisual(inputState(v,NO));
    HUHoldState *h=objc_getAssociatedObject(v,&holdKey);
    if(!h||!h.icon||!buttonBitsIvar)return;
    BOOL pressed=((readBits(v,buttonBitsIvar)|readBits(v,faceBitsIvar)) & (1ull<<PadA))!=0;
    if(pressed==h.pressed)return;
    h.pressed=pressed;NSUInteger serial=++h.serial;h.sprint=NO;setAImage(h,NO);
    if(pressed){
        __weak UIView *weak=v;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIView *current=weak;HUHoldState *state=current?objc_getAssociatedObject(current,&holdKey):nil;
            if(state&&state.serial==serial&&state.pressed&&state.icon&&active(current)){
                state.sprint=YES;setAImage(state,YES);
            }
        });
    }
}
static void cameraGuide(UIView *v,CALayer *group,NSDictionary *p,BOOL enabled){
    CALayer *guide=objc_getAssociatedObject(v,&guideKey);
    if(!enabled||!group||!guideEnabled(p)||(layoutMode(v)!=1&&layoutMode(v)!=3)){
        [guide removeFromSuperlayer];return;
    }
    if(!guide){
        guide=[CALayer layer];guide.name=@"HUCameraGuide";
        CALayer *icon=[CALayer layer];icon.name=@"HUCameraGlyph";icon.contentsGravity=kCAGravityResizeAspect;
        UIImage *img=symbolImage(PadCamera);icon.contents=(__bridge id)img.CGImage;icon.contentsScale=img.scale;
        [guide addSublayer:icon];objc_setAssociatedObject(v,&guideKey,guide,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if(guide.superlayer!=group)[group addSublayer:guide];
    CGFloat r=radius(v,PadCamera,p);CGPoint c=coord(v,PadCamera);
    guide.bounds=CGRectMake(0,0,2*r,2*r);guide.position=c;guide.cornerRadius=r;
    guide.backgroundColor=[UIColor colorWithWhite:.04 alpha:.28].CGColor;
    guide.borderColor=[UIColor colorWithWhite:1 alpha:.32].CGColor;guide.borderWidth=1;
    guide.opacity=opacityFor(p,PadCamera);
    guide.sublayers.firstObject.frame=centeredGlyphFrame(CGPointMake(r,r),r,PadCamera,iconScaleFor(p,PadCamera));
}
static void decorate(UIView *v){
    int mode=layoutMode(v);BOOL enabled=active(v)&&mode!=2;NSDictionary *p=enabled?posePrefs(v):@{};
    NSMutableArray<CATextLayer*> *labels=[NSMutableArray array];collectLabels(v.layer,labels,0);
    CALayer *group=nil;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(CATextLayer *label in labels){
        NSString *letter=(NSString*)label.string;int b=idForLetter(letter);
        if(b<0||![label.superlayer isKindOfClass:CAShapeLayer.class])continue;
        CAShapeLayer *key=(CAShapeLayer*)label.superlayer;
        if(b==PadA)group=key.superlayer;
        if(b==PadZL&&inputHooksReady){HUInputState *h=inputState(v,YES);if(h.zlShape!=key){h.zlShape=key;h.normalStroke=key.strokeColor?[UIColor colorWithCGColor:key.strokeColor]:nil;h.normalWidth=key.lineWidth;h.visualLocked=NO;}updateZLVisual(h);}
        if(!enabled){removeIcon(key);key.opacity=1;if(b==PadA){HUHoldState *h=objc_getAssociatedObject(v,&holdKey);h.icon=nil;h.pressed=NO;h.sprint=NO;h.serial++;}continue;}
        key.opacity=opacityFor(p,b);
        CGPoint c=coord(v,b);CGFloat r=radius(v,b,p);
        if(b<=PadY||b==PadLS||b==PadRS)circle(key,c,r);
        CALayer *icon=iconLayer(key,b);if(!icon)continue;
        // Large, centered glyph; a lightweight letter chip provides the original input name.
        CGFloat extent=glyphRadiusExtent(v,b,r);
        icon.frame=centeredGlyphFrame(c,extent,b,iconScaleFor(p,b));
        if(b==PadA){HUHoldState *h=holdState(v);h.icon=icon;setAImage(h,h.sprint);}
        CGFloat fs=MAX(6,extent*.32),h=fs*1.35,w=MAX(h,fs*(letter.length+.65));
        // Keep the input badge outside the centered glyph's visual space.
        CGFloat bx=extent*.72,by=extent*.76;
        if(mode!=3&&(b==PadPlus||b==PadMinus))bx=CGRectGetWidth(pill(v,sel_registerName("pillRect:"),b))*.30;
        label.fontSize=fs;label.frame=CGRectMake(c.x+bx-w/2,c.y+by-h/2,w,h);
        label.backgroundColor=[UIColor colorWithWhite:.07 alpha:.9].CGColor;
        label.borderColor=[UIColor colorWithWhite:.78 alpha:.85].CGColor;
        label.borderWidth=.8;label.cornerRadius=h*.23;
        [key insertSublayer:label above:icon];
    }
    // The native class keeps one shape per key; newer versions interleave native icon layers.
    NSMutableArray<CAShapeLayer*> *shapes=[NSMutableArray array];
    NSMutableArray<CALayer*> *children=[NSMutableArray array];
    for(CALayer *l in group.sublayers)if(![l.name isEqualToString:@"HUCameraGuide"])[children addObject:l];
    for(CALayer *l in children)if([l isKindOfClass:CAShapeLayer.class])[shapes addObject:(CAShapeLayer *)l];
    if(shapes.count==18){
        shapes[0].opacity=shapes[1].opacity=enabled?opacityFor(p,PadStick):1;
        CAShapeLayer *knob=shapes[1];
        if(enabled){CALayer *glyph=iconLayer(knob,PadStick);CGRect box=knob.bounds;
            glyph.frame=centeredGlyphFrame(CGPointMake(CGRectGetMidX(box),CGRectGetMidY(box)),MIN(box.size.width,box.size.height)*.5,PadStick,iconScaleFor(p,PadStick));
        }else removeIcon(knob);
        for(int b=PadLeft;b<=PadDown;b++){
            CAShapeLayer *key=shapes[b+2];key.opacity=enabled?opacityFor(p,PadDpad):1;
            if(!enabled){removeIcon(key);continue;}
            CALayer *icon=iconLayer(key,b);
            if(icon&&key.path){CGRect box=CGPathGetBoundingBox(key.path);
                icon.frame=centeredGlyphFrame(CGPointMake(CGRectGetMidX(box),CGRectGetMidY(box)),MIN(box.size.width,box.size.height)*.5,b,iconScaleFor(p,PadDpad));
            }
        }
        // Only suppress built-in glyph siblings when the exact known interleaved structure matches.
        if(enabled&&mode==3&&children.count==34){
            BOOL matches=YES;
            for(int b=0;b<16;b++)if(children[2+b*2]!=shapes[b+2]||[children[3+b*2] isKindOfClass:CAShapeLayer.class]){matches=NO;break;}
            if(matches)for(int b=0;b<16;b++)if(symbolImage(b))children[3+b*2].hidden=YES;
        }
    }
    cameraGuide(v,group,p,enabled);
    [CATransaction commit];
}

@interface HUEditor : UIView
@property(nonatomic,weak)UIView *pad;
@property(nonatomic,copy)NSString *profile;
@property(nonatomic,strong)NSMutableDictionary *draft;
@property(nonatomic,strong)UIView *stage,*toolbar,*settings;
@property(nonatomic,strong)UIButton *selectButton;
@property(nonatomic,strong)UILabel *sizeLabel,*iconLabel,*opacityLabel,*guideLabel;
@property(nonatomic,strong)UISlider *sizeSlider,*iconSlider,*opacitySlider;
@property(nonatomic,strong)UISwitch *guideSwitch;
@property(nonatomic,strong)NSMutableDictionary<NSNumber*,UIButton*> *grips;
@property(nonatomic)int selected;
- (instancetype)initWithPad:(UIView*)pad;
- (void)refresh;
- (void)cancel;
@end

static UIButton *editorButton(NSString *s,id target,SEL sel){
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:s forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];b.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    b.backgroundColor=[UIColor colorWithWhite:.18 alpha:1];b.layer.cornerRadius=7;
    [b addTarget:target action:sel forControlEvents:UIControlEventTouchUpInside];return b;
}
@implementation HUEditor
- (instancetype)initWithPad:(UIView*)pad{
    if((self=[super initWithFrame:safeRect(pad)])){
        _pad=pad;_profile=[pose(pad) copy];_draft=[posePrefs(pad) mutableCopy];_selected=PadY;_grips=[NSMutableDictionary dictionary];
        self.backgroundColor=[UIColor colorWithWhite:.025 alpha:.95]; self.layer.cornerRadius=12;self.clipsToBounds=YES;
        _toolbar=[UIView new];[self addSubview:_toolbar];
        NSArray *buttons=@[editorButton(@"Cancel",self,@selector(cancel)),editorButton(@"Reset",self,@selector(resetDraft)),editorButton(@"Save / Lock",self,@selector(save))];
        for(UIButton *b in buttons)[_toolbar addSubview:b];
        _stage=[UIView new];_stage.backgroundColor=[UIColor colorWithWhite:.10 alpha:1];_stage.layer.borderColor=[UIColor colorWithWhite:.30 alpha:1].CGColor;_stage.layer.borderWidth=1;_stage.clipsToBounds=YES;[self addSubview:_stage];
        for(NSNumber *n in editableButtons()){
            int b=n.intValue;UIButton *grip=[UIButton buttonWithType:UIButtonTypeSystem];grip.tag=b;
            [grip setTitle:controlName(b) forState:UIControlStateNormal];
            grip.accessibilityLabel=controlName(b);
            if(b==PadDpad){
                [grip setTitle:@"" forState:UIControlStateNormal];
                for(int dir=PadLeft;dir<=PadDown;dir++){UIImageView *iv=[[UIImageView alloc]initWithImage:symbolImage(dir)];iv.tag=800+dir;iv.contentMode=UIViewContentModeScaleAspectFit;iv.userInteractionEnabled=NO;[grip addSubview:iv];}
            }
            if(b==PadStick){UIView *knob=[UIView new];knob.tag=703;knob.backgroundColor=[UIColor colorWithWhite:.08 alpha:.45];knob.layer.borderWidth=1;knob.layer.borderColor=[UIColor colorWithWhite:.65 alpha:.7].CGColor;knob.userInteractionEnabled=NO;[grip addSubview:knob];}
            UIImage *glyph=symbolImage(b);
            if(glyph){UIImageView *iv=[[UIImageView alloc]initWithImage:glyph];iv.tag=701;iv.contentMode=UIViewContentModeScaleAspectFit;iv.userInteractionEnabled=NO;[grip addSubview:iv];[grip setTitle:@"" forState:UIControlStateNormal];
                if(b!=PadStick&&b!=PadCamera){UILabel *badge=[UILabel new];badge.tag=702;badge.text=controlName(b);badge.textColor=UIColor.whiteColor;badge.textAlignment=NSTextAlignmentCenter;badge.userInteractionEnabled=NO;[grip addSubview:badge];}}[grip setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            grip.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightBold];grip.backgroundColor=[UIColor colorWithWhite:.18 alpha:1];
            grip.layer.borderWidth=1;grip.layer.borderColor=[UIColor colorWithWhite:.65 alpha:1].CGColor;
            [grip addTarget:self action:@selector(selectGrip:) forControlEvents:UIControlEventTouchUpInside];
            UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(drag:)];[grip addGestureRecognizer:pan];
            [_stage addSubview:grip];_grips[n]=grip;
        }
        _settings=[UIView new];[self addSubview:_settings];
        _selectButton=editorButton(@"Select",self,@selector(noop));_selectButton.showsMenuAsPrimaryAction=YES;[_settings addSubview:_selectButton];
        _sizeLabel=[UILabel new];_iconLabel=[UILabel new];_opacityLabel=[UILabel new];
        for(UILabel *l in @[_sizeLabel,_iconLabel,_opacityLabel]){l.font=[UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];l.textColor=UIColor.whiteColor;[_settings addSubview:l];}
        _sizeSlider=[UISlider new];_sizeSlider.minimumValue=.6;_sizeSlider.maximumValue=1.45;_sizeSlider.minimumTrackTintColor=[UIColor colorWithRed:.35 green:.8 blue:.8 alpha:1];
        _iconSlider=[UISlider new];_iconSlider.minimumValue=.5;_iconSlider.maximumValue=1.5;_iconSlider.minimumTrackTintColor=[UIColor colorWithRed:.35 green:.8 blue:.8 alpha:1];
        _sizeSlider.accessibilityLabel=@"Button size";_iconSlider.accessibilityLabel=@"Icon size";
        _opacitySlider=[UISlider new];_opacitySlider.minimumValue=.2;_opacitySlider.maximumValue=1;_opacitySlider.accessibilityLabel=@"Opacity";
        for(UISlider *s in @[_sizeSlider,_iconSlider,_opacitySlider]){[s addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];[_settings addSubview:s];}
        _guideSwitch=[UISwitch new];_guideSwitch.accessibilityLabel=@"Show camera guide";[_guideSwitch addTarget:self action:@selector(guideChanged:) forControlEvents:UIControlEventValueChanged];[_settings addSubview:_guideSwitch];
        _guideLabel=[UILabel new];_guideLabel.text=@"Show guide";_guideLabel.font=[UIFont systemFontOfSize:10 weight:UIFontWeightMedium];_guideLabel.textColor=UIColor.whiteColor;[_settings addSubview:_guideLabel];
        [self selectControl:PadY];
    }return self;
}
- (void)noop{}
- (void)layoutSubviews{
    [super layoutSubviews];
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height;
    _toolbar.frame=CGRectMake(8,4,w-16,34);
    CGFloat bw=(_toolbar.bounds.size.width-12)/3;
    for(NSUInteger i=0;i<_toolbar.subviews.count;i++)_toolbar.subviews[i].frame=CGRectMake(i*(bw+6),0,bw,34);
    CGFloat availH=MAX(60,h-138),availW=w-12;CGRect sr=safeRect(_pad);
    CGFloat ratio=sr.size.width/MAX(1,sr.size.height);
    CGFloat sw=MIN(availW,availH*ratio),sh=sw/MAX(.1,ratio);
    _stage.frame=CGRectMake((w-sw)/2,40+(availH-sh)/2,sw,sh);
    _settings.frame=CGRectMake(6,h-92,w-12,88);
    CGFloat lw=MIN(125,_settings.bounds.size.width*.29),right=_settings.bounds.size.width-lw-6;
    _selectButton.frame=CGRectMake(0,8,lw,36);
    _guideLabel.frame=CGRectMake(0,45,lw,13);
    _guideSwitch.transform=CGAffineTransformMakeScale(.72,.72);_guideSwitch.center=CGPointMake(lw*.35,72);
    CGFloat labelW=MIN(110,MAX(84,right*.43)),sliderX=lw+6+labelW;
    NSArray *labels=@[_sizeLabel,_iconLabel,_opacityLabel],*sliders=@[_sizeSlider,_iconSlider,_opacitySlider];
    for(int j=0;j<3;j++){
        ((UILabel*)labels[j]).frame=CGRectMake(lw+6,j*29+5,labelW,18);
        ((UISlider*)sliders[j]).frame=CGRectMake(sliderX,j*29,MAX(44,_settings.bounds.size.width-sliderX-3),28);
    }
    [self refresh];
}
- (void)selectControl:(int)b{
    _selected=b;_sizeSlider.value=scaleFor(_draft,b);_iconSlider.value=iconScaleFor(_draft,b);_opacitySlider.value=opacityFor(_draft,b);
    _iconSlider.enabled=symbol(b)!=nil||b==PadDpad;
    _guideSwitch.hidden=_guideLabel.hidden=(b!=PadCamera);_guideSwitch.on=guideEnabled(_draft);
    _guideSwitch.enabled=layoutMode(_pad)==1||layoutMode(_pad)==3;_guideLabel.text=_guideSwitch.enabled?@"Show guide":@"3D only";
    [_selectButton setTitle:[NSString stringWithFormat:@"%@ ▾",controlName(b)] forState:UIControlStateNormal];
    __weak HUEditor *weak=self;
    NSMutableArray *actions=[NSMutableArray array];
    for(NSNumber *n in editableButtons()){
        int i=n.intValue;[actions addObject:[UIAction actionWithTitle:controlName(i) image:nil identifier:nil handler:^(UIAction *a){(void)a;[weak selectControl:i];}]];
    }
    _selectButton.menu=[UIMenu menuWithTitle:_profile children:actions];
    [_stage bringSubviewToFront:_grips[@(b)]];[self refresh];
}
- (void)selectGrip:(UIButton*)sender{[self selectControl:(int)sender.tag];}
- (void)updateSelected:(NSString*)k value:(CGFloat)value{
    NSString *key=keyFor(_selected);NSMutableDictionary *d=[item(_draft,_selected) mutableCopy];d[k]=@(value);_draft[key]=[d copy];[self refresh];
}
- (void)sliderChanged:(UISlider*)s{[self updateSelected:s==_sizeSlider?@"s":s==_iconSlider?@"i":@"o" value:s.value];}
- (void)guideChanged:(UISwitch*)sender{if(_selected==PadCamera)[self updateSelected:@"g" value:sender.on?1:0];}
- (void)drag:(UIPanGestureRecognizer*)pan{
    if(CGRectIsEmpty(_stage.bounds))return;
    int b=(int)pan.view.tag;if(pan.state==UIGestureRecognizerStateBegan)[self selectControl:b];
    CGPoint pt=[pan locationInView:_stage];CGFloat w=_stage.bounds.size.width,h=_stage.bounds.size.height;
    if(w<=0||h<=0)return;
    NSMutableDictionary *d=[item(_draft,b) mutableCopy];d[@"x"]=@(clamp(pt.x/w,0,1));d[@"y"]=@(clamp(pt.y/h,0,1));_draft[keyFor(b)]=[d copy];[self refresh];
}
- (void)refresh{
    if(!_pad||CGRectIsEmpty(_stage.bounds))return;
    CGRect sr=safeRect(_pad);CGFloat factor=_stage.bounds.size.width/MAX(1,sr.size.width);
    for(NSNumber *n in editableButtons()){
        int b=n.intValue;UIButton *grip=_grips[n];CGPoint pt=normalized(_pad,b,_draft);
        CGFloat r=MAX(10,radius(_pad,b,_draft)*factor);
        grip.bounds=CGRectMake(0,0,r*2,r*2);
        grip.center=CGPointMake(pt.x*_stage.bounds.size.width,pt.y*_stage.bounds.size.height);
        grip.layer.cornerRadius=r;
        grip.layer.borderColor=(b==_selected?[UIColor colorWithRed:.35 green:.9 blue:.85 alpha:1]:[UIColor colorWithWhite:.65 alpha:1]).CGColor;
        grip.layer.borderWidth=b==_selected?2:1;
        grip.backgroundColor=[UIColor colorWithWhite:.25 alpha:1];
        grip.alpha=((b==PadCamera&&!guideEnabled(_draft))||(b==PadCombo&&comboMode()==HUComboOff))&&b!=_selected?.35:MAX(.20,opacityFor(_draft,b));
        grip.titleLabel.font=[UIFont systemFontOfSize:clamp(r*.55,8,15) weight:UIFontWeightBold];
        UIView *iv=[grip viewWithTag:701];if(iv){
            CGFloat extent=r;
            if(b==PadStick){
                extent=MIN(r,oldKnobR(_pad,sel_registerName("stickKnobR"))*scaleFor(_draft,b)*factor);
                UIView *knob=[grip viewWithTag:703];knob.frame=CGRectMake(r-extent,r-extent,2*extent,2*extent);knob.layer.cornerRadius=extent;
            }
            if(layoutMode(_pad)!=3&&(b==PadPlus||b==PadMinus))
                extent=MIN(r,CGRectGetHeight(oldPill(_pad,sel_registerName("pillRect:"),b))*.5*scaleFor(_draft,b)*factor);
            iv.frame=centeredGlyphFrame(CGPointMake(r,r),extent,b,iconScaleFor(_draft,b));
        }
        UILabel *badge=(UILabel*)[grip viewWithTag:702];if(badge){
            CGFloat fs=clamp(r*.32,6,12),h=fs*1.35,w=MAX(h,fs*(controlName(b).length+.65));
            badge.font=[UIFont systemFontOfSize:fs weight:UIFontWeightSemibold];
            badge.frame=CGRectMake(r*1.72-w/2,r*1.76-h/2,w,h);
            badge.clipsToBounds=YES;badge.layer.cornerRadius=h*.23;
            badge.backgroundColor=[UIColor colorWithWhite:.07 alpha:.9];
            badge.layer.borderColor=[UIColor colorWithWhite:.78 alpha:.85].CGColor;badge.layer.borderWidth=.65;
        }
        if(b==PadDpad)for(int dir=PadLeft;dir<=PadDown;dir++){
            CGPoint c=CGPointMake(r,r);
            if(dir==PadLeft)c.x-=r*.56;else if(dir==PadRight)c.x+=r*.56;
            else if(dir==PadUp)c.y-=r*.56;else c.y+=r*.56;
            [grip viewWithTag:800+dir].frame=centeredGlyphFrame(c,r*.39,dir,iconScaleFor(_draft,PadDpad));
        }
    }
    _sizeLabel.text=[NSString stringWithFormat:@"Button %d%%",(int)round(scaleFor(_draft,_selected)*100)];
    _iconLabel.text=_iconSlider.enabled?[NSString stringWithFormat:@"Icon %d%%",(int)round(iconScaleFor(_draft,_selected)*100)]:@"No glyph";
    _opacityLabel.text=[NSString stringWithFormat:@"Opacity %d%%",(int)round(opacityFor(_draft,_selected)*100)];
}
- (void)resetDraft{[_draft removeAllObjects];[self selectControl:_selected];}
- (void)save{setPosePrefs(_profile,_draft);[self close];}
- (void)cancel{[self close];}
- (void)close{
    UIView *v=_pad;if(v){resetPad(v);objc_setAssociatedObject(v,&editorKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);[v setNeedsLayout];}
    [self removeFromSuperview];
}
@end

static void openEditor(UIView *pad){
    if(!pad.window||!active(pad)||layoutMode(pad)==2||objc_getAssociatedObject(pad,&editorKey))return;
    resetPad(pad);
    HUEditor *editor=[[HUEditor alloc]initWithPad:pad];
    objc_setAssociatedObject(pad,&editorKey,editor,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [pad addSubview:editor];[pad setNeedsLayout];
}
// Compose with the native gear's menu instead of replacing its settings or gesture.
// Its existing uncached deferred children remain intact and update on every opening.
static void addEditorMenu(UIView *pad){
    static NSString *const sectionID=@"org.hyruleunbound.controller-editor";
    Class gearClass=NSClassFromString(@"DmMenuButton");
    if(!gearClass)return;
    UIButton *gear=nil;
    for(UIView *child in pad.subviews){
        if([child isKindOfClass:gearClass]&&[child isKindOfClass:UIButton.class]){gear=(UIButton *)child;break;}
    }
    UIMenu *native=gear.menu;if(!native)return;
    for(UIMenuElement *child in native.children){
        if([child isKindOfClass:UIMenu.class]&&[((UIMenu *)child).identifier isEqualToString:sectionID])return;
    }
    __weak UIView *weakPad=pad;
    UIDeferredMenuElement *deferred=[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)){
        UIView *current=weakPad;
        BOOL enabled=current&&active(current)&&layoutMode(current)!=2&&!objc_getAssociatedObject(current,&editorKey);
        UIAction *action=[UIAction actionWithTitle:@"Edit Layout" image:[UIImage systemImageNamed:@"slider.horizontal.3"]
            identifier:@"org.hyruleunbound.edit-layout" handler:^(UIAction *a){
                (void)a;
                // Let UIKit close the context menu before showing the editor.
                dispatch_async(dispatch_get_main_queue(),^{UIView *target=weakPad;if(target)openEditor(target);});
            }];
        if(!enabled)action.attributes=UIMenuElementAttributesDisabled;
        BOOL canInput=enabled&&current&&inputHooksReady&&nativeOwner(current)!=nil&&!padOff(current);
        UIAction *lock=[UIAction actionWithTitle:@"ZL Target Lock" image:[UIImage systemImageNamed:@"lock.shield"] identifier:@"org.hyruleunbound.zl-lock" handler:^(UIAction *a){
            (void)a;UIView *target=weakPad;if(!target)return;
            [NSUserDefaults.standardUserDefaults setBool:!lockEnabled() forKey:zlLockPref];resetPad(target);[target setNeedsLayout];
        }];
        lock.state=lockEnabled()?UIMenuElementStateOn:UIMenuElementStateOff;
        if(!canInput)lock.attributes=UIMenuElementAttributesDisabled;
        NSMutableArray *modes=[NSMutableArray array];
        NSArray *names=comboNames();
        for(NSInteger i=0;i<names.count;i++){
            NSInteger choice=i;
            UIAction *mode=[UIAction actionWithTitle:names[i] image:nil identifier:nil handler:^(UIAction *a){
                (void)a;UIView *target=weakPad;if(!target)return;
                [NSUserDefaults.standardUserDefaults setInteger:choice forKey:comboPref];resetPad(target);[target setNeedsLayout];
            }];
            mode.state=comboMode()==choice?UIMenuElementStateOn:UIMenuElementStateOff;
            if(!canInput)mode.attributes=UIMenuElementAttributesDisabled;
            [modes addObject:mode];
        }
        UIMenu *combo=[UIMenu menuWithTitle:@"Shield Combo" image:[UIImage systemImageNamed:@"shield.lefthalf.filled"] identifier:@"org.hyruleunbound.combo-mode" options:UIMenuOptionsSingleSelection children:modes];
        completion(@[action,lock,combo]);
    }];
    UIMenu *section=[UIMenu menuWithTitle:@"" image:nil identifier:sectionID options:UIMenuOptionsDisplayInline children:@[deferred]];
    gear.menu=[native menuByReplacingChildren:[@[section] arrayByAddingObjectsFromArray:native.children]];
}
static void layout(id v,SEL s){
    oldLayout(v,s);UIView *pad=v;decorate(pad);layoutCombo(pad);
    addEditorMenu(pad);
    HUEditor *editor=objc_getAssociatedObject(pad,&editorKey);
    BOOL enabled=active(pad)&&layoutMode(pad)!=2;
    if(editor&&(!enabled||![editor.profile isEqual:pose(pad)])){[editor cancel];editor=nil;}
    if(editor){editor.frame=safeRect(pad);[pad bringSubviewToFront:editor];}
    else if(inputHooksReady){Class gearClass=NSClassFromString(@"DmMenuButton");for(UIView *view in [pad.subviews copy])if([view isKindOfClass:gearClass])[pad bringSubviewToFront:view];}
}

static BOOL signature(Class c,const char *name,const char *ret,unsigned argc){
    Method m=class_getInstanceMethod(c,sel_registerName(name));if(!m||method_getNumberOfArguments(m)!=argc)return NO;
    char *actual=method_copyReturnType(m);BOOL okay=actual&&strcmp(actual,ret)==0;free(actual);return okay;
}
static Ivar safeBitsIvar(Class c,const char *name){Ivar i=class_getInstanceVariable(c,name);if(!i)return NULL;const char *t=ivar_getTypeEncoding(i);ptrdiff_t o=ivar_getOffset(i);return t&&strcmp(t,@encode(uint64_t))==0&&o>=0&&(size_t)o+sizeof(uint64_t)<=class_getInstanceSize(c)?i:NULL;}
static Ivar verifiedField(Class c,const char *name,const char *type,size_t bytes){
    Ivar i=class_getInstanceVariable(c,name);if(!i)return NULL;
    const char *t=ivar_getTypeEncoding(i);ptrdiff_t o=ivar_getOffset(i);
    return t&&strcmp(t,type)==0&&o>=0&&(size_t)o+bytes<=class_getInstanceSize(c)?i:NULL;
}
static BOOL ownTouchMethod(Class c,const char *name){
    Method m=class_getInstanceMethod(c,sel_registerName(name));
    if(!m||!signature(c,name,@encode(void),4))return NO;
    char *arg1=method_copyArgumentType(m,2),*arg2=method_copyArgumentType(m,3);
    BOOL okay=arg1&&arg1[0]=='@'&&arg2&&arg2[0]=='@';free(arg1);free(arg2);return okay;
}
static void install(unsigned retries){
    if(installed)return;Class c=NSClassFromString(@"DmGamepad");
    if(!c){if(retries)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{install(retries-1);});return;}
    const char *points[]={"dropCenter:","facePos:","clickCenter:","stickHome","dpadCenter","faceCenter"};
    for(int i=0;i<6;i++)if(!signature(c,points[i],@encode(CGPoint),i<3?3:2))return;
    const char *metrics[]={"u","faceR","faceGap","dpadR","stickR:","stickKnobR","dropR:"};
    for(int i=0;i<7;i++)if(!signature(c,metrics[i],@encode(CGFloat),(i==4||i==6)?3:2))return;
    if(!signature(c,"safe",@encode(CGRect),2)||!signature(c,"pillRect:",@encode(CGRect),3)||!signature(c,"layoutSubviews",@encode(void),2)||!signature(c,"reset",@encode(void),2)||!signature(c,"padLayout",@encode(int),2)||!signature(c,"btnAt:",@encode(int),3)||!signature(c,"buttonDistance:point:",@encode(CGFloat),4))return;
#define HOOK(name,fn,old) do{Method m=class_getInstanceMethod(c,sel_registerName(name));old=(__typeof__(old))method_getImplementation(m);method_setImplementation(m,(IMP)fn);}while(0)
    HOOK("dropCenter:",drop,oldDrop);HOOK("facePos:",face,oldFace);HOOK("clickCenter:",click,oldClick);
    HOOK("stickHome",stick,oldStick);HOOK("dpadCenter",dpad,oldDpad);HOOK("faceCenter",center,oldCenter);
    HOOK("pillRect:",pill,oldPill);HOOK("dropR:",dropR,oldDropR);HOOK("stickR:",stickR,oldStickR);HOOK("dpadR",dpadR,oldDpadR);HOOK("stickKnobR",knobR,oldKnobR);
    HOOK("buttonDistance:point:",distanceFor,oldDistance);HOOK("btnAt:",btnAt,oldBtnAt);
    Method am=class_getInstanceMethod(c,sel_registerName("arrange:"));
    if(am&&signature(c,"arrange:",@encode(void),3)){
        char *arg=method_copyArgumentType(am,2);
        BOOL exact=arg&&strcmp(arg,@encode(HULayout))==0;free(arg);
        if(exact){HOOK("arrange:",arrange,oldArrange);}
    }
    if(signature(c,"mobileCenter:",@encode(CGPoint),3)&&signature(c,"mobileRadius:",@encode(CGFloat),3)){
        HOOK("mobileCenter:",mobileCenter,oldMobileCenter);HOOK("mobileRadius:",mobileRadius,oldMobileRadius);
    }
    buttonBitsIvar=safeBitsIvar(c,"_btnBits");faceBitsIvar=safeBitsIvar(c,"_faceBits");
    ownerIvar=verifiedField(c,"_owner","@\"NSMapTable\"",sizeof(void*));
    padOffIvar=verifiedField(c,"_padOff",@encode(BOOL),sizeof(BOOL));
    if(ownerIvar&&padOffIvar&&buttonBitsIvar&&faceBitsIvar&&signature(c,"recompute",@encode(void),2)&&signature(c,"reset",@encode(void),2)&&signature(c,"refresh",@encode(void),2)&&
        ownTouchMethod(c,"touchesBegan:withEvent:")&&ownTouchMethod(c,"touchesMoved:withEvent:")&&ownTouchMethod(c,"touchesEnded:withEvent:")&&ownTouchMethod(c,"touchesCancelled:withEvent:")){
        HOOK("recompute",recomputeHook,oldRecompute);HOOK("reset",resetHook,oldReset);
        HOOK("touchesBegan:withEvent:",inputBegan,oldBegan);HOOK("touchesMoved:withEvent:",inputMoved,oldMoved);
        HOOK("touchesEnded:withEvent:",inputEnded,oldEnded);HOOK("touchesCancelled:withEvent:",inputCancelled,oldCancelled);
        inputHooksReady=YES;
    }
    if(buttonBitsIvar&&signature(c,"refresh",@encode(void),2)){HOOK("refresh",refreshHook,oldRefresh);}
    HOOK("layoutSubviews",layout,oldLayout);
#undef HOOK
    installed=YES;NSLog(@"[Hyrule Unbound] action icon editor v7 loaded; DM_DS_SKIN=0 required");
}
__attribute__((constructor)) static void start(void){dispatch_async(dispatch_get_main_queue(),^{install(120);});}

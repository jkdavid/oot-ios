// Hyrule Unbound controller editor, MIT. Targets MIT DmGamepad c742f96615d9.
// No game assets, game executable changes, networking or save access.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

enum { PadA=0,PadB,PadX,PadY,PadLS,PadRS,PadL,PadR,PadZL,PadZR,PadPlus,PadMinus,PadLeft,PadUp,PadRight,PadDown,PadStick,PadDpad,PadCount };
typedef struct { CGRect game,controls; BOOL separated,topSafeOnly,customPicture,folded; CGFloat foldTop; } HULayout;
static CGPoint (*oldDrop)(id,SEL,int),(*oldFace)(id,SEL,int),(*oldClick)(id,SEL,int);
static CGPoint (*oldStick)(id,SEL),(*oldDpad)(id,SEL),(*oldCenter)(id,SEL);
static CGRect (*oldPill)(id,SEL,int);
static CGFloat (*oldDropR)(id,SEL,int),(*oldStickR)(id,SEL,int),(*oldDpadR)(id,SEL),(*oldKnobR)(id,SEL);
static CGFloat (*oldDistance)(id,SEL,int,CGPoint);
static int (*oldBtnAt)(id,SEL,CGPoint);
static void (*oldLayout)(id,SEL),(*oldArrange)(id,SEL,HULayout);
static BOOL installed=NO;
static char poseKey,editorKey;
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
    static NSArray *names; if(!names)names=@[@"A",@"B",@"X",@"Y",@"L3",@"R3",@"L",@"R",@"ZL",@"ZR",@"+",@"−",@"←",@"↑",@"→",@"↓",@"Move",@"D-pad"];
    return b>=0&&b<PadCount?names[b]:@"?";
}
static NSArray<NSNumber *> *editableButtons(void){return @[@(PadStick),@(PadDpad),@0,@1,@2,@3,@6,@7,@8,@9,@10,@11,@4,@5];}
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
static CGFloat opacityFor(NSDictionary *p,int b){return val(p,b,@"o",.95,.2,1);}
static CGPoint normDefault(id v,int b){
    CGRect r=safeRect(v);CGFloat u=metric(v,"u"),g=metric(v,"faceGap");
    CGFloat cx=clamp(.82, (g+27*u+6)/r.size.width,1-(g+27*u+6)/r.size.width);
    CGFloat cy=clamp(.75, (g+27*u+6)/r.size.height,1-(g+27*u+6)/r.size.height);
    switch(b){
        case PadStick:return CGPointMake(.23,.76);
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
    if(b==PadDpad)return oldDpadR(v,sel_registerName("dpadR"));
    if(b==PadL||b==PadR||b==PadZL||b==PadZR)return oldDropR(v,sel_registerName("dropR:"),b);
    if(b==PadLS||b==PadRS)return 17*u;
    if(b==PadPlus||b==PadMinus)return 29*u;
    return metric(v,"faceR")*(b==PadY?1.15:1);
}
static CGFloat radius(id v,int b,NSDictionary *p){return baseRadius(v,b)*scaleFor(p,b);}
static CGPoint normalized(id v,int b,NSDictionary *p){
    CGPoint d=normDefault(v,b);CGRect r=safeRect(v);
    CGFloat rad=radius(v,b,p)+3;
    if(b>=PadL&&b<=PadZR)rad*=1.45;
    CGFloat mx=MIN(.45,rad/MAX(1,r.size.width)),my=MIN(.45,rad/MAX(1,r.size.height));
    return CGPointMake(clamp(val(p,b,@"x",d.x,0,1),mx,1-mx),clamp(val(p,b,@"y",d.y,0,1),my,1-my));
}
static CGPoint coord(id v,int b){CGRect r=safeRect(v);CGPoint n=normalized(v,b,posePrefs(v));return CGPointMake(r.origin.x+n.x*r.size.width,r.origin.y+n.y*r.size.height);}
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
static int idForLetter(NSString *s){for(int b=0;b<=PadMinus;b++)if([s isEqual:controlName(b)])return b;return -1;}
static void circle(CAShapeLayer *l,CGPoint c,CGFloat r){
    CGPathRef p=CGPathCreateWithEllipseInRect(CGRectMake(c.x-r,c.y-r,2*r,2*r),NULL);
    l.path=p;l.shadowPath=p;CGPathRelease(p);
}
static void decorate(UIView *v){
    BOOL enabled=active(v);NSDictionary *p=enabled?posePrefs(v):@{};
    NSMutableArray<CATextLayer*> *labels=[NSMutableArray array];collectLabels(v.layer,labels,0);
    CGFloat u=enabled?metric(v,"u"):1; CALayer *group=nil;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(CATextLayer *label in labels){
        NSString *letter=(NSString*)label.string;int b=idForLetter(letter);
        if(b<0||![label.superlayer isKindOfClass:CAShapeLayer.class])continue;
        CAShapeLayer *key=(CAShapeLayer*)label.superlayer;
        if(b==PadA)group=key.superlayer;
        CALayer *icon=nil;
        for(CALayer *l in key.sublayers)if([l.name isEqual:@"HUActionIcon"]){icon=l;break;}
        if(!enabled){[icon removeFromSuperlayer];key.opacity=1;continue;}
        key.opacity=opacityFor(p,b);
        CGPoint c=CGPointMake(CGRectGetMidX(label.frame),CGRectGetMidY(label.frame));CGFloat k=scaleFor(p,b);
        if(b<=PadY||b==PadLS||b==PadRS)circle(key,c,radius(v,b,p));
        if(!symbol(letter)){label.fontSize*=k;continue;}
        if(!icon){icon=[CALayer layer];icon.name=@"HUActionIcon";icon.contents=(__bridge id)symbolImage(letter).CGImage;icon.contentsGravity=kCAGravityResizeAspect;[key insertSublayer:icon below:label];}
        CGFloat size=(b==PadY?33:26)*u*k;
        icon.frame=CGRectMake(c.x-size/2,c.y-size*.65,size,size);
        label.fontSize=10*u*k;label.frame=CGRectMake(c.x-15*u*k,c.y+11*u*k,30*u*k,14*u*k);
    }
    // Validate the known public-source layer ordering before applying group opacity.
    NSArray<CALayer*> *layers=group.sublayers;
    if(layers.count==18){
        BOOL valid=YES;for(CALayer *l in layers)if(![l isKindOfClass:CAShapeLayer.class]){valid=NO;break;}
        if(valid){
            layers[0].opacity=layers[1].opacity=enabled?opacityFor(p,PadStick):1;
            for(int i=14;i<18;i++)layers[i].opacity=enabled?opacityFor(p,PadDpad):1;
        }
    }
    [CATransaction commit];
}

@interface HUEditor : UIView
@property(nonatomic,weak)UIView *pad;
@property(nonatomic,copy)NSString *profile;
@property(nonatomic,strong)NSMutableDictionary *draft;
@property(nonatomic,strong)UIView *stage,*toolbar,*settings;
@property(nonatomic,strong)UIButton *selectButton;
@property(nonatomic,strong)UILabel *sizeLabel,*opacityLabel;
@property(nonatomic,strong)UISlider *sizeSlider,*opacitySlider;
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
            [grip setTitle:controlName(b) forState:UIControlStateNormal];[grip setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            grip.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightBold];grip.backgroundColor=[UIColor colorWithWhite:.18 alpha:1];
            grip.layer.borderWidth=1;grip.layer.borderColor=[UIColor colorWithWhite:.65 alpha:1].CGColor;
            [grip addTarget:self action:@selector(selectGrip:) forControlEvents:UIControlEventTouchUpInside];
            UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(drag:)];[grip addGestureRecognizer:pan];
            [_stage addSubview:grip];_grips[n]=grip;
        }
        _settings=[UIView new];[self addSubview:_settings];
        _selectButton=editorButton(@"Select",self,@selector(noop));_selectButton.showsMenuAsPrimaryAction=YES;[_settings addSubview:_selectButton];
        _sizeLabel=[UILabel new];_opacityLabel=[UILabel new];
        for(UILabel *l in @[_sizeLabel,_opacityLabel]){l.font=[UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];l.textColor=UIColor.whiteColor;[_settings addSubview:l];}
        _sizeSlider=[UISlider new];_sizeSlider.minimumValue=.6;_sizeSlider.maximumValue=1.45;_sizeSlider.minimumTrackTintColor=[UIColor colorWithRed:.35 green:.8 blue:.8 alpha:1];
        _opacitySlider=[UISlider new];_opacitySlider.minimumValue=.2;_opacitySlider.maximumValue=1;
        for(UISlider *s in @[_sizeSlider,_opacitySlider]){[s addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];[_settings addSubview:s];}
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
    CGFloat availH=MAX(80,h-114),availW=w-12;CGRect sr=safeRect(_pad);
    CGFloat ratio=sr.size.width/MAX(1,sr.size.height);
    CGFloat sw=MIN(availW,availH*ratio),sh=sw/MAX(.1,ratio);
    _stage.frame=CGRectMake((w-sw)/2,40+(availH-sh)/2,sw,sh);
    _settings.frame=CGRectMake(6,h-70,w-12,66);
    CGFloat lw=MIN(125,_settings.bounds.size.width*.29),right=_settings.bounds.size.width-lw-6;
    _selectButton.frame=CGRectMake(0,9,lw,46);
    _sizeLabel.frame=CGRectMake(lw+6,0,82,14);
    _sizeSlider.frame=CGRectMake(lw+86,0,MAX(44,right-80),28);
    _opacityLabel.frame=CGRectMake(lw+6,32,82,14);
    _opacitySlider.frame=CGRectMake(lw+86,27,MAX(44,right-80),28);
    [self refresh];
}
- (void)selectControl:(int)b{
    _selected=b;_sizeSlider.value=scaleFor(_draft,b);_opacitySlider.value=opacityFor(_draft,b);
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
- (void)sliderChanged:(UISlider*)s{[self updateSelected:s==_sizeSlider?@"s":@"o" value:s.value];}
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
        grip.backgroundColor=[UIColor colorWithWhite:.25 alpha:MAX(.25,opacityFor(_draft,b))];
        grip.titleLabel.font=[UIFont systemFontOfSize:clamp(r*.55,8,15) weight:UIFontWeightBold];
    }
    _sizeLabel.text=[NSString stringWithFormat:@"Size %d%%",(int)round(scaleFor(_draft,_selected)*100)];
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
            identifier:@"org.hyruleunbound.edit-layout" discoverabilityTitle:nil
            attributes:enabled?0:UIMenuElementAttributesDisabled state:UIMenuElementStateOff handler:^(UIAction *a){
                (void)a;
                // Let UIKit close the context menu before showing the editor.
                dispatch_async(dispatch_get_main_queue(),^{UIView *target=weakPad;if(target)openEditor(target);});
            }];
        completion(@[action]);
    }];
    UIMenu *section=[UIMenu menuWithTitle:@"" image:nil identifier:sectionID options:UIMenuOptionsDisplayInline children:@[deferred]];
    gear.menu=[native menuByReplacingChildren:[@[section] arrayByAddingObjectsFromArray:native.children]];
}
static void layout(id v,SEL s){
    oldLayout(v,s);UIView *pad=v;decorate(pad);
    addEditorMenu(pad);
    HUEditor *editor=objc_getAssociatedObject(pad,&editorKey);
    BOOL enabled=active(pad)&&layoutMode(pad)!=2;
    if(editor&&(!enabled||![editor.profile isEqual:pose(pad)])){[editor cancel];editor=nil;}
    if(editor){editor.frame=safeRect(pad);[pad bringSubviewToFront:editor];}
}

static BOOL signature(Class c,const char *name,const char *ret,unsigned argc){
    Method m=class_getInstanceMethod(c,sel_registerName(name));if(!m||method_getNumberOfArguments(m)!=argc)return NO;
    char *actual=method_copyReturnType(m);BOOL okay=actual&&strcmp(actual,ret)==0;free(actual);return okay;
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
    HOOK("layoutSubviews",layout,oldLayout);
#undef HOOK
    installed=YES;NSLog(@"[Hyrule Unbound] gear-menu controller editor v3 loaded; DM_DS_SKIN=0 required");
}
__attribute__((constructor)) static void start(void){dispatch_async(dispatch_get_main_queue(),^{install(120);});}

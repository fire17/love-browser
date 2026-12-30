// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// Native presentation only. Command tags and navigation belong to Love.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CommonCrypto/CommonDigest.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
static NSString *profile;
static NSInteger theme;
static __weak NSView *backdrop;
static NSRect contentArea;
// Background inspection always starts with prohibited activation, no key window,
// and a private test profile. Ordering below ordinary apps does not activate us.
bool LBShowBehind(NSWindow *w) {
    if(NSApp.activationPolicy!=NSApplicationActivationPolicyProhibited || NSApp.active) return false;
    w.ignoresMouseEvents=YES;
    w.level=NSNormalWindowLevel-1;
    w.animationBehavior=NSWindowAnimationBehaviorNone;
    [w orderWindow:NSWindowBelow relativeTo:0];
    return !NSApp.active && !w.keyWindow;
}
static BOOL privacy;
static __weak NSWindow *mainWindow;
static BOOL dark(void) {
    return [[NSAppearance.currentDrawingAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua,NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua];
}
static NSColor *rgb(int v) { return [NSColor colorWithSRGBRed:(v>>16)/255. green:((v>>8)&255)/255. blue:(v&255)/255. alpha:1]; }
static NSImage *symbol(NSString *key, CGFloat size) {
    return [[NSImage imageWithSystemSymbolName:key accessibilityDescription:nil] imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium]];
}
@interface LBWash : NSView @end
@implementation LBWash
- (void)drawRect:(NSRect)r {
    BOOL night=dark();
    NSArray *cols=night ? @[rgb(0x27283e),rgb(0x392d3c),rgb(0x373443)] : @[rgb(0xf4cfd5),rgb(0xe6def3),rgb(0xcedef5)];
    if (theme==1) cols=night ? @[rgb(0x203036),rgb(0x1b3831)] : @[rgb(0xccf0df),rgb(0xd4e6f6)];
    if (theme==2) cols=night ? @[rgb(0x35272f),rgb(0x3b2525)] : @[rgb(0xffe3c8),rgb(0xffcecb)];
    if (theme==3) cols=night ? @[rgb(0x242529),rgb(0x2c2d32)] : @[rgb(0xededee),rgb(0xdadee3)];
    if (privacy) cols=night ? @[rgb(0x332a54),rgb(0x212036)] : @[rgb(0xcfc9ff),rgb(0xb3c1ef)];
    [[[NSGradient alloc] initWithColors:cols] drawInRect:self.bounds angle:-56];
}
- (NSView *)hitTest:(NSPoint)p {return nil;}
@end
void LBDecorate(NSWindow *window,NSView *effect,NSString *dir,bool priv) {
    mainWindow=window; profile=dir.copy; privacy=priv;
    if (priv) {
        window.titleVisibility=NSWindowTitleVisible;
        if([NSProcessInfo.processInfo.environment[@"LOVE_MINI"] boolValue]){
            [window setContentSize:NSMakeSize(740,590)];[window center];window.level=NSFloatingWindowLevel;
        }
    }
    LBWash *wash=[[LBWash alloc] initWithFrame:effect.bounds];
    wash.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    backdrop=wash;
    window.backgroundColor=[NSColor colorWithName:@"Love Border" dynamicProvider:^NSColor *(NSAppearance *a){
        return [[a bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqual:NSAppearanceNameDarkAqua]?rgb(0x312d39):rgb(0xe6def3);
    }];
    [effect addSubview:wash];
}
NSImage *LBBadge(NSString *url, bool big) {
    static NSCache *cache;
    if (!cache) {cache=[NSCache new];cache.countLimit=256;}
    NSString *host=[NSURL URLWithString:url].host.lowercaseString ?: @"";
    if (!host.length) return symbol(@"house",big?20:14);
    NSString *key=[host stringByAppendingString:big?@"-L":@"-S"];
    NSImage *img=[cache objectForKey:key]; if(img) return img;
    unsigned char bytes[32]; CC_SHA256(host.UTF8String,(CC_LONG)strlen(host.UTF8String),bytes);
    CGFloat size=big?23:16;
    if (!privacy && profile.length) {
        NSMutableString *path=[NSMutableString stringWithFormat:@"%@/Icons/",profile];
        for (int i=0;i<32;i++) [path appendFormat:@"%02x",bytes[i]];
        img=[[NSImage alloc] initWithContentsOfFile:[path stringByAppendingString:@".png"]];
        img.size=NSMakeSize(size,size);
    }
    if (!img) {
        if([host hasPrefix:@"www."]) host=[host substringFromIndex:4];
        NSString *letter=host.length?[host substringWithRange:[host rangeOfComposedCharacterSequenceAtIndex:0]].uppercaseString:@"•";
        NSColor *ink=[NSColor colorWithHue:bytes[0]/255. saturation:.57 brightness:.72 alpha:1];
        img=[NSImage imageWithSize:NSMakeSize(size,size) flipped:NO drawingHandler:^BOOL(NSRect rect){
            [ink setFill]; [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:size*.29 yRadius:size*.29] fill];
            NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:size*.68 weight:NSFontWeightBold],NSForegroundColorAttributeName:NSColor.whiteColor};
            NSSize s=[letter sizeWithAttributes:attrs]; [letter drawAtPoint:NSMakePoint((size-s.width)*.5,(size-s.height)*.5) withAttributes:attrs]; return YES;
        }];
    }
    [cache setObject:img forKey:key]; return img;
}
void LBStyle(NSButton *b,int64_t role,bool chosen) {
    if(role==1) b.imagePosition=NSImageLeft;
    if(role==1||role==2)b.wantsLayer=YES; b.layer.cornerRadius=role==2?11:9;
    b.layer.backgroundColor=[NSColor colorWithWhite:1 alpha:role==1?.26:role==2?(chosen?.33:.17):0].CGColor;
    b.contentTintColor=(role==5||role==6) ? NSColor.tertiaryLabelColor : NSColor.labelColor;
    b.font=[NSFont systemFontOfSize:role==3?12:13 weight:chosen||role==3?NSFontWeightSemibold:NSFontWeightRegular];
    if (b.image.isTemplate) {
        b.image=[b.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:role==6?6:role==5?10:role==2?17:13 weight:NSFontWeightMedium]];
    }
}
static NSString *shortcut(NSMenuItem *i) {
    if(!i.keyEquivalent.length)return @"";
    NSUInteger f=i.keyEquivalentModifierMask;
    NSString *key=i.keyEquivalent.uppercaseString;
    key=@{@"\t":@"Tab",@"\x19":@"Tab",@"\x1b":@"esc",@"\uf700":@"↑",@"\uf701":@"↓",@"\uf702":@"←",@"\uf703":@"→"}[key] ?: key;
    return [NSString stringWithFormat:@"%@%@%@%@%@",f&NSEventModifierFlagControl?@"⌃":@"",f&NSEventModifierFlagOption?@"⌥":@"",f&NSEventModifierFlagShift?@"⇧":@"",f&NSEventModifierFlagCommand?@"⌘":@"",key];
}
@interface LBFlip : NSView @end
@implementation LBFlip
- (BOOL)isFlipped{return YES;}
@end
@interface LBPalette : LBFlip<NSTextFieldDelegate>
@property(weak) id target;
@property(weak) NSResponder *prior;
@property(strong) LBFlip *box;
@property(strong) NSTextField *entry;
@property(strong) NSMutableArray *source;
@property(strong) NSMutableArray *results;
@property(strong) NSArray *buttons;
@property(strong) NSTextField *foot;
@property(copy) NSString *initial;
@property NSInteger mode, commit, index, capacity;
@property BOOL edited;
- (void)filter;
- (void)close;
- (void)choose;
- (void)shift:(NSInteger)step;
@end
static LBPalette *panel;
static NSString *value;
static NSInteger lastMode;
static NSTextField *label(NSString *text,CGFloat size,BOOL bold) {
    NSTextField *t=[NSTextField labelWithString:text];
    t.font=[NSFont systemFontOfSize:size weight:bold?NSFontWeightMedium:NSFontWeightRegular];
    t.lineBreakMode=NSLineBreakByTruncatingTail; t.maximumNumberOfLines=1;
    t.textColor=bold?NSColor.labelColor:NSColor.secondaryLabelColor;return t;
}
static NSArray *item(NSString *title,NSString *subtitle,NSInteger kind,NSInteger tag,NSString *image) {
    return @[title,subtitle,@(kind),@(tag),image];
}
@implementation LBPalette
- (void)drawRect:(NSRect)r { [[NSColor colorWithWhite:.10 alpha:.19] setFill]; NSRectFillUsingOperation(r,NSCompositingOperationSourceOver); }
- (void)mouseDown:(NSEvent *)e {if(!NSPointInRect([self convertPoint:e.locationInWindow fromView:nil],self.box.frame)) [self close];}
- (void)close {
    NSWindow *w=self.window;
    if(!w)return;
    [w makeFirstResponder:self.prior?:w.contentView];
    [self removeFromSuperview]; if(panel==self)panel=nil;
}
- (void)build {
    self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    self.wantsLayer=YES;
    self.box=[LBFlip new]; self.box.wantsLayer=YES;
    [self addSubview:self.box];
    CALayer *l=self.box.layer;
    l.cornerRadius=19; l.masksToBounds=NO; l.borderColor=[NSColor colorWithWhite:1 alpha:.32].CGColor; l.borderWidth=1;
    l.shadowOpacity=.26; l.shadowOffset=CGSizeMake(0,-10); l.shadowRadius=24;
    l.backgroundColor=(dark()?rgb(0x302d38):rgb(0xfffbfc)).CGColor;
    NSImageView *glass=[NSImageView imageViewWithImage:symbol(self.mode==1?@"command":self.mode==3?@"star":@"magnifyingglass",19)];
    glass.frame=NSMakeRect(20,18,24,24); glass.contentTintColor=NSColor.secondaryLabelColor;
    [self.box addSubview:glass];
    self.entry=[NSTextField new]; self.entry.bezeled=NO; self.entry.drawsBackground=NO;
    self.entry.focusRingType=NSFocusRingTypeNone; self.entry.font=[NSFont systemFontOfSize:19 weight:NSFontWeightMedium];
    self.entry.usesSingleLineMode=YES; self.entry.cell.scrollable=YES;
    self.entry.placeholderString=self.mode==1?@"Search commands, tabs or spaces":self.mode==3?@"Add a favorite by address":@"Search or enter URL";
    self.entry.accessibilityLabel=self.entry.placeholderString;
    self.entry.delegate=self; self.entry.stringValue=self.mode==0?self.initial:@"";
    [self.box addSubview:self.entry];
    NSMutableArray *buttons=[NSMutableArray new];
    for(int j=0;j<7;j++){
        NSButton *button=[NSButton buttonWithTitle:@"" target:self action:@selector(clicked:)];
        button.bordered=NO; button.wantsLayer=YES; button.layer.cornerRadius=9; button.tag=j;
        button.focusRingType=NSFocusRingTypeNone;
        NSImageView *img=[NSImageView new]; [button addSubview:img];
        [button addSubview:label(@"",14,YES)];
        [button addSubview:label(@"",12,NO)];
        [self.box addSubview:button]; [buttons addObject:button];
    }
    self.buttons=buttons;
    self.foot=label(@"",11,NO); [self.box addSubview:self.foot];
    [self filter];
    [self.window makeFirstResponder:self.entry]; [self.entry selectText:nil];
}
- (void)setFrameSize:(NSSize)s { [super setFrameSize:s]; if(self.buttons)[self paint]; }
- (void)paint {
    NSRect area=NSIntersectionRect(contentArea,self.bounds);
    if(NSIsEmptyRect(area)) area=self.bounds;
    CGFloat w=MIN(642,NSWidth(area)-(NSWidth(area)<520?24:44));
    self.capacity=MIN(7,MAX(1,floor((NSHeight(area)-136)/42)));
    NSInteger count=MIN(self.capacity,self.results.count);
    CGFloat h=98+42*MAX(1,count);
    self.box.frame=NSMakeRect(NSMidX(area)-w*.5,NSMidY(area)-h*.5,w,h);
    self.entry.font=[NSFont systemFontOfSize:w<520?16:19 weight:NSFontWeightMedium];
    self.entry.frame=NSMakeRect(54,17,w-76,29);
    NSInteger first=MAX(0,self.index-self.capacity+1);
    for(NSInteger j=0;j<self.buttons.count;j++){
        NSButton *b=self.buttons[j]; b.hidden=j>=count;
        if(b.hidden)continue;
        NSArray *it=self.results[first+j]; NSInteger kind=[it[2] integerValue];
        b.frame=NSMakeRect(10,60+j*42,w-20,40);
        BOOL sel=self.index==j+first;
        b.layer.backgroundColor=[rgb(0xc06083) colorWithAlphaComponent:sel?.19:0].CGColor;
        NSImageView *img=b.subviews[0]; NSTextField *title=b.subviews[1], *detail=b.subviews[2];
        img.image=(kind==1||kind==3)?LBBadge(it[1],false):symbol(it[4],15);
        img.frame=NSMakeRect(11,11,18,18); img.contentTintColor=NSColor.secondaryLabelColor;
        title.stringValue=it[0]; detail.stringValue=(kind==1||kind==3)?[NSString stringWithFormat:@"%@  ·  %@",[NSURL URLWithString:it[1]].host?:@"Home",kind==1?@"Tab":@"History"]:it[1];
        detail.alignment=NSTextAlignmentRight; CGFloat width=MIN([detail fittingSize].width+8,w*.39);
        detail.frame=NSMakeRect(w-36-width,11,width,18);title.frame=NSMakeRect(42,10,w-92-width,20);
        b.accessibilityLabel=[NSString stringWithFormat:@"%@  %@",title.stringValue,detail.stringValue];
        b.accessibilitySelected=sel;
    }
    self.foot.stringValue=count?[NSString stringWithFormat:@"↑ ↓   Move       ↩   Open       esc   Dismiss                                     %ld of %ld",self.index+1,(long)self.results.count]:@"No matches    ·    Clear the search to see commands";
    if(w<520 && count) self.foot.stringValue=@"↑ ↓   Move       ↩   Open       esc   Dismiss";
    self.foot.frame=NSMakeRect(23,h-28,w-44,18);
}
- (void)filter {
    self.index=0; self.results=[NSMutableArray new];
    NSString *q=[[self.entry.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] copy];
    BOOL tab=[q hasPrefix:@"@"], action=[q hasPrefix:@">"];
    if(tab||action)q=[[q substringFromIndex:1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if(!self.edited && self.mode==0)q=@"";
    BOOL direct=!tab&&!action&&self.entry.stringValue.length;
    NSArray *go=item(self.entry.stringValue,self.mode==2?@"New tab":self.mode==3?@"Favorite":@"Go or search",0,self.commit,@"arrow.up.right");
    if(direct&&self.mode!=1)[self.results addObject:go];
    NSMutableArray *matches=[NSMutableArray new], *other=[NSMutableArray new];
    for(NSArray *x in self.source){
        NSInteger k=[x[2] integerValue];
        if((tab&&k!=1)||(action&&k!=4)||(self.mode==3&&k!=3))continue;
        NSString *name=x[0];
        if(q.length && ![name localizedCaseInsensitiveContainsString:q] && ![x[1] localizedCaseInsensitiveContainsString:q])continue;
        BOOL top=q.length?[name.lowercaseString hasPrefix:q.lowercaseString]:(self.mode==1?k==4:k!=4);
        [(top?matches:other) addObject:x];
    }
    [self.results addObjectsFromArray:matches]; [self.results addObjectsFromArray:other];
    if(direct&&self.mode==1)[self.results addObject:go];
    [self paint];
}
- (void)controlTextDidChange:(NSNotification *)note {self.edited=YES;[self filter];}
- (void)clicked:(NSButton *)button {self.index=MAX(0,self.index-self.capacity+1)+button.tag;[self choose];}
- (void)shift:(NSInteger)step {NSInteger n=self.results.count;if(n)self.index=(self.index+n+step)%n;[self paint];}
- (void)scrollWheel:(NSEvent *)e {if(e.scrollingDeltaY)[self shift:e.scrollingDeltaY>0?-1:1];}
- (BOOL)control:(NSControl *)c textView:(NSTextView *)t doCommandBySelector:(SEL)sel {
    if(sel==@selector(moveDown:)||sel==@selector(insertTab:)){[self shift:1];return YES;}
    if(sel==@selector(moveUp:)||sel==@selector(insertBacktab:)){[self shift:-1];return YES;}
    if(sel==@selector(cancelOperation:)){[self close];return YES;}
    if(sel==@selector(insertNewline:)||sel==@selector(insertNewlineIgnoringFieldEditor:)){[self choose];return YES;}
    return NO;
}
- (void)choose {
    if(self.index>=self.results.count)return;
    NSArray *x=self.results[self.index];
    NSInteger kind=[x[2] integerValue],tag=[x[3] integerValue];
    value=kind==3?x[1]:kind==0?self.entry.stringValue.copy:nil;
    lastMode=self.mode;
    if(kind==0||kind==3){
        if(NSEvent.modifierFlags&NSEventModifierFlagShift)lastMode=4;
        else if(NSEvent.modifierFlags&NSEventModifierFlagCommand)lastMode=2;
    }
    id target=self.target;[self close];
    NSMenuItem *sender=[NSMenuItem new];sender.tag=tag;
    [NSApp sendAction:NSSelectorFromString(@"fire:") to:target from:sender];
}
@end
void LBContentArea(double x,double y,double width,double height){
    NSRect next=NSMakeRect(x,y,MAX(1,width),MAX(1,height));
    if(NSEqualRects(next,contentArea))return;
    contentArea=next;
    if(panel.superview)[panel paint];
}
bool LBCentered(NSView *web){
    if(!panel.superview || NSApp.active || panel.window.keyWindow)return false;
    NSRect page=[web.superview convertRect:web.frame toView:panel];
    NSRect box=panel.box.frame;
    return fabs(NSMidX(box)-NSMidX(page))<=0.5 && fabs(NSMidY(box)-NSMidY(page))<=0.5 && NSContainsRect(page,box);
}
void LBHide(void){[panel close];}
bool LBVisible(void){return panel.superview!=nil;}
NSInteger LBMode(void){return lastMode;}
NSString *LBValue(void){NSString *s=value; value=nil;return s;}
void LBBegin(NSWindow *w,id target,NSInteger mode,NSString *url,NSInteger commit){
    LBHide();
    panel=[[LBPalette alloc] initWithFrame:w.contentView.bounds];
    panel.mode=mode;panel.commit=commit;panel.target=target;
    panel.prior=w.firstResponder;panel.initial=url.copy;
    panel.source=[NSMutableArray new];
}
void LBRow(NSString *name,NSString *detail,NSInteger kind,NSInteger tag){
    [panel.source addObject:item(name.length?name:detail,detail,kind,tag,kind==2?@"square.stack.3d.up":@"globe")];
}
void LBShow(void){
    NSDictionary *fav=@{@"New Tab":@"plus",@"Add Split View":@"rectangle.split.2x1",@"Pin or Unpin Tab":@"pin",@"Add to or Remove from Favorites":@"star",@"Library & Archive":@"books.vertical",@"New Space":@"square.stack.3d.up",@"Love Trace":@"waveform.path.ecg"};
    NSMutableArray *more=[NSMutableArray new];
    for(NSMenuItem *menu in NSApp.mainMenu.itemArray) for(NSMenuItem *m in menu.submenu.itemArray){
        if(m.target!=panel.target||m.action!=NSSelectorFromString(@"fire:")||[m.title isEqual:@"Command Bar"]||[m.title isEqual:@"Quit Love Browser"]||[m.title hasPrefix:@"Space "]||[m.title hasPrefix:@"Tab "])continue;
        NSArray *it=item(m.title,shortcut(m),4,m.tag,fav[m.title]?:@"command");
        [(fav[m.title]?panel.source:more) addObject:it];
    }
    [panel.source addObjectsFromArray:more];
    [mainWindow.contentView addSubview:panel positioned:NSWindowAbove relativeTo:nil];
    [mainWindow.effectiveAppearance performAsCurrentDrawingAppearance:^{[panel build];}];
}
void LBTestInput(NSString *query,NSInteger key) {
    panel.entry.stringValue=query;panel.edited=YES;[panel filter];
    if(key==1)[panel choose];else if(key==2)[panel close];else if(key==3)[panel shift:1];
}

static void saveData(NSWindow *w,NSData *data,NSString *ext) {
    if(!data || !w){NSBeep();return;}
    NSSavePanel *p=[NSSavePanel savePanel];
    p.allowedContentTypes=@[[ext isEqual:@"pdf"]?UTTypePDF:UTTypePNG];
    p.nameFieldStringValue=[@"Love Capture." stringByAppendingString:ext];
    [p beginSheetModalForWindow:w completionHandler:^(NSModalResponse result){
        if(result==NSModalResponseOK) {
            NSError *error;
            if(![data writeToURL:p.URL options:NSDataWritingAtomic error:&error]) [NSApp presentError:error];
        }
    }];
}
void LBUtility(WKWebView *view, NSInteger action) {
    if(action==1||action==2) {
        NSTask *t=[NSTask new];t.executableURL=NSBundle.mainBundle.executableURL;
        t.arguments=action==2?@[@"--private",@"--commands"]:@[@"--private"];
        if(action==2){NSMutableDictionary *env=NSProcessInfo.processInfo.environment.mutableCopy;env[@"LOVE_MINI"]=@"1"; t.environment=env;}
        NSError *error; if(![t launchAndReturnError:&error])[NSApp presentError:error];
    } else if(action==3) {
        NSAlert *alert=[NSAlert new];alert.messageText=privacy?@"Private browsing":@"Browser Settings";
        alert.informativeText=privacy?@"This window uses temporary storage. Files you save stay on your Mac.":@"Edit search and idle time in settings.json. Changes take effect on restart.";
        [alert addButtonWithTitle:@"Done"];if(!privacy)[alert addButtonWithTitle:@"Edit Settings…"];
        if([alert runModal]==NSAlertSecondButtonReturn) {
            NSURL *url=[NSURL fileURLWithPath:[profile stringByAppendingPathComponent:@"settings.json"]];
            [NSWorkspace.sharedWorkspace openURLs:@[url] withApplicationAtURL:[NSURL fileURLWithPath:@"/System/Applications/TextEdit.app"] configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
        }
    } else if(action==4) {
        BOOL night=[[mainWindow.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
        NSApp.appearance=[NSAppearance appearanceNamed:night?NSAppearanceNameAqua:NSAppearanceNameDarkAqua];
        [mainWindow.contentView setNeedsDisplay:YES];
        backdrop.needsDisplay=YES;
    } else if(action==8) {
        theme=(theme+1)%4;
        backdrop.needsDisplay=YES;
    } else if(action==5) {
        [[view printOperationWithPrintInfo:NSPrintInfo.sharedPrintInfo.copy] runOperation];
    } else if(action==6) {
        [view takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *img,NSError *error){
            if(error){[NSApp presentError:error];return;}
            NSData *png=[[NSBitmapImageRep imageRepWithData:img.TIFFRepresentation] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            saveData(view.window,png,@"png");
        }];
    } else if(action==7) {
        [view createPDFWithConfiguration:nil completionHandler:^(NSData *pdf,NSError *error){
            if(error) [NSApp presentError:error]; else saveData(view.window,pdf,@"pdf");
        }];
    }
}

// Keep tab actions inside this window. Do not export tab URLs to the pasteboard.
extern void LBMoveTab(int64_t source,int64_t dest);
static void dragTab(NSButton *button, SEL cmd, NSEvent *down) {
    NSInteger tag=button.tag;
    if (tag<1000000000000LL||tag>=2000000000000LL) {
        IMP imp=[NSButton instanceMethodForSelector:cmd];
        ((void(*)(id,SEL,NSEvent *))imp)(button,cmd,down);
        return;
    }
    if(down.modifierFlags&NSEventModifierFlagControl){
        [button rightMouseDown:down];return;
    }
    NSWindow *window=button.window;
    NSView *root=window.contentView;
    NSButton *over=nil;
    BOOL moving=NO;
    for (;;) {
        NSEvent *e=[window nextEventMatchingMask:NSEventMaskLeftMouseDragged|NSEventMaskLeftMouseUp];
        if(!e)break;
        NSPoint p=e.locationInWindow;
        if(!moving && hypot(p.x-down.locationInWindow.x,p.y-down.locationInWindow.y)>5){
            moving=YES;button.alphaValue=.45;[NSCursor.closedHandCursor push];
        }
        NSView *hit=[root hitTest:[root.superview convertPoint:p fromView:nil]];
        while(hit&&![hit isKindOfClass:button.class])hit=hit.superview;
        if(over!=hit){ [over highlight:NO];over=(NSButton *)hit;[over highlight:YES]; }
        if(e.type==NSEventTypeLeftMouseUp){
            if(moving && over && over!=button) LBMoveTab(button.tag,over.tag);
            else if(!moving && over==button)[button sendAction:button.action to:button.target];
            break;
        }
        [hit autoscroll:e];
    }
    [over highlight:NO];button.alphaValue=1;
    if(moving)[NSCursor pop];
}
void LBInstallDrag(Class c) {
    class_addMethod(c,@selector(mouseDown:),(IMP)dragTab,"v@:@");
}

// Local AppKit event injection, used only by --smoke in its own hidden window.
void LBDragTest(NSButton *a,NSButton *b) {
    NSPoint p=[a convertPoint:NSMakePoint(NSMidX(a.bounds),NSMidY(a.bounds)) toView:nil];
    NSPoint q=[b convertPoint:NSMakePoint(NSMidX(b.bounds),NSMidY(b.bounds)) toView:nil];
    NSEvent *(^mouse)(NSEventType,NSPoint)=^NSEvent *(NSEventType type,NSPoint at){
        return [NSEvent mouseEventWithType:type location:at modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:a.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    [NSApp postEvent:mouse(NSEventTypeLeftMouseUp,q) atStart:YES];
    [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged,q) atStart:YES];
    [a mouseDown:mouse(NSEventTypeLeftMouseDown,p)];
}

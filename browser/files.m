// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

// Native async adapters. All callbacks run on the main thread. WebKit retains
// control of HTTP, credentials, content and user gestures. No JavaScript shim.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <CoreServices/CoreServices.h>
#import <objc/runtime.h>
#import <sys/xattr.h>
#import <unistd.h>

extern void LoveTransferEvent(int64_t code);
static BOOL visible(WKWebView *view) {
    return view.window.isVisible && !view.hiddenOrHasHiddenAncestor && !view.window.attachedSheet;
}
static BOOL supported(NSURL *u) {
    NSString *s = u.scheme.lowercaseString;
    return [s isEqual:@"https"] || [s isEqual:@"http"] || [s isEqual:@"blob"];
}
static void failed(NSWindow *window, NSString *why) {
    LoveTransferEvent(8);
    if (!window.isVisible) return;
    NSAlert *a = [NSAlert new];
    a.messageText = @"Download stopped";
    a.informativeText = why;
    [a beginSheetModalForWindow:window completionHandler:nil];
}
static void pick(id self, SEL cmd, WKWebView *web, WKOpenPanelParameters *p, WKFrameInfo *frame,
                 void (^done)(NSArray<NSURL *> *)) {
    if (!visible(web)) { LoveTransferEvent(3); done(nil); return; }
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = p.allowsDirectories;
    panel.canChooseFiles = !p.allowsDirectories;
    panel.allowsMultipleSelection = p.allowsMultipleSelection;
    panel.prompt = @"Choose";
    NSString *sender = frame.securityOrigin.host;
    panel.message = sender.length ? [@"Share with " stringByAppendingString:sender] : @"Choose files to share with this page";
    LoveTransferEvent(1);
    [panel beginSheetModalForWindow:web.window completionHandler:^(NSModalResponse answer) {
        NSArray *urls = answer == NSModalResponseOK && web.window && !web.hiddenOrHasHiddenAncestor ? panel.URLs : nil;
        LoveTransferEvent(urls.count ? 2 : 3);
        done(urls);
    }];
}

static void media(id self, SEL cmd, WKWebView *web, WKSecurityOrigin *origin, WKFrameInfo *frame,
                  WKMediaCaptureType type, void (^done)(WKPermissionDecision)) {
    // WKPermissionDecisionPrompt asks WebKit to show its own origin-aware dialog.
    // No affirmative decision is synthesized, even after an earlier grant.
    BOOL ask = visible(web) && frame.isMainFrame;
    LoveTransferEvent(ask ? 9 : 10);
    done(ask ? WKPermissionDecisionPrompt : WKPermissionDecisionDeny);
}

static NSString *safeName(NSString *name) {
    NSString *leaf = name.lastPathComponent;
    if (!leaf.length || leaf.length > 160 || [leaf hasPrefix:@"."] || [leaf isEqual:@"/"]) return @"Download";
    NSMutableCharacterSet *unsafe = [NSCharacterSet.controlCharacterSet mutableCopy];
    [unsafe addCharactersInString:@":/\\"];
    return [[leaf componentsSeparatedByCharactersInSet:unsafe] componentsJoinedByString:@"_"];
}

static BOOL attachment(NSURLResponse *response) {
    if (![response isKindOfClass:NSHTTPURLResponse.class]) return NO;
    NSString *field = [(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"Content-Disposition"];
    NSString *kind = [[field componentsSeparatedByString:@";"].firstObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [kind.lowercaseString isEqual:@"attachment"];
}

static void decide(id self, SEL cmd, WKWebView *web, WKNavigationResponse *nav, void (^done)(WKNavigationResponsePolicy)) {
    if (nav.canShowMIMEType && !attachment(nav.response)) { done(WKNavigationResponsePolicyAllow); return; }
    BOOL allow = nav.isForMainFrame && visible(web) && supported(nav.response.URL);
    done(allow ? WKNavigationResponsePolicyDownload : WKNavigationResponsePolicyCancel);
}

// WKDownload requires a path that doesn't exist. Stage in a private replacement
// directory on the same volume. No partial download appears at the chosen URL.
@interface LoveTransfer : NSObject <WKDownloadDelegate>
@property(strong) NSURL *dest;
@property(strong) NSURL *stage;
@property(weak) NSWindow *window;
@property(weak) WKDownload *transfer;
@property NSInteger status;
- (void)handle:(id)sender;
@end

// The queue only exists in memory. Observing WebKit's progress avoids a timer,
// and the panel itself is not built until the user requests Downloads.
enum { Saving, Saved, Cancelled, Interrupted };
@class LoveTransfersPanel;
static LoveTransfersPanel *panel;
static NSMutableArray<LoveTransfer *> *recent;

@interface LoveDownloadList : NSView @end
@implementation LoveDownloadList
- (BOOL)isFlipped { return YES; }
@end

@interface LoveTransfersPanel : NSPanel
@property(strong) NSScrollView *list;
@property(strong) NSButton *clear;
- (void)refresh;
@end

@implementation LoveTransfersPanel
- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0,0,424,352)
                          styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskUtilityWindow
                            backing:NSBackingStoreBuffered defer:NO];
    if (!self) return nil;
    self.title = @"Downloads";
    self.releasedWhenClosed = NO;
    self.hidesOnDeactivate = NO;
    _list = [[NSScrollView alloc] initWithFrame:NSMakeRect(0,52,424,300)];
    _list.hasVerticalScroller = YES;
    _list.drawsBackground = NO;
    _list.documentView = [[LoveDownloadList alloc] initWithFrame:NSMakeRect(0,0,398,300)];
    [self.contentView addSubview:_list];
    _clear = [NSButton buttonWithTitle:@"Clear Finished" target:self action:@selector(clearFinished:)];
    _clear.frame = NSMakeRect(13,11,128,30);
    _clear.toolTip = @"Remove completed items from this list. Files stay on disk.";
    [self.contentView addSubview:_clear];
    NSButton *folder = [NSButton buttonWithTitle:@"Open Downloads Folder" target:self action:@selector(folder:)];
    folder.frame = NSMakeRect(217,11,194,30);
    [self.contentView addSubview:folder];
    [self center];
    return self;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if ((event.keyCode == 13 && (event.modifierFlags & NSEventModifierFlagCommand)) || event.keyCode == 53) {
        [self orderOut:nil]; return YES;
    }
    return [super performKeyEquivalent:event];
}
- (void)folder:(id)sender {
    NSURL *dir = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory inDomains:NSUserDomainMask].firstObject;
    if (dir) [NSWorkspace.sharedWorkspace openURL:dir];
}
- (void)clearFinished:(id)sender {
    for (LoveTransfer *item in recent.copy) if (item.status != Saving) [recent removeObject:item];
    [self refresh];
}
- (void)refresh {
    NSView *doc = self.list.documentView;
    doc.subviews = @[];
    doc.frame = NSMakeRect(0,0,398,MAX(300.0, 16.0 + 64.0 * recent.count));
    self.clear.enabled = NO;
    if (!recent.count) {
        NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"arrow.down.circle" accessibilityDescription:@"Downloads"]];
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:38 weight:NSFontWeightLight];
        icon.frame = NSMakeRect(175,99,74,50);
        icon.contentTintColor = NSColor.secondaryLabelColor;
        [doc addSubview:icon];
        NSTextField *empty = [NSTextField labelWithString:@"No downloads this session"];
        empty.frame = NSMakeRect(26,162,372,20);
        empty.alignment = NSTextAlignmentCenter;
        empty.textColor = NSColor.secondaryLabelColor;
        [doc addSubview:empty];
    }
    CGFloat y = 8;
    for (LoveTransfer *item in recent) {
        NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"doc" accessibilityDescription:@"File"]];
        icon.frame = NSMakeRect(16,y+14,28,32);
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:24 weight:NSFontWeightRegular];
        icon.contentTintColor = NSColor.controlAccentColor;
        [doc addSubview:icon];
        NSTextField *title = [NSTextField labelWithString:item.dest.lastPathComponent];
        title.frame = NSMakeRect(54,y+10,242,20);
        title.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
        title.cell.lineBreakMode = NSLineBreakByTruncatingMiddle;
        title.toolTip = item.dest.path;
        [doc addSubview:title];
        if (item.status == Saving) {
            NSProgressIndicator *bar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(56,y+33,233,10)];
            bar.style = NSProgressIndicatorStyleBar;
            bar.controlSize = NSControlSizeSmall;
            bar.observedProgress = item.transfer.progress;
            [doc addSubview:bar];
        } else {
            self.clear.enabled = YES;
            NSString *status = item.status == Saved ? @"Saved" : (item.status == Cancelled ? @"Canceled" : @"Interrupted");
            NSTextField *detail = [NSTextField labelWithString:status];
            detail.frame = NSMakeRect(54,y+32,242,18);
            detail.textColor = NSColor.secondaryLabelColor;
            detail.font = [NSFont systemFontOfSize:12];
            [doc addSubview:detail];
        }
        if (item.status == Saving || item.status == Saved) {
            NSButton *button = [NSButton buttonWithTitle:item.status == Saving ? @"Cancel" : @"Reveal"
                                                  target:item action:@selector(handle:)];
            button.frame = NSMakeRect(306,y+16,91,30);
            [doc addSubview:button];
        }
        NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(54,y+61,338,1)];
        line.boxType = NSBoxSeparator;
        [doc addSubview:line];
        y += 64;
    }
}
@end

void LoveRevealDownload(void) {
    if (!panel) panel = [LoveTransfersPanel new];
    [panel refresh];
    [panel makeKeyAndOrderFront:nil];
}

static void updateRecent(void) {
    NSUInteger completed = 0;
    for (LoveTransfer *item in recent.copy) {
        if (item.status != Saving && ++completed > 32) [recent removeObject:item];
    }
    [panel refresh];
}


static BOOL publish(NSURL *stage, NSURL *dest) {
    if (!stage || !dest) return NO;
    const char *path = stage.fileSystemRepresentation;
    if (getxattr(path, "com.apple.quarantine", NULL, 0, 0, XATTR_NOFOLLOW) <= 0) {
        NSDictionary *q = @{ (__bridge NSString *)kLSQuarantineTypeKey : (__bridge NSString *)kLSQuarantineTypeWebDownload };
        if (![stage setResourceValue:q forKey:NSURLQuarantinePropertiesKey error:nil]) return NO;
    }
    if (getxattr(path, "com.apple.quarantine", NULL, 0, 0, XATTR_NOFOLLOW) <= 0) return NO;
    return renamex_np(path, dest.fileSystemRepresentation, RENAME_EXCL) == 0;
}

@implementation LoveTransfer
- (void)discard {
    if (!_stage) return;
    unlink(_stage.fileSystemRepresentation);
    rmdir(_stage.URLByDeletingLastPathComponent.fileSystemRepresentation);
    _stage = nil;
}
- (void)dealloc { [self discard]; }
- (void)download:(WKDownload *)d decideDestinationUsingResponse:(NSURLResponse *)r suggestedFilename:(NSString *)name completionHandler:(void (^)(NSURL *))done {
    WKWebView *web = d.webView;
    if (!visible(web) || !supported(r.URL)) { LoveTransferEvent(7); done(nil); return; }
    self.window = web.window;
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.nameFieldStringValue = safeName(name);
    panel.extensionHidden = NO;
    panel.canSelectHiddenExtension = NO;
    NSString *site = r.URL.host ?: web.URL.host;
    panel.message = site.length ? [@"Download from " stringByAppendingString:site] : @"Save this download";
    panel.directoryURL = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory inDomains:NSUserDomainMask].firstObject;
    LoveTransferEvent(4);
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        NSURL *target = panel.URL;
        if (result != NSModalResponseOK || !target.isFileURL || !self.window.isVisible) {
            LoveTransferEvent(7); done(nil); return;
        }
        NSFileManager *fm = NSFileManager.defaultManager;
        if ([fm fileExistsAtPath:target.path]) {
            failed(self.window, @"Choose a new filename to keep the existing file intact."); done(nil); return;
        }
        NSURL *dir = [fm URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask appropriateForURL:target create:YES error:nil];
        if (!dir) { failed(self.window, @"Cannot prepare a temporary file on this volume."); done(nil); return; }
        self.stage = [dir URLByAppendingPathComponent:@"payload.download"];
        self.dest = target;
        self.transfer = d;
        if (!recent) recent = [NSMutableArray array];
        [recent insertObject:self atIndex:0];
        updateRecent();
        LoveTransferEvent(5);
        done(self.stage);
    }];
}
- (void)handle:(id)sender {
    if (self.status == Saved) {
        if ([NSFileManager.defaultManager fileExistsAtPath:self.dest.path]) {
            [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[self.dest]];
        } else {
            NSAlert *a = [NSAlert new];
            a.messageText = @"File moved or removed";
            [a beginSheetModalForWindow:panel completionHandler:nil];
        }
    } else if (self.status == Saving) {
        self.status = Cancelled;
        WKDownload *active = self.transfer;
        if (active) [active cancel:^(NSData *resume) { [self discard]; }];
        else [self discard];
        LoveTransferEvent(7);
        updateRecent();
    }
}
- (void)downloadDidFinish:(WKDownload *)d {
    if (self.status != Saving) { [self discard]; return; }
    if (publish(self.stage, self.dest)) {
        self.status = Saved;
        LoveTransferEvent(6);
    } else {
        self.status = Interrupted;
        failed(self.window, @"Cannot quarantine the file or save it without replacing an existing item.");
    }
    [self discard];
    updateRecent();
}
- (void)download:(WKDownload *)d didFailWithError:(NSError *)error resumeData:(NSData *)data {
    if (self.stage && self.status == Saving) {
        self.status = Interrupted;
        updateRecent();
        failed(self.window, @"The transfer was interrupted. Try downloading the file again.");
    }
    [self discard];
}
- (void)download:(WKDownload *)d willPerformHTTPRedirection:(NSHTTPURLResponse *)r newRequest:(NSURLRequest *)q decisionHandler:(void (^)(WKDownloadRedirectPolicy))done {
    done(supported(q.URL) ? WKDownloadRedirectPolicyAllow : WKDownloadRedirectPolicyCancel);
}
@end

static void became(id self, SEL cmd, WKWebView *web, id request, WKDownload *d) {
    // The WKDownload delegate is weak. Give every download its own context.
    static char key;
    LoveTransfer *item = [LoveTransfer new];
    objc_setAssociatedObject(d, &key, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    d.delegate = item;
}

// Render only a bounded piece of website-provided text. Keep the origin in
// the main label and the page's own message in a separate unformatted field.
static NSString *bounded(NSString *value, NSUInteger limit) {
    if (!value) return @"";
    if (value.length <= limit) return value;
    NSRange split = [value rangeOfComposedCharacterSequenceAtIndex:limit];
    return [[value substringToIndex:split.location] stringByAppendingString:@"…"];
}

static NSAlert *siteDialog(WKFrameInfo *frame, NSString *message, BOOL cancel) {
    NSAlert *dialog = [NSAlert new];
    NSString *host = frame.securityOrigin.host;
    dialog.messageText = host.length ? [@"Website message from " stringByAppendingString:bounded(host, 256)] : @"Website message";
    dialog.informativeText = bounded(message, 1500);
    dialog.icon = [NSImage imageWithSystemSymbolName:@"globe" accessibilityDescription:@"Website"];
    [dialog addButtonWithTitle:@"OK"];
    if (cancel) [dialog addButtonWithTitle:@"Cancel"];
    return dialog;
}

static void pageAlert(id self, SEL cmd, WKWebView *web, NSString *message, WKFrameInfo *frame, void (^done)(void)) {
    if (!visible(web)) { done(); return; }
    LoveTransferEvent(11);
    [siteDialog(frame, message, NO) beginSheetModalForWindow:web.window completionHandler:^(NSModalResponse result) {
        done();
    }];
}

static void pageConfirm(id self, SEL cmd, WKWebView *web, NSString *message, WKFrameInfo *frame, void (^done)(BOOL)) {
    if (!visible(web)) { done(NO); return; }
    LoveTransferEvent(12);
    [siteDialog(frame, message, YES) beginSheetModalForWindow:web.window completionHandler:^(NSModalResponse result) {
        done(result == NSAlertFirstButtonReturn && web.window && !web.hiddenOrHasHiddenAncestor);
    }];
}

static void pagePrompt(id self, SEL cmd, WKWebView *web, NSString *message, NSString *value, WKFrameInfo *frame, void (^done)(NSString *)) {
    if (!visible(web)) { done(nil); return; }
    NSAlert *dialog = siteDialog(frame, message, YES);
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 315, 24)];
    field.stringValue = bounded(value, 2048);
    dialog.accessoryView = field;
    dialog.window.initialFirstResponder = field;
    LoveTransferEvent(13);
    [dialog beginSheetModalForWindow:web.window completionHandler:^(NSModalResponse result) {
        done(result == NSAlertFirstButtonReturn && web.window && !web.hiddenOrHasHiddenAncestor ? field.stringValue : nil);
    }];
}

void LoveInstallFiles(Class c) {
    class_addMethod(c, @selector(webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:), (IMP)pageAlert, "v@:@@@@?");
    class_addMethod(c, @selector(webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:), (IMP)pageConfirm, "v@:@@@@?");
    class_addMethod(c, @selector(webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:), (IMP)pagePrompt, "v@:@@@@@?");
    class_addMethod(c, @selector(webView:runOpenPanelWithParameters:initiatedByFrame:completionHandler:), (IMP)pick, "v@:@@@@?");
    class_addMethod(c, @selector(webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:), (IMP)media, "v@:@@@q@?");
    class_addMethod(c, @selector(webView:decidePolicyForNavigationResponse:decisionHandler:), (IMP)decide, "v@:@@@?");
    class_addMethod(c, @selector(webView:navigationAction:didBecomeDownload:), (IMP)became, "v@:@@@");
    class_addMethod(c, @selector(webView:navigationResponse:didBecomeDownload:), (IMP)became, "v@:@@@");
}

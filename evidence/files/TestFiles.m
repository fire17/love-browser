#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
static NSURL *output;
static int eventCode;
static BOOL shouldAccept = YES;

// The smoke harness substitutes only the sheet. No screen clicks or personal files.
@interface TestPanel : NSObject
@property BOOL canChooseDirectories, canChooseFiles, allowsMultipleSelection, canSelectHiddenExtension,
    extensionHidden;
@property(strong) NSString *prompt, *nameFieldStringValue, *message;
@property(strong) NSURL *directoryURL;
@end
@implementation TestPanel
+ (id)openPanel {
    return [self new];
}
+ (id)savePanel {
    return [self new];
}
- (NSArray *)URLs {
    return @[ output ];
}
- (NSURL *)URL {
    return output;
}
- (void)beginSheetModalForWindow:(NSWindow *)window completionHandler:(void (^)(NSModalResponse))done {
    NSLog(@"simulated panel %@", self.nameFieldStringValue ?: @"open");
    dispatch_async(dispatch_get_main_queue(), ^{
      done(shouldAccept ? NSModalResponseOK : NSModalResponseCancel);
    });
}
@end

#define NSOpenPanel TestPanel
#define NSSavePanel TestPanel
#import "files.m"
#undef NSOpenPanel
#undef NSSavePanel

static BOOL finished;
static __weak NSWindow *myWindow;
static BOOL dialogOK;
static BOOL uploadOK;
static NSString *scenario;
void LoveTransferEvent(int64_t code) {
    NSLog(@"event %lld", code);
    eventCode = (int)code;
    if (code == 5 && [scenario isEqual:@"midCancel"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_MSEC * 50), dispatch_get_main_queue(), ^{
          LoveRevealDownload();
          NSButton *cancel = nil;
          for (id sub in [panel.list.documentView subviews])
              if ([sub isKindOfClass:NSButton.class] && [[sub title] isEqual:@"Cancel"])
                  cancel = sub;
          NSLog(@"in-progress cancel button %@", cancel ? @"yes" : @"no");
          [cancel performClick:nil];
        });
    }
    if (code >= 11 && code <= 13) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_MSEC * 150), dispatch_get_main_queue(), ^{
          NSWindow *sheet = myWindow.attachedSheet;
          if (!sheet) {
              NSLog(@"missing sheet");
              return;
          }
          [myWindow endSheet:sheet
                  returnCode:code == 12 ? NSAlertSecondButtonReturn : NSAlertFirstButtonReturn];
        });
    }
    if (code == 2 || code == 3) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_MSEC * 160), dispatch_get_main_queue(), ^{
          WKWebView *w = (WKWebView *)myWindow.contentView;
          [w evaluateJavaScript:@"(()=>{const f=document.querySelector('input').files;return f.length ? "
                                @"f[0].size : 0;})()"
              completionHandler:^(id n, NSError *err) {
                uploadOK = !err && [n isEqual:shouldAccept ? @4 : @0];
                finished = YES;
              }];
        });
    }
    if (code == 6 || code == 8 || code == 7)
        finished = YES;
}
@interface TestDelegate : NSObject <WKNavigationDelegate, WKUIDelegate>
@end
@implementation TestDelegate
- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)a
                    decisionHandler:(void (^)(WKNavigationActionPolicy))d {
    d(a.shouldPerformDownload ? WKNavigationActionPolicyDownload : WKNavigationActionPolicyAllow);
}
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n {
    NSString *js;
    if ([scenario hasPrefix:@"dialogs"]) {
        if ([scenario isEqual:@"dialogsHidden"])
            w.hidden = YES;
        [w evaluateJavaScript:@"alert('a'); let r=confirm('b'); let p=prompt('c','xyz'); (!r && p === "
                              @"'xyz')?'ok':(!r && p === null)?'hidden':'bad'"
            completionHandler:^(id result, NSError *error) {
              NSLog(@"dialog result %@ %@", result, error);
              dialogOK = [result isEqual:[scenario isEqual:@"dialogsHidden"] ? @"hidden" : @"ok"];
              finished = YES;
            }];
        return;
    }
    if ([scenario isEqual:@"midCancel"])
        js = @"location.href='/slow'";
    else if ([scenario hasPrefix:@"upload"])
        js = @"document.querySelector('input').click()";
    else if ([scenario isEqual:@"blob"])
        js = @"let a = document.querySelector('a');a.href = URL.createObjectURL(new "
             @"Blob(['love']));a.download='a.txt';a.click()";
    else if ([scenario isEqual:@"attachment"])
        js = @"location.href='/attachment'";
    else
        js = @"document.querySelector('a').click()";
    [w evaluateJavaScript:js
        completionHandler:^(id result, NSError *error) {
          if (error)
              NSLog(@"%@", error);
        }];
}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 3)
            return 2;
        scenario = @(argv[1]);
        output = [NSURL fileURLWithPath:@"fixture.txt"];
        NSInteger port = [@(argv[2]) integerValue];
        if (port <= 0 || port > 65535)
            return 2;
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%ld/", (long)port]];
        shouldAccept = ![scenario isEqual:@"cancel"] && ![scenario isEqual:@"uploadCancel"];
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSRect r = NSMakeRect(60, 60, 200, 200);
        NSWindow *window = [[NSWindow alloc] initWithContentRect:r
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        WKWebViewConfiguration *c = [WKWebViewConfiguration new];
        c.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
        WKWebView *web = [[WKWebView alloc] initWithFrame:r configuration:c];
        LoveInstallFiles([TestDelegate class]);
        TestDelegate *delegate = [TestDelegate new];
        web.navigationDelegate = delegate;
        web.UIDelegate = delegate;
        window.contentView = web;
        myWindow = window;
        window.alphaValue = 0.03;
        [window orderFrontRegardless];
        if ([scenario isEqual:@"hiddenMedia"]) {
            web.hidden = YES;
            __block BOOL denied = NO;
            media(nil, NULL, web, nil, nil, WKMediaCaptureTypeCamera, ^(WKPermissionDecision result) {
              denied = (result == WKPermissionDecisionDeny);
            });
            return denied && eventCode == 10 ? 0 : 1;
        }
        [web loadRequest:[NSURLRequest requestWithURL:url]];
        NSTimeInterval end = NSDate.timeIntervalSinceReferenceDate + 8;
        while (!finished && NSDate.timeIntervalSinceReferenceDate < end) {
            @autoreleasepool {
                NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny
                                                untilDate:[NSDate dateWithTimeIntervalSinceNow:.025]
                                                   inMode:NSDefaultRunLoopMode
                                                  dequeue:YES];
                if (e)
                    [NSApp sendEvent:e];
            }
        }
        [window orderOut:nil];
        web.navigationDelegate = nil;
        web.UIDelegate = nil;
        NSLog(@"%@ result %d %@", scenario, eventCode, delegate);
        if ([scenario isEqual:@"midCancel"]) {
            NSLog(@"cancel row %@, status %ld", recent.firstObject.dest.lastPathComponent,
                  recent.firstObject.status);
            return eventCode == 7 && recent.firstObject.status == Cancelled ? 0 : 1;
        }
        if ([scenario isEqual:@"attribute"]) {
            LoveRevealDownload();
            NSButton *reveal = nil;
            for (id sub in [panel.list.documentView subviews])
                if ([sub isKindOfClass:NSButton.class] && [[sub title] isEqual:@"Reveal"])
                    reveal = sub;
            if (!reveal || !panel.visible || !panel.clear.enabled)
                return 1;
            [panel.clear performClick:nil];
            if (recent.count || panel.clear.enabled)
                return 1;
            [panel orderOut:nil];
            NSLog(@"panel and clear passed");
        }
        if ([scenario hasPrefix:@"dialogs"])
            return dialogOK ? 0 : 1;
        if ([scenario hasPrefix:@"upload"])
            return uploadOK && eventCode == (shouldAccept ? 2 : 3) ? 0 : 1;
        if ([scenario isEqual:@"exists"])
            return eventCode == 8 ? 0 : 1;
        if (!shouldAccept)
            return eventCode == 7 ? 0 : 1;
        return eventCode == 6 ? 0 : 1;
    }
}

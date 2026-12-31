/*
 * File: unseen-windows-for-one-app.m
 * ----------------------------------
 * Layer: Scripts
 * Description: Lets one process play a scene of the Guide's videos while someone else works on the Mac: its windows are
 *              never seen, never take the front or the keyboard, and are drawn as the windows of the application in front.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 *
 * Only the process it is given to is changed:
 * - every window is transparent from when it is made, and does not take the pointer; its views draw as they always do;
 * - the application has no icon in the Dock, and asks for the front in vain;
 * - it reads itself as the active application, so its menu bar answers shortcuts and its controls have their colours;
 * - its general pasteboard is one of its own, no drag begins, the pointer keeps its shape, and nothing beeps;
 * - the mouse button it reads is the one of the events posted in it, not the one held on the desk;
 * - with a home folder of its own (CFFIXED_USER_HOME), it finds Graphite's folder of iCloud Drive in there.
 *
 * Build:  clang -dynamiclib -fobjc-arc -framework AppKit -o <scratch>/unseen-windows-for-one-app.dylib scripts/unseen-windows-for-one-app.m
 * Use:    as scripts/keyboard-layout-for-one-app.c says, in TEST_RUNNER_DYLD_INSERT_LIBRARIES beside libXCTestBundleInject.dylib.
 */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

#define INTERPOSE(replacement, replaced) \
    __attribute__((used)) static struct { const void *replacementFunction; const void *replacedFunction; } \
    interpose_##replaced __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&replacement, \
                                                                            (const void *)(unsigned long)&replaced }

static void beepInSilence(void) {}
INTERPOSE(beepInSilence, NSBeep);

/* Gives a method another body, and returns the one it had; nil when the class has no such method. */
static IMP replaceMethod(Class owner, SEL selector, id block) {
    Method method = class_getInstanceMethod(owner, selector);
    if (method == NULL) return NULL;
    IMP replacement = imp_implementationWithBlock(block);
    IMP original = method_getImplementation(method);
    if (!class_addMethod(owner, selector, replacement, method_getTypeEncoding(method))) method_setImplementation(method, replacement);
    return original;
}

typedef void (*SetAlpha)(id, SEL, CGFloat);
typedef void (*SetFlag)(id, SEL, BOOL);
typedef id (*MakeWindow)(id, SEL, NSRect, NSWindowStyleMask, NSBackingStoreType, BOOL);
typedef id (*MakeWindowOnScreen)(id, SEL, NSRect, NSWindowStyleMask, NSBackingStoreType, BOOL, NSScreen *);

static void hideWindows(void) {
    SEL alphaSelector = @selector(setAlphaValue:), mouseSelector = @selector(setIgnoresMouseEvents:);
    __block SetAlpha setAlpha;
    __block SetFlag setIgnoresMouse;
    setAlpha = (SetAlpha)replaceMethod(NSWindow.class, alphaSelector, ^(NSWindow *window, CGFloat alpha) { setAlpha(window, alphaSelector, 0); });
    setIgnoresMouse = (SetFlag)replaceMethod(NSWindow.class, mouseSelector, ^(NSWindow *window, BOOL ignores) { setIgnoresMouse(window, mouseSelector, YES); });
    void (^hide)(NSWindow *) = ^(NSWindow *window) {
        if (window == nil) return;
        setAlpha(window, alphaSelector, 0);
        setIgnoresMouse(window, mouseSelector, YES);
    };
    SEL makeSelector = @selector(initWithContentRect:styleMask:backing:defer:);
    __block MakeWindow makeWindow;
    makeWindow = (MakeWindow)replaceMethod(NSWindow.class, makeSelector, ^id(NSWindow *window, NSRect rect, NSWindowStyleMask style, NSBackingStoreType backing, BOOL defers) {
        NSWindow *made = makeWindow(window, makeSelector, rect, style, backing, defers);
        hide(made);
        return made;
    });
    SEL makeOnScreenSelector = @selector(initWithContentRect:styleMask:backing:defer:screen:);
    __block MakeWindowOnScreen makeWindowOnScreen;
    makeWindowOnScreen = (MakeWindowOnScreen)replaceMethod(NSWindow.class, makeOnScreenSelector,
        ^id(NSWindow *window, NSRect rect, NSWindowStyleMask style, NSBackingStoreType backing, BOOL defers, NSScreen *screen) {
            NSWindow *made = makeWindowOnScreen(window, makeOnScreenSelector, rect, style, backing, defers, screen);
            hide(made);
            return made;
        });
}

static void drawAsTheApplicationInFront(void) {
    replaceMethod(NSApplication.class, @selector(isActive), ^BOOL(NSApplication *application) { return YES; });
    /* AppKit names no key window of an application that is not in front, though the window itself says it is key. */
    NSWindow *(^keyWindow)(NSApplication *) = ^NSWindow *(NSApplication *application) {
        for (NSWindow *window in application.orderedWindows) if (window.isVisible && window.isKeyWindow) return window;
        return nil;
    };
    replaceMethod(NSApplication.class, @selector(keyWindow), keyWindow);
    replaceMethod(NSApplication.class, @selector(mainWindow), ^NSWindow *(NSApplication *application) {
        for (NSWindow *window in application.orderedWindows) if (window.isVisible && window.canBecomeMainWindow) return window;
        return nil;
    });
    /* A transparent window counts as covered, and SwiftUI then leaves some of its changes for when it is seen again. */
    replaceMethod(NSWindow.class, @selector(occlusionState), ^NSWindowOcclusionState(NSWindow *window) { return NSWindowOcclusionStateVisible; });
    for (NSString *name in @[ @"_hasActiveAppearance", @"_hasKeyAppearance", @"_hasMainAppearance", @"_hasActiveControls", @"_hasActiveAppearanceIgnoringKeyFocus" ])
        replaceMethod(NSWindow.class, NSSelectorFromString(name), ^BOOL(NSWindow *window) { return YES; });
}

static void leaveTheFrontAlone(void) {
    replaceMethod(NSApplication.class, @selector(activateIgnoringOtherApps:), ^(NSApplication *application, BOOL ignoresOthers) {});
    replaceMethod(NSApplication.class, @selector(activate), ^(NSApplication *application) {});
    replaceMethod(NSRunningApplication.class, @selector(activateWithOptions:), ^BOOL(NSRunningApplication *application, NSApplicationActivationOptions options) { return NO; });
    SEL policySelector = @selector(setActivationPolicy:);
    __block BOOL (*setPolicy)(id, SEL, NSApplicationActivationPolicy);
    setPolicy = (BOOL (*)(id, SEL, NSApplicationActivationPolicy))replaceMethod(NSApplication.class, policySelector, ^BOOL(NSApplication *application, NSApplicationActivationPolicy policy) {
        return setPolicy(application, policySelector, NSApplicationActivationPolicyAccessory);
    });
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *notification) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    }];
}

static void leaveThePointerAndThePasteboardAlone(void) {
    replaceMethod(NSCursor.class, @selector(set), ^(NSCursor *cursor) {});
    replaceMethod(object_getClass(NSCursor.class), @selector(setHiddenUntilMouseMoves:), ^(id cursorClass, BOOL hides) {});
    replaceMethod(object_getClass(NSCursor.class), @selector(hide), ^(id cursorClass) {});
    replaceMethod(NSView.class, @selector(beginDraggingSessionWithItems:event:source:), ^id(NSView *view, NSArray *items, NSEvent *event, id source) { return nil; });
    replaceMethod(NSSound.class, @selector(play), ^BOOL(NSSound *sound) { return NO; });
    static NSPasteboard *ownPasteboard;
    replaceMethod(object_getClass(NSPasteboard.class), @selector(generalPasteboard), ^NSPasteboard *(id pasteboardClass) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            ownPasteboard = [NSPasteboard pasteboardWithUniqueName];
            atexit_b(^{ [ownPasteboard releaseGlobally]; });
        });
        return ownPasteboard;
    });
}

/* A drag in a PDF asks whether the button is still held. */
static void readTheButtonOfPostedEvents(void) {
    static NSUInteger pressedButtons = 0;
    SEL postSelector = @selector(postEvent:atStart:);
    __block void (*postEvent)(id, SEL, NSEvent *, BOOL);
    postEvent = (void (*)(id, SEL, NSEvent *, BOOL))replaceMethod(NSApplication.class, postSelector, ^(NSApplication *application, NSEvent *event, BOOL atStart) {
        if (event.type == NSEventTypeLeftMouseDown) pressedButtons = 1;
        if (event.type == NSEventTypeLeftMouseUp) pressedButtons = 0;
        postEvent(application, postSelector, event, atStart);
    });
    replaceMethod(object_getClass(NSEvent.class), @selector(pressedMouseButtons), ^NSUInteger(id eventClass) { return pressedButtons; });
}

/* The scene that makes a vault puts it where a reader's goes, without the person's iCloud. */
static void keepICloudDriveInTheHomeFolderGiven(void) {
    NSString *home = NSProcessInfo.processInfo.environment[@"CFFIXED_USER_HOME"];
    if (home.length == 0) return;
    NSURL *container = [[NSURL fileURLWithPath:home isDirectory:YES] URLByAppendingPathComponent:@"Library/Mobile Documents/iCloud~com~graphite~study" isDirectory:YES];
    replaceMethod(NSFileManager.class, @selector(URLForUbiquityContainerIdentifier:), ^NSURL *(NSFileManager *files, NSString *identifier) { return container; });
}

__attribute__((constructor)) static void start(void) {
    @autoreleasepool {
        /* xcodebuild's helpers inherit the variable: only an application with Graphite's name is changed. */
        if (![NSProcessInfo.processInfo.processName isEqualToString:@"Graphite"]) return;
        hideWindows();
        drawAsTheApplicationInFront();
        leaveTheFrontAlone();
        leaveThePointerAndThePasteboardAlone();
        readTheButtonOfPostedEvents();
        keepICloudDriveInTheHomeFolderGiven();
    }
}

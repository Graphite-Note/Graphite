/*
 * File: keyboard-layout-for-one-app.c
 * -----------------------------------
 * Layer: Scripts
 * Description: Makes one process read another keyboard layout as the current one, to check shortcuts on that layout
 *              without changing the Mac's input sources.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 *
 * The process asks Text Input Sources for the current layout; this library answers with the layout named by
 * GRAPHITE_KEYBOARD_LAYOUT (an input source identifier, Swiss French by default) from the layouts macOS has installed,
 * whether or not the person added it. AppKit then fits the menu bar's key equivalents to that layout and
 * `NSEvent.characters(byApplyingModifiers:)` types its characters, as on a keyboard of that layout. Nothing else is
 * changed, and only the process it is given to.
 *
 * Build:  clang -dynamiclib -framework Carbon -o <scratch>/keyboard-layout-for-one-app.dylib scripts/keyboard-layout-for-one-app.c
 * Use:    a Debug build without the hardened runtime, for example the hosted Mac test MacKeyboardLayoutInAppHostedTests,
 *         with the variables in xcodebuild's environment (not as build settings). Hosted tests reach the app through
 *         Xcode's own inserted library, which the list must keep, or the test runner never connects:
 *         env TEST_RUNNER_DYLD_INSERT_LIBRARIES=<scratch>/keyboard-layout-for-one-app.dylib:<Xcode>/Contents/Developer/\
 *             Platforms/MacOSX.platform/Developer/usr/lib/libXCTestBundleInject.dylib \
 *             TEST_RUNNER_GRAPHITE_MAC_KEYBOARD_LAYOUT=<output folder> xcodebuild test ...
 */
#include <Carbon/Carbon.h>
#include <stdlib.h>

#define INTERPOSE(replacement, replaced) \
    __attribute__((used)) static struct { const void *replacementFunction; const void *replacedFunction; } \
    interpose_##replaced __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&replacement, \
                                                                            (const void *)(unsigned long)&replaced }

static TISInputSourceRef chosenLayout(void) {
    static TISInputSourceRef layout = NULL;
    if (layout != NULL) return layout;
    const char *identifier = getenv("GRAPHITE_KEYBOARD_LAYOUT");
    CFStringRef identifierString = CFStringCreateWithCString(NULL, identifier ? identifier : "com.apple.keylayout.SwissFrench",
                                                             kCFStringEncodingUTF8);
    const void *keys[] = { kTISPropertyInputSourceID };
    const void *values[] = { identifierString };
    CFDictionaryRef filter = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFArrayRef layouts = TISCreateInputSourceList(filter, true);
    if (layouts != NULL && CFArrayGetCount(layouts) > 0) {
        layout = (TISInputSourceRef)CFRetain(CFArrayGetValueAtIndex(layouts, 0));
    }
    if (layouts != NULL) CFRelease(layouts);
    CFRelease(filter);
    CFRelease(identifierString);
    return layout;
}

static TISInputSourceRef copyChosenLayout(void) {
    TISInputSourceRef layout = chosenLayout();
    return layout != NULL ? (TISInputSourceRef)CFRetain(layout) : TISCopyCurrentKeyboardLayoutInputSource();
}

static TISInputSourceRef copyChosenKeyboardInputSource(void) {
    TISInputSourceRef layout = chosenLayout();
    return layout != NULL ? (TISInputSourceRef)CFRetain(layout) : TISCopyCurrentKeyboardInputSource();
}

static TISInputSourceRef copyChosenASCIICapableLayout(void) {
    TISInputSourceRef layout = chosenLayout();
    return layout != NULL ? (TISInputSourceRef)CFRetain(layout) : TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
}

INTERPOSE(copyChosenLayout, TISCopyCurrentKeyboardLayoutInputSource);
INTERPOSE(copyChosenKeyboardInputSource, TISCopyCurrentKeyboardInputSource);
INTERPOSE(copyChosenASCIICapableLayout, TISCopyCurrentASCIICapableKeyboardLayoutInputSource);

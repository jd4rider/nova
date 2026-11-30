/*
 * nova-gui — a native window, immediate-mode rasterizer and input queue.
 *
 * macOS implementation (AppKit + CoreGraphics + CoreText). Nova has no
 * callbacks across the FFI boundary, so this follows the same shape as the
 * terminal bindings: the host owns a window and an event queue, and a Nova
 * `while` loop drains events, draws a frame and calls nova_gui_present().
 *
 * Coordinates are in points with the origin at the top-left, so drawing code
 * reads like CSS or a canvas. The backing bitmap is device-sized (2x on a
 * Retina display) and every draw is scaled by the same factor, which keeps
 * text crisp without the caller knowing about pixel ratios.
 *
 * Only macOS is implemented. The build compiles this file only when a program
 * references nova_gui_ symbols, so non-GUI Nova programs never link AppKit.
 */

#import <Cocoa/Cocoa.h>
#import <CoreServices/CoreServices.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#include <pthread.h>
#include <poll.h>
#include <libproc.h>
#include <errno.h>
#include <fcntl.h>
#include <termios.h>
#include <time.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <signal.h>
#import <QuartzCore/QuartzCore.h>

#include <math.h>
#include <stdint.h>
#include <stdarg.h>
#include <string.h>
#include <dirent.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

/* Matches the runtime ABI: { const char *ptr; int64_t len; } UTF-8 bytes. */
typedef struct {
    const char *ptr;
    int64_t len;
} nova_str;

/* Internal Metal-to-GUI handoff. nova-metal remains optional for GUI-only apps,
 * so this is a weak import: if the program never referenced @nova_metal_ the
 * symbol stays null and metal_frame simply reports that no frame exists. */
typedef struct {
    const uint8_t *pixels;
    int64_t width;
    int64_t height;
    int64_t stride;
} NovaMetalFrameView;

extern int64_t nova_metal_frame_view(NovaMetalFrameView *out) __attribute__((weak_import));

/* runtime/metal.m is linked only when the app asks for Metal. Without that
 * object the weak_import reference above is still an undefined symbol to ld64,
 * so this weak fallback keeps every GUI build linking; a linked metal.m's
 * strong definition wins instead. */
__attribute__((weak)) int64_t nova_metal_frame_view(NovaMetalFrameView *out) {
    if (out) {
        out->pixels = NULL;
        out->width = 0;
        out->height = 0;
        out->stride = 0;
    }
    return 0;
}

/* Input events. Printable keys report their Unicode scalar (32..0x10FFFF);
 * everything else uses these codes, which match nova-tui where they overlap. */
#define NOVA_GUI_NONE 0
#define NOVA_GUI_KEY 1
#define NOVA_GUI_MOUSE_DOWN 2
#define NOVA_GUI_MOUSE_UP 3
#define NOVA_GUI_MOUSE_MOVE 4
#define NOVA_GUI_DRAG 5
#define NOVA_GUI_SCROLL 6
#define NOVA_GUI_RESIZE 7
#define NOVA_GUI_CLOSE 8
#define NOVA_GUI_REPAINT 9
#define NOVA_GUI_KEY_UP 10
#define NOVA_GUI_TEXT 11
/* Captured mouse look: x and y carry relative motion in points. */
#define NOVA_GUI_MOUSE_LOOK 12

#define NOVA_KEY_ENTER 13
#define NOVA_KEY_TAB 9
#define NOVA_KEY_ESCAPE 27
#define NOVA_KEY_BACKSPACE 127
#define NOVA_KEY_DELETE 1010
#define NOVA_KEY_LEFT 1004
#define NOVA_KEY_RIGHT 1003
#define NOVA_KEY_UP 1001
#define NOVA_KEY_DOWN 1002
#define NOVA_KEY_HOME 1005
#define NOVA_KEY_END 1006
#define NOVA_KEY_PAGE_UP 1007
#define NOVA_KEY_PAGE_DOWN 1008
#define NOVA_KEY_F12 1009

/* Modifier bits: 1 command, 2 shift, 4 option, 8 control. */
#define NOVA_MOD_COMMAND 1
#define NOVA_MOD_SHIFT 2
#define NOVA_MOD_OPTION 4
#define NOVA_MOD_CONTROL 8

typedef struct {
    int64_t kind;
    int64_t code;
    int64_t x;
    int64_t y;
    int64_t mods;
    int64_t delta;
} NovaGuiEvent;

#define NOVA_GUI_QUEUE 1024
#define NOVA_GUI_TEXT_MAX 255

static NovaGuiEvent nova_queue[NOVA_GUI_QUEUE];
static char nova_text_queue[NOVA_GUI_QUEUE][NOVA_GUI_TEXT_MAX];
static int nova_q_head = 0;
static int nova_q_tail = 0;

static nova_str nova_gui_empty(void);

static CGContextRef nova_ctx = NULL;
static CGImageRef nova_image = NULL;
static int64_t nova_w = 0;
static int64_t nova_h = 0;
static int64_t nova_scale = 1;
static int nova_clip_depth = 0;
static int nova_running = 0;
static NSWindow *nova_window = nil;
static NSView *nova_view = nil;
static NSMutableString *nova_title = nil;
/* Pointer shape requested by the app: 0 arrow, 1 pointing hand, 2 I-beam.
 * A view that draws its own controls cannot rely on AppKit to pick a cursor
 * from a hit-tested widget, so the app decides and this file applies it. */
static int64_t nova_cursor_kind = 0;
/* Apps that hit-test their own chrome set this and start window drags through
 * nova_gui_begin_window_drag(), so the host does not grab their title strip. */
static int64_t nova_manual_drag = 0;
/* Games ask for raw key events so a held W reaches the app as a key, not only
 * as composed text. Editors keep the old behaviour (text only). */
static int64_t nova_all_key_events = 0;
/* Pointer capture: the cursor is hidden and dissociated from the pointer, so
 * motion arrives as relative deltas and the pointer cannot leave the window. */
static int64_t nova_mouse_captured = 0;

static NSCursor *nova_gui_cursor(int64_t kind) {
    switch (kind) {
        case 1: return [NSCursor pointingHandCursor];
        case 2: return [NSCursor IBeamCursor];
        default: return [NSCursor arrowCursor];
    }
}

/* The chrome is one rasterized view, so AppKit cannot infer controls from a
 * widget tree. The app pushes a flat element list while it draws and this file
 * turns each entry into an NSAccessibilityElement child. Roles are small
 * integers (0 button, 1 text field, 2 tab, 3 static text, 4 group, 5 link) so
 * the Nova side never has to join strings for the FFI. */
#define NOVA_GUI_AX_MAX 64
#define NOVA_GUI_AX_TEXT 192

typedef struct {
    int64_t role;
    int64_t x, y, w, h;
    int64_t selected;
    char label[NOVA_GUI_AX_TEXT];
    char value[NOVA_GUI_AX_TEXT];
} NovaAxItem;

static NovaAxItem nova_ax[NOVA_GUI_AX_MAX];
static int nova_ax_count = 0;
static int nova_ax_dumped = 0;

static NSString *nova_ax_role_name(int64_t role);
static void nova_gui_ax_dump(void);

@interface NovaAxElement : NSAccessibilityElement
@property (assign) NSInteger novaIndex;
@property (assign) BOOL novaSelected;
@end

/* Opt-in event trace: NOVA_GUI_TRACE=/path appends one line per input and
 * activation change. Headless checks read it to tell "the click never arrived"
 * apart from "the click arrived and the UI ignored it". */
static void nova_gui_trace(const char *format, ...) {
    static FILE *log = NULL;
    static int tried = 0;
    if (!tried) {
        tried = 1;
        const char *path = getenv("NOVA_GUI_TRACE");
        if (path && *path) log = fopen(path, "a");
    }
    if (!log) return;
    va_list args;
    va_start(args, format);
    fprintf(log, "%.3f ", CFAbsoluteTimeGetCurrent());
    vfprintf(log, format, args);
    va_end(args);
    fputc('\n', log);
    fflush(log);
}

/* LaunchServices decides which app opens http and https. The bundle declares
 * both schemes in Info.plist; these two calls ask for and report that position.
 * A bare binary has no bundle identifier, so both report 0 rather than claiming
 * a default the system never recorded. */
int64_t nova_gui_default_browser_state(void) {
    NSString *identifier = [[NSBundle mainBundle] bundleIdentifier];
    if (!identifier) return 0;
    CFStringRef handler = LSCopyDefaultHandlerForURLScheme(CFSTR("http"));
    if (!handler) return 0;
    int64_t state = CFStringCompare(handler, (__bridge CFStringRef)identifier,
                                    kCFCompareCaseInsensitive) == kCFCompareEqualTo ? 1 : 0;
    CFRelease(handler);
    return state;
}

int64_t nova_gui_set_default_browser(void) {
    NSBundle *bundle = [NSBundle mainBundle];
    NSString *identifier = bundle.bundleIdentifier;
    if (!identifier) return 0;
    if (bundle.bundleURL) LSRegisterURL((__bridge CFURLRef)bundle.bundleURL, true);
    OSStatus http = LSSetDefaultHandlerForURLScheme(CFSTR("http"), (__bridge CFStringRef)identifier);
    OSStatus https = LSSetDefaultHandlerForURLScheme(CFSTR("https"), (__bridge CFStringRef)identifier);
    return (http == noErr && https == noErr) ? 1 : 0;
}

/* Brings the app forward and makes the window key. A window launched from a
 * shell script does not become active on its own, and macOS tints inactive
 * windows, which reads as a greyed-out, frozen application. */
static void nova_gui_activate_window(void) {
    if (!nova_window) return;
    [nova_window makeKeyAndOrderFront:nil];
    /* makeKeyAndOrderFront only raises the window within its own app when the
     * app is not yet active, so another app's full-size window can stay on top
     * and hide the whole UI. This raises it above every normal window. */
    [nova_window orderFrontRegardless];
    [nova_window makeKeyWindow];
    if (nova_view) {
        BOOL made = [nova_window makeFirstResponder:nova_view];
        nova_gui_trace("firstResponder made=%d responder=%s", (int)made,
                       [[[nova_window firstResponder] className] UTF8String]);
    }
    if ([NSApp respondsToSelector:@selector(activate)]) {
        [NSApp activate];
    }
    /* Still honoured on current macOS, and the only call that pulls a window
     * forward when the launch was not user-initiated. */
    [NSApp activateIgnoringOtherApps:YES];
}

static void nova_gui_emit(int64_t kind, int64_t code, int64_t x, int64_t y, int64_t mods, int64_t delta) {
    int next = (nova_q_tail + 1) % NOVA_GUI_QUEUE;
    if (next == nova_q_head) return; /* queue full: drop the newest event */
    NovaGuiEvent *event = &nova_queue[nova_q_tail];
    event->kind = kind;
    event->code = code;
    event->x = x;
    event->y = y;
    event->mods = mods;
    event->delta = delta;
    nova_q_tail = next;
}

/* Printable keys also emit their composed UTF-8 text. The key event stays for
 * shortcuts and games; text events let an input field accept real characters
 * without reconstructing them from key codes. */
static void nova_gui_emit_text(NSString *text) {
    if (!text || text.length == 0) return;
    const char *utf8 = text.UTF8String;
    if (!utf8) return;
    size_t length = strlen(utf8);
    if (length == 0) return;
    if (length >= NOVA_GUI_TEXT_MAX) {
        length = NOVA_GUI_TEXT_MAX - 1;
        /* Do not split a multi-byte UTF-8 sequence at the cap. */
        while (length > 0 && ((unsigned char)utf8[length] & 0xC0) == 0x80) {
            length--;
        }
    }
    int next = (nova_q_tail + 1) % NOVA_GUI_QUEUE;
    if (next == nova_q_head) return;
    int slot = nova_q_tail;
    memcpy(nova_text_queue[slot], utf8, length);
    nova_text_queue[slot][length] = '\0';
    nova_gui_trace("text bytes=%zu", length);
    NovaGuiEvent *event = &nova_queue[slot];
    event->kind = NOVA_GUI_TEXT;
    event->code = 0;
    event->x = 0;
    event->y = 0;
    event->mods = 0;
    event->delta = slot;
    nova_q_tail = next;
}

static int64_t nova_gui_modifiers(NSEventModifierFlags flags) {
    int64_t mods = 0;
    if (flags & NSEventModifierFlagCommand) mods |= NOVA_MOD_COMMAND;
    if (flags & NSEventModifierFlagShift) mods |= NOVA_MOD_SHIFT;
    if (flags & NSEventModifierFlagOption) mods |= NOVA_MOD_OPTION;
    if (flags & NSEventModifierFlagControl) mods |= NOVA_MOD_CONTROL;
    return mods;
}

/* Marked text is the IME's in-progress composition. It is owned here rather
 * than in Nova so the candidate window and the app agree on the same string. */
static NSMutableString *nova_marked_text_store = nil;
static int64_t nova_pending_mods = 0;

@implementation NovaAxElement

- (BOOL)accessibilitySelected {
    return self.novaSelected;
}

- (BOOL)isAccessibilitySelected {
    return self.novaSelected;
}

- (NSArray<NSString *> *)accessibilityActionNames {
    return @[NSAccessibilityPressAction];
}

/* An immediate-mode UI has no retained action object: a press is exactly the
 * click event the mouse would send, so VoiceOver drives the existing chrome
 * hit-testing instead of a second, drifting action path. */
- (void)accessibilityPerformPress {
    if (self.novaIndex < 0 || self.novaIndex >= nova_ax_count) return;
    NovaAxItem *item = &nova_ax[self.novaIndex];
    int64_t center_x = item->x + item->w / 2;
    int64_t center_y = item->y + item->h / 2;
    nova_gui_emit(NOVA_GUI_MOUSE_DOWN, 1, center_x, center_y, 0, 1);
    nova_gui_emit(NOVA_GUI_MOUSE_UP, 0, center_x, center_y, 0, 1);
    nova_gui_trace("ax press role=%lld label=%s", (long long)item->role, item->label);
}

@end

@interface NovaGuiView : NSView <NSTextInputClient>
@end

@implementation NovaGuiView

/* AppKit resets the pointer to an arrow whenever the mouse enters the view.
 * Cursor rects are re-applied after that reset, so the app's current choice
 * survives instead of only lasting until the pointer leaves and returns. */
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:nova_gui_cursor(nova_cursor_kind)];
}

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (BOOL)isOpaque {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    CGContextRef context = [[NSGraphicsContext currentContext] CGContext];
    if (!context) return;
    if (nova_image) {
        CGContextSaveGState(context);
        CGContextSetInterpolationQuality(context, kCGInterpolationLow);
        CGContextDrawImage(context, self.bounds, nova_image);
        CGContextRestoreGState(context);
    }
}

/* The page itself is a WKWebView and brings its own accessibility tree. This
 * view owns the chrome around it, which Nova paints into a single bitmap. */
- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSString *)accessibilityRole {
    return NSAccessibilityGroupRole;
}

- (NSString *)accessibilityLabel {
    return nova_window.title.length > 0 ? nova_window.title : @"Nova Browser";
}

/* Children come from the list the app last pushed. Frames are converted from
 * the top-left drawing space to bottom-left view space and then to screen
 * coordinates, which is the space accessibility clients expect. */
- (NSArray *)accessibilityChildren {
    if (nova_ax_count <= 0) return @[];
    NSMutableArray *children = [NSMutableArray arrayWithCapacity:(NSUInteger)nova_ax_count];
    int index = 0;
    while (index < nova_ax_count) {
        NovaAxItem *item = &nova_ax[index];
        NSRect local = NSMakeRect((CGFloat)item->x, (CGFloat)(nova_h - item->y - item->h),
                                  (CGFloat)item->w, (CGFloat)item->h);
        NSRect in_window = [self convertRect:local toView:nil];
        NSRect frame = self.window ? [self.window convertRectToScreen:in_window] : in_window;
        NSString *label = [[NSString alloc] initWithUTF8String:item->label] ?: @"";
        NovaAxElement *element = (NovaAxElement *)[NovaAxElement accessibilityElementWithRole:nova_ax_role_name(item->role)
                                                                                       frame:frame
                                                                                       label:label
                                                                                      parent:self];
        if (element) {
            element.novaIndex = index;
            element.novaSelected = item->selected != 0;
            if (item->value[0] != '\0') {
                element.accessibilityValue = [[NSString alloc] initWithUTF8String:item->value];
            }
            [children addObject:element];
        }
        index++;
    }
    return children;
}

/* View coordinates are bottom-left; the drawing API is top-left. */
- (NSPoint)nova_point:(NSEvent *)event {
    NSPoint local = [self convertPoint:event.locationInWindow fromView:nil];
    return NSMakePoint(local.x, (CGFloat)nova_h - local.y);
}

/* Maps an AppKit key event to the Nova key vocabulary: named keys get the
 * codes from nova-tui, printable characters keep their Unicode scalar. */
static int64_t nova_gui_key_code(NSEvent *event, int64_t mods) {
    switch (event.keyCode) {
        case 36: return NOVA_KEY_ENTER;
        case 48: return NOVA_KEY_TAB;
        case 53: return NOVA_KEY_ESCAPE;
        case 51: return NOVA_KEY_BACKSPACE;
        case 117: return NOVA_KEY_DELETE;
        case 123: return NOVA_KEY_LEFT;
        case 124: return NOVA_KEY_RIGHT;
        case 126: return NOVA_KEY_UP;
        case 125: return NOVA_KEY_DOWN;
        case 115: return NOVA_KEY_HOME;
        case 119: return NOVA_KEY_END;
        case 116: return NOVA_KEY_PAGE_UP;
        case 121: return NOVA_KEY_PAGE_DOWN;
        case 111: return NOVA_KEY_F12;
        default: break;
    }
    NSString *text = (mods & NOVA_MOD_COMMAND) ? event.charactersIgnoringModifiers : event.characters;
    /* Command chords are compared against the lowercase letters the app
     * documents (Cmd+Shift+I, Cmd+Shift+L, ...). charactersIgnoringModifiers
     * still applies Shift, so without this every shifted chord arrived as an
     * uppercase scalar the app never matched. */
    if (mods & NOVA_MOD_COMMAND) text = text.lowercaseString;
    if (text.length == 0) return 0;
    unichar first = [text characterAtIndex:0];
    if (first >= 0xD800 && first <= 0xDBFF && text.length > 1) {
        unichar low = [text characterAtIndex:1];
        return 0x10000 + ((int64_t)(first - 0xD800) << 10) + (int64_t)(low - 0xDC00);
    }
    return first;
}

- (void)keyDown:(NSEvent *)event {
    int64_t mods = nova_gui_modifiers(event.modifierFlags);
    nova_pending_mods = mods;
    nova_gui_trace("keyDown keyCode=%d mods=%lld key=%d repeat=%d active=%d marked=%d",
                   (int)event.keyCode, mods, (int)nova_window.isKeyWindow,
                   (int)event.isARepeat, (int)NSApp.isActive,
                   (int)(nova_marked_text_store.length > 0));
    if (!(mods & (NOVA_MOD_COMMAND | NOVA_MOD_CONTROL))) {
        /* Editable keys go through the input context: that is what lets a
         * Japanese, Chinese or Korean IME compose marked text and show its
         * candidate window. AppKit answers with insertText: for committed
         * text or doCommandBySelector: for the editing keys we translate
         * back into the Nova key vocabulary. */
        if (nova_all_key_events) {
            int64_t key = nova_gui_key_code(event, mods);
            if (key >= 32 && key != 127) nova_gui_emit(NOVA_GUI_KEY, key, 0, 0, mods, 0);
        }
        [self interpretKeyEvents:@[event]];
        return;
    }
    int64_t code = nova_gui_key_code(event, mods);
    nova_gui_emit(NOVA_GUI_KEY, code, 0, 0, mods, 0);
}

- (NSArray<NSString *> *)validAttributesForMarkedText {
    /* AppKit asks for this the moment the view becomes an input client, before
     * any key arrives; without it the protocol throws at launch. */
    return @[];
}

- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actualRange {
    (void)range;
    if (actualRange) *actualRange = NSMakeRange(NSNotFound, 0);
    return nil;
}

- (NSUInteger)characterIndexForPoint:(NSPoint)point {
    (void)point;
    return 0;
}

- (BOOL)hasMarkedText {
    return nova_marked_text_store.length > 0;
}

- (NSRange)markedRange {
    if (nova_marked_text_store.length == 0) return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(0, nova_marked_text_store.length);
}

- (NSRange)selectedRange {
    return NSMakeRange(nova_marked_text_store.length, 0);
}

- (void)setMarkedText:(id)string selectedRange:(NSRange)selectedRange replacementRange:(NSRange)replacementRange {
    (void)selectedRange;
    (void)replacementRange;
    if ([string isKindOfClass:[NSAttributedString class]]) string = [string string];
    nova_marked_text_store = [NSMutableString stringWithString:([string isKindOfClass:[NSString class]] ? string : @"")];
}

- (void)unmarkText {
    nova_marked_text_store = nil;
}

- (void)insertText:(id)string replacementRange:(NSRange)replacementRange {
    (void)replacementRange;
    if ([string isKindOfClass:[NSAttributedString class]]) string = [string string];
    if (![string isKindOfClass:[NSString class]] || [string length] == 0) return;
    nova_marked_text_store = nil;
    nova_gui_emit_text((NSString *)string);
}

/* Candidate windows anchor to this rectangle; the field sits just under the
 * toolbar, so the caret is reported at the top of the view. */
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actualRange {
    (void)range;
    if (actualRange) *actualRange = NSMakeRange(0, nova_marked_text_store.length);
    NSRect bounds = self.bounds;
    return NSMakeRect(bounds.size.width / 2, bounds.size.height - 64, 2, 20);
}

- (void)doCommandBySelector:(SEL)selector {
    int64_t code = -1;
    int64_t mods = nova_pending_mods;
    if (selector == @selector(moveLeft:)) code = NOVA_KEY_LEFT;
    else if (selector == @selector(moveRight:)) code = NOVA_KEY_RIGHT;
    else if (selector == @selector(moveUp:)) code = NOVA_KEY_UP;
    else if (selector == @selector(moveDown:)) code = NOVA_KEY_DOWN;
    else if (selector == @selector(moveWordLeft:)) { code = NOVA_KEY_LEFT; mods |= NOVA_MOD_OPTION; }
    else if (selector == @selector(moveWordRight:)) { code = NOVA_KEY_RIGHT; mods |= NOVA_MOD_OPTION; }
    else if (selector == @selector(deleteWordBackward:)) { code = NOVA_KEY_BACKSPACE; mods |= NOVA_MOD_OPTION; }
    else if (selector == @selector(deleteWordForward:)) { code = NOVA_KEY_DELETE; mods |= NOVA_MOD_OPTION; }
    else if (selector == @selector(moveToBeginningOfLine:) || selector == @selector(moveToLeftEndOfLine:) ||
             selector == @selector(moveToBeginningOfDocument:)) code = NOVA_KEY_HOME;
    else if (selector == @selector(moveToEndOfLine:) || selector == @selector(moveToRightEndOfLine:) ||
             selector == @selector(moveToEndOfDocument:)) code = NOVA_KEY_END;
    else if (selector == @selector(deleteBackward:)) code = NOVA_KEY_BACKSPACE;
    else if (selector == @selector(deleteForward:)) code = NOVA_KEY_DELETE;
    else if (selector == @selector(insertNewline:)) code = NOVA_KEY_ENTER;
    else if (selector == @selector(insertTab:)) code = NOVA_KEY_TAB;
    else if (selector == @selector(cancelOperation:)) {
        code = NOVA_KEY_ESCAPE;
        /* Escape cancels the input context's composition. Clearing the store
         * here is what makes the app stop painting the preedit; without it a
         * cancelled composition would remain on screen forever. */
        if (nova_marked_text_store.length > 0) {
            nova_marked_text_store = nil;
            nova_gui_trace("ime: cancelOperation cleared marked text");
        }
    }
    else if (selector == @selector(pageUp:) || selector == @selector(scrollPageUp:)) code = NOVA_KEY_PAGE_UP;
    else if (selector == @selector(pageDown:) || selector == @selector(scrollPageDown:)) code = NOVA_KEY_PAGE_DOWN;
    if (code >= 0) nova_gui_emit(NOVA_GUI_KEY, code, 0, 0, mods, 0);
}

/* Marked (uncommitted) text, so the address field can paint the composition
 * under the caret while the IME's candidate window is open. */
nova_str nova_gui_marked_text(void) {
    if (nova_marked_text_store.length == 0) return nova_gui_empty();
    const char *utf8 = [nova_marked_text_store UTF8String];
    if (!utf8) return nova_gui_empty();
    size_t length = strlen(utf8);
    char *copy = (char *)malloc(length + 1);
    if (!copy) return nova_gui_empty();
    memcpy(copy, utf8, length + 1);
    nova_str result = {copy, (int64_t)length};
    return result;
}

/* Key releases let a program distinguish "held" from "tapped": the arrows are
 * sampled every tick while held, instead of relying on the OS repeat delay. */
- (void)keyUp:(NSEvent *)event {
    int64_t mods = nova_gui_modifiers(event.modifierFlags);
    int64_t code = nova_gui_key_code(event, mods);
    nova_gui_trace("keyUp keyCode=%d code=%lld", (int)event.keyCode, code);
    nova_gui_emit(NOVA_GUI_KEY_UP, code, 0, 0, mods, 0);
}

- (void)flagsChanged:(NSEvent *)event {
    /* Keep the modifier state fresh so a later click reports shift/command. */
    nova_gui_emit(NOVA_GUI_NONE, 0, 0, 0, nova_gui_modifiers(event.modifierFlags), 0);
}

/* Without this the click that activates an inactive window is swallowed by
 * AppKit: the app comes forward but the click is never delivered, so the first
 * click on every control appears to do nothing. */
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}

- (void)mouseDown:(NSEvent *)event {
    /* The first click on an inactive window has to pull the app forward. */
    nova_gui_activate_window();
    NSPoint point = [self nova_point:event];
    /* The click count rides in the event code so the app can tell a single
     * click (place the caret) from a double (select word) or triple (select
     * all) without a second host API. */
    nova_gui_emit(NOVA_GUI_MOUSE_DOWN, (int64_t)event.clickCount, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 1);
    nova_gui_trace("mouseDown point=%.0f,%.0f frame=%dx%d viewH=%.0f key=%d active=%d",
                   point.x, point.y, (int)nova_w, (int)nova_h, self.bounds.size.height,
                   (int)nova_window.isKeyWindow, (int)NSApp.isActive);
    /* The window hides the system title bar and draws its own strip, so
     * dragging there has to be done by hand. Apps that know which of their
     * presses are background (the browser: the whole tab strip and toolbar)
     * call nova_gui_begin_window_drag instead, so a press on a tab is never
     * also a window drag. The traffic lights own the top left corner and get
     * their clicks from the window server, not from here. */
    if (!nova_manual_drag && point.y < 35 && !(point.x < 76 && point.y < 28)) {
        [nova_window performWindowDragWithEvent:event];
        return;
    }
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint point = [self nova_point:event];
    nova_gui_emit(NOVA_GUI_MOUSE_UP, 0, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 1);
}

- (void)rightMouseDown:(NSEvent *)event {
    NSPoint point = [self nova_point:event];
    nova_gui_emit(NOVA_GUI_MOUSE_DOWN, 1, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 2);
}

- (void)rightMouseUp:(NSEvent *)event {
    NSPoint point = [self nova_point:event];
    nova_gui_emit(NOVA_GUI_MOUSE_UP, 0, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 2);
}

/* The middle button pans in both workspaces, the way Godot and Unity navigate
 * a viewport. The button number rides in the delta slot, so `code` stays the
 * click count and a middle double-click still reads as two. */
- (void)otherMouseDown:(NSEvent *)event {
    NSPoint point = [self nova_point:event];
    nova_gui_emit(NOVA_GUI_MOUSE_DOWN, 1, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 3);
}

- (void)otherMouseUp:(NSEvent *)event {
    NSPoint point = [self nova_point:event];
    nova_gui_emit(NOVA_GUI_MOUSE_UP, 0, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 3);
}

- (void)otherMouseDragged:(NSEvent *)event {
    [self mouseDragged:event];
}

- (void)mouseMoved:(NSEvent *)event {
    if (nova_mouse_captured) {
        nova_gui_emit(NOVA_GUI_MOUSE_LOOK, 0, (int64_t)lround(event.deltaX),
                      (int64_t)lround(event.deltaY), nova_gui_modifiers(event.modifierFlags), 0);
        return;
    }
    NSPoint point = [self nova_point:event];
    nova_gui_emit(NOVA_GUI_MOUSE_MOVE, 0, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 0);
}

- (void)mouseDragged:(NSEvent *)event {
    if (nova_mouse_captured) {
        nova_gui_emit(NOVA_GUI_MOUSE_LOOK, 0, (int64_t)lround(event.deltaX),
                      (int64_t)lround(event.deltaY), nova_gui_modifiers(event.modifierFlags), 0);
        return;
    }
    NSPoint point = [self nova_point:event];
    nova_gui_emit(NOVA_GUI_DRAG, 0, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), 1);
}

- (void)rightMouseDragged:(NSEvent *)event {
    [self mouseDragged:event];
}

- (void)scrollWheel:(NSEvent *)event {
    NSPoint point = [self nova_point:event];
    CGFloat delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10.0;
    if (delta == 0.0) return;
    nova_gui_emit(NOVA_GUI_SCROLL, 0, (int64_t)point.x, (int64_t)point.y, nova_gui_modifiers(event.modifierFlags), (int64_t)lround(delta));
}

- (void)updateTrackingAreas {
    for (NSTrackingArea *area in [self trackingAreas]) {
        [self removeTrackingArea:area];
    }
    NSTrackingAreaOptions options = NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
                                    NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect;
    NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:[self bounds]
                                                        options:options
                                                          owner:self
                                                       userInfo:nil];
    [self addTrackingArea:area];
}

@end

@interface NovaGuiDelegate : NSObject <NSWindowDelegate, NSApplicationDelegate>
@end

@implementation NovaGuiDelegate

/* Menu action: ask LaunchServices to open web addresses with this bundle. The
 * system can decline when the bundle is not registered; the result is logged
 * and the status command reports it. */
- (void)novaMakeDefaultBrowser:(id)sender {
    (void)sender;
    int64_t set = nova_gui_set_default_browser();
    nova_gui_trace("default browser set=%lld state=%lld",
                   (long long)set, (long long)nova_gui_default_browser_state());
}

/* LaunchServices sends an open/reopen Apple Event when the bundle is started
 * from Finder or `open`. This app has no restorable documents, so it declines
 * state restoration in both directions. */

- (BOOL)applicationShouldSaveApplicationState:(NSApplication *)sender {
    (void)sender;
    return NO;
}

- (BOOL)applicationShouldRestoreApplicationState:(NSApplication *)sender {
    (void)sender;
    return NO;
}

- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app {
    (void)app;
    return YES;
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    (void)sender;
    nova_running = 0;
    nova_gui_emit(NOVA_GUI_CLOSE, 0, 0, 0, 0, 0);
    return NO;
}

/* Activation arrives asynchronously after `activate`, so the window has to be
 * made key when it lands. An active app whose window is not key receives mouse
 * events but no key events at all — which looks like a frozen editor. */
- (void)applicationDidBecomeActive:(NSNotification *)notification {
    (void)notification;
    nova_gui_trace("applicationDidBecomeActive window=%p", (__bridge void *)nova_window);
    if (nova_window) {
        [nova_window makeKeyAndOrderFront:nil];
        if (nova_view) [nova_window makeFirstResponder:nova_view];
    }
    nova_gui_emit(NOVA_GUI_REPAINT, 0, 0, 0, 0, 0);
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    (void)notification;
    nova_gui_trace("windowDidBecomeKey");
    nova_gui_emit(NOVA_GUI_REPAINT, 0, 0, 0, 0, 0);
}

/* Clicking the Dock icon, or opening an already running app, arrives as a
 * reopen. Without this the window stays behind whatever is in front, which
 * looks exactly like an app that ignores clicks. */
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    (void)app;
    nova_gui_trace("reopen visible=%d", (int)visible);
    if (nova_window) {
        if (!visible) [nova_window makeKeyAndOrderFront:nil];
        nova_gui_activate_window();
    }
    /* NO means "handled here": returning YES also asks AppKit to run its own
     * window-restoration pass, which has nothing to restore and never returns
     * when the bundle is started by LaunchServices. */
    return NO;
}

- (void)windowDidResignKey:(NSNotification *)notification {
    (void)notification;
    nova_gui_trace("windowDidResignKey active=%d", (int)NSApp.isActive);
    nova_gui_emit(NOVA_GUI_REPAINT, 0, 0, 0, 0, 0);
}

- (void)windowDidResize:(NSNotification *)notification {
    (void)notification;
    NSSize size = nova_view ? nova_view.bounds.size : NSMakeSize(nova_w, nova_h);
    nova_gui_emit(NOVA_GUI_RESIZE, 0, (int64_t)size.width, (int64_t)size.height, 0, 0);
}

@end

static NovaGuiDelegate *nova_delegate = nil;

/* ------------------------------------------------------------------ */
/* Menu bar                                                           */
/* ------------------------------------------------------------------ */

/* A menu item enqueues the same key event the keyboard would produce, so a
 * command and its shortcut take exactly one path through the program. */
@interface NovaGuiMenuTarget : NSObject
@end

static NovaGuiMenuTarget *nova_menu_target = nil;
/* Tag of the item picked from a context menu, polled by the Nova loop. */
static int64_t nova_menu_choice = 0;

@implementation NovaGuiMenuTarget

- (void)menuCommand:(id)sender {
    int64_t tag = (int64_t)[(NSMenuItem *)sender tag];
    nova_gui_emit(NOVA_GUI_KEY, tag & 0xFFFF, 0, 0, (tag >> 16) & 0xF, 0);
}

- (void)openDocs:(id)sender {
    (void)sender;
    NSURL *url = [NSURL URLWithString:@"https://jd4rider.github.io/nova/"];
    if (url) [[NSWorkspace sharedWorkspace] openURL:url];
}

/* Context-menu item: the choice is polled next frame rather than delivered as
 * a callback, which matches the rest of the host's input contract. */
- (void)takeTabMenuChoice:(id)sender {
    nova_menu_choice = (int64_t)[(NSMenuItem *)sender tag];
}

@end

static void nova_gui_menu_item(NSMenu *menu, NSString *title, NSString *key,
                               NSEventModifierFlags mask, int64_t mods, int64_t code) {
    NSMenuItem *item = [menu addItemWithTitle:title action:@selector(menuCommand:)
                                keyEquivalent:key ? key : @""];
    item.tag = (code & 0xFFFF) | ((mods & 0xF) << 16);
    item.keyEquivalentModifierMask = mask;
    item.target = nova_menu_target;
}

/* Without a menu bar the app looks like a stray window: macOS only gives a
 * process its own menu bar when the app is properly launched and activated. */
static void nova_gui_build_menu(void) {
    nova_menu_target = [[NovaGuiMenuTarget alloc] init];
    NSMenu *menubar = [[NSMenu alloc] init];
    NSEventModifierFlags command = NSEventModifierFlagCommand;

    NSMenuItem *app_item = [[NSMenuItem alloc] init];
    [menubar addItem:app_item];
    NSString *app_name = nova_title.length > 0 ? nova_title : @"Nova";
    NSMenu *app = [[NSMenu alloc] initWithTitle:app_name];
    [app addItemWithTitle:[NSString stringWithFormat:@"About %@", app_name]
                  action:@selector(orderFrontStandardAboutPanel:)
           keyEquivalent:@""];
    /* nil target: the respondable chain reaches the app delegate, which owns
     * the LaunchServices call. Selecting it twice is harmless. */
    [app addItemWithTitle:[NSString stringWithFormat:@"Make %@ the Default Browser", app_name]
                  action:@selector(novaMakeDefaultBrowser:)
           keyEquivalent:@""];
    [app addItem:[NSMenuItem separatorItem]];
    nova_gui_menu_item(app, @"Settings…", @",", command, NOVA_MOD_COMMAND, ',');
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:[NSString stringWithFormat:@"Hide %@", app_name]
                  action:@selector(hide:) keyEquivalent:@"h"];
    NSMenuItem *hide_others = [app addItemWithTitle:@"Hide Others"
                                            action:@selector(hideOtherApplications:)
                                     keyEquivalent:@"h"];
    hide_others.keyEquivalentModifierMask = command | NSEventModifierFlagOption;
    [app addItemWithTitle:@"Show All" action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [app addItem:[NSMenuItem separatorItem]];
    [app addItemWithTitle:[NSString stringWithFormat:@"Quit %@", app_name]
                  action:@selector(terminate:) keyEquivalent:@"q"];
    app_item.submenu = app;

    NSMenuItem *file_item = [[NSMenuItem alloc] init];
    [menubar addItem:file_item];
    NSMenu *file = [[NSMenu alloc] initWithTitle:@"File"];
    nova_gui_menu_item(file, @"Open File…", @"o", command, NOVA_MOD_COMMAND, 'o');
    nova_gui_menu_item(file, @"Open Folder…", @"O", command | NSEventModifierFlagShift,
                       NOVA_MOD_COMMAND | NOVA_MOD_SHIFT, 'O');
    [file addItem:[NSMenuItem separatorItem]];
    nova_gui_menu_item(file, @"Go to File…", @"p", command, NOVA_MOD_COMMAND, 'p');
    nova_gui_menu_item(file, @"Close Tab", @"w", command, NOVA_MOD_COMMAND, 'w');
    [file addItem:[NSMenuItem separatorItem]];
    nova_gui_menu_item(file, @"Save", @"s", command, NOVA_MOD_COMMAND, 's');
    [file addItem:[NSMenuItem separatorItem]];
    nova_gui_menu_item(file, @"Build", @"b", command, NOVA_MOD_COMMAND, 'b');
    nova_gui_menu_item(file, @"Check", @"B", command | NSEventModifierFlagShift,
                       NOVA_MOD_COMMAND | NOVA_MOD_SHIFT, 'b');
    nova_gui_menu_item(file, @"Build and Run in Terminal", @"r", command, NOVA_MOD_COMMAND, 'r');
    file_item.submenu = file;

    NSMenuItem *edit_item = [[NSMenuItem alloc] init];
    [menubar addItem:edit_item];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    nova_gui_menu_item(edit, @"Undo", @"z", command, NOVA_MOD_COMMAND, 'z');
    nova_gui_menu_item(edit, @"Redo", @"Z", command | NSEventModifierFlagShift,
                       NOVA_MOD_COMMAND | NOVA_MOD_SHIFT, 'z');
    [edit addItem:[NSMenuItem separatorItem]];
    nova_gui_menu_item(edit, @"Cut", @"x", command, NOVA_MOD_COMMAND, 'x');
    nova_gui_menu_item(edit, @"Copy", @"c", command, NOVA_MOD_COMMAND, 'c');
    nova_gui_menu_item(edit, @"Paste", @"v", command, NOVA_MOD_COMMAND, 'v');
    nova_gui_menu_item(edit, @"Select All", @"a", command, NOVA_MOD_COMMAND, 'a');
    [edit addItem:[NSMenuItem separatorItem]];
    nova_gui_menu_item(edit, @"Find", @"f", command, NOVA_MOD_COMMAND, 'f');
    edit_item.submenu = edit;

    NSMenuItem *view_item = [[NSMenuItem alloc] init];
    [menubar addItem:view_item];
    NSMenu *view = [[NSMenu alloc] initWithTitle:@"View"];
    nova_gui_menu_item(view, @"Command Palette…", @"P", command | NSEventModifierFlagShift,
                       NOVA_MOD_COMMAND | NOVA_MOD_SHIFT, 'p');
    nova_gui_menu_item(view, @"Toggle Sidebar", @"E", command | NSEventModifierFlagShift,
                       NOVA_MOD_COMMAND | NOVA_MOD_SHIFT, 'e');
    nova_gui_menu_item(view, @"Toggle Panel", @"`", command, NOVA_MOD_COMMAND, '`');
    view_item.submenu = view;

    NSMenuItem *window_item = [[NSMenuItem alloc] init];
    [menubar addItem:window_item];
    NSMenu *window = [[NSMenu alloc] initWithTitle:@"Window"];
    [window addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [window addItemWithTitle:@"Zoom" action:@selector(performZoom:) keyEquivalent:@""];
    [window addItem:[NSMenuItem separatorItem]];
    NSMenuItem *full = [window addItemWithTitle:@"Enter Full Screen"
                                         action:@selector(toggleFullScreen:)
                                  keyEquivalent:@"f"];
    full.keyEquivalentModifierMask = command | NSEventModifierFlagControl;
    window_item.submenu = window;
    [NSApp setWindowsMenu:window];

    NSMenuItem *help_item = [[NSMenuItem alloc] init];
    [menubar addItem:help_item];
    NSMenu *help = [[NSMenu alloc] initWithTitle:@"Help"];
    NSMenuItem *docs = [help addItemWithTitle:@"Nova Documentation"
                                       action:@selector(openDocs:)
                                keyEquivalent:@""];
    docs.target = nova_menu_target;
    help_item.submenu = help;
    [NSApp setHelpMenu:help];

    [NSApp setMainMenu:menubar];
}

/* ------------------------------------------------------------------ */
/* Framebuffer                                                        */
/* ------------------------------------------------------------------ */

static void nova_gui_build_context(void) {
    if (nova_ctx) {
        CGContextRelease(nova_ctx);
        nova_ctx = NULL;
    }
    if (nova_image) {
        CGImageRelease(nova_image);
        nova_image = NULL;
    }
    if (nova_w <= 0 || nova_h <= 0) return;
    size_t pixels_w = (size_t)(nova_w * nova_scale);
    size_t pixels_h = (size_t)(nova_h * nova_scale);
    /* sRGB, not DeviceRGB. DeviceRGB is Generic RGB with a 1.8 gamma, so
     * compositing it into an sRGB window lifts every midtone: #1e1e1e arrives
     * as roughly #2c2c2c and the whole UI reads as washed out. */
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    nova_ctx = CGBitmapContextCreate(NULL, pixels_w, pixels_h, 8, 0, space,
                                     kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!nova_ctx) return;
    /* Top-left origin with y growing downward, expressed in points. */
    CGContextTranslateCTM(nova_ctx, 0, (CGFloat)pixels_h);
    CGContextScaleCTM(nova_ctx, (CGFloat)nova_scale, -(CGFloat)nova_scale);
    CGContextSetShouldAntialias(nova_ctx, true);
    CGContextSetLineWidth(nova_ctx, 1.0);
    CGContextSetTextMatrix(nova_ctx, CGAffineTransformMakeScale(1.0, -1.0));
}

/* Rebuild the bitmap when the window is resized, and re-clamp the clip stack. */
static void nova_gui_sync_size(void) {
    if (!nova_view) return;
    int64_t width = (int64_t)lround(nova_view.bounds.size.width);
    int64_t height = (int64_t)lround(nova_view.bounds.size.height);
    if (width <= 0 || height <= 0) return;
    if (width == nova_w && height == nova_h && nova_ctx) return;
    nova_w = width;
    nova_h = height;
    nova_clip_depth = 0;
    nova_gui_build_context();
}

static CGColorRef nova_gui_color(int64_t rgb) {
    CGFloat components[4] = {
        (CGFloat)((rgb >> 16) & 0xFF) / 255.0,
        (CGFloat)((rgb >> 8) & 0xFF) / 255.0,
        (CGFloat)(rgb & 0xFF) / 255.0,
        1.0,
    };
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGColorRef color = CGColorCreate(space, components);
    CGColorSpaceRelease(space);
    return color;
}

/* The monospaced family is a setting, not a constant: terminals want a Nerd
 * Font for its icons, editors may want Menlo. The cache lives at file scope so
 * changing the family can drop it. */
static char nova_mono_family[160] = {0};
static int nova_mono_ready = 0;
static CTFontRef nova_font_cache[3][8][80];

static void nova_mono_pick(void) {
    if (nova_mono_ready) return;
    nova_mono_ready = 1;
    const char *env = getenv("NOVA_MONO_FONT");
    if (env && env[0]) {
        snprintf(nova_mono_family, sizeof(nova_mono_family), "%s", env);
        return;
    }
    @autoreleasepool {
        NSString *best = nil;
        NSString *any_nerd = nil;
        for (NSString *name in [[NSFontManager sharedFontManager] availableFontFamilies]) {
            if ([name rangeOfString:@"Nerd Font"].location == NSNotFound) continue;
            if (!any_nerd) any_nerd = name;
            if (!best && [name rangeOfString:@"Mono"].location != NSNotFound) best = name;
        }
        NSString *chosen = best ? best : any_nerd;
        if (!chosen) chosen = @"Menlo";
        snprintf(nova_mono_family, sizeof(nova_mono_family), "%s", [chosen UTF8String]);
    }
}

static const char *nova_mono_name(void) {
    nova_mono_pick();
    return nova_mono_family;
}

/* Families: 0 system sans, 1 monospaced, 2 serif. Style bits: 1 bold,
 * 2 italic, 4 underline. CoreText owns shaping, fallback and glyph metrics;
 * Writer owns line breaking, pagination and painting order. */
static CTFontRef nova_gui_font_style(int64_t size, int64_t family, int64_t style) {
    int index = (int)(size < 1 ? 1 : (size > 79 ? 79 : size));
    int fam = family < 0 ? 0 : (family > 2 ? 2 : (int)family);
    int st = (int)(style & 7);
    if (!nova_font_cache[fam][st][index]) {
        CTFontRef font = NULL;
        if (fam == 1) {
            CFStringRef mono_family = CFStringCreateWithCString(NULL, nova_mono_name(), kCFStringEncodingUTF8);
            if (mono_family) {
                font = CTFontCreateWithName(mono_family, (CGFloat)index, NULL);
                CFRelease(mono_family);
            }
        } else if (fam == 2) {
            font = CTFontCreateWithName(CFSTR("Times New Roman"), (CGFloat)index, NULL);
        }
        if (!font) {
            font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, (CGFloat)index, NULL);
        }
        if (!font) {
            font = CTFontCreateWithName(CFSTR("Helvetica"), (CGFloat)index, NULL);
        }
        CTFontSymbolicTraits traits = 0;
        if (st & 1) traits |= kCTFontBoldTrait;
        if (st & 2) traits |= kCTFontItalicTrait;
        if (font && traits) {
            CTFontRef styled = CTFontCreateCopyWithSymbolicTraits(font, (CGFloat)index, NULL, traits, traits);
            if (styled) {
                CFRelease(font);
                font = styled;
            }
        }
        nova_font_cache[fam][st][index] = font;
    }
    return nova_font_cache[fam][st][index];
}

static CTFontRef nova_gui_font(int64_t size, int64_t mono) {
    return nova_gui_font_style(size, mono ? 1 : 0, 0);
}

static CTLineRef nova_gui_make_line(nova_str text, int64_t size, int64_t family, int64_t style) {
    if (!text.ptr || text.len <= 0) return NULL;
    CFStringRef string = CFStringCreateWithBytes(NULL, (const UInt8 *)text.ptr, (CFIndex)text.len,
                                                 kCFStringEncodingUTF8, false);
    if (!string) return NULL;
    CTFontRef font = nova_gui_font_style(size, family, style);
    /* Without this flag CTLineDraw ignores the fill colour set on the context
     * and paints the line black, which makes every label invisible on a dark
     * background. The line is cached per (text, size, family, style), so the
     * colour has to come from the context at draw time rather than from an
     * attribute. Underline is the one style CoreText must apply while shaping. */
    int underline = (style & 4) ? kCTUnderlineStyleSingle : kCTUnderlineStyleNone;
    CFNumberRef underline_value = CFNumberCreate(NULL, kCFNumberIntType, &underline);
    const void *keys[3] = { kCTFontAttributeName, kCTForegroundColorFromContextAttributeName,
                            kCTUnderlineStyleAttributeName };
    const void *values[3] = { font, kCFBooleanTrue, underline_value };
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 3,
                                                    &kCFTypeDictionaryKeyCallBacks,
                                                    &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef attributed = CFAttributedStringCreate(NULL, string, attributes);
    CTLineRef line = CTLineCreateWithAttributedString(attributed);
    CFRelease(attributed);
    CFRelease(attributes);
    if (underline_value) CFRelease(underline_value);
    CFRelease(string);
    return line;
}

#include <stdint.h>
#include <string.h>
#include <pthread.h>

/* An immediate-mode loop redraws the same strings many times a second, and
 * building a CTLine (attribute dictionary, font lookup, shaping) costs far more
 * than drawing it. These are the most recently used lines, keyed by content. */
#define NOVA_LINE_CACHE 512

typedef struct {
    uint64_t hash;
    char *bytes;
    int64_t len;
    int64_t size;
    int64_t family;
    int64_t style;
    CTLineRef line;
} NovaLineEntry;

static NovaLineEntry nova_lines[NOVA_LINE_CACHE];

static CTLineRef nova_gui_cached_line(nova_str text, int64_t size, int64_t family, int64_t style) {
    if (!text.ptr || text.len <= 0 || text.len > 2048) return NULL;
    uint64_t hash = 1469598103934665603ULL;
    int64_t i = 0;
    while (i < text.len) {
        hash = (hash ^ (uint64_t)(unsigned char)text.ptr[i]) * 1099511628211ULL;
        i = i + 1;
    }
    hash = hash * 1099511628211ULL ^ (uint64_t)size;
    hash = hash * 1099511628211ULL ^ (uint64_t)family;
    hash = hash * 1099511628211ULL ^ (uint64_t)style;
    NovaLineEntry *entry = &nova_lines[hash % NOVA_LINE_CACHE];
    if (entry->line && entry->hash == hash && entry->size == size &&
        entry->family == family && entry->style == style &&
        entry->len == text.len && entry->bytes &&
        memcmp(entry->bytes, text.ptr, (size_t)text.len) == 0) {
        return (CTLineRef)CFRetain(entry->line);
    }
    CTLineRef line = nova_gui_make_line(text, size, family, style);
    if (!line) return NULL;
    if (entry->line) CFRelease(entry->line);
    free(entry->bytes);
    entry->bytes = (char *)malloc((size_t)text.len);
    if (entry->bytes) memcpy(entry->bytes, text.ptr, (size_t)text.len);
    entry->len = entry->bytes ? text.len : 0;
    entry->size = size;
    entry->family = family;
    entry->style = style;
    entry->hash = hash;
    entry->line = line;                /* the cache owns this reference */
    return (CTLineRef)CFRetain(line);  /* the caller owns its own */
}

/* ------------------------------------------------------------------ */
/* Public API                                                         */
/* ------------------------------------------------------------------ */

/* Persistent UI is AppKit's own window memory: it has nothing to restore here
 * (the browser restores a text session itself), and after a crash it raises a
 * modal "restore windows?" alert that can sit behind the window and block the
 * main loop forever. `ApplePersistenceIgnoreState` is read before AppKit builds
 * the restorer, so it must be set before NSApplication exists. */
static void nova_gui_disable_persistence(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:YES forKey:@"ApplePersistenceIgnoreState"];
    [defaults setBool:NO forKey:@"NSQuitAlwaysKeepsWindows"];
    NSString *bundle_id = [[NSBundle mainBundle] bundleIdentifier];
    if (bundle_id.length == 0) return;
    NSString *dir = [@"~/Library/Saved Application State" stringByExpandingTildeInPath];
    NSString *path = [dir stringByAppendingPathComponent:[bundle_id stringByAppendingString:@".savedState"]];
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

/* Last line of defence: a system modal (the crash-restore alert, a permission
 * prompt) runs its own nested loop and the Nova loop simply stops. Aborting it
 * is better than an app that looks hung; the trace records what happened. */
/* Set while this file runs one of its own modal panels; the guard must not
 * dismiss a dialog the app itself opened. */
static int nova_gui_own_modal = 0;

static void nova_gui_install_modal_guard(void) {
    NSTimer *guard = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        NSWindow *modal = [NSApp modalWindow];
        if (modal && !nova_gui_own_modal) {
            nova_gui_trace("aborting modal window");
            [NSApp abortModal];
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:guard forMode:NSDefaultRunLoopMode];
    [[NSRunLoop mainRunLoop] addTimer:guard forMode:NSModalPanelRunLoopMode];
    [[NSRunLoop mainRunLoop] addTimer:guard forMode:NSRunLoopCommonModes];
}

/* Tab context menu. Nova decides which tab was right-clicked (it owns the tab
 * geometry) and only asks for the menu; the picked tag comes back through
 * nova_gui_menu_result(). The menu runs AppKit's tracking loop, so the modal
 * guard is told this is the app's own panel. */
static NSMenu *nova_gui_build_tab_menu(int64_t tabs) {
    if (!nova_menu_target) return nil;
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Tab"];

    NSMenuItem *item = [menu addItemWithTitle:@"New Tab"
                                       action:@selector(takeTabMenuChoice:)
                                keyEquivalent:@"t"];
    item.tag = 1;
    item.target = nova_menu_target;
    item.keyEquivalentModifierMask = NSEventModifierFlagCommand;

    item = [menu addItemWithTitle:@"Duplicate Tab"
                           action:@selector(takeTabMenuChoice:)
                    keyEquivalent:@""];
    item.tag = 2;
    item.target = nova_menu_target;
    item.enabled = tabs < 6;

    item = [menu addItemWithTitle:@"Close Tab"
                           action:@selector(takeTabMenuChoice:)
                    keyEquivalent:@"w"];
    item.tag = 3;
    item.target = nova_menu_target;
    item.keyEquivalentModifierMask = NSEventModifierFlagCommand;

    item = [menu addItemWithTitle:@"Close Other Tabs"
                           action:@selector(takeTabMenuChoice:)
                    keyEquivalent:@""];
    item.tag = 4;
    item.target = nova_menu_target;
    item.enabled = tabs > 1;
    return menu;
}

/* NOVA_BROWSER_TAB_MENU_ITEMS builds the menu once and reports it without
 * showing it, so the item set and target wiring are testable without a click. */
static void nova_gui_menu_probe(void) {
    const char *env = getenv("NOVA_BROWSER_TAB_MENU_ITEMS");
    if (!env || !env[0]) return;
    static int done = 0;
    if (done) return;
    done = 1;
    NSMenu *menu = nova_gui_build_tab_menu(1);
    if (!menu) return;
    NSMutableString *titles = [NSMutableString string];
    NSMutableString *enabled = [NSMutableString string];
    for (NSMenuItem *item in menu.itemArray) {
        if (titles.length > 0) {
            [titles appendString:@"|"];
            [enabled appendString:@","];
        }
        [titles appendString:item.title];
        [enabled appendString:(item.isEnabled ? @"1" : @"0")];
    }
    printf("menu: items=%s enabled=%s\n", [titles UTF8String], [enabled UTF8String]);
    fflush(stdout);
}

void nova_gui_tab_menu(int64_t tabs) {
    if (!nova_window || !nova_view) return;
    if (tabs < 1) return;
    NSMenu *menu = nova_gui_build_tab_menu(tabs);
    if (!menu) return;

    /* The menu opens at the pointer, not at the tab: that is where the user
     * looked when they right-clicked. */
    NSPoint screen = [NSEvent mouseLocation];
    NSPoint window_point = [nova_window convertPointFromScreen:screen];
    NSPoint view_point = [nova_view convertPoint:window_point fromView:nil];
    nova_gui_own_modal = 1;
    [menu popUpMenuPositioningItem:nil atLocation:view_point inView:nova_view];
    nova_gui_own_modal = 0;
}

int64_t nova_gui_menu_result(void) {
    int64_t choice = nova_menu_choice;
    nova_menu_choice = 0;
    return choice;
}

int64_t nova_gui_open(nova_str title, int64_t width, int64_t height) {
    @autoreleasepool {
        nova_title = [[NSMutableString alloc] initWithBytes:title.ptr ? title.ptr : ""
                                                     length:(NSUInteger)(title.len > 0 ? title.len : 0)
                                                   encoding:NSUTF8StringEncoding];
        if (!nova_title) nova_title = [NSMutableString stringWithString:@"Nova"];

        nova_gui_disable_persistence();
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        nova_gui_install_modal_guard();

        nova_gui_build_menu();

        NSRect frame = NSMakeRect(0, 0, (CGFloat)width, (CGFloat)height);
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                  NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
                                  NSWindowStyleMaskFullSizeContentView;
        nova_window = [[NSWindow alloc] initWithContentRect:frame
                                                  styleMask:style
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    /* The window is owned by the Nova loop and has no document model, so
     * AppKit's restorable-state bookkeeping cannot do anything useful with it.
     * Leaving it on makes the reopen Apple Event run a restoration pass that
     * never completes, which hangs the app when it is launched from Finder. */
    [nova_window setRestorable:NO];
        if (!nova_window) return 0;

        nova_window.title = nova_title;
        nova_window.titlebarAppearsTransparent = YES;
        nova_window.titleVisibility = NSWindowTitleHidden;
        nova_window.backgroundColor = [NSColor colorWithCalibratedRed:0.094 green:0.094 blue:0.094 alpha:1.0];
        /* Frame for the framebuffer image: sRGB, so 0x1e1e1e stays 0x1e1e1e. */
        nova_window.colorSpace = [NSColorSpace sRGBColorSpace];
        /* Opaque, fully opaque content: a window that composites with alpha
         * picks up whatever is behind it and reads as washed out. */
        nova_window.opaque = YES;
        nova_window.alphaValue = 1.0;
        nova_window.minSize = NSMakeSize(720, 480);

        nova_view = [[NovaGuiView alloc] initWithFrame:frame];
        nova_window.contentView = nova_view;
        nova_delegate = [[NovaGuiDelegate alloc] init];
        nova_window.delegate = nova_delegate;
        [NSApp setDelegate:nova_delegate];

        [nova_window center];
        /* Tracking areas report motion only when the window asks for it; without
         * this the app cannot highlight anything under the pointer. */
        [nova_window setAcceptsMouseMovedEvents:YES];
        [nova_window makeKeyAndOrderFront:nil];
        [nova_window makeFirstResponder:nova_view];
        nova_gui_activate_window();
        nova_gui_trace("open %dx%d key=%d active=%d", (int)nova_w, (int)nova_h,
                       (int)nova_window.isKeyWindow, (int)NSApp.isActive);
        /* One turn so the window is ordered and its first frame can commit. */
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];

        NSScreen *screen = [nova_window screen];
        nova_scale = screen ? (int64_t)lround(screen.backingScaleFactor) : 1;
        if (nova_scale < 1) nova_scale = 1;
        nova_w = (int64_t)lround(nova_view.bounds.size.width);
        nova_h = (int64_t)lround(nova_view.bounds.size.height);
        nova_gui_build_context();
        if (!nova_ctx) return 0;
        nova_running = 1;
        return 1;
    }
}

int64_t nova_gui_is_open(void) {
    return nova_running;
}

int64_t nova_gui_width(void) {
    return nova_w;
}

/* Set by an app that hit-tests its own chrome. The host then leaves the title
 * strip alone and drags only when the app asks with
 * nova_gui_begin_window_drag(). */
void nova_gui_set_manual_drag(int64_t on) {
    nova_manual_drag = on ? 1 : 0;
}

/* Starts an interactive window move from the press the app is handling. The
 * mouse-down event is still current, which is what AppKit requires; the call
 * blocks until the drag ends, the same way the old title-strip code did. */
void nova_gui_begin_window_drag(void) {
    if (!nova_window) return;
    NSEvent *event = [NSApp currentEvent];
    if (!event) return;
    [nova_window performWindowDragWithEvent:event];
}

/* The traffic lights stay AppKit's own buttons: the window server delivers their
 * clicks, VoiceOver names them, and the green button keeps its zoom menu. Nova
 * only moves them onto the row it is drawing, because a full-size content view
 * otherwise pins them to the top of the window while the tab strip and toolbar
 * move with the layout. center_y is in Nova's top-left coordinates.
 *
 * The buttons live in AppKit's titlebar view, not in the window frame and not
 * in the content view. That view is 32 pt tall (not the window's height) and
 * uses bottom-up coordinates, so the row is placed from its own bounds. Using
 * the window height here put the buttons hundreds of points below the strip,
 * which is why they disappeared. A row the titlebar cannot hold is pulled up
 * so the three buttons stay whole instead of hanging off its bottom edge. */
void nova_gui_place_traffic_lights(int64_t center_y) {
    if (!nova_window) return;
    CGFloat x = 20;
    NSWindowButton kinds[3] = { NSWindowCloseButton, NSWindowMiniaturizeButton, NSWindowZoomButton };
    int i = 0;
    while (i < 3) {
        NSButton *button = [nova_window standardWindowButton:kinds[i]];
        if (button) {
            NSView *host = button.superview;
            NSRect frame = button.frame;
            CGFloat host_height = host ? host.bounds.size.height : nova_window.frame.size.height;
            CGFloat top = (CGFloat)center_y - frame.size.height / 2;
            if (top < 0) top = 0;
            if (host_height > frame.size.height && top > host_height - frame.size.height) {
                top = host_height - frame.size.height;
            }
            frame.origin.x = x - frame.size.width / 2;
            frame.origin.y = (host && !host.isFlipped) ? (host_height - top - frame.size.height) : top;
            button.frame = frame;
        }
        x += 20;
        i++;
    }
    static int64_t reported = -1;
    if (center_y != reported) {
        reported = center_y;
        NSButton *close = [nova_window standardWindowButton:NSWindowCloseButton];
        NSView *host = close.superview;
        const char *host_name = host ? NSStringFromClass([host class]).UTF8String : "none";
        long long placed = -1;
        if (close && host) {
            CGFloat bottom = close.frame.origin.y;
            CGFloat h = close.frame.size.height;
            placed = (long long)lround(host.isFlipped ? (bottom + h / 2)
                                                      : (host.bounds.size.height - bottom - h / 2));
        }
        nova_gui_trace("traffic center_y=%lld placed=%lld close=%.0f,%.0f host=%s flipped=%d hostH=%.0f buttonH=%.0f",
                       (long long)center_y, placed,
                       close ? close.frame.origin.x : -1.0,
                       close ? close.frame.origin.y : -1.0,
                       host_name,
                       host ? (int)host.isFlipped : -1,
                       host ? host.bounds.size.height : -1.0,
                       close ? close.frame.size.height : -1.0);
    }
}

/* Opaque native content-view handle for trusted platform adapters. The value
 * is an NSView pointer valid until nova_gui_close(); callers must stay on the
 * main thread. Browser and other embedders use this instead of exposing raw
 * Objective-C objects through the Nova type system. */
int64_t nova_gui_native_view(void) {
    return (int64_t)(intptr_t)(__bridge void *)nova_view;
}

/* Light/dark appearance for everything the chrome does not paint: menus,
 * dialogs and the page's prefers-color-scheme. */
void nova_gui_set_appearance(int64_t light) {
    if (!nova_window) return;
    NSAppearanceName name = light ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua;
    NSAppearance *appearance = [NSAppearance appearanceNamed:name];
    if (!appearance) return;
    nova_window.appearance = appearance;
    if (nova_view) nova_view.appearance = appearance;
    if (NSApp) NSApp.appearance = appearance;
}

/* The app decides the pointer shape from what its own hit test found. Called
 * every pass, but only a change touches AppKit, so steady frames cost nothing. */
/* Opt in to raw key events for printable keys. Text events keep flowing. */
void nova_gui_set_key_events(int64_t on) {
    nova_all_key_events = on ? 1 : 0;
}

/* Capture or release the pointer. While captured the app owns look control and
 * receives NOVA_GUI_MOUSE_LOOK deltas instead of absolute positions. */
int64_t nova_gui_set_mouse_captured(int64_t on) {
    on = on ? 1 : 0;
    if (on == nova_mouse_captured) return nova_mouse_captured;
    nova_mouse_captured = on;
    if (on) {
        CGDisplayHideCursor(kCGNullDirectDisplay);
        CGAssociateMouseAndMouseCursorPosition(false);
        [NSCursor hide];
    } else {
        [NSCursor unhide];
        CGAssociateMouseAndMouseCursorPosition(true);
        CGDisplayShowCursor(kCGNullDirectDisplay);
    }
    nova_gui_trace("mouse captured=%lld", (long long)nova_mouse_captured);
    return nova_mouse_captured;
}

int64_t nova_gui_mouse_captured(void) {
    return nova_mouse_captured;
}

int64_t nova_gui_is_fullscreen(void) {
    if (!nova_window) return 0;
    return (nova_window.styleMask & NSWindowStyleMaskFullScreen) ? 1 : 0;
}

/* Returns the state the window is heading into; the animation lands there. */
int64_t nova_gui_toggle_fullscreen(void) {
    if (!nova_window) return 0;
    [nova_window toggleFullScreen:nil];
    return (nova_window.styleMask & NSWindowStyleMaskFullScreen) ? 0 : 1;
}

void nova_gui_set_cursor(int64_t kind) {
    if (!nova_view) return;
    if (kind < 0 || kind > 2) kind = 0;
    if (kind == nova_cursor_kind) return;
    nova_cursor_kind = kind;
    [nova_gui_cursor(kind) set];
    [nova_view.window invalidateCursorRectsForView:nova_view];
}

int64_t nova_gui_height(void) {
    return nova_h;
}

/* Backing scale of the GUI bitmap. The 3D viewport renders at this size so its
 * pixels are native-resolution instead of being upscaled by the shell. */
int64_t nova_gui_scale(void) {
    return nova_scale;
}

/* Composites the latest offscreen Metal frame into the shell bitmap. The
 * caller has already clipped to the viewport and drawn its background. */
int64_t nova_gui_metal_frame(int64_t x, int64_t y, int64_t w, int64_t h) {
    if (!nova_ctx || w <= 0 || h <= 0) return 0;
    if (!nova_metal_frame_view) return 0;
    NovaMetalFrameView frame = {0};
    if (!nova_metal_frame_view(&frame)) return 0;
    if (!frame.pixels || frame.width <= 0 || frame.height <= 0 || frame.stride <= 0) return 0;

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGDataProviderRef provider = CGDataProviderCreateWithData(
        NULL, frame.pixels, (size_t)(frame.stride * frame.height), NULL);
    CGImageRef image = (space && provider)
        ? CGImageCreate((size_t)frame.width, (size_t)frame.height, 8, 32,
                        (size_t)frame.stride, space,
                        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
                        provider, NULL, false, kCGRenderingIntentDefault)
        : NULL;
    if (!image) {
        if (provider) CGDataProviderRelease(provider);
        if (space) CGColorSpaceRelease(space);
        return 0;
    }
    CGContextSaveGState(nova_ctx);
    CGContextTranslateCTM(nova_ctx, (CGFloat)x, (CGFloat)(y + h));
    CGContextScaleCTM(nova_ctx, 1.0, -1.0);
    CGContextSetInterpolationQuality(nova_ctx, kCGInterpolationLow);
    CGContextDrawImage(nova_ctx, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), image);
    CGContextRestoreGState(nova_ctx);
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    return 1;
}

void nova_gui_begin(void) {
    nova_gui_sync_size();
    nova_clip_depth = 0;
    if (nova_ctx) {
        CGContextRestoreGState(nova_ctx);
        CGContextSaveGState(nova_ctx);
        CGContextSetTextMatrix(nova_ctx, CGAffineTransformMakeScale(1.0, -1.0));
        CGContextSetLineWidth(nova_ctx, 1.0);
    }
}

void nova_gui_clear(int64_t rgb) {
    if (!nova_ctx) return;
    CGColorRef color = nova_gui_color(rgb);
    CGContextSetFillColorWithColor(nova_ctx, color);
    CGContextFillRect(nova_ctx, CGRectMake(0, 0, (CGFloat)nova_w, (CGFloat)nova_h));
    CGColorRelease(color);
}

void nova_gui_rect(int64_t x, int64_t y, int64_t w, int64_t h, int64_t rgb) {
    if (!nova_ctx || w <= 0 || h <= 0) return;
    CGColorRef color = nova_gui_color(rgb);
    CGContextSetFillColorWithColor(nova_ctx, color);
    CGContextFillRect(nova_ctx, CGRectMake((CGFloat)x, (CGFloat)y, (CGFloat)w, (CGFloat)h));
    CGColorRelease(color);
}

void nova_gui_rect_alpha(int64_t x, int64_t y, int64_t w, int64_t h, int64_t rgb, int64_t alpha) {
    if (!nova_ctx || w <= 0 || h <= 0) return;
    CGFloat a = (CGFloat)(alpha < 0 ? 0 : (alpha > 255 ? 255 : alpha)) / 255.0;
    CGFloat components[4] = {
        (CGFloat)((rgb >> 16) & 0xFF) / 255.0,
        (CGFloat)((rgb >> 8) & 0xFF) / 255.0,
        (CGFloat)(rgb & 0xFF) / 255.0,
        a,
    };
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef color = CGColorCreate(space, components);
    CGColorSpaceRelease(space);
    CGContextSetFillColorWithColor(nova_ctx, color);
    CGContextFillRect(nova_ctx, CGRectMake((CGFloat)x, (CGFloat)y, (CGFloat)w, (CGFloat)h));
    CGColorRelease(color);
}

/* Draws an image file (PNG, JPEG, ICO) into the top-left rectangle. The
 * context counts y downwards, so the image is flipped locally. */
int64_t nova_gui_image(nova_str path, int64_t x, int64_t y, int64_t w, int64_t h) {
    if (!nova_ctx || w <= 0 || h <= 0 || !path.ptr || path.len <= 0) return 0;
    NSString *file = [[NSString alloc] initWithBytes:path.ptr
                                              length:(NSUInteger)path.len
                                            encoding:NSUTF8StringEncoding];
    if (!file) return 0;
    NSImage *image = [[NSImage alloc] initWithContentsOfFile:file];
    if (!image) return 0;
    CGImageRef cg = [image CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cg) return 0;
    CGContextSaveGState(nova_ctx);
    CGContextTranslateCTM(nova_ctx, (CGFloat)x, (CGFloat)(y + h));
    CGContextScaleCTM(nova_ctx, 1.0, -1.0);
    CGContextSetInterpolationQuality(nova_ctx, kCGInterpolationHigh);
    CGContextDrawImage(nova_ctx, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), cg);
    CGContextRestoreGState(nova_ctx);
    return 1;
}

void nova_gui_round_rect(int64_t x, int64_t y, int64_t w, int64_t h, int64_t radius, int64_t rgb) {
    if (!nova_ctx || w <= 0 || h <= 0) return;
    CGFloat r = (CGFloat)(radius > 0 ? radius : 0);
    CGFloat limit = (CGFloat)(w < h ? w : h) / 2.0;
    if (r > limit) r = limit;
    CGRect rect = CGRectMake((CGFloat)x, (CGFloat)y, (CGFloat)w, (CGFloat)h);
    CGColorRef color = nova_gui_color(rgb);
    if (r <= 0) {
        CGContextSetFillColorWithColor(nova_ctx, color);
        CGContextFillRect(nova_ctx, rect);
    } else {
        CGPathRef path = CGPathCreateWithRoundedRect(rect, r, r, NULL);
        CGContextAddPath(nova_ctx, path);
        CGContextSetFillColorWithColor(nova_ctx, color);
        CGContextFillPath(nova_ctx);
        CGPathRelease(path);
    }
    CGColorRelease(color);
}

/* Same shape as nova_gui_round_rect, with an opacity. Layered calls make a
 * soft halo without a shadow filter, which would need an offscreen pass. */
void nova_gui_round_rect_alpha(int64_t x, int64_t y, int64_t w, int64_t h, int64_t radius, int64_t rgb, int64_t alpha) {
    if (!nova_ctx || w <= 0 || h <= 0) return;
    CGFloat a = (CGFloat)(alpha < 0 ? 0 : (alpha > 255 ? 255 : alpha)) / 255.0;
    CGFloat r = (CGFloat)(radius > 0 ? radius : 0);
    CGFloat limit = (CGFloat)(w < h ? w : h) / 2.0;
    if (r > limit) r = limit;
    CGRect rect = CGRectMake((CGFloat)x, (CGFloat)y, (CGFloat)w, (CGFloat)h);
    CGFloat components[4] = {
        (CGFloat)((rgb >> 16) & 0xFF) / 255.0,
        (CGFloat)((rgb >> 8) & 0xFF) / 255.0,
        (CGFloat)(rgb & 0xFF) / 255.0,
        a,
    };
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef color = CGColorCreate(space, components);
    CGColorSpaceRelease(space);
    if (r <= 0) {
        CGContextSetFillColorWithColor(nova_ctx, color);
        CGContextFillRect(nova_ctx, rect);
    } else {
        CGPathRef path = CGPathCreateWithRoundedRect(rect, r, r, NULL);
        CGContextAddPath(nova_ctx, path);
        CGContextSetFillColorWithColor(nova_ctx, color);
        CGContextFillPath(nova_ctx);
        CGPathRelease(path);
    }
    CGColorRelease(color);
}

void nova_gui_stroke_rect(int64_t x, int64_t y, int64_t w, int64_t h, int64_t rgb) {
    if (!nova_ctx || w <= 0 || h <= 0) return;
    CGColorRef color = nova_gui_color(rgb);
    CGContextSetStrokeColorWithColor(nova_ctx, color);
    CGContextSetLineWidth(nova_ctx, 1.0);
    /* A half-pixel inset keeps a one-point border on the pixel grid. */
    CGContextStrokeRect(nova_ctx, CGRectMake((CGFloat)x + 0.5, (CGFloat)y + 0.5,
                                             (CGFloat)w - 1.0, (CGFloat)h - 1.0));
    CGColorRelease(color);
}

void nova_gui_line(int64_t x0, int64_t y0, int64_t x1, int64_t y1, int64_t rgb) {
    if (!nova_ctx) return;
    CGColorRef color = nova_gui_color(rgb);
    CGContextSetStrokeColorWithColor(nova_ctx, color);
    CGContextSetLineWidth(nova_ctx, 1.0);
    CGContextBeginPath(nova_ctx);
    CGContextMoveToPoint(nova_ctx, (CGFloat)x0 + 0.5, (CGFloat)y0 + 0.5);
    CGContextAddLineToPoint(nova_ctx, (CGFloat)x1 + 0.5, (CGFloat)y1 + 0.5);
    CGContextStrokePath(nova_ctx);
    CGColorRelease(color);
}

/* Filled triangle. Faceted art (gems, bevels, chevrons) is a fan of these;
 * the primitive exists so an app never has to fake a polygon out of
 * rectangles. Points are top-left, like every other draw call. */
void nova_gui_triangle(int64_t x0, int64_t y0, int64_t x1, int64_t y1,
                       int64_t x2, int64_t y2, int64_t rgb) {
    if (!nova_ctx) return;
    CGColorRef color = nova_gui_color(rgb);
    CGContextSetFillColorWithColor(nova_ctx, color);
    CGContextBeginPath(nova_ctx);
    CGContextMoveToPoint(nova_ctx, (CGFloat)x0, (CGFloat)y0);
    CGContextAddLineToPoint(nova_ctx, (CGFloat)x1, (CGFloat)y1);
    CGContextAddLineToPoint(nova_ctx, (CGFloat)x2, (CGFloat)y2);
    CGContextClosePath(nova_ctx);
    CGContextFillPath(nova_ctx);
    CGColorRelease(color);
}

void nova_gui_triangle_alpha(int64_t x0, int64_t y0, int64_t x1, int64_t y1,
                             int64_t x2, int64_t y2, int64_t rgb, int64_t alpha) {
    if (!nova_ctx) return;
    CGFloat a = (CGFloat)(alpha < 0 ? 0 : (alpha > 255 ? 255 : alpha)) / 255.0;
    CGFloat components[4] = {
        (CGFloat)((rgb >> 16) & 0xFF) / 255.0,
        (CGFloat)((rgb >> 8) & 0xFF) / 255.0,
        (CGFloat)(rgb & 0xFF) / 255.0,
        a,
    };
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef color = CGColorCreate(space, components);
    CGColorSpaceRelease(space);
    CGContextSetFillColorWithColor(nova_ctx, color);
    CGContextBeginPath(nova_ctx);
    CGContextMoveToPoint(nova_ctx, (CGFloat)x0, (CGFloat)y0);
    CGContextAddLineToPoint(nova_ctx, (CGFloat)x1, (CGFloat)y1);
    CGContextAddLineToPoint(nova_ctx, (CGFloat)x2, (CGFloat)y2);
    CGContextClosePath(nova_ctx);
    CGContextFillPath(nova_ctx);
    CGColorRelease(color);
}

int64_t nova_gui_text_fmt_width(nova_str text, int64_t size, int64_t family, int64_t style);
void nova_gui_text_fmt(int64_t x, int64_t y, nova_str text, int64_t size, int64_t rgb,
                       int64_t family, int64_t style);

void nova_gui_text(int64_t x, int64_t y, nova_str text, int64_t size, int64_t rgb, int64_t mono) {
    if (!nova_ctx) return;
    CTLineRef line = nova_gui_cached_line(text, size, mono ? 1 : 0, 0);
    if (!line) return;
    CTFontRef font = nova_gui_font(size, mono);
    CGColorRef color = nova_gui_color(rgb);
    CGContextSetFillColorWithColor(nova_ctx, color);
    /* Subpixel/light smoothing blurs light glyphs on a dark background.
     * Grayscale antialiasing keeps small text crisp instead of milky. */
    CGContextSetTextPosition(nova_ctx, (CGFloat)x, (CGFloat)y + CTFontGetAscent(font));
    CTLineDraw(line, nova_ctx);
    CGColorRelease(color);
    CFRelease(line);
}

int64_t nova_gui_text_width(nova_str text, int64_t size, int64_t mono) {
    return nova_gui_text_fmt_width(text, size, mono ? 1 : 0, 0);
}

/* Styled text for document runs. `family` selects sans/serif/mono and `style`
 * carries bold, italic and underline bits; the host measures and draws, while
 * Writer decides what a run means and where the line breaks. */
void nova_gui_text_fmt(int64_t x, int64_t y, nova_str text, int64_t size, int64_t rgb,
                       int64_t family, int64_t style) {
    if (!nova_ctx) return;
    CTLineRef line = nova_gui_cached_line(text, size, family, style);
    if (!line) return;
    CTFontRef font = nova_gui_font_style(size, family, style);
    CGColorRef color = nova_gui_color(rgb);
    CGContextSetFillColorWithColor(nova_ctx, color);
    CGContextSetTextPosition(nova_ctx, (CGFloat)x, (CGFloat)y + CTFontGetAscent(font));
    CTLineDraw(line, nova_ctx);
    CGColorRelease(color);
    CFRelease(line);
}

int64_t nova_gui_text_fmt_width(nova_str text, int64_t size, int64_t family, int64_t style) {
    CTLineRef line = nova_gui_cached_line(text, size, family, style);
    if (!line) return 0;
    /* CTLineGetTypographicBounds returns the width; its pointer arguments are
     * ascent, descent and leading. Measuring into the first one yields the
     * ascent, which is why this reads the return value instead. */
    double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CFRelease(line);
    return (int64_t)ceil(width);
}

/* Width of one space, which is the cell width a monospaced layout needs. */
/* Monotonic milliseconds. Chrome animations interpolate against this rather
 * than counting frames, so they run at the same speed on a 60Hz and a 120Hz
 * display. It never jumps backwards, unlike wall-clock time. */
int64_t nova_gui_now_ms(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0;
    return (int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000);
}

/* Wall-clock milliseconds since the Unix epoch. Recovery file names embed
 * this so files from separate launches sort in creation order. */
int64_t nova_epoch_ms(void) {
    return (int64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
}

int64_t nova_gui_advance(int64_t size, int64_t mono) {
    static int64_t cache[2][80];
    int index = (int)(size < 1 ? 1 : (size > 79 ? 79 : size));
    int which = mono ? 1 : 0;
    if (!cache[which][index]) {
        nova_str space = {" ", 1};
        int64_t width = nova_gui_text_width(space, size, mono);
        cache[which][index] = width > 0 ? width : (int64_t)((double)index * (mono ? 0.6 : 0.55));
    }
    return cache[which][index];
}

void nova_gui_clip(int64_t x, int64_t y, int64_t w, int64_t h) {
    if (!nova_ctx) return;
    CGContextSaveGState(nova_ctx);
    nova_clip_depth += 1;
    CGContextClipToRect(nova_ctx, CGRectMake((CGFloat)x, (CGFloat)y, (CGFloat)w, (CGFloat)h));
}

void nova_gui_clip_reset(void) {
    if (!nova_ctx) return;
    while (nova_clip_depth > 0) {
        CGContextRestoreGState(nova_ctx);
        nova_clip_depth -= 1;
    }
    CGContextSetTextMatrix(nova_ctx, CGAffineTransformMakeScale(1.0, -1.0));
    CGContextSetLineWidth(nova_ctx, 1.0);
}

/* ------------------------------------------------------------------ */
/* Stack headroom and IME probe                                       */
/* ------------------------------------------------------------------ */

/* The main thread's stack was exhausted once with a backtrace only three Nova
 * frames deep and no function reserving more than 2160 bytes (engineering/
 * browser/BLOCKERS.md). That shape means the stack pointer arrived at the loop
 * already below the usable stack, so the loop now measures its own headroom: a
 * single unbalanced frame or a runaway recursion shows up as a falling number
 * instead of a silent SIGSEGV inside mach_msg. */
static int64_t nova_stack_peak = 0;

int64_t nova_gui_stack_span(void) {
    return (int64_t)pthread_get_stacksize_np(pthread_self());
}

int64_t nova_gui_stack_used(void) {
    char probe;
    intptr_t base = (intptr_t)pthread_get_stackaddr_np(pthread_self());
    intptr_t here = (intptr_t)&probe;
    int64_t used = (int64_t)(base - here);
    if (used < 0) used = 0;
    if (used > nova_stack_peak) nova_stack_peak = used;
    return used;
}

int64_t nova_gui_stack_peak(void) {
    return nova_stack_peak;
}

int64_t nova_gui_stack_headroom(void) {
    int64_t room = nova_gui_stack_span() - nova_gui_stack_used();
    return room < 0 ? 0 : room;
}

static void nova_gui_stack_check(void) {
    static int ticks = 0;
    /* Sampling the peak on every pump is two pointer reads; the trace line is
     * what stays periodic so the log does not grow with the frame count. */
    (void)nova_gui_stack_used();
    ticks++;
    if (ticks % 300 != 0) return;
    if (nova_gui_stack_headroom() < 256 * 1024) {
        nova_gui_trace("stack: low headroom used=%lldKB", (long long)(nova_gui_stack_used() / 1024));
    } else {
        nova_gui_trace("stack: used=%lldKB headroom=%lldKB",
                       (long long)(nova_gui_stack_used() / 1024),
                       (long long)(nova_gui_stack_headroom() / 1024));
    }
}

/* A real Japanese/Chinese/Korean input source cannot be driven from a test
 * harness, but the two entry points AppKit uses can: setMarkedText: puts the
 * composition in front of the app, insertText: commits it. NOVA_BROWSER_IME_PROBE
 * drives exactly that pair, so the marked-text drawing and the commit path have
 * automated coverage; the converter itself is still a manual check. */
static void nova_gui_ime_probe(void) {
    const char *browser_env = getenv("NOVA_BROWSER_IME_PROBE");
    const char *generic_env = getenv("NOVA_GUI_IME_PROBE");
    int browser_probe = browser_env && browser_env[0];
    int generic_probe = generic_env && generic_env[0];
    if ((!browser_probe && !generic_probe) || !nova_view) return;
    NovaGuiView *view = (NovaGuiView *)nova_view;
    static CFAbsoluteTime started = 0;
    static int stage = 0;
    if (started == 0) started = CFAbsoluteTimeGetCurrent();
    double elapsed = CFAbsoluteTimeGetCurrent() - started;
    int cancel_probe = generic_probe && strcmp(generic_env, "cancel") == 0;
    if (cancel_probe) {
        /* Mark, cancel through the same selector AppKit uses for Escape, then
         * mark again and commit. This exercises both ends of the protocol in
         * one run and proves cancellation leaves no uncommitted text behind. */
        if (stage == 0 && elapsed > 0.40) {
            NSString *marked = @"にほ";
            [view setMarkedText:marked selectedRange:NSMakeRange(2, 0)
               replacementRange:NSMakeRange(NSNotFound, 0)];
            printf("ime: marked=%s has=%d\n", [marked UTF8String], (int)[view hasMarkedText]);
            fflush(stdout);
            stage = 1;
        } else if (stage == 1 && elapsed > 0.80) {
            [view doCommandBySelector:@selector(cancelOperation:)];
            printf("ime: cancelled has=%d\n", (int)[view hasMarkedText]);
            fflush(stdout);
            stage = 2;
        } else if (stage == 2 && elapsed > 1.20) {
            NSString *marked = @"にほ";
            [view setMarkedText:marked selectedRange:NSMakeRange(2, 0)
               replacementRange:NSMakeRange(NSNotFound, 0)];
            printf("ime: marked=%s has=%d\n", [marked UTF8String], (int)[view hasMarkedText]);
            fflush(stdout);
            stage = 3;
        } else if (stage == 3 && elapsed > 2.00) {
            NSString *commit = @"日本";
            [view insertText:commit replacementRange:NSMakeRange(NSNotFound, 0)];
            printf("ime: committed=%s has=%d\n", [commit UTF8String], (int)[view hasMarkedText]);
            fflush(stdout);
            stage = 4;
        }
        return;
    }
    if (stage == 0 && elapsed > 0.40) {
        NSString *marked = @"にほ";
        [view setMarkedText:marked selectedRange:NSMakeRange(2, 0)
           replacementRange:NSMakeRange(NSNotFound, 0)];
        printf("ime: marked=%s has=%d\n", [marked UTF8String], (int)[view hasMarkedText]);
        fflush(stdout);
        stage = 1;
    } else if (stage == 1 && elapsed > 1.20) {
        NSString *commit = @"日本";
        [view insertText:commit replacementRange:NSMakeRange(NSNotFound, 0)];
        printf("ime: committed=%s has=%d\n", [commit UTF8String], (int)[view hasMarkedText]);
        fflush(stdout);
        stage = 2;
    }
}

/* Drains the platform queue and gives AppKit one turn to finish deferred work.
 * A program that only pumps when it draws will go unresponsive the moment it
 * idles, and a window whose layer transaction never commits stays blank, so
 * this is called on every iteration of a Nova loop, not only on redraws. */
void nova_gui_pump(void) {
    /* A freshly launched app can lose the activation race against the app that
     * was in front, leaving a dim window that ignores clicks. Nudge it forward
     * for the first fraction of a second, then leave focus alone. */
    static int startup_ticks = 40;
    if (startup_ticks > 0) {
        startup_ticks--;
        if (![NSApp isActive] && nova_window) {
            [NSApp activateIgnoringOtherApps:YES];
            [nova_window orderFrontRegardless];
        }
    }
    @autoreleasepool {
        nova_gui_stack_check();
        nova_gui_ime_probe();
        nova_gui_menu_probe();
        for (;;) {
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny
                                                untilDate:[NSDate distantPast]
                                                   inMode:NSDefaultRunLoopMode
                                                  dequeue:YES];
            if (!event) break;
            [NSApp sendEvent:event];
        }
        /* `[NSDate date]` as the deadline means: run what is ready, never block. */
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate date]];
    }
}

static void nova_gui_ax_copy(char *out, size_t capacity, nova_str text) {
    if (capacity == 0) return;
    size_t length = (text.ptr && text.len > 0) ? (size_t)text.len : 0;
    if (length > capacity - 1) {
        length = capacity - 1;
        /* Never cut a UTF-8 sequence in half. */
        while (length > 0 && ((unsigned char)text.ptr[length] & 0xC0) == 0x80) length--;
    }
    if (length > 0) memcpy(out, text.ptr, length);
    out[length] = '\0';
}

static NSString *nova_ax_role_name(int64_t role) {
    switch (role) {
        case 1: return NSAccessibilityTextFieldRole;
        case 2: return @"AXTab";
        case 3: return NSAccessibilityStaticTextRole;
        case 4: return NSAccessibilityGroupRole;
        case 5: return NSAccessibilityLinkRole;
        default: return NSAccessibilityButtonRole;
    }
}

void nova_gui_ax_begin(void) {
    nova_ax_count = 0;
}

/* One call carries one string at most: the bundled compiler miscompiles an
 * extern call that passes two nova_str arguments plus a trailing integer (the
 * second string and the integer arrive as register garbage), so value and
 * selection are attached to the element just pushed by their own tiny calls. */
void nova_gui_ax_push(int64_t role, int64_t x, int64_t y, int64_t w, int64_t h, nova_str label) {
    if (nova_ax_count >= NOVA_GUI_AX_MAX) return;
    NovaAxItem *item = &nova_ax[nova_ax_count];
    item->role = role;
    item->x = x;
    item->y = y;
    item->w = w;
    item->h = h;
    item->selected = 0;
    nova_gui_ax_copy(item->label, sizeof(item->label), label);
    item->value[0] = '\0';
    nova_ax_count++;
}

void nova_gui_ax_value(nova_str value) {
    if (nova_ax_count <= 0) return;
    nova_gui_ax_copy(nova_ax[nova_ax_count - 1].value, sizeof(nova_ax[0].value), value);
}

void nova_gui_ax_select(int64_t selected) {
    if (nova_ax_count <= 0) return;
    nova_ax[nova_ax_count - 1].selected = selected;
}

/* One-shot dump for a shell test. It asks for the same children AppKit gets,
 * so a broken role, label or frame shows up as a missing or wrong line rather
 * than as an untested claim. */
static void nova_gui_ax_dump(void) {
    if (nova_ax_dumped) return;
    const char *env = getenv("NOVA_GUI_AX_DUMP");
    if (!env || env[0] == '\0') return;
    if (!nova_view || nova_ax_count <= 0) return;
    nova_ax_dumped = 1;
    NSArray *children = [nova_view accessibilityChildren];
    fprintf(stdout, "ax: children=%d built=%lu\n", nova_ax_count, (unsigned long)children.count);
    NSUInteger index = 0;
    while (index < children.count) {
        NovaAxElement *element = children[index];
        if (![element isKindOfClass:[NovaAxElement class]]) { index++; continue; }
        NSRect frame = element.accessibilityFrame;
        NSString *role = element.accessibilityRole ?: @"";
        NSString *label = element.accessibilityLabel ?: @"";
        NSString *value = @"";
        id raw = element.accessibilityValue;
        if ([raw isKindOfClass:[NSString class]]) value = raw;
        fprintf(stdout, "ax: role=%s label=%s value=%s selected=%d frame=%.0f,%.0f,%.0f,%.0f\n",
                role.UTF8String ?: "", label.UTF8String ?: "", value.UTF8String ?: "",
                (int)element.novaSelected,
                frame.origin.x, frame.origin.y, frame.size.width, frame.size.height);
        index++;
    }
    fflush(stdout);
}

/* ---------- chrome above a native page view ----------
 *
 * The chrome is the window's content view and a WKWebView is its subview, so
 * anything the app paints below the page rectangle is covered by the page.
 * Menus and suggestion lists need to cross that line. The app registers the
 * rectangles it wants on top; this view sits above the page views and copies
 * the already-rasterized frame, clipped to those rectangles. Outside them it
 * hit-tests to nil, so the page keeps its own clicks, and inside them a press
 * re-enters the normal Nova input queue, so the chrome keeps its own.
 */
#define NOVA_GUI_OVERLAY_MAX 8

typedef struct {
    int64_t x, y, w, h;
    int64_t input;
} NovaOverlayRect;

static NovaOverlayRect nova_ovl[NOVA_GUI_OVERLAY_MAX];
static int nova_ovl_count = 0;
static NSView *nova_overlay_view = nil;

void nova_gui_overlay_begin(void) {
    nova_ovl_count = 0;
}

void nova_gui_overlay_add(int64_t x, int64_t y, int64_t w, int64_t h, int64_t input) {
    if (nova_ovl_count >= NOVA_GUI_OVERLAY_MAX) return;
    if (w <= 0 || h <= 0) return;
    NovaOverlayRect *rect = &nova_ovl[nova_ovl_count++];
    rect->x = x;
    rect->y = y;
    rect->w = w;
    rect->h = h;
    rect->input = input;
}

@interface NovaOverlayView : NSView
@end

@implementation NovaOverlayView

- (BOOL)isOpaque {
    return NO;
}

/* The frame is drawn at native scale; the host copies pixels rather than
 * re-running the app's drawing, so text and glyphs stay identical. */
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    CGContextRef context = [[NSGraphicsContext currentContext] CGContext];
    if (!context || !nova_image) return;
    CGMutablePathRef path = CGPathCreateMutable();
    int i = 0;
    while (i < nova_ovl_count) {
        NovaOverlayRect *rect = &nova_ovl[i];
        CGRect clipped = CGRectMake((CGFloat)rect->x,
                                    (CGFloat)(self.bounds.size.height - (CGFloat)rect->y - (CGFloat)rect->h),
                                    (CGFloat)rect->w, (CGFloat)rect->h);
        CGPathAddRect(path, NULL, clipped);
        i++;
    }
    CGContextSaveGState(context);
    CGContextAddPath(context, path);
    CGContextClip(context);
    CGContextSetInterpolationQuality(context, kCGInterpolationLow);
    CGContextDrawImage(context, self.bounds, nova_image);
    CGContextRestoreGState(context);
    CGPathRelease(path);
}

- (NSPoint)nova_top_left:(NSEvent *)event {
    NSPoint local = [self convertPoint:event.locationInWindow fromView:nil];
    return NSMakePoint(local.x, self.bounds.size.height - local.y);
}

- (NSView *)hitTest:(NSPoint)point {
    /* `point` arrives in the superview's coordinates; convert once into this
     * view, then flip to the app's top-left space. */
    NSPoint local = [self convertPoint:point fromView:self.superview];
    CGFloat top = self.bounds.size.height - local.y;
    int i = 0;
    while (i < nova_ovl_count) {
        NovaOverlayRect *rect = &nova_ovl[i];
        if (rect->input && local.x >= (CGFloat)rect->x && local.x < (CGFloat)(rect->x + rect->w) &&
            top >= (CGFloat)rect->y && top < (CGFloat)(rect->y + rect->h)) {
            return self;
        }
        i++;
    }
    return nil;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas) {
        [self removeTrackingArea:area];
    }
    NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                        options:(NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                          owner:self
                                                       userInfo:nil];
    [self addTrackingArea:area];
}

- (void)mouseDown:(NSEvent *)event {
    nova_gui_activate_window();
    NSPoint point = [self nova_top_left:event];
    nova_gui_emit(NOVA_GUI_MOUSE_DOWN, (int64_t)event.clickCount, (int64_t)point.x, (int64_t)point.y,
                  nova_gui_modifiers(event.modifierFlags), 1);
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint point = [self nova_top_left:event];
    nova_gui_emit(NOVA_GUI_MOUSE_UP, 0, (int64_t)point.x, (int64_t)point.y,
                  nova_gui_modifiers(event.modifierFlags), 1);
}

- (void)mouseMoved:(NSEvent *)event {
    NSPoint point = [self nova_top_left:event];
    nova_gui_emit(NOVA_GUI_MOUSE_MOVE, 0, (int64_t)point.x, (int64_t)point.y,
                  nova_gui_modifiers(event.modifierFlags), 0);
}

@end

void nova_gui_present(void) {
    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
    nova_gui_pump();
    @autoreleasepool {
        if (!nova_ctx || !nova_view) return;
        if (nova_image) {
            CGImageRelease(nova_image);
            nova_image = NULL;
        }
        nova_image = CGBitmapContextCreateImage(nova_ctx);
        [nova_view setNeedsDisplay:YES];
        [nova_view display];
        [CATransaction flush];
        nova_gui_ax_dump();
        if (nova_ovl_count > 0) {
            if (!nova_overlay_view) {
                nova_overlay_view = [[NovaOverlayView alloc] initWithFrame:nova_view.bounds];
                nova_overlay_view.wantsLayer = YES;
                nova_overlay_view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
            }
            nova_overlay_view.frame = nova_view.bounds;
            if (nova_overlay_view.superview != nova_view || nova_view.subviews.lastObject != nova_overlay_view) {
                /* Page views are created after the chrome, so the overlay has to
                 * be re-raised when a tab is added. */
                [nova_view addSubview:nova_overlay_view positioned:NSWindowAbove relativeTo:nil];
            }
            nova_overlay_view.hidden = NO;
            [nova_overlay_view setNeedsDisplay:YES];
            [nova_overlay_view display];
            nova_gui_trace("overlay rects=%d top=%d", nova_ovl_count,
                           (int)(nova_view.subviews.lastObject == nova_overlay_view));
        } else if (nova_overlay_view && !nova_overlay_view.hidden) {
            nova_overlay_view.hidden = YES;
        }
    }
    nova_gui_trace("present %.2fms", (CFAbsoluteTimeGetCurrent() - started) * 1000.0);
}

int64_t nova_gui_next_event(void) {
    if (nova_q_head == nova_q_tail) return NOVA_GUI_NONE;
    NovaGuiEvent *event = &nova_queue[nova_q_head];
    if (event->kind == NOVA_GUI_NONE) {
        /* Modifier-only event: consume it, report nothing. */
        nova_q_head = (nova_q_head + 1) % NOVA_GUI_QUEUE;
        return NOVA_GUI_NONE;
    }
    static NovaGuiEvent current;
    NovaGuiEvent *last = event;
    nova_q_head = (nova_q_head + 1) % NOVA_GUI_QUEUE;
    /* Pointer motion outruns the frame loop: a 60 Hz pass can only use the
     * newest position, but the mouse can report several between frames. Keep
     * only the last move so hover answers to where the cursor is now instead
     * of replaying a backlog. Drags coalesce the same way; a move never
     * swallows the drag or click that follows it. */
    if (last->kind == NOVA_GUI_MOUSE_MOVE || last->kind == NOVA_GUI_DRAG) {
        int64_t kind = last->kind;
        while (nova_q_head != nova_q_tail) {
            NovaGuiEvent *next = &nova_queue[nova_q_head];
            if (next->kind != kind) break;
            last = next;
            nova_q_head = (nova_q_head + 1) % NOVA_GUI_QUEUE;
        }
    }
    current = *last;
    return current.kind;
}

int64_t nova_gui_event_code(void) {
    return nova_queue[(nova_q_head + NOVA_GUI_QUEUE - 1) % NOVA_GUI_QUEUE].code;
}

int64_t nova_gui_event_x(void) {
    return nova_queue[(nova_q_head + NOVA_GUI_QUEUE - 1) % NOVA_GUI_QUEUE].x;
}

int64_t nova_gui_event_y(void) {
    return nova_queue[(nova_q_head + NOVA_GUI_QUEUE - 1) % NOVA_GUI_QUEUE].y;
}

int64_t nova_gui_event_mods(void) {
    return nova_queue[(nova_q_head + NOVA_GUI_QUEUE - 1) % NOVA_GUI_QUEUE].mods;
}

int64_t nova_gui_event_delta(void) {
    return nova_queue[(nova_q_head + NOVA_GUI_QUEUE - 1) % NOVA_GUI_QUEUE].delta;
}

nova_str nova_gui_event_text(void) {
    int index = (nova_q_head + NOVA_GUI_QUEUE - 1) % NOVA_GUI_QUEUE;
    if (nova_queue[index].kind != NOVA_GUI_TEXT) return nova_gui_empty();
    const char *text = nova_text_queue[index];
    size_t length = strlen(text);
    char *copy = (char *)malloc(length + 1);
    if (!copy) return nova_gui_empty();
    memcpy(copy, text, length + 1);
    nova_str result = {copy, (int64_t)length};
    return result;
}

void nova_gui_set_title(nova_str title) {
    if (!nova_window) return;
    NSString *text = [[NSString alloc] initWithBytes:title.ptr ? title.ptr : ""
                                              length:(NSUInteger)(title.len > 0 ? title.len : 0)
                                            encoding:NSUTF8StringEncoding];
    if (text) nova_window.title = text;
}

void nova_gui_activate(void) {
    nova_gui_activate_window();
}

void nova_gui_close(void) {
    nova_running = 0;
    if (nova_window) [nova_window orderOut:nil];
}

/* ------------------------------------------------------------------ */
/* Workspace access and process running                               */
/* ------------------------------------------------------------------ */

/* Nova's stdlib is still a placeholder, so a GUI workbench needs the host to
 * read, list and write files and to run a compiler. These functions are part
 * of the macOS nova-gui host, which is linked only into GUI programs. They are
 * deliberately not a sandbox: the caller decides which paths are allowed. */

static char *nova_gui_cstr(nova_str text) {
    char *buffer = (char *)malloc((size_t)(text.len > 0 ? text.len : 0) + 1);
    if (!buffer) return NULL;
    if (text.len > 0 && text.ptr) memcpy(buffer, text.ptr, (size_t)text.len);
    buffer[text.len > 0 ? text.len : 0] = '\0';
    return buffer;
}

static nova_str nova_gui_empty(void) {
    /* Nova takes ownership of host strings, so this must be heap memory: a
     * pointer to the "" literal would be handed to free() later. */
    char *buffer = (char *)malloc(1);
    if (buffer) buffer[0] = '\0';
    nova_str empty = {buffer, 0};
    return empty;
}

nova_str nova_gui_mono_font(void) {
    const char *name = nova_mono_name();
    size_t len = strlen(name);
    char *copy = (char *)malloc(len + 1);
    if (!copy) return nova_gui_empty();
    memcpy(copy, name, len + 1);
    nova_str result = {copy, (int64_t)len};
    return result;
}

int64_t nova_gui_set_mono_font(nova_str family) {
    char *name = nova_gui_cstr(family);
    if (!name) return 0;
    int matched = 0;
    @autoreleasepool {
        NSString *wanted = [NSString stringWithUTF8String:name];
        if (wanted) {
            for (NSString *candidate in [[NSFontManager sharedFontManager] availableFontFamilies]) {
                if ([candidate isEqualToString:wanted]) {
                    matched = 1;
                    break;
                }
            }
        }
        if (matched) {
            snprintf(nova_mono_family, sizeof(nova_mono_family), "%s", name);
        }
    }
    free(name);
    if (matched) {
        nova_mono_ready = 1;
        for (int st = 0; st < 8; st++) {
            for (int i = 0; i < 80; i++) {
                if (nova_font_cache[1][st][i]) {
                    CFRelease(nova_font_cache[1][st][i]);
                    nova_font_cache[1][st][i] = NULL;
                }
            }
        }
    }
    return matched;
}

/* Families worth offering in a terminal: patched (Nerd), monospaced or code. */
nova_str nova_gui_mono_fonts(void) {
    @autoreleasepool {
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (NSString *name in [[NSFontManager sharedFontManager] availableFontFamilies]) {
            int nerd = [name rangeOfString:@"Nerd Font"].location != NSNotFound;
            int mono = [name rangeOfString:@"Mono"].location != NSNotFound;
            int code = [name rangeOfString:@"Code"].location != NSNotFound;
            if (nerd || mono || code) [names addObject:name];
        }
        [names sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
        NSMutableString *out = [NSMutableString string];
        for (NSString *name in names) {
            if ([name rangeOfString:@"Nerd Font"].location != NSNotFound) {
                [out appendFormat:@"%@\n", name];
            }
        }
        for (NSString *name in names) {
            if ([name rangeOfString:@"Nerd Font"].location == NSNotFound) {
                [out appendFormat:@"%@\n", name];
            }
        }
        const char *utf8 = [out UTF8String];
        if (!utf8) return nova_gui_empty();
        size_t len = strlen(utf8);
        char *copy = (char *)malloc(len + 1);
        if (!copy) return nova_gui_empty();
        memcpy(copy, utf8, len + 1);
        nova_str result = {copy, (int64_t)len};
        return result;
    }
}

/* Reads a whole file. An unreadable path yields an empty string, which the
 * caller can distinguish with nova_fs_exists. */
nova_str nova_fs_read(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return nova_gui_empty();
    FILE *file = fopen(name, "rb");
    free(name);
    if (!file) return nova_gui_empty();
    size_t cap = 8192;
    size_t len = 0;
    char *buffer = (char *)malloc(cap);
    if (!buffer) {
        fclose(file);
        return nova_gui_empty();
    }
    for (;;) {
        if (len + 4096 > cap) {
            cap *= 2;
            char *grown = (char *)realloc(buffer, cap);
            if (!grown) break;
            buffer = grown;
        }
        size_t got = fread(buffer + len, 1, 4096, file);
        len += got;
        if (got == 0) break;
    }
    fclose(file);
    buffer[len] = '\0';
    nova_str result = {buffer, (int64_t)len};
    return result;
}

/* Reads a text resource from the running app bundle. Unbundled development
 * runs simply return empty and let the caller fall back to a repo path. */
nova_str nova_gui_resource(nova_str name) {
    char *filename = nova_gui_cstr(name);
    if (!filename || filename[0] == '\0') {
        free(filename);
        return nova_gui_empty();
    }
    @autoreleasepool {
        NSString *resource = [NSString stringWithUTF8String:filename];
        free(filename);
        if (!resource) return nova_gui_empty();
        NSString *path = [[NSBundle mainBundle] pathForResource:resource ofType:nil];
        if (!path) return nova_gui_empty();
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (!data) return nova_gui_empty();
        char *copy = (char *)malloc(data.length + 1);
        if (!copy) return nova_gui_empty();
        memcpy(copy, data.bytes, data.length);
        copy[data.length] = '\0';
        nova_str result = {copy, (int64_t)data.length};
        return result;
    }
}

int64_t nova_fs_write(nova_str path, nova_str data) {
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    FILE *file = fopen(name, "wb");
    free(name);
    if (!file) return 0;
    int ok = 1;
    if (data.len > 0 && data.ptr) ok = fwrite(data.ptr, 1, (size_t)data.len, file) == (size_t)data.len;
    if (fclose(file) != 0) ok = 0;
    return ok ? 1 : 0;
}

/* Shows a file in Finder. A path that no longer exists is not revealed and
 * returns 0, so download history rows can report a moved file instead of
 * pretending the Finder was opened. */
int64_t nova_gui_reveal(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    @autoreleasepool {
        NSString *target = [NSString stringWithUTF8String:name];
        free(name);
        if (!target) return 0;
        if (![[NSFileManager defaultManager] fileExistsAtPath:target]) return 0;
        [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:target]]];
        return 1;
    }
}

/* Raw byte reads use the same binary-safe path as nova_fs_read; the Nova
 * wrapper turns the result into a List<Int>. */
nova_str nova_fs_read_bytes(nova_str path) { return nova_fs_read(path); }

/* Writes one byte per List<Int> element. Values outside 0..255 are rejected
 * rather than truncated, so a bug cannot silently corrupt an archive. */
int64_t nova_fs_write_bytes(nova_str path, nova_str data) {
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    FILE *file = fopen(name, "wb");
    free(name);
    if (!file) return 0;
    int ok = 1;
    if (data.len > 0 && data.ptr) ok = fwrite(data.ptr, 1, (size_t)data.len, file) == (size_t)data.len;
    if (fclose(file) != 0) ok = 0;
    return ok ? 1 : 0;
}

/* Atomic replacement for document saves: the caller writes a temporary file,
 * verifies it, then renames it over the destination. A failed save therefore
 * leaves the original document untouched. */
int64_t nova_fs_rename(nova_str from, nova_str to) {
    char *source = nova_gui_cstr(from);
    char *target = nova_gui_cstr(to);
    if (!source || !target) {
        free(source);
        free(target);
        return 0;
    }
    int ok = rename(source, target) == 0;
    free(source);
    free(target);
    return ok ? 1 : 0;
}

/* Removes a file. A missing path is already the desired state, so cleanup
 * after a save can be idempotent. */
int64_t nova_fs_delete(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    int ok = remove(name) == 0;
    if (!ok && errno == ENOENT) ok = 1;
    free(name);
    return ok ? 1 : 0;
}

/* --- SHA-256 ---------------------------------------------------------- */
typedef struct {
    uint32_t state[8];
    uint64_t bits;
    unsigned char block[64];
    size_t used;
} nova_sha256_ctx;

static const uint32_t nova_sha256_k[64] = {
    0x428a2f98u,0x71374491u,0xb5c0fbcfu,0xe9b5dba5u,0x3956c25bu,0x59f111f1u,0x923f82a4u,0xab1c5ed5u,
    0xd807aa98u,0x12835b01u,0x243185beu,0x550c7dc3u,0x72be5d74u,0x80deb1feu,0x9bdc06a7u,0xc19bf174u,
    0xe49b69c1u,0xefbe4786u,0x0fc19dc6u,0x240ca1ccu,0x2de92c6fu,0x4a7484aau,0x5cb0a9dcu,0x76f988dau,
    0x983e5152u,0xa831c66du,0xb00327c8u,0xbf597fc7u,0xc6e00bf3u,0xd5a79147u,0x06ca6351u,0x14292967u,
    0x27b70a85u,0x2e1b2138u,0x4d2c6dfcu,0x53380d13u,0x650a7354u,0x766a0abbu,0x81c2c92eu,0x92722c85u,
    0xa2bfe8a1u,0xa81a664bu,0xc24b8b70u,0xc76c51a3u,0xd192e819u,0xd6990624u,0xf40e3585u,0x106aa070u,
    0x19a4c116u,0x1e376c08u,0x2748774cu,0x34b0bcb5u,0x391c0cb3u,0x4ed8aa4au,0x5b9cca4fu,0x682e6ff3u,
    0x748f82eeu,0x78a5636fu,0x84c87814u,0x8cc70208u,0x90befffau,0xa4506cebu,0xbef9a3f7u,0xc67178f2u
};

static uint32_t nova_rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

static void nova_sha256_compress(nova_sha256_ctx *ctx, const unsigned char *p) {
    uint32_t w[64];
    for (int i = 0; i < 16; i++) {
        w[i] = ((uint32_t)p[i*4] << 24) | ((uint32_t)p[i*4+1] << 16) |
               ((uint32_t)p[i*4+2] << 8) | (uint32_t)p[i*4+3];
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = nova_rotr(w[i-15],7) ^ nova_rotr(w[i-15],18) ^ (w[i-15] >> 3);
        uint32_t s1 = nova_rotr(w[i-2],17) ^ nova_rotr(w[i-2],19) ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    uint32_t a=ctx->state[0],b=ctx->state[1],c=ctx->state[2],d=ctx->state[3];
    uint32_t e=ctx->state[4],f=ctx->state[5],g=ctx->state[6],h=ctx->state[7];
    for (int i = 0; i < 64; i++) {
        uint32_t s1 = nova_rotr(e,6) ^ nova_rotr(e,11) ^ nova_rotr(e,25);
        uint32_t ch = (e & f) ^ (~e & g);
        uint32_t t1 = h + s1 + ch + nova_sha256_k[i] + w[i];
        uint32_t s0 = nova_rotr(a,2) ^ nova_rotr(a,13) ^ nova_rotr(a,22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = s0 + maj;
        h=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
    }
    ctx->state[0]+=a; ctx->state[1]+=b; ctx->state[2]+=c; ctx->state[3]+=d;
    ctx->state[4]+=e; ctx->state[5]+=f; ctx->state[6]+=g; ctx->state[7]+=h;
}

static void nova_sha256_update(nova_sha256_ctx *ctx, const unsigned char *p, size_t n) {
    ctx->bits += (uint64_t)n * 8;
    while (n > 0) {
        size_t take = 64 - ctx->used;
        if (take > n) take = n;
        memcpy(ctx->block + ctx->used, p, take);
        ctx->used += take; p += take; n -= take;
        if (ctx->used == 64) { nova_sha256_compress(ctx, ctx->block); ctx->used = 0; }
    }
}

static nova_str nova_sha256_final(nova_sha256_ctx *ctx) {
    uint64_t bits = ctx->bits;
    unsigned char pad[72];
    size_t padlen = 0;
    pad[padlen++] = 0x80;
    while ((ctx->used + padlen) % 64 != 56) pad[padlen++] = 0;
    nova_sha256_update(ctx, pad, padlen);
    unsigned char lenbuf[8];
    for (int i = 7; i >= 0; i--) { lenbuf[i] = (unsigned char)(bits & 0xff); bits >>= 8; }
    nova_sha256_update(ctx, lenbuf, 8);
    static const char hex[] = "0123456789abcdef";
    char *out = (char *)malloc(65);
    if (!out) return nova_gui_empty();
    for (int i = 0; i < 8; i++) {
        for (int j = 0; j < 4; j++) {
            unsigned char byte = (unsigned char)(ctx->state[i] >> (24 - j*8));
            out[(i*4+j)*2] = hex[byte >> 4];
            out[(i*4+j)*2+1] = hex[byte & 0x0f];
        }
    }
    out[64] = '\0';
    nova_str result = {out, 64};
    return result;
}

static void nova_sha256_init(nova_sha256_ctx *ctx) {
    ctx->state[0]=0x6a09e667u; ctx->state[1]=0xbb67ae85u; ctx->state[2]=0x3c6ef372u; ctx->state[3]=0xa54ff53au;
    ctx->state[4]=0x510e527fu; ctx->state[5]=0x9b05688cu; ctx->state[6]=0x1f83d9abu; ctx->state[7]=0x5be0cd19u;
    ctx->bits=0; ctx->used=0;
}

/* Hashes a file's bytes. Returns an empty string when the file cannot be read,
 * which callers must treat as failure rather than as an empty hash. */
nova_str nova_sha256_file(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return nova_gui_empty();
    FILE *file = fopen(name, "rb");
    free(name);
    if (!file) return nova_gui_empty();
    nova_sha256_ctx ctx;
    nova_sha256_init(&ctx);
    unsigned char buffer[65536];
    for (;;) {
        size_t got = fread(buffer, 1, sizeof(buffer), file);
        if (got > 0) nova_sha256_update(&ctx, buffer, got);
        if (got < sizeof(buffer)) break;
    }
    int failed = ferror(file);
    fclose(file);
    if (failed) return nova_gui_empty();
    return nova_sha256_final(&ctx);
}

/* Hashes bytes already in memory, which is how the registry derives its
 * sharded index path from a package name. */
nova_str nova_sha256_bytes(nova_str data) {
    nova_sha256_ctx ctx;
    nova_sha256_init(&ctx);
    if (data.len > 0 && data.ptr) nova_sha256_update(&ctx, (const unsigned char *)data.ptr, (size_t)data.len);
    return nova_sha256_final(&ctx);
}

int64_t nova_fs_exists(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    struct stat info;
    int exists = stat(name, &info) == 0;
    free(name);
    return exists ? 1 : 0;
}

/* Creates one directory. Returns 1 when it exists afterwards, so callers can
 * treat "already there" as success and build nested paths without a separate
 * create_dir_all primitive. */
int64_t nova_fs_mkdir(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    int ok = mkdir(name, 0755) == 0;
    if (!ok && errno == EEXIST) {
        struct stat info;
        ok = stat(name, &info) == 0 && S_ISDIR(info.st_mode);
    }
    free(name);
    return ok ? 1 : 0;
}

int64_t nova_fs_is_dir(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    struct stat info;
    int is_dir = stat(name, &info) == 0 && S_ISDIR(info.st_mode);
    free(name);
    return is_dir ? 1 : 0;
}

/* Directories sort before files, then by name, so a Nova file tree does not
 * need a string comparison of its own to present a stable order. */
static int nova_gui_entry_compare(const void *left, const void *right) {
    const struct dirent *a = *(const struct dirent *const *)left;
    const struct dirent *b = *(const struct dirent *const *)right;
    int a_dir = a->d_type == DT_DIR;
    int b_dir = b->d_type == DT_DIR;
    if (a_dir != b_dir) return a_dir ? -1 : 1;
    return strcmp(a->d_name, b->d_name);
}

/* Lists a directory as one entry per line: "d<TAB>name" or "f<TAB>name" for
 * children only, directories first, with no dot entries. Missing or unreadable
 * directories list as empty, which the caller renders as an empty tree. */
nova_str nova_fs_list(nova_str path) {
    char *name = nova_gui_cstr(path);
    if (!name) return nova_gui_empty();
    struct dirent **entries = NULL;
    int count = scandir(name, &entries, NULL, NULL);
    free(name);
    if (count < 0) {
        if (entries) free(entries);
        return nova_gui_empty();
    }
    qsort(entries, (size_t)count, sizeof(struct dirent *), nova_gui_entry_compare);

    size_t cap = 4096;
    size_t len = 0;
    char *buffer = (char *)malloc(cap);
    if (!buffer) {
        for (int i = 0; i < count; i++) free(entries[i]);
        free(entries);
        return nova_gui_empty();
    }
    for (int i = 0; i < count; i++) {
        const char *child_name = entries[i]->d_name;
        if (child_name[0] == '.') continue; /* hidden files stay out of the tree */
        size_t need = strlen(child_name) + 3;
        if (len + need + 1 > cap) {
            while (len + need + 1 > cap) cap *= 2;
            char *grown = (char *)realloc(buffer, cap);
            if (!grown) break;
            buffer = grown;
        }
        buffer[len++] = entries[i]->d_type == DT_DIR ? 'd' : 'f';
        buffer[len++] = '\t';
        memcpy(buffer + len, child_name, strlen(child_name));
        len += strlen(child_name);
        buffer[len++] = '\n';
    }
    for (int i = 0; i < count; i++) free(entries[i]);
    free(entries);
    buffer[len] = '\0';
    nova_str result = {buffer, (int64_t)len};
    return result;
}

static int nova_gui_exit_status = -1;

/* Runs a shell command in a directory and returns its combined output. The
 * compiler is invoked with a command string the app builds from fixed parts. */
nova_str nova_process_run(nova_str command, nova_str cwd) {
    char *cmd = nova_gui_cstr(command);
    char *dir = nova_gui_cstr(cwd);
    if (!cmd || !dir) {
        free(cmd);
        free(dir);
        return nova_gui_empty();
    }
    size_t size = strlen(cmd) + strlen(dir) + 32;
    char *full = (char *)malloc(size);
    if (!full) {
        free(cmd);
        free(dir);
        return nova_gui_empty();
    }
    snprintf(full, size, "cd '%s' && %s 2>&1", dir, cmd);
    free(cmd);
    free(dir);

    FILE *pipe = popen(full, "r");
    free(full);
    if (!pipe) {
        nova_gui_exit_status = -1;
        return nova_gui_empty();
    }
    size_t cap = 8192;
    size_t len = 0;
    char *buffer = (char *)malloc(cap);
    if (!buffer) {
        pclose(pipe);
        return nova_gui_empty();
    }
    for (;;) {
        if (len + 4096 > cap) {
            cap *= 2;
            char *grown = (char *)realloc(buffer, cap);
            if (!grown) break;
            buffer = grown;
        }
        size_t got = fread(buffer + len, 1, 4096, pipe);
        len += got;
        if (got == 0) break;
    }
    int status = pclose(pipe);
    nova_gui_exit_status = WIFEXITED(status) ? WEXITSTATUS(status) : -1;
    buffer[len] = '\0';
    nova_str result = {buffer, (int64_t)len};
    return result;
}

int64_t nova_process_status(void) {
    return nova_gui_exit_status;
}

nova_str nova_fs_cwd(void) {
    char buffer[4096];
    if (!getcwd(buffer, sizeof(buffer))) return nova_gui_empty();
    size_t len = strlen(buffer);
    char *copy = (char *)malloc(len + 1);
    if (!copy) return nova_gui_empty();
    memcpy(copy, buffer, len + 1);
    nova_str result = {copy, (int64_t)len};
    return result;
}

/* Native open panel: mode 0 picks a file, mode 1 picks a folder. The panel
 * runs its own modal loop, which is safe here because the app's loop is the
 * main thread and nothing holds state across the call. */
/* ------------------------------------------------------------------ */
/* Terminal pool (pty)                                                */
/* ------------------------------------------------------------------ */

/* A terminal is a child under a real pty: it can prompt, colourise, read keys
 * and see a window size. Up to eight run at once, each with its own reader
 * thread that appends to a locked buffer. Slot 0 keeps the older single
 * terminal API working. */

#define NOVA_PTY_SLOTS 8

/* The app polls every frame, so pending output is normally tiny. A command
 * like `yes` can still outrun the parser; the buffer is bounded so a flood
 * costs dropped output instead of the process' memory. */
#define NOVA_PTY_PENDING_CAP (4u * 1024u * 1024u)

/* One poll hands the parser at most this much. Parsing in one giant burst is
 * what makes a heavy build log freeze input and frames. */
#define NOVA_PTY_POLL_MAX (32u * 1024u)

typedef struct {
    pthread_mutex_t lock;
    char *buffer;
    size_t length;
    size_t capacity;
    size_t seen;
    int active;
    int master;
    int exit_code;
    pid_t pid;
    /* Incremented for every session started in this slot. A reader thread
     * remembers its own value and may only clear state that still belongs to
     * it, so a closed session cannot stomp a tab that reused the slot. */
    unsigned long generation;
} nova_pty_slot;

static nova_pty_slot nova_pty_pool[NOVA_PTY_SLOTS];
static pthread_once_t nova_pty_once = PTHREAD_ONCE_INIT;

static void nova_pty_setup(void) {
    for (int i = 0; i < NOVA_PTY_SLOTS; i++) {
        pthread_mutex_init(&nova_pty_pool[i].lock, NULL);
        nova_pty_pool[i].buffer = NULL;
        nova_pty_pool[i].length = 0;
        nova_pty_pool[i].capacity = 0;
        nova_pty_pool[i].seen = 0;
        nova_pty_pool[i].active = 0;
        nova_pty_pool[i].master = -1;
        nova_pty_pool[i].exit_code = -1;
        nova_pty_pool[i].pid = 0;
        nova_pty_pool[i].generation = 0;
    }
}

static nova_pty_slot *nova_pty_get(int64_t slot) {
    pthread_once(&nova_pty_once, nova_pty_setup);
    if (slot < 0 || slot >= NOVA_PTY_SLOTS) return NULL;
    return &nova_pty_pool[slot];
}

static void nova_pty_append(nova_pty_slot *term, unsigned long generation, const char *data, size_t len) {
    pthread_mutex_lock(&term->lock);
    if (term->generation != generation) {
        /* A newer session owns this slot; this reader belongs to a corpse. */
        pthread_mutex_unlock(&term->lock);
        return;
    }
    if (term->length + len + 1 > NOVA_PTY_PENDING_CAP) {
        /* Drop the oldest bytes, keeping the newest half. The parser may see
         * one torn escape at the join; that is better than unbounded growth. */
        size_t drop = term->length + len - NOVA_PTY_PENDING_CAP / 2;
        if (drop > term->length) drop = term->length;
        if (drop > 0 && term->buffer) {
            memmove(term->buffer, term->buffer + drop, term->length - drop);
            term->length -= drop;
            term->seen = term->seen > drop ? term->seen - drop : 0;
        }
    }
    if (term->length + len + 1 > term->capacity) {
        size_t cap = term->capacity ? term->capacity : 8192;
        while (cap < term->length + len + 1) cap *= 2;
        char *grown = (char *)realloc(term->buffer, cap);
        if (grown) {
            term->buffer = grown;
            term->capacity = cap;
        }
    }
    if (term->buffer && term->capacity >= term->length + len + 1) {
        memcpy(term->buffer + term->length, data, len);
        term->length += len;
        term->buffer[term->length] = '\0';
    }
    pthread_mutex_unlock(&term->lock);
}

struct nova_pty_job {
    nova_pty_slot *term;
    int master;
    pid_t pid;
    unsigned long generation;
};

/* The reader thread owns its master fd for its whole life. Closing a tab only
 * signals the child and forgets the slot; it never closes an fd the reader may
 * still be using, because a recycled fd number would let two sessions read the
 * same stream. */
static void *nova_pty_worker(void *arg) {
    struct nova_pty_job *job = (struct nova_pty_job *)arg;
    char chunk[8192];
    const char *trace = getenv("NOVA_PTY_TRACE");
    int trace_fd = trace ? open(trace, O_WRONLY | O_CREAT | O_APPEND, 0600) : -1;
    for (;;) {
        struct pollfd watch;
        watch.fd = job->master;
        watch.events = POLLIN;
        watch.revents = 0;
        int ready = poll(&watch, 1, 100);
        if (ready < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (ready == 0) {
            /* No bytes for 100 ms: stop if the tab was closed or the slot was
             * handed to a new session while we were blocked. */
            pthread_mutex_lock(&job->term->lock);
            int stale = job->term->generation != job->generation || !job->term->active;
            pthread_mutex_unlock(&job->term->lock);
            if (stale) break;
            continue;
        }
        ssize_t got = read(job->master, chunk, sizeof(chunk));
        if (got > 0) {
            if (trace_fd >= 0) {
                ssize_t ignored = write(trace_fd, chunk, (size_t)got);
                (void)ignored;
            }
            nova_pty_append(job->term, job->generation, chunk, (size_t)got);
        } else if (got == 0) {
            break;
        } else if (errno == EINTR) {
            continue;
        } else if (errno == EAGAIN || errno == EWOULDBLOCK) {
            struct timespec pause = {0, 1000000};
            nanosleep(&pause, NULL);
        } else {
            break;
        }
    }
    if (trace_fd >= 0) close(trace_fd);
    close(job->master);
    int status = 0;
    waitpid(job->pid, &status, 0);
    int code = WIFEXITED(status) ? WEXITSTATUS(status) : -1;
    pthread_mutex_lock(&job->term->lock);
    /* Only the newest session in this slot may publish its exit state. */
    if (job->term->generation == job->generation) {
        job->term->active = 0;
        job->term->master = -1;
        job->term->exit_code = code;
        nova_gui_exit_status = code;
    }
    pthread_mutex_unlock(&job->term->lock);
    free(job);
    return NULL;
}

/* Opens `command` under a fresh pty in `cwd`, sized cols x rows. Returns 1 on
 * success; a slot that is still running is not replaced. */
/* A terminal must describe itself, not inherit whoever launched it. Running
 * inside Warp or iTerm, the child shell otherwise sees that program's TERM and
 * TERM_PROGRAM and picks a prompt or glyph set for the wrong terminal. Test
 * variables must not leak into the shell either. */
static int nova_pty_env_drop(const char *entry) {
    static const char *exact[] = {
        "TERM=", "TERM_PROGRAM=", "TERM_PROGRAM_VERSION=", "COLORTERM=",
        "TERM_SESSION_ID=", "TMUX=", "TMUX_PANE=", "STY=",
        "LC_TERMINAL=", "LC_TERMINAL_VERSION=", "LINES=", "COLUMNS=", NULL
    };
    static const char *prefix[] = {
        "WARP_", "NOVA_TERM_", "ITERM_", "VSCODE_", "KITTY_",
        "WEZTERM_", "GHOSTTY_", NULL
    };
    for (int i = 0; exact[i]; i++) {
        size_t n = strlen(exact[i]);
        if (strncmp(entry, exact[i], n) == 0) return 1;
    }
    for (int i = 0; prefix[i]; i++) {
        if (strncmp(entry, prefix[i], strlen(prefix[i])) == 0) return 1;
    }
    return 0;
}

static void nova_pty_child_env(void) {
    extern char **environ;
    int count = 0;
    if (environ) {
        while (environ[count]) count++;
    }
    char **kept = (char **)malloc(sizeof(char *) * (size_t)(count + 1));
    if (kept) {
        int n = 0;
        for (int i = 0; i < count; i++) {
            if (!nova_pty_env_drop(environ[i])) kept[n++] = environ[i];
        }
        kept[n] = NULL;
        environ = kept;
    }
    setenv("TERM", "xterm-256color", 1);
    setenv("TERM_PROGRAM", "NovaTerminal", 1);
    setenv("TERM_PROGRAM_VERSION", "0.1.0", 1);
    setenv("COLORTERM", "truecolor", 1);
    if (!getenv("LANG")) setenv("LANG", "en_US.UTF-8", 1);
}

int64_t nova_pty_open(int64_t slot, nova_str command, nova_str cwd, int64_t cols, int64_t rows) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return 0;
    pthread_mutex_lock(&term->lock);
    int busy = term->active;
    pthread_mutex_unlock(&term->lock);
    if (busy) return 0;
    char *cmd = nova_gui_cstr(command);
    char *dir = nova_gui_cstr(cwd);
    if (!cmd || !dir) {
        free(cmd);
        free(dir);
        return 0;
    }
    int master = posix_openpt(O_RDWR | O_NOCTTY);
    if (master < 0) {
        free(cmd);
        free(dir);
        return 0;
    }
    if (grantpt(master) != 0 || unlockpt(master) != 0) {
        close(master);
        free(cmd);
        free(dir);
        return 0;
    }
    const char *slave_name = ptsname(master);
    if (!slave_name) {
        close(master);
        free(cmd);
        free(dir);
        return 0;
    }
    struct winsize size;
    size.ws_row = (unsigned short)(rows > 0 ? rows : 30);
    size.ws_col = (unsigned short)(cols > 0 ? cols : 120);
    size.ws_xpixel = 0;
    size.ws_ypixel = 0;
    ioctl(master, TIOCSWINSZ, &size);
    fcntl(master, F_SETFL, fcntl(master, F_GETFL, 0) | O_NONBLOCK);

    pid_t pid = fork();
    if (pid < 0) {
        close(master);
        free(cmd);
        free(dir);
        return 0;
    }
    if (pid == 0) {
        setsid();
        int slave = open(slave_name, O_RDWR);
        if (slave < 0) _exit(127);
        ioctl(slave, TIOCSCTTY, 0);
        /* Setting the size on the master alone has been observed to leave the
         * child's winsize at 0x0 on macOS. Set the slave after it is the
         * controlling terminal as well, so TUIs see the real grid. */
        struct winsize child_size;
        child_size.ws_row = (unsigned short)(rows > 0 ? rows : 30);
        child_size.ws_col = (unsigned short)(cols > 0 ? cols : 120);
        child_size.ws_xpixel = 0;
        child_size.ws_ypixel = 0;
        ioctl(slave, TIOCSWINSZ, &child_size);
        dup2(slave, 0);
        dup2(slave, 1);
        dup2(slave, 2);
        if (slave > 2) close(slave);
        if (chdir(dir) != 0) _exit(127);
        nova_pty_child_env();
        execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
        _exit(127);
    }
    free(cmd);
    free(dir);
    pthread_mutex_lock(&term->lock);
    term->length = 0;
    term->seen = 0;
    term->exit_code = -1;
    if (term->buffer) term->buffer[0] = '\0';
    term->generation += 1;
    term->active = 1;
    term->master = master;
    term->pid = pid;
    unsigned long generation = term->generation;
    pthread_mutex_unlock(&term->lock);
    struct nova_pty_job *job = (struct nova_pty_job *)malloc(sizeof(struct nova_pty_job));
    if (!job) {
        close(master);
        pthread_mutex_lock(&term->lock);
        term->active = 0;
        term->master = -1;
        pthread_mutex_unlock(&term->lock);
        return 0;
    }
    job->term = term;
    job->master = master;
    job->pid = pid;
    job->generation = generation;
    pthread_t thread;
    if (pthread_create(&thread, NULL, nova_pty_worker, job) != 0) {
        close(master);
        free(job);
        pthread_mutex_lock(&term->lock);
        term->active = 0;
        pthread_mutex_unlock(&term->lock);
        return 0;
    }
    pthread_detach(thread);
    return 1;
}

/* Returns only the bytes produced since the last poll, capped so one burst
 * cannot turn a frame into a multi-second parse. */
nova_str nova_pty_poll(int64_t slot) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return nova_gui_empty();
    pthread_mutex_lock(&term->lock);
    size_t from = term->seen;
    size_t to = term->length;
    char *copy = NULL;
    size_t len = 0;
    if (to > from && term->buffer) {
        len = to - from;
        if (len > NOVA_PTY_POLL_MAX) len = NOVA_PTY_POLL_MAX;
        to = from + len;
        copy = (char *)malloc(len + 1);
        if (copy) {
            memcpy(copy, term->buffer + from, len);
            copy[len] = '\0';
            term->seen = to;
        } else {
            len = 0;
        }
    }
    pthread_mutex_unlock(&term->lock);
    if (len > 0) nova_gui_trace("pty read slot=%lld len=%zu", (long long)slot, len);
    if (!copy) return nova_gui_empty();
    nova_str result = {copy, (int64_t)len};
    return result;
}

int64_t nova_pty_running(int64_t slot) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return 0;
    pthread_mutex_lock(&term->lock);
    int active = term->active;
    pthread_mutex_unlock(&term->lock);
    return active;
}

/* A non-blocking master can accept a short write; a paste must not be
 * truncated at the first EAGAIN, so retry until it is all in or the pty is
 * persistently full. */
static int nova_pty_write_all(int fd, const char *data, size_t len) {
    size_t done = 0;
    int waits = 0;
    while (done < len) {
        ssize_t wrote = write(fd, data + done, len - done);
        if (wrote > 0) {
            done += (size_t)wrote;
            waits = 0;
            continue;
        }
        if (wrote < 0 && errno == EINTR) continue;
        if (wrote < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) && waits < 100) {
            waits++;
            struct timespec pause = {0, 1000000};
            nanosleep(&pause, NULL);
            continue;
        }
        break;
    }
    return done == len ? 1 : 0;
}

static int nova_pty_writable(int64_t slot, int *master) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return 0;
    pthread_mutex_lock(&term->lock);
    int ok = term->active && term->master >= 0;
    *master = term->master;
    pthread_mutex_unlock(&term->lock);
    return ok;
}

/* One byte: 13 Enter, 127 Backspace, ASCII, or a UTF-8 lead byte. */
int64_t nova_pty_write(int64_t slot, int64_t code) {
    int master = -1;
    if (!nova_pty_writable(slot, &master)) return 0;
    unsigned char byte = (unsigned char)(code & 0xFF);
    return nova_pty_write_all(master, (const char *)&byte, 1);
}

/* Writes a whole UTF-8 string, e.g. an escape sequence, a paste or a tab. */
int64_t nova_pty_write_text(int64_t slot, nova_str text) {
    if (text.len <= 0) return 0;
    int master = -1;
    if (!nova_pty_writable(slot, &master)) return 0;
    int ok = nova_pty_write_all(master, text.ptr, (size_t)text.len);
    nova_gui_trace("pty write slot=%lld len=%lld ok=%d", (long long)slot, (long long)text.len, ok);
    return ok;
}

void nova_pty_resize(int64_t slot, int64_t cols, int64_t rows) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return;
    pthread_mutex_lock(&term->lock);
    int master = term->master;
    pid_t pid = term->pid;
    int active = term->active;
    pthread_mutex_unlock(&term->lock);
    if (!active || master < 0) return;
    struct winsize size;
    size.ws_row = (unsigned short)(rows > 0 ? rows : 24);
    size.ws_col = (unsigned short)(cols > 0 ? cols : 80);
    size.ws_xpixel = 0;
    size.ws_ypixel = 0;
    ioctl(master, TIOCSWINSZ, &size);
    if (pid > 0) kill(pid, SIGWINCH);
}

void nova_pty_clear(int64_t slot) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return;
    pthread_mutex_lock(&term->lock);
    term->length = 0;
    term->seen = 0;
    if (term->buffer) term->buffer[0] = '\0';
    pthread_mutex_unlock(&term->lock);
}

/* Exit code of the last process in the slot, or -1 while it runs. */
/* The live working directory of the shell in a slot. Read from the kernel
 * instead of scraping the prompt, so a new session can open where the active
 * one is even with no shell integration. */
nova_str nova_pty_cwd(int64_t slot) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return nova_gui_empty();
    pthread_mutex_lock(&term->lock);
    pid_t pid = term->pid;
    int active = term->active;
    pthread_mutex_unlock(&term->lock);
    if (!active || pid <= 0) return nova_gui_empty();
    struct proc_vnodepathinfo info;
    int got = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, sizeof(info));
    if (got <= 0) return nova_gui_empty();
    const char *cwd = info.pvi_cdir.vip_path;
    size_t length = strlen(cwd);
    char *copy = (char *)malloc(length + 1);
    if (!copy) return nova_gui_empty();
    memcpy(copy, cwd, length + 1);
    nova_str result = {copy, (int64_t)length};
    return result;
}

int64_t nova_pty_status(int64_t slot) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return -1;
    pthread_mutex_lock(&term->lock);
    int code = term->exit_code;
    pthread_mutex_unlock(&term->lock);
    return code;
}

/* Asks the child to go away and retires the slot. The master fd is left to
 * its reader thread: closing it here could recycle the number into another
 * session while that thread is still reading, which aliases two ptys. */
void nova_pty_close(int64_t slot) {
    nova_pty_slot *term = nova_pty_get(slot);
    if (!term) return;
    pthread_mutex_lock(&term->lock);
    pid_t pid = term->pid;
    int was_active = term->active;
    term->active = 0;
    term->master = -1;
    term->generation += 1;
    pthread_mutex_unlock(&term->lock);
    if (was_active && pid > 0) {
        kill(pid, SIGHUP);
        kill(pid, SIGTERM);
    }
}

/* The original single-terminal API, kept as slot 0 for existing callers. */
int64_t nova_term_start(nova_str command, nova_str cwd) {
    return nova_pty_open(0, command, cwd, 120, 30);
}

nova_str nova_term_poll(void) {
    return nova_pty_poll(0);
}

int64_t nova_term_running(void) {
    return nova_pty_running(0);
}

int64_t nova_term_send(int64_t code) {
    return nova_pty_write(0, code);
}

void nova_term_clear(void) {
    nova_pty_clear(0);
}

/* Clipboard access for the editor: ⌘C, ⌘X and ⌘V go through NSPasteboard. */
nova_str nova_gui_clipboard_get(void) {
    @autoreleasepool {
        NSString *text = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
        if (!text) return nova_gui_empty();
        const char *utf8 = [text UTF8String];
        size_t len = strlen(utf8);
        char *copy = (char *)malloc(len + 1);
        if (!copy) return nova_gui_empty();
        memcpy(copy, utf8, len + 1);
        nova_str result = {copy, (int64_t)len};
        return result;
    }
}

void nova_gui_clipboard_set(nova_str text) {
    @autoreleasepool {
        char *utf8 = nova_gui_cstr(text);
        if (!utf8) return;
        NSString *value = [[NSString alloc] initWithUTF8String:utf8];
        free(utf8);
        NSPasteboard *board = [NSPasteboard generalPasteboard];
        [board clearContents];
        if (value) [board setString:value forType:NSPasteboardTypeString];
    }
}

nova_str nova_gui_panel(int64_t mode) {
    @autoreleasepool {
        /* Tests, scripted import and the offscreen capture run cannot answer a
         * modal panel. The probe answers it directly: a path is returned as if
         * chosen, "cancel" returns the cancel result, and the real panel never
         * opens. It is checked before NSApp because capture has no app. */
        const char *probe = getenv("NOVA_GUI_OPEN_PANEL_PROBE");
        if (probe && probe[0]) {
            if (strcmp(probe, "cancel") == 0) return nova_gui_empty();
            size_t len = strlen(probe);
            char *copy = (char *)malloc(len + 1);
            if (!copy) return nova_gui_empty();
            memcpy(copy, probe, len + 1);
            nova_str picked = {copy, (int64_t)len};
            return picked;
        }
        if (!NSApp) return nova_gui_empty();
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setCanChooseFiles:mode == 0 || mode == 2];
        [panel setCanChooseDirectories:mode == 1];
        [panel setAllowsMultipleSelection:NO];
        [panel setCanCreateDirectories:YES];
        if (mode == 2) {
            [panel setAllowedFileTypes:@[@"obj"]];
            [panel setTitle:@"Import OBJ Model"];
        } else {
            [panel setTitle:(mode == 1 ? @"Open Folder" : @"Open File")];
        }
        /* A borderless Nova window can leave the app inactive, and an inactive
         * app's modal panel never comes forward: activate first. */
        [NSApp activateIgnoringOtherApps:YES];
        nova_gui_own_modal = 1;
        NSModalResponse panel_response = [panel runModal];
        nova_gui_own_modal = 0;
        if (panel_response != NSModalResponseOK) return nova_gui_empty();
        NSURL *url = [[panel URLs] firstObject];
        if (!url || ![url path]) return nova_gui_empty();
        const char *utf8 = [[url path] UTF8String];
        size_t len = strlen(utf8);
        char *copy = (char *)malloc(len + 1);
        if (!copy) return nova_gui_empty();
        memcpy(copy, utf8, len + 1);
        nova_str result = {copy, (int64_t)len};
        return result;
    }
}

/* Native Save As panel. The caller supplies a suggested filename and an
 * optional starting directory; the panel owns overwrite confirmation and
 * returns "" when the user cancels. NOVA_GUI_SAVE_PANEL_PROBE auto-confirms a
 * path (or cancels with "cancel") so the bridge and Writer's Save As path can
 * be tested without a human. */
nova_str nova_gui_save_panel(nova_str default_name, nova_str directory) {
    @autoreleasepool {
        if (!NSApp) return nova_gui_empty();
        NSSavePanel *panel = [NSSavePanel savePanel];
        [panel setTitle:@"Save Document"];
        [panel setCanCreateDirectories:YES];
        [panel setExtensionHidden:NO];
        [panel setAllowsOtherFileTypes:NO];
        [panel setAllowedFileTypes:@[@"novadoc"]];

        char *name = nova_gui_cstr(default_name);
        if (name && name[0]) {
            [panel setNameFieldStringValue:[NSString stringWithUTF8String:name]];
        }
        free(name);

        char *dir = nova_gui_cstr(directory);
        if (dir && dir[0]) {
            NSString *path = [NSString stringWithUTF8String:dir];
            [panel setDirectoryURL:[NSURL fileURLWithPath:path isDirectory:YES]];
        }
        free(dir);

        const char *probe = getenv("NOVA_GUI_SAVE_PANEL_PROBE");
        int probe_cancel = probe && strcmp(probe, "cancel") == 0;
        NSString *probe_path = nil;
        NSTimer *probe_timer = nil;
        if (probe && probe[0] && !probe_cancel) {
            probe_path = [NSString stringWithUTF8String:probe];
            if (probe_path.length > 0) {
                [panel setDirectoryURL:[NSURL fileURLWithPath:[probe_path stringByDeletingLastPathComponent]
                                                   isDirectory:YES]];
                [panel setNameFieldStringValue:[probe_path lastPathComponent]];
            }
        }
        if (probe && probe[0]) {
            probe_timer = [NSTimer timerWithTimeInterval:0.35 repeats:NO block:^(NSTimer *timer) {
                (void)timer;
                [NSApp stopModalWithCode:(probe_cancel ? NSModalResponseCancel : NSModalResponseOK)];
            }];
            [[NSRunLoop mainRunLoop] addTimer:probe_timer forMode:NSModalPanelRunLoopMode];
            [[NSRunLoop mainRunLoop] addTimer:probe_timer forMode:NSDefaultRunLoopMode];
        }

        /* A borderless Nova window can leave the app inactive, and an inactive
         * app's modal panel never comes forward: activate first. */
        [NSApp activateIgnoringOtherApps:YES];
        nova_gui_own_modal = 1;
        NSModalResponse panel_response = [panel runModal];
        nova_gui_own_modal = 0;
        if (probe_timer) [probe_timer invalidate];

        NSString *chosen = nil;
        if (!probe_cancel && panel_response == NSModalResponseOK) {
            chosen = [[panel URL] path];
        }
        nova_gui_trace("save panel response=%lld cancelled=%d path=%s",
                       (long long)panel_response, probe_cancel,
                       chosen ? [chosen UTF8String] : "");
        if (!chosen || chosen.length == 0) return nova_gui_empty();
        const char *utf8 = [chosen UTF8String];
        size_t len = strlen(utf8);
        char *copy = (char *)malloc(len + 1);
        if (!copy) return nova_gui_empty();
        memcpy(copy, utf8, len + 1);
        nova_str result = {copy, (int64_t)len};
        return result;
    }
}

/* Native alert bridge. The app supplies a title, message and up to three
 * button labels; the result is 1/2/3 for the clicked button and 0 when the
 * alert is dismissed. The calls are split because the FFI path for several
 * strings plus a trailing integer is unreliable. The second button is the
 * Escape/cancel action, so dismissing a recovery prompt never discards work. */
static NSAlert *nova_alert = nil;
static int nova_alert_buttons = 0;
static char nova_alert_probe_buf[256];
static char *nova_alert_probe_parts[8];
static int nova_alert_probe_count = -1;
static int nova_alert_probe_at = 0;

static const char *nova_alert_next_probe(void) {
    if (nova_alert_probe_count < 0) {
        nova_alert_probe_count = 0;
        const char *env = getenv("NOVA_GUI_ALERT_PROBE");
        if (env && env[0]) {
            snprintf(nova_alert_probe_buf, sizeof(nova_alert_probe_buf), "%s", env);
            char *p = nova_alert_probe_buf;
            while (*p && nova_alert_probe_count < 8) {
                while (*p == ',' || *p == ' ' || *p == '\t') p++;
                if (!*p) break;
                nova_alert_probe_parts[nova_alert_probe_count] = p;
                nova_alert_probe_count++;
                while (*p && *p != ',' && *p != ' ' && *p != '\t') p++;
                if (*p) {
                    *p = '\0';
                    p++;
                }
            }
        }
    }
    if (nova_alert_probe_at >= nova_alert_probe_count) return NULL;
    const char *part = nova_alert_probe_parts[nova_alert_probe_at];
    nova_alert_probe_at++;
    return part;
}

void nova_gui_alert_begin(nova_str title, nova_str message) {
    @autoreleasepool {
        nova_alert = [[NSAlert alloc] init];
        char *title_text = nova_gui_cstr(title);
        char *message_text = nova_gui_cstr(message);
        NSString *title_string = (title_text && title_text[0])
            ? [NSString stringWithUTF8String:title_text] : @"Nova Writer";
        NSString *message_string = (message_text && message_text[0])
            ? [NSString stringWithUTF8String:message_text] : nil;
        free(title_text);
        free(message_text);
        nova_alert.messageText = title_string ? title_string : @"Nova Writer";
        nova_alert.informativeText = message_string ? message_string : @"";
        nova_alert.alertStyle = NSAlertStyleWarning;
        nova_alert_buttons = 0;
    }
}

void nova_gui_alert_button(nova_str label) {
    if (!nova_alert) return;
    @autoreleasepool {
        char *label_text = nova_gui_cstr(label);
        NSString *title = (label_text && label_text[0])
            ? [NSString stringWithUTF8String:label_text] : @"OK";
        free(label_text);
        NSButton *button = [nova_alert addButtonWithTitle:title ? title : @"OK"];
        /* The second button is the cancel action. AppKit maps Escape to it, so
         * a dismissed alert returns 0/2 without choosing the destructive third
         * button. */
        if (nova_alert_buttons == 1) button.keyEquivalent = @"\033";
        nova_alert_buttons++;
    }
}

int64_t nova_gui_alert_run(void) {
    if (!nova_alert) return 0;
    @autoreleasepool {
        const char *probe = nova_alert_next_probe();
        NSModalResponse probe_code = 0;
        int probe_valid = 0;
        if (probe) {
            if (strcmp(probe, "primary") == 0) {
                probe_code = NSAlertFirstButtonReturn;
                probe_valid = 1;
            } else if (strcmp(probe, "secondary") == 0) {
                probe_code = NSAlertSecondButtonReturn;
                probe_valid = 1;
            } else if (strcmp(probe, "tertiary") == 0) {
                probe_code = NSAlertThirdButtonReturn;
                probe_valid = 1;
            } else if (strcmp(probe, "dismiss") == 0) {
                probe_code = 0;
                probe_valid = 1;
            }
        }

        NSTimer *probe_timer = nil;
        if (probe_valid) {
            probe_timer = [NSTimer timerWithTimeInterval:0.35 repeats:NO block:^(NSTimer *timer) {
                (void)timer;
                [NSApp stopModalWithCode:probe_code];
            }];
            [[NSRunLoop mainRunLoop] addTimer:probe_timer forMode:NSModalPanelRunLoopMode];
            [[NSRunLoop mainRunLoop] addTimer:probe_timer forMode:NSDefaultRunLoopMode];
        }

        [NSApp activateIgnoringOtherApps:YES];
        nova_gui_own_modal = 1;
        NSModalResponse response = [nova_alert runModal];
        nova_gui_own_modal = 0;
        if (probe_timer) [probe_timer invalidate];

        int64_t choice = 0;
        if (response == NSAlertFirstButtonReturn) choice = 1;
        else if (response == NSAlertSecondButtonReturn) choice = 2;
        else if (response == NSAlertThirdButtonReturn) choice = 3;
        nova_gui_trace("alert buttons=%d response=%lld choice=%lld probe=%s",
                       nova_alert_buttons, (long long)response, (long long)choice,
                       probe ? probe : "");
        nova_alert = nil;
        nova_alert_buttons = 0;
        return choice;
    }
}

nova_str nova_env(nova_str name) {
    char *key = nova_gui_cstr(name);
    if (!key) return nova_gui_empty();
    const char *value = getenv(key);
    free(key);
    if (!value) return nova_gui_empty();
    size_t len = strlen(value);
    char *copy = (char *)malloc(len + 1);
    if (!copy) return nova_gui_empty();
    memcpy(copy, value, len + 1);
    nova_str result = {copy, (int64_t)len};
    return result;
}

/* Writes the current framebuffer to a PNG. This exists so a headless run can
 * verify what the window drew without a screen recorder. */
int64_t nova_gui_save_png(nova_str path) {
    if (!nova_ctx) return 0;
    char *name = nova_gui_cstr(path);
    if (!name) return 0;
    CGImageRef image = CGBitmapContextCreateImage(nova_ctx);
    CFStringRef target = CFStringCreateWithCString(NULL, name, kCFStringEncodingUTF8);
    free(name);
    if (!image || !target) {
        if (image) CGImageRelease(image);
        if (target) CFRelease(target);
        return 0;
    }
    CFURLRef url = CFURLCreateWithFileSystemPath(NULL, target, kCFURLPOSIXPathStyle, false);
    int64_t ok = 0;
    if (url) {
        CGImageDestinationRef destination = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, NULL);
        if (destination) {
            CGImageDestinationAddImage(destination, image, NULL);
            ok = CGImageDestinationFinalize(destination) ? 1 : 0;
            CFRelease(destination);
        }
        CFRelease(url);
    }
    CFRelease(target);
    CGImageRelease(image);
    return ok;
}

/* ---------- sound ----------
 *
 * Short UI tones are synthesized here rather than shipped as files: a sine with
 * a 6 ms attack and an exponential decay, wrapped in a small WAV container and
 * handed to NSSound. That keeps a game bundle self-contained and lets the Nova
 * side pick a pitch per event. Several tones may overlap, which gives a level
 * clear its little chord.
 */

static NSMutableArray *nova_sounds = nil;

static void nova_wav_u32(unsigned char *p, uint32_t v) {
    p[0] = (unsigned char)(v & 0xff);
    p[1] = (unsigned char)((v >> 8) & 0xff);
    p[2] = (unsigned char)((v >> 16) & 0xff);
    p[3] = (unsigned char)((v >> 24) & 0xff);
}

static void nova_wav_u16(unsigned char *p, uint16_t v) {
    p[0] = (unsigned char)(v & 0xff);
    p[1] = (unsigned char)((v >> 8) & 0xff);
}

int nova_sound_tone(int64_t frequency, int64_t milliseconds, int64_t volume) {
    if (frequency < 40) frequency = 40;
    if (frequency > 8000) frequency = 8000;
    if (milliseconds < 10) milliseconds = 10;
    if (milliseconds > 1200) milliseconds = 1200;
    if (volume <= 0) return 0;
    if (volume > 100) volume = 100;

    const int64_t rate = 44100;
    const int64_t frames = rate * milliseconds / 1000;
    const int64_t data_bytes = frames * 2;
    const int64_t total = 44 + data_bytes;
    unsigned char *buffer = calloc(1, (size_t)total);
    if (!buffer) return 0;

    memcpy(buffer + 0, "RIFF", 4);
    nova_wav_u32(buffer + 4, (uint32_t)(36 + data_bytes));
    memcpy(buffer + 8, "WAVEfmt ", 8);
    nova_wav_u32(buffer + 16, 16);
    nova_wav_u16(buffer + 20, 1);
    nova_wav_u16(buffer + 22, 1);
    nova_wav_u32(buffer + 24, (uint32_t)rate);
    nova_wav_u32(buffer + 28, (uint32_t)(rate * 2));
    nova_wav_u16(buffer + 32, 2);
    nova_wav_u16(buffer + 34, 16);
    memcpy(buffer + 36, "data", 4);
    nova_wav_u32(buffer + 40, (uint32_t)data_bytes);

    const double amplitude = 0.32 * (double)volume / 100.0;
    const double attack = 0.006 * (double)rate;
    const double decay = (double)frames * 0.32;
    for (int64_t i = 0; i < frames; i++) {
        double t = (double)i / (double)rate;
        double envelope = 1.0;
        if ((double)i < attack) envelope = (double)i / attack;
        envelope *= exp(-(double)i / decay);
        double phase = 2.0 * M_PI * (double)frequency * t;
        /* A touch of second harmonic reads as "game" rather than "beep". */
        double sample = sin(phase) * 0.82 + sin(phase * 2.0) * 0.18;
        int16_t pcm = (int16_t)(sample * envelope * amplitude * 32767.0);
        nova_wav_u16(buffer + 44 + i * 2, (uint16_t)pcm);
    }

    NSData *data = [NSData dataWithBytes:buffer length:(NSUInteger)total];
    free(buffer);
    NSSound *sound = [[NSSound alloc] initWithData:data];
    if (!sound) return 0;
    sound.volume = (float)volume / 100.0f;
    if (!nova_sounds) nova_sounds = [NSMutableArray array];
    [nova_sounds addObject:sound];
    while (nova_sounds.count > 24) [nova_sounds removeObjectAtIndex:0];
    return [sound play] ? 1 : 0;
}

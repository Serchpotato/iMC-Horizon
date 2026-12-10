#import "DesktopInputBridge.h"
#import <GameController/GameController.h>
#import <objc/runtime.h>

@interface HZDesktopState : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic) HZDesktopEvent callback;
@property(nonatomic) BOOL captured;
@property(nonatomic) BOOL ime;
@property(nonatomic, strong) UIView *emptyInput;
@property(nonatomic, strong) NSMutableDictionary<NSNumber *, UIKey *> *keys;
@property(nonatomic, strong) NSMutableSet<NSNumber *> *buttons;
@property(nonatomic, strong) NSMutableArray<id> *observers;
@property(nonatomic, strong) NSTimer *repeatTimer;
@property(nonatomic, strong) UIKey *repeatKey;
- (BOOL)active;
- (void)releaseKeys;
- (void)releaseButtons;
- (void)hover:(UIHoverGestureRecognizer *)recognizer;
@end

static const char kStateKey;
static HZDesktopState *State(UIView *view) {
    return objc_getAssociatedObject(view, &kStateKey);
}

static void Send(HZDesktopState *s, int kind, uint32_t code, double x, double y,
                 NSString *text, uint32_t modifiers, bool down, bool repeat) {
    UIView *view = s.view;
    if (!view.window || !s.callback) return;
    s.callback((__bridge const void *)view, kind, code, x, y, text.UTF8String,
               modifiers, down, repeat);
}

static void Key(HZDesktopState *s, UIKey *key, BOOL down, BOOL repeat) {
    // UIKit characters respect the connected keyboard's layout and Shift/Alt.
    // Do not also call super pressesBegan: that would insert the same text twice.
    UIKeyModifierFlags flags = key.modifierFlags;
    flags &= ~(UIKeyModifierShift | UIKeyModifierControl | UIKeyModifierAlternate | UIKeyModifierCommand);
    if (s.keys[@225] || s.keys[@229]) flags |= UIKeyModifierShift;
    if (s.keys[@224] || s.keys[@228]) flags |= UIKeyModifierControl;
    if (s.keys[@226] || s.keys[@230]) flags |= UIKeyModifierAlternate;
    if (s.keys[@227] || s.keys[@231]) flags |= UIKeyModifierCommand;
    // Shortcut matching needs the letter, even if UIKit supplies a control
    // character for Ctrl+C, Ctrl+V, etc. The Rust side suppresses shortcut text.
    NSString *characters = (flags & (UIKeyModifierControl | UIKeyModifierCommand))
        ? key.charactersIgnoringModifiers : key.characters;
    Send(s, 0, (uint32_t)key.keyCode, 0, 0, characters,
         (uint32_t)flags, down, repeat);
}

@implementation HZDesktopState
- (BOOL)active {
    return self.view.window.isKeyWindow && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}
- (void)releaseKeys {
    [self.repeatTimer invalidate]; self.repeatTimer = nil; self.repeatKey = nil;
    NSArray<UIKey *> *held = self.keys.allValues;
    [self.keys removeAllObjects];
    for (UIKey *key in held) Key(self, key, NO, NO);
    Send(self, 5, 0, 0, 0, nil, 0, NO, NO);
}
- (void)releaseButtons {
    NSArray<NSNumber *> *held = self.buttons.allObjects;
    [self.buttons removeAllObjects];
    for (NSNumber *button in held) Send(self, 3, button.unsignedIntValue, 0, 0, nil, 0, NO, NO);
}
- (void)hover:(UIHoverGestureRecognizer *)recognizer {
    if (![self active] || self.captured) return;
    CGPoint point = [recognizer locationInView:self.view];
    CGFloat scale = self.view.contentScaleFactor;
    Send(self, 1, 0, point.x * scale, point.y * scale, nil, 0, NO, NO);
}
- (void)dealloc {
    [_repeatTimer invalidate];
    for (id token in _observers) [NSNotificationCenter.defaultCenter removeObserver:token];
}
@end

// Each real mouse is read separately; no single global handler can keep sending
// to a game window that has been destroyed and recreated by Quit/Play.
static void BindMouse(HZDesktopState *s, GCMouse *mouse) {
    mouse.handlerQueue = dispatch_get_main_queue();
    GCMouseInput *input = mouse.mouseInput;
    __weak HZDesktopState *weakState = s;
    input.mouseMovedHandler = ^(GCMouseInput *profile, float dx, float dy) {
        HZDesktopState *state = weakState;
        if (![state active] || !state.captured) return;
        // GameController uses up-positive Y; winit uses down-positive Y.
        Send(state, 2, 0, dx, -dy, nil, 0, NO, NO);
    };
    NSArray *buttons = @[input.leftButton ?: NSNull.null,
                         input.rightButton ?: NSNull.null,
                         input.middleButton ?: NSNull.null];
    NSMutableArray *all = [buttons mutableCopy];
    [all addObjectsFromArray:input.auxiliaryButtons ?: @[]];
    [all enumerateObjectsUsingBlock:^(id object, NSUInteger index, BOOL *stop) {
        if (![object isKindOfClass:GCControllerButtonInput.class]) return;
        GCControllerButtonInput *button = object;
        button.pressedChangedHandler = ^(GCControllerButtonInput *b, float value, BOOL down) {
            HZDesktopState *state = weakState;
            if (![state active]) return;
            if (down) [state.buttons addObject:@(index)];
            else [state.buttons removeObject:@(index)];
            Send(state, 3, (uint32_t)index, 0, 0, nil, 0, down, NO);
        };
    }];
    input.scroll.valueChangedHandler = ^(GCControllerDirectionPad *pad, float x, float y) {
        HZDesktopState *state = weakState;
        if ([state active]) Send(state, 4, 0, x, y, nil, 0, NO, NO);
    };
}

void HZDesktopAttach(UIView *view, HZDesktopEvent callback) {
    if (State(view)) return;
    HZDesktopState *s = [HZDesktopState new];
    s.view = view; s.callback = callback;
    s.keys = [NSMutableDictionary new]; s.buttons = [NSMutableSet new];
    s.observers = [NSMutableArray new]; s.emptyInput = [[UIView alloc] initWithFrame:CGRectZero];
    objc_setAssociatedObject(view, &kStateKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIHoverGestureRecognizer *hover = [[UIHoverGestureRecognizer alloc] initWithTarget:s action:@selector(hover:)];
    [view addGestureRecognizer:hover];
    view.inputAssistantItem.leadingBarButtonGroups = @[];
    view.inputAssistantItem.trailingBarButtonGroups = @[];
    __weak HZDesktopState *weakState = s;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [s.observers addObject:[nc addObserverForName:UIWindowDidBecomeKeyNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        HZDesktopState *state = weakState;
        if (n.object == state.view.window) {
            [state.view becomeFirstResponder];
            [state.view reloadInputViews];
        }
    }]];
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIWindowDidResignKeyNotification,
                              GCKeyboardDidDisconnectNotification]) {
        [s.observers addObject:[nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *n) {
            HZDesktopState *state = weakState;
            if ([n.name isEqualToString:UIWindowDidResignKeyNotification] && n.object != state.view.window) return;
            [state releaseKeys]; [state releaseButtons];
        }]];
    }
    [s.observers addObject:[nc addObserverForName:GCMouseDidConnectNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        HZDesktopState *state = weakState;
        if (state) BindMouse(state, n.object);
    }]];
    [s.observers addObject:[nc addObserverForName:GCMouseDidDisconnectNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        [weakState releaseButtons];
    }]];
    for (GCMouse *mouse in GCMouse.mice) BindMouse(s, mouse);
}

bool HZDesktopPresses(UIView *view, NSSet<UIPress *> *presses, bool down) {
    HZDesktopState *s = State(view);
    if (!s || ![s active]) return false;
    BOOL handled = NO;
    for (UIPress *press in presses) {
        UIKey *key = press.key;
        if (!key) continue;
        handled = YES;
        NSNumber *code = @((NSUInteger)key.keyCode);
        // Holding a key is a real hold, not a stream of touch taps.
        BOOL alreadyDown = s.keys[code] != nil;
        if (down) s.keys[code] = key; else [s.keys removeObjectForKey:code];
        // Our timer is the only repeat source, even if UIKit reports another
        // began for the same held key on a particular iPadOS release.
        if (down && alreadyDown) continue;
        Key(s, key, down, NO);
        if (!down && s.repeatKey.keyCode == key.keyCode) {
            [s.repeatTimer invalidate]; s.repeatTimer = nil; s.repeatKey = nil;
        }
        // Modifiers, lock keys and Escape are not auto-repeated. UIKit's
        // physical presses have no repeat guarantee, so repeat edits ourselves.
        BOOL repeatable = key.keyCode >= 4 && key.keyCode < 224
            && key.keyCode != 41 && key.keyCode != 57 && key.keyCode != 71 && key.keyCode != 83;
        if (down && !alreadyDown && repeatable) {
            [s.repeatTimer invalidate]; s.repeatKey = key;
            __weak HZDesktopState *weakState = s;
            s.repeatTimer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
                HZDesktopState *state = weakState;
                if (![state active] || !state.repeatKey) { [timer invalidate]; return; }
                Key(state, state.repeatKey, YES, YES);
            }];
            s.repeatTimer.fireDate = [NSDate dateWithTimeIntervalSinceNow:0.45];
            [NSRunLoop.mainRunLoop addTimer:s.repeatTimer forMode:NSRunLoopCommonModes];
        }
    }
    return handled;
}

void HZDesktopSetIME(UIView *view, bool allowed) {
    HZDesktopState *s = State(view);
    s.ime = allowed;
    if (view.window.isKeyWindow) [view becomeFirstResponder];
    [view reloadInputViews];
}
UIView *HZDesktopInputView(UIView *view) {
    HZDesktopState *s = State(view);
    return s.ime ? nil : s.emptyInput;
}
void HZDesktopSetCaptured(UIView *view, bool captured) {
    State(view).captured = captured;
    [view.window.rootViewController setNeedsUpdateOfPrefersPointerLocked];
}
bool HZDesktopCaptured(UIView *view) { return State(view).captured; }

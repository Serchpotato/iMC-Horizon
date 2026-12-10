// Private ABI shared with our vendored winit iOS backend. Main thread only.
#import <UIKit/UIKit.h>
#include <stdbool.h>
#include <stdint.h>

typedef void (*HZDesktopEvent)(const void *view, int kind, uint32_t code,
                               double x, double y, const char *text,
                               uint32_t modifiers, bool pressed, bool repeat);
// kinds: 0 key (USB HID), 1 absolute pointer pixels, 2 relative motion,
// 3 mouse button (0 left, 1 right, 2 middle, 3+ auxiliary), 4 wheel lines, 5 modifiers.
void HZDesktopAttach(UIView *view, HZDesktopEvent callback);
bool HZDesktopPresses(UIView *view, NSSet<UIPress *> *presses, bool down);
void HZDesktopSetIME(UIView *view, bool allowed);
UIView *HZDesktopInputView(UIView *view);
void HZDesktopSetCaptured(UIView *view, bool captured);
bool HZDesktopCaptured(UIView *view);

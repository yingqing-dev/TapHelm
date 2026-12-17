#import <Cocoa/Cocoa.h>
#import <IOKit/hid/IOHIDManager.h>

static IOHIDDeviceRef remote;
static uint8_t buffer[64];
static int finger = -1, startX, startY, lastX, lastY;
static double started, lastEpisode = -10;

static int decode(const uint8_t *bytes, CFIndex size, double now) {
    if (size != 7 || bytes[0] != 1) {
        finger = -1;
        return -1;
    }
    int flags = bytes[1], contact = bytes[2];
    int horizontal = bytes[3] | bytes[4] << 8;
    int vertical = bytes[5] | bytes[6] << 8;
    if (flags == 6 || flags == 1) {
        finger = contact;
        started = now;
        startX = lastX = horizontal;
        startY = lastY = vertical;
        return -1;
    }
    if (contact != finger || now - started > 0.7 || (flags != 7 && flags != 0)) {
        finger = -1;
        return -1;
    }
    if (flags == 7) {
        lastX = horizontal;
        lastY = vertical;
        return -1;
    }
    finger = -1;
    int deltaX = lastX - startX, deltaY = lastY - startY;
    if (contact == 0 && abs(startX-2048)<100 && abs(startY-2048)<100 &&
        abs(deltaX)<100 && abs(deltaY)<100) return 49;
    if (contact != 1) return -1;
    if (abs(deltaY)>1000 && abs(deltaX)<400) return deltaY>0 ? 33 : 30;
    if (abs(deltaX)>1000 && abs(deltaY)<400) return deltaX>0 ? 123 : 124;
    return -1;
}

static void receive(void *context, IOReturn status, void *sender, IOHIDReportType type,
                    uint32_t identifier, uint8_t *bytes, CFIndex size) {
    @autoreleasepool {
        if (sender != remote || status) return;
        double now = NSProcessInfo.processInfo.systemUptime;
        int key = decode(bytes, size, now);
        if (identifier == 3) puts("Keyboard mode: hold M for 3 seconds");
        if (key < 0) return;
        BOOL episode = key == 33 || key == 30;
        if (episode && now - lastEpisode < 1.5) return;
        NSArray *apps = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.bilibili.bilibiliPC"];
        NSRunningApplication *app = apps.firstObject;
        if (apps.count != 1 || app.terminated || !CGPreflightPostEventAccess()) {
            puts("Skipped: no unique Bilibili target or permission");
            return;
        }
        AXUIElementRef target = AXUIElementCreateApplication(app.processIdentifier);
        CFTypeRef focused = NULL, role = NULL, window = NULL, title = NULL;
        AXUIElementCopyAttributeValue(target, kAXFocusedUIElementAttribute, &focused);
        if (focused) AXUIElementCopyAttributeValue(focused, kAXRoleAttribute, &role);
        AXUIElementCopyAttributeValue(target, kAXFocusedWindowAttribute, &window);
        if (window) AXUIElementCopyAttributeValue(window, kAXTitleAttribute, &title);
        NSString *name = CFBridgingRelease(title);
        NSString *kind = CFBridgingRelease(role);
        if (focused) CFRelease(focused);
        if (window) CFRelease(window);
        CFRelease(target);
        if (!name.length || [name hasPrefix:@"哔哩哔哩 ("] || [kind containsString:@"Text"] ||
            [kind isEqual:@"AXSearchField"] || app.terminated) {
            puts("Skipped: check player window or text focus");
            return;
        }
        if (episode) lastEpisode = now;
        for (int down = 1; down >= 0; down--) {
            CGEventRef event = CGEventCreateKeyboardEvent(NULL, key, down);
            CGEventSetFlags(event, 0);
            CGEventPostToPid(app.processIdentifier, event);
            CFRelease(event);
            if (down) usleep(50000);
        }
        printf("Sent key %d to Bilibili pid %d\n", key, app.processIdentifier);
    }
}

static void connected(void *context, IOReturn status, void *sender, IOHIDDeviceRef device) {
    NSString *name = (__bridge NSString *)IOHIDDeviceGetProperty(device, CFSTR("Product"));
    if (remote || status || ![name isEqual:@"HUAWEI Tripod Selfie Stick"]) return;
    if (IOHIDDeviceOpen(device, 0)) { puts("Open failed"); return; }
    remote = device;
    IOHIDDeviceRegisterInputReportCallback(device, buffer, sizeof buffer, receive, NULL);
    puts("Huawei ready");
}

static void removed(void *context, IOReturn status, void *sender, IOHIDDeviceRef device) {
    if (device != remote) return;
    remote = NULL;
    finger = -1;
    puts("Disconnected; waiting for Huawei");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setbuf(stdout, NULL);
        if (argc == 2 && !strcmp(argv[1], "--test")) {
            const uint8_t samples[][7] = {
                {1,1,0,255,7,255,7},{1,0,0,255,7,255,7},
                {1,6,1,255,7,112,2},{1,7,1,27,8,188,11},{1,0,1,35,8,100,14},
                {1,6,1,255,7,52,12},{1,7,1,227,7,232,2},{1,0,1,219,7,64,0},
                {1,6,1,88,2,156,4},{1,7,1,72,13,128,4},{1,0,1,104,16,120,4},
                {1,6,1,32,13,156,4},{1,7,1,48,2,128,4},{1,0,1,16,255,120,4}
            };
            const int expected[] = {-1,49,-1,-1,33,-1,-1,30,-1,-1,123,-1,-1,124};
            for (int index = 0; index < 14; index++)
                if (decode(samples[index],7,index*0.02) != expected[index]) return 1;
            puts("Five gestures passed");
            return 0;
        }
        if (!AXIsProcessTrusted() || !CGPreflightPostEventAccess()) return 2;
        IOHIDManagerRef manager = IOHIDManagerCreate(NULL,0);
        NSDictionary *match = @{@"VendorID":@0x4f7, @"ProductID":@0x1234};
        IOHIDManagerSetDeviceMatching(manager, (__bridge CFDictionaryRef)match);
        IOHIDManagerRegisterDeviceMatchingCallback(manager, connected, NULL);
        IOHIDManagerRegisterDeviceRemovalCallback(manager, removed, NULL);
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
        if (IOHIDManagerOpen(manager,0)) return 3;
        puts("Waiting for Huawei; 15 minute session");
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,900,false);
        IOHIDManagerClose(manager,0);
        CFRelease(manager);
    }
}

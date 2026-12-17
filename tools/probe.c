#include <IOKit/hid/IOHIDManager.h>
#include <stdio.h>

static void report(void *context, IOReturn result, void *sender,
                   IOHIDReportType type, uint32_t identifier,
                   uint8_t *bytes, CFIndex length) {
    printf("%.2f report %u:", CFAbsoluteTimeGetCurrent(), identifier);
    for (CFIndex index = 0; index < length; index++)
        printf(" %02x", bytes[index]);
    puts("");
}

int main(void) {
    setbuf(stdout, NULL);
    IOHIDManagerRef manager = IOHIDManagerCreate(NULL, 0);
    int vendor = 0x4f7, product = 0x1234;
    const void *keys[] = {CFSTR("VendorID"), CFSTR("ProductID")};
    const void *values[] = {CFNumberCreate(NULL,kCFNumberIntType,&vendor),
                            CFNumberCreate(NULL,kCFNumberIntType,&product)};
    CFDictionaryRef match = CFDictionaryCreate(NULL, keys, values, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    IOHIDManagerSetDeviceMatching(manager, match);
    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    IOReturn status = IOHIDManagerOpen(manager, 0);
    CFSetRef devices = IOHIDManagerCopyDevices(manager);
    printf("open=%x devices=%ld\n", status, devices ? CFSetGetCount(devices) : 0L);
    if (status || !devices || CFSetGetCount(devices) != 1) return 1;
    IOHIDDeviceRef device;
    CFSetGetValues(devices, (const void **)&device);
    CFTypeRef name = IOHIDDeviceGetProperty(device, CFSTR("Product"));
    if (!name || !CFEqual(name, CFSTR("HUAWEI Tripod Selfie Stick"))) return 2;
    uint8_t buffer[64];
    IOHIDDeviceRegisterInputReportCallback(device, buffer, sizeof buffer, report, NULL);
    puts("Huawei ready");
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 300, false);
    IOHIDManagerClose(manager, 0);
}

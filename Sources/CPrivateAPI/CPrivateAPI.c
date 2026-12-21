#include "CPrivateAPI.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <stdint.h>

// MediaAccessibility's filter object. MADisplayFilterGetMatrix returns nine doubles by value.
typedef CFTypeRef MADisplayFilterRef;
typedef struct { double m[9]; } MAMatrix3;

// Display-filter category that holds Color Filters on macOS (universalaccessd checks this one).
static const int64_t kColorFiltersCategory = 1;

static struct {
    bool (*rwpEnabled)(void);
    void (*setRWPEnabled)(bool);
    bool (*invertEnabled)(void);
    bool (*grayscaleEnabled)(void);

    double (*getIntensity)(void);
    void (*setIntensity)(double);
    CFStringRef *filterNotification;
    bool (*categoryEnabled)(int64_t);
    MADisplayFilterRef (*copySystemFilter)(bool, bool, bool);
    MADisplayFilterRef (*createIdentity)(void);
    MAMatrix3 (*getMatrix)(MADisplayFilterRef);
    double (*getGain)(MADisplayFilterRef);

    int32_t (*setAdjustments)(CFDictionaryRef);
    CFStringRef *matrixKey;
    CFStringRef *scaleKey;
    bool (*usesInvertedPolarity)(void);
    bool (*usesForceToGray)(void);

    bool ok;
} api;

static void load(void *unused) {
    (void)unused;
    void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
    void *ma = dlopen("/System/Library/Frameworks/MediaAccessibility.framework/MediaAccessibility", RTLD_NOW);
    void *sl = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW);
    void *cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW);

    api.rwpEnabled = dlsym(ax, "_AXSReduceWhitePointEnabled");
    api.setRWPEnabled = dlsym(ax, "_AXSSetReduceWhitePointEnabled");
    api.invertEnabled = dlsym(ax, "_AXSInvertColorsEnabled");
    api.grayscaleEnabled = dlsym(ax, "_AXSGrayscaleEnabled");

    api.getIntensity = dlsym(ma, "MADisplayFilterPrefGetReduceWhitePointIntensity");
    api.setIntensity = dlsym(ma, "MADisplayFilterPrefSetReduceWhitePointIntensity");
    api.filterNotification = dlsym(ma, "kMADisplayFilterSettingsChangedNotification");
    api.categoryEnabled = dlsym(ma, "MADisplayFilterPrefGetCategoryEnabled");
    api.copySystemFilter = dlsym(ma, "MADisplayFilterCopySystemFilter");
    api.createIdentity = dlsym(ma, "MADisplayFilterCreateIdentity");
    api.getMatrix = dlsym(ma, "MADisplayFilterGetMatrix");
    api.getGain = dlsym(ma, "MADisplayFilterGetGain");

    api.setAdjustments = dlsym(sl, "SLSSetAccessibilityAdjustments");
    api.matrixKey = dlsym(sl, "kSLSAccessibilityAdjustmentMatrix");
    api.scaleKey = dlsym(sl, "kSLSAccessibilityAdjustmentScale");
    api.usesInvertedPolarity = dlsym(cg, "CGDisplayUsesInvertedPolarity");
    api.usesForceToGray = dlsym(cg, "CGDisplayUsesForceToGray");

    api.ok = api.rwpEnabled && api.setRWPEnabled && api.invertEnabled &&
             api.grayscaleEnabled && api.getIntensity && api.setIntensity && api.filterNotification &&
             api.categoryEnabled && api.copySystemFilter && api.createIdentity && api.getMatrix &&
             api.getGain && api.setAdjustments && api.matrixKey && api.scaleKey &&
             api.usesInvertedPolarity && api.usesForceToGray;
}

static bool ready(void) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, load);
    return api.ok;
}

bool wp_available(void) { return ready(); }

bool wp_rwp_enabled(void) { return ready() && api.rwpEnabled(); }

void wp_set_rwp_enabled(bool enabled) {
    if (ready()) api.setRWPEnabled(enabled);
}

double wp_rwp_intensity(void) { return ready() ? api.getIntensity() : 0.8; }

void wp_set_rwp_intensity(double intensity) {
    if (ready()) api.setIntensity(intensity);
}

const char *wp_filter_notification(void) {
    if (!ready() || !*api.filterNotification) return "";
    return CFStringGetCStringPtr(*api.filterNotification, kCFStringEncodingUTF8) ?: "";
}

bool wp_invert_colors_enabled(void) {
    return ready() && (api.invertEnabled() || api.usesInvertedPolarity());
}

bool wp_grayscale_enabled(void) {
    return ready() && (api.grayscaleEnabled() || api.usesForceToGray());
}

wp_filter wp_current_filter(void) {
    wp_filter out = {{1, 0, 0, 0, 1, 0, 0, 0, 1}, 1.0};
    if (!ready()) return out;
    // Same choice universalaccessd makes before it calls SLSSetAccessibilityAdjustments.
    MADisplayFilterRef filter = api.categoryEnabled(kColorFiltersCategory)
                                    ? api.copySystemFilter(false, true, false)
                                    : api.createIdentity();
    if (!filter) return out;
    MAMatrix3 m = api.getMatrix(filter);
    for (int i = 0; i < 9; i++) out.matrix[i] = (float)m.m[i];
    out.gain = api.getGain(filter);
    CFRelease(filter);
    return out;
}

int wp_set_adjustments(const float matrix[9], float scale) {
    if (!ready()) return -1;
    CFDataRef data = CFDataCreate(NULL, (const UInt8 *)matrix, 9 * sizeof(float));
    double scaleValue = scale;
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberDoubleType, &scaleValue);
    const void *keys[] = {*api.matrixKey, *api.scaleKey};
    const void *values[] = {data, number};
    CFDictionaryRef dict = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    int32_t error = api.setAdjustments(dict);
    CFRelease(dict);
    CFRelease(number);
    CFRelease(data);
    return error;
}

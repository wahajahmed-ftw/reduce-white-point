// Thin C wrappers around the private Apple functions WhitePoint needs.
// Every symbol is looked up with dlsym at first use, so a missing symbol fails softly
// (wp_available() returns false) instead of crashing at launch.
// Reverse-engineering notes for every function: research/FINDINGS.md.
#pragma once
#include <stdbool.h>

/// True when every private symbol below was found on this macOS version.
bool wp_available(void);

// MARK: Apple's own Reduce White Point preference (libAccessibility + MediaAccessibility)

bool wp_rwp_enabled(void);
void wp_set_rwp_enabled(bool enabled);
/// 0.25...1.0, default 0.8 (the iOS Settings slider shows 25%...100%).
double wp_rwp_intensity(void);
void wp_set_rwp_intensity(double intensity);

/// Darwin notification posted, across processes, when any display-filter preference changes:
/// Reduce White Point on/off, its intensity, or Color Filters. (libAccessibility's own
/// kAXSReduceWhitePointEnabledNotification is only posted inside the process that made the change.)
const char *wp_filter_notification(void);

// MARK: State the iOS formula depends on

bool wp_invert_colors_enabled(void);
bool wp_grayscale_enabled(void);

/// The Color Filters matrix and gain that macOS would show, built the same way universalaccessd builds it.
typedef struct {
    float matrix[9];  // 3x3, row-major, exactly as MADisplayFilterGetMatrix returns it
    double gain;      // MADisplayFilterGetGain, 1.0 unless a brightness filter is active
} wp_filter;
wp_filter wp_current_filter(void);

// MARK: WindowServer

/// SLSSetAccessibilityAdjustments({matrix, scale}) for every display. Returns the CGError (0 = success).
int wp_set_adjustments(const float matrix[9], float scale);

#pragma once
#include <stdbool.h>

bool wp_available(void);

const char *wp_filter_notification(void);

bool wp_invert_colors_enabled(void);
bool wp_grayscale_enabled(void);

typedef struct {
    float matrix[9];
    double gain;
} wp_filter;
wp_filter wp_current_filter(void);

int wp_set_adjustments(const float matrix[9], float scale);

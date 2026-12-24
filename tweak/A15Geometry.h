// Pure layout maths, kept free of UIKit so it can be unit-tested off-device.
// All coordinates are measured from the active corner: x along the horizontal
// edge (into the screen), y along the vertical edge (into the screen).
#pragma once
#include <math.h>
#include <stdbool.h>

#define A15_QUARTER 1.5707963267948966

typedef struct { double radius, size, step; int count; } A15Layout;

static inline A15Layout A15MakeLayout(int count, double shortSide) {
    A15Layout l = { 0, 50, 0, count };
    if (count < 1) return l;
    l.step = A15_QUARTER / count;
    double wanted = 62.0 / l.step;             // 50pt button + 12pt gap along the arc
    double most = shortSide - 50.0;            // keep the far button on screen
    l.radius = fmax(125.0, fmin(wanted, most));
    l.size = fmin(50.0, l.radius * l.step * 0.86);
    return l;
}
// Index 0 is always the visually highest button.
static inline double A15Angle(A15Layout l, int i, bool bottom) {
    double fromHorizontalEdge = (i + 0.5) * l.step;
    return bottom ? A15_QUARTER - fromHorizontalEdge : fromHorizontalEdge;
}
static inline void A15Center(A15Layout l, int i, bool bottom, double progress, double *x, double *y) {
    double a = A15Angle(l, i, bottom);
    *x = l.radius * progress * cos(a);
    *y = l.radius * progress * sin(a);
}
// How far from the corner, along the edge, a swipe may start. Sensitivity runs from 1 (right in
// the corner) to 5. The cap keeps the middle of the edge free for Control Center.
static inline double A15CornerReach(double sensitivity, double edgeLength) {
    return fmin(20 + (sensitivity - 1) * 25, edgeLength * 0.4);
}
// How far the finger travels before the arc is fully open. Dividing by a fixed base radius
// keeps the arc moving at the same speed under the finger however many buttons there are.
static inline double A15Travel(A15Layout l, double dragDistance) {
    return fmax(dragDistance * l.radius / 175.0, 1);
}
// Returns -1 when the finger is close enough to the corner to mean "cancel".
static inline int A15HitIndex(A15Layout l, double x, double y, bool bottom) {
    if (l.count < 1) return -1;
    x = fmax(x, 0); y = fmax(y, 0);
    if (hypot(x, y) < l.radius * 0.4) return -1;
    double a = atan2(y, x);
    if (bottom) a = A15_QUARTER - a;
    int i = (int)floor(a / l.step);
    return i < 0 ? 0 : (i >= l.count ? l.count - 1 : i);
}

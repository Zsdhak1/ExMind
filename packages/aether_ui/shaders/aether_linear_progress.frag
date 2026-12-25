// Adapted from AetherUI (MIT, assets/fonts/LICENSE-AetherUI).
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uActiveColor;
uniform vec4 uTrackColor;
uniform float uProgress;
uniform float uIndeterminate;
uniform float uIndeterminatePhase;
uniform float uWavy;
uniform float uWaveAmplitude;
uniform float uWaveAmplitudeFactor;
uniform float uWaveLength;
uniform float uWavePhase;
uniform float uTrackHeight;
uniform float uTrackGap;
uniform float uShowStopIndicator;
uniform float uCompletionSheen;
uniform float uAA;

out vec4 fragColor;

const float kTwoPi = 6.283185307179586;

float cubicBezierComp(float u, float p1, float p2) {
    float inv = 1.0 - u;
    return 3.0 * inv * inv * u * p1 + 3.0 * inv * u * u * p2 + u * u * u;
}

float cubicBezierDeriv(float u, float p1, float p2) {
    float inv = 1.0 - u;
    return 3.0 * inv * inv * p1 + 6.0 * inv * u * (p2 - p1) + 3.0 * u * u * (1.0 - p2);
}

float cubicBezierY(float x, float x1, float y1, float x2, float y2) {
    float cx = clamp(x, 0.0, 1.0);
    if (cx <= 0.0) return 0.0;
    if (cx >= 1.0) return 1.0;

    float lo = 0.0;
    float hi = 1.0;
    float u = cx;
    for (int i = 0; i < 6; ++i) {
        float bx = cubicBezierComp(u, x1, x2);
        float err = bx - cx;
        if (err < 0.0) {
            lo = u;
        } else {
            hi = u;
        }
        if (abs(err) < 1e-6) break;
        float d = cubicBezierDeriv(u, x1, x2);
        if (abs(d) > 1e-6) {
            float next = u - err / d;
            u = (next > lo && next < hi) ? next : 0.5 * (lo + hi);
        } else {
            u = 0.5 * (lo + hi);
        }
    }
    return clamp(cubicBezierComp(u, y1, y2), 0.0, 1.0);
}

float sdFlatPill(vec2 p, float x0, float x1, float cy, float thickness, float totalW) {
    float left = max(0.0, x0);
    float right = min(totalW, x1);
    float w = right - left;
    if (w <= 0.25) return 1e5;

    float halfW = w * 0.5;
    float halfT = thickness * 0.5;
    float cx = (left + right) * 0.5;
    float rad = min(halfW, halfT);
    vec2 q = abs(p - vec2(cx, cy)) - vec2(max(0.0, halfW - rad), max(0.0, halfT - rad));
    return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - rad;
}

float sdWavyCapsule(vec2 p, float x0, float x1, float cy, float thickness, float effAmp, float wavelength, float phaseCycles, float totalW) {
    float left = max(0.0, x0);
    float right = min(totalW, x1);
    float w = right - left;
    if (w <= 0.25) return 1e5;

    float segAmp = (uWavy > 0.5) ? (effAmp * smoothstep(thickness * 1.15, thickness * 3.0, w)) : 0.0;
    if (segAmp <= 0.08) {
        return sdFlatPill(p, left, right, cy, thickness, totalW);
    }

    float r = thickness * 0.5;
    float c0 = left + r;
    float c1 = right - r;
    if (c1 - c0 <= 0.5) {
        return sdFlatPill(p, left, right, cy, thickness, totalW);
    }

    float k = kTwoPi / wavelength;
    float phi = kTwoPi * phaseCycles;

    float xc = clamp(p.x, c0, c1);
    float yc = cy + segAmp * sin(k * xc - phi);
    float minD2 = dot(p - vec2(xc, yc), p - vec2(xc, yc));

    float y0 = cy + segAmp * sin(k * c0 - phi);
    minD2 = min(minD2, dot(p - vec2(c0, y0), p - vec2(c0, y0)));
    float y1 = cy + segAmp * sin(k * c1 - phi);
    minD2 = min(minD2, dot(p - vec2(c1, y1), p - vec2(c1, y1)));

    float x = xc;
    for (int i = 0; i < 3; ++i) {
        float ang = k * x - phi;
        float s = sin(ang);
        float c = cos(ang);
        float y = cy + segAmp * s;
        float dy = segAmp * k * c;
        float d2y = -segAmp * k * k * s;
        float g = (x - p.x) + (y - p.y) * dy;
        float gp = 1.0 + dy * dy + (y - p.y) * d2y;
        float dx = clamp(g / max(gp, 0.25), -wavelength * 0.25, wavelength * 0.25);
        x = clamp(x - dx, c0, c1);
        float yn = cy + segAmp * sin(k * x - phi);
        minD2 = min(minD2, dot(p - vec2(x, yn), p - vec2(x, yn)));
    }

    return sqrt(minD2) - r;
}

float covFromSdf(float sd) {
    float aa = max(uAA, 0.65);
    return 1.0 - smoothstep(-aa, aa, sd);
}

vec4 blendOver(vec4 srcPremul, vec4 dstPremul) {
    return srcPremul + dstPremul * (1.0 - srcPremul.a);
}

void main() {
    float W = uSize.x;
    float H = uSize.y;
    if (W <= 0.5 || H <= 0.5) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 p = FlutterFragCoord().xy;
    float cy = H * 0.5;
    float t = max(4.0, uTrackHeight);
    float r = t * 0.5;
    float gap = max(0.0, uTrackGap);
    float maxAllowedAmp = max(0.0, (H - t) * 0.5 - 0.75);
    float baseAmp = min(max(0.0, uWaveAmplitude), maxAllowedAmp) * clamp(uWaveAmplitudeFactor, 0.0, 1.0);
    float wavelength = max(12.0, uWaveLength);

    float trackSdf = 1e5;
    float activeSdf = 1e5;
    float stopDotSdf = 1e5;
    float stopDotAlpha = 0.0;
    float sheenOverlayAlpha = 0.0;

    if (uIndeterminate <= 0.5) {
        float pos = clamp(uProgress, 0.0, 1.0);
        float activeEnd = pos * W;
        float dotD = min(4.0, t);
        float dotCx = W - r;

        if (activeEnd <= 0.25) {
            trackSdf = sdFlatPill(p, 0.0, W, cy, t, W);
            if (uShowStopIndicator > 0.5) {
                stopDotSdf = length(p - vec2(dotCx, cy)) - dotD * 0.5;
                stopDotAlpha = uActiveColor.a;
            }
        } else {
            float gapScale = clamp(activeEnd / t, 0.0, 1.0);
            float effGap = gap * gapScale;
            float trackStart = activeEnd + effGap;

            if (W - trackStart > 0.5) {
                trackSdf = sdFlatPill(p, trackStart, W, cy, t, W);
            }

            if (uShowStopIndicator > 0.5) {
                float clearance = (dotCx - dotD * 0.5) - activeEnd;
                float stopFactor = clamp(clearance / max(1.0, gap + dotD), 0.0, 1.0);
                if (stopFactor > 0.01) {
                    float dotRad = (dotD * 0.5) * (0.4 + 0.6 * stopFactor);
                    stopDotSdf = length(p - vec2(dotCx, cy)) - dotRad;
                    stopDotAlpha = uActiveColor.a * stopFactor;
                }
            }

            float edgeEnv = smoothstep(0.0, 0.05, pos) * smoothstep(1.0, 0.95, pos);
            float effAmp = baseAmp * edgeEnv;
            activeSdf = sdWavyCapsule(p, 0.0, activeEnd, cy, t, effAmp, wavelength, uWavePhase, W);

            float w = activeEnd;
            if (uCompletionSheen >= -0.25 && uCompletionSheen <= 1.25 && w > 0.25) {
                float segAmp = (uWavy > 0.5) ? (effAmp * smoothstep(t * 1.15, t * 3.0, w)) : 0.0;
                if (segAmp <= 0.08 && w > t) {
                    float sheenW = max(44.0, w * 0.26);
                    float sheenCenter = uCompletionSheen * w;
                    float u = clamp(1.0 - abs(p.x - sheenCenter) / (sheenW * 0.5), 0.0, 1.0);
                    sheenOverlayAlpha = u * (92.0 / 255.0);
                } else if (segAmp > 0.08) {
                    float halfWidth = max(28.0, w * 0.14);
                    float sheenCenter = uCompletionSheen * w;
                    float u = clamp(1.0 - abs(p.x - sheenCenter) / halfWidth, 0.0, 1.0);
                    sheenOverlayAlpha = u * (92.0 / 255.0);
                }
            }
        }
    } else {
        float phase = fract(uIndeterminatePhase);

        const float bar1HeadEnd = 750.0 / 1800.0;
        const float bar1TailStart = 333.0 / 1800.0;
        const float bar1TailDur = 850.0 / 1800.0;
        const float bar1TailEnd = 1183.0 / 1800.0;

        const float bar2HeadStart = 1000.0 / 1800.0;
        const float bar2HeadDur = 567.0 / 1800.0;
        const float bar2HeadEnd = 1567.0 / 1800.0;
        const float bar2TailStart = 1267.0 / 1800.0;
        const float bar2TailDur = 533.0 / 1800.0;

        float h1 = (phase <= 0.0) ? 0.0 : (phase >= bar1HeadEnd ? 1.0 : cubicBezierY(phase / bar1HeadEnd, 0.2, 0.0, 0.4, 1.0));
        float t1 = (phase <= bar1TailStart) ? 0.0 : (phase >= bar1TailEnd ? 1.0 : cubicBezierY((phase - bar1TailStart) / bar1TailDur, 0.4, 0.0, 0.2, 1.0));

        float h2 = (phase <= bar2HeadStart) ? 0.0 : (phase >= bar2HeadEnd ? 1.0 : cubicBezierY((phase - bar2HeadStart) / bar2HeadDur, 0.1, 0.0, 0.3, 1.0));
        float t2 = (phase <= bar2TailStart) ? 0.0 : (phase >= 1.0 ? 1.0 : cubicBezierY((phase - bar2TailStart) / bar2TailDur, 0.4, 0.0, 0.2, 1.0));

        vec2 seg0 = vec2(t1 * W, h1 * W);
        vec2 seg1 = vec2(t2 * W, h2 * W);
        bool has0 = (seg0.y - seg0.x) > 0.5;
        bool has1 = (seg1.y - seg1.x) > 0.5;

        if (!has0 && has1) {
            seg0 = seg1;
            has0 = true;
            has1 = false;
        } else if (has0 && has1 && seg1.x < seg0.x) {
            vec2 tmp = seg0;
            seg0 = seg1;
            seg1 = tmp;
        }

        float cursor = 0.0;
        if (has0) {
            float segLen = seg0.y - seg0.x;
            float ramp = clamp(segLen / t, 0.0, 1.0);
            float leftGap = (seg0.x > 0.5) ? gap * ramp : 0.0;
            float rightGap = (seg0.y < W - 0.5) ? gap * ramp : 0.0;
            float pieceEnd = seg0.x - leftGap;
            if (pieceEnd - cursor > 0.5) {
                trackSdf = min(trackSdf, sdFlatPill(p, cursor, pieceEnd, cy, t, W));
            }
            cursor = max(cursor, seg0.y + rightGap);
            activeSdf = min(activeSdf, sdWavyCapsule(p, seg0.x, seg0.y, cy, t, baseAmp, wavelength, uWavePhase, W));
        }
        if (has1) {
            float segLen = seg1.y - seg1.x;
            float ramp = clamp(segLen / t, 0.0, 1.0);
            float leftGap = (seg1.x > 0.5) ? gap * ramp : 0.0;
            float rightGap = (seg1.y < W - 0.5) ? gap * ramp : 0.0;
            float pieceEnd = seg1.x - leftGap;
            if (pieceEnd - cursor > 0.5) {
                trackSdf = min(trackSdf, sdFlatPill(p, cursor, pieceEnd, cy, t, W));
            }
            cursor = max(cursor, seg1.y + rightGap);
            activeSdf = min(activeSdf, sdWavyCapsule(p, seg1.x, seg1.y, cy, t, baseAmp, wavelength, uWavePhase, W));
        }
        if (W - cursor > 0.5) {
            trackSdf = min(trackSdf, sdFlatPill(p, cursor, W, cy, t, W));
        }
    }

    vec4 outPremul = vec4(0.0);
    if (trackSdf < 1e4) {
        float covT = covFromSdf(trackSdf) * uTrackColor.a;
        outPremul = blendOver(vec4(uTrackColor.rgb * covT, covT), outPremul);
    }
    if (stopDotSdf < 1e4 && stopDotAlpha > 0.001) {
        float covD = covFromSdf(stopDotSdf) * stopDotAlpha;
        outPremul = blendOver(vec4(uActiveColor.rgb * covD, covD), outPremul);
    }
    if (activeSdf < 1e4) {
        float covA = covFromSdf(activeSdf);
        float alphaA = covA * uActiveColor.a;
        vec4 activePremul = vec4(uActiveColor.rgb * alphaA, alphaA);
        if (sheenOverlayAlpha > 0.001) {
            float sa = sheenOverlayAlpha * covA;
            activePremul = blendOver(vec4(vec3(sa), sa), activePremul);
        }
        outPremul = blendOver(activePremul, outPremul);
    }

    fragColor = outPremul;
}

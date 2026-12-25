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
uniform float uMorphing;
uniform float uContained;
uniform float uMorphPhase;
uniform float uStrokeWidth;
uniform float uTrackGap;
uniform float uShowTrack;
uniform float uCompletionPulse;
uniform float uAA;

out vec4 fragColor;

const float kPi = 3.14159265358979323846;
const float kTwoPi = 6.28318530717958647692;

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

float shapeRadiusFactor(float idx, float theta) {
    if (idx < 0.5) return 0.87 + 0.13 * cos(8.0 * theta);
    if (idx < 1.5) return 0.78 + 0.22 * cos(4.0 * theta);
    if (idx < 2.5) return 0.88 + 0.12 * cos(5.0 * theta);
    if (idx < 3.5) return 0.76 + 0.24 * cos(2.0 * theta);
    return 0.83 + 0.17 * cos(6.0 * theta);
}

float shapeRadiusDeriv(float idx, float theta) {
    if (idx < 0.5) return -1.04 * sin(8.0 * theta);
    if (idx < 1.5) return -0.88 * sin(4.0 * theta);
    if (idx < 2.5) return -0.60 * sin(5.0 * theta);
    if (idx < 3.5) return -0.48 * sin(2.0 * theta);
    return -1.02 * sin(6.0 * theta);
}

float sdArcSegment(vec2 p, float R, float halfT, float startRad, float sweepRad, float segAmp, float waveCount, float wavePhaseRad) {
    if (sweepRad <= 0.004) return 1e5;

    float lenP = length(p);
    if (sweepRad >= kTwoPi - 0.004) {
        if (segAmp <= 0.08) {
            return abs(lenP - R) - halfT;
        }
        float theta = atan(p.x, -p.y);
        float ph = waveCount * theta - wavePhaseRad;
        float rTarget = R + segAmp * sin(ph);
        float dr = segAmp * waveCount * cos(ph);
        float slope = dr / max(rTarget, 1.0);
        float gradNorm = sqrt(1.0 + slope * slope);
        return abs(lenP - rTarget) / gradNorm - halfT;
    }

    float mid = startRad + 0.5 * sweepRad;
    float thetaRel = atan(p.x, -p.y);
    float delta = mod(thetaRel - mid + kPi, kTwoPi) - kPi;

    float a0 = -kPi * 0.5 + startRad;
    float a1 = -kPi * 0.5 + startRad + sweepRad;

    if (segAmp <= 0.08) {
        if (abs(delta) <= 0.5 * sweepRad) {
            return abs(lenP - R) - halfT;
        }
        vec2 e0 = R * vec2(cos(a0), sin(a0));
        vec2 e1 = R * vec2(cos(a1), sin(a1));
        return min(length(p - e0), length(p - e1)) - halfT;
    }

    float r0 = R + segAmp * sin(waveCount * startRad - wavePhaseRad);
    float r1 = R + segAmp * sin(waveCount * (startRad + sweepRad) - wavePhaseRad);
    vec2 e0 = r0 * vec2(cos(a0), sin(a0));
    vec2 e1 = r1 * vec2(cos(a1), sin(a1));
    float dCaps = min(length(p - e0), length(p - e1)) - halfT;

    if (abs(delta) <= 0.5 * sweepRad) {
        float theta = mid + delta;
        float ph = waveCount * theta - wavePhaseRad;
        float rTarget = R + segAmp * sin(ph);
        float dr = segAmp * waveCount * cos(ph);
        float slope = dr / max(rTarget, 1.0);
        float gradNorm = sqrt(1.0 + slope * slope);
        float dBand = abs(lenP - rTarget) / gradNorm - halfT;
        return min(dBand, dCaps);
    }

    return dCaps;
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
    float S = min(W, H);
    if (S <= 2.0) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 p = FlutterFragCoord().xy - uSize * 0.5;
    vec4 outPremul = vec4(0.0);

    if (uMorphing > 0.5) {
        if (uContained > 0.5) {
            float bgR = max(1.0, S * 0.5 - 0.75);
            float covBg = covFromSdf(length(p) - bgR) * uTrackColor.a;
            outPremul = blendOver(vec4(uTrackColor.rgb * covBg, covBg), outPremul);
        }

        float shapeR = (uContained > 0.5) ? (S * 0.34) : (S * 0.45);
        float ph = fract(uMorphPhase);
        float scaled = ph * 5.0;
        float idx0 = mod(floor(scaled), 5.0);
        float idx1 = mod(idx0 + 1.0, 5.0);
        float u = fract(scaled);
        float v = clamp(u / 0.78, 0.0, 1.0);

        float raw = 1.0 - exp(-5.2 * v) * (cos(8.2 * v) + (5.2 / 8.2) * sin(8.2 * v));
        float raw1 = 1.0 - exp(-5.2) * (cos(8.2) + (5.2 / 8.2) * sin(8.2));
        float eased = (v <= 0.0) ? 0.0 : ((v >= 1.0) ? 1.0 : raw / raw1);
        float rotRad = (idx0 + eased) * (kPi * 0.5) + ph * kTwoPi;

        float lenP = length(p);
        float sdShape;
        if (lenP < 0.25) {
            sdShape = -shapeR * 0.7;
        } else {
            float theta = atan(p.y, p.x) - rotRad;
            float rf = mix(shapeRadiusFactor(idx0, theta), shapeRadiusFactor(idx1, theta), eased);
            float dr = mix(shapeRadiusDeriv(idx0, theta), shapeRadiusDeriv(idx1, theta), eased);
            float rTarget = shapeR * rf;
            float dTarget = shapeR * dr;
            float slope = dTarget / max(rTarget, 1.0);
            float gradNorm = sqrt(1.0 + slope * slope);
            sdShape = (lenP - rTarget) / gradNorm;
        }

        float covS = covFromSdf(sdShape) * uActiveColor.a;
        outPremul = blendOver(vec4(uActiveColor.rgb * covS, covS), outPremul);
        fragColor = outPremul;
        return;
    }

    float t = clamp(uStrokeWidth, 1.5, S * 0.25);
    float halfT = t * 0.5;
    float maxSafeAmp = max(0.0, min(3.5, S * 0.09));
    float ampSetting = min(max(0.0, uWaveAmplitude), maxSafeAmp);
    float baseAmp = ampSetting * clamp(uWaveAmplitudeFactor, 0.0, 1.0);
    float radiusMargin = halfT + ((uWavy > 0.5) ? ampSetting : 0.0) + 0.75;
    float R = max(3.0, S * 0.5 - radiusMargin);

    float gapPx = min(max(0.0, uTrackGap), R * 0.65);
    float gapAngleRad = min(0.95, (gapPx + t) / R);

    float startRad = 0.0;
    float sweepRad = 0.0;
    float effAmp = 0.0;

    if (uIndeterminate > 0.5) {
        float ph = fract(uIndeterminatePhase);
        float beatF = ph * 4.0;
        float beat = floor(beatF);
        float u = beatF - beat;

        float headAdd = (u < 0.5) ? cubicBezierY(u * 2.0, 0.4, 0.0, 0.2, 1.0) * 270.0 : 270.0;
        float tailAdd = (u < 0.5) ? 0.0 : cubicBezierY((u - 0.5) * 2.0, 0.4, 0.0, 0.2, 1.0) * 270.0;

        float baseDeg = ph * 720.0 + beat * 270.0;
        float startDeg = baseDeg + tailAdd;
        float sweepDeg = 18.0 + (headAdd - tailAdd);

        startRad = startDeg * (kPi / 180.0);
        sweepRad = sweepDeg * (kPi / 180.0);
        effAmp = (uWavy > 0.5) ? baseAmp : 0.0;
    } else {
        float pos = clamp(uProgress, 0.0, 1.0);
        startRad = 0.0;
        sweepRad = pos * kTwoPi;
        float edgeEnv = smoothstep(0.0, 0.05, pos) * smoothstep(1.0, 0.95, pos);
        effAmp = (uWavy > 0.5) ? (baseAmp * edgeEnv) : 0.0;
    }

    if (uShowTrack > 0.5) {
        float trackSdf = 1e5;
        if (sweepRad <= 0.004) {
            trackSdf = sdArcSegment(p, R, halfT, 0.0, kTwoPi, 0.0, 1.0, 0.0);
        } else if (sweepRad < kTwoPi - 0.004) {
            float gapRamp = clamp(sweepRad / max(0.05, t / R), 0.0, 1.0);
            float effGapRad = gapAngleRad * gapRamp;
            float trackStart = startRad + sweepRad + effGapRad;
            float trackSweep = (kTwoPi - sweepRad) - 2.0 * effGapRad;
            if (trackSweep > 0.01) {
                trackSdf = sdArcSegment(p, R, halfT, trackStart, trackSweep, 0.0, 1.0, 0.0);
            }
        }
        if (trackSdf < 1e4) {
            float covT = covFromSdf(trackSdf) * uTrackColor.a;
            outPremul = blendOver(vec4(uTrackColor.rgb * covT, covT), outPremul);
        }
    }

    if (sweepRad > 0.004) {
        float arcLen = R * sweepRad;
        float segAmp = effAmp * smoothstep(t * 1.15, t * 2.8, arcLen);
        float waveCount = max(6.0, floor((kTwoPi * R) / max(8.0, uWaveLength) + 0.5));
        float activeSdf = sdArcSegment(p, R, halfT, startRad, sweepRad, segAmp, waveCount, kTwoPi * uWavePhase);
        if (activeSdf < 1e4) {
            float covA = covFromSdf(activeSdf) * uActiveColor.a;
            outPremul = blendOver(vec4(uActiveColor.rgb * covA, covA), outPremul);
        }
    }

    if (uIndeterminate <= 0.5 && uCompletionPulse > 0.001 && uCompletionPulse < 0.999) {
        float pulseR = min(S * 0.5 - 1.0, R + uCompletionPulse * 3.5);
        float pulseHalfW = max(1.2, t * 0.45) * 0.5;
        float pulseSdf = abs(length(p) - pulseR) - pulseHalfW;
        float covP = covFromSdf(pulseSdf) * uActiveColor.a * 0.35 * (1.0 - uCompletionPulse);
        outPremul = blendOver(vec4(uActiveColor.rgb * covP, covP), outPremul);
    }

    fragColor = outPremul;
}

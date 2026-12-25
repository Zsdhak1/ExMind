// Adapted from AetherUI (MIT, assets/fonts/LICENSE-AetherUI).
#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform vec4 uInk;
uniform vec4 uAccent;
uniform float uAmount;
uniform float uPhase;
uniform float uAA;
out vec4 fragColor;
const float uLineWidth = 1.6;
const float uRadius = 18.0;
const float uDashLen = 7.0;
const float uGapLen = 7.0;
const float kPi = 3.14159265358979323846;

void main() {
    if (uSize.x < 4.0 || uSize.y < 4.0 || uInk.a <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    const float inset = 1.0;
    float W = uSize.x - inset * 2.0;
    float H = uSize.y - inset * 2.0;
    vec2 halfSize = vec2(W, H) * 0.5;
    float r = clamp(uRadius, 0.0, min(halfSize.x, halfSize.y));

    vec2 p = FlutterFragCoord().xy;
    vec2 q = p - uSize * 0.5;

    vec2 d = abs(q) - halfSize + vec2(r);
    float sdBox = min(max(d.x, d.y), 0.0) + length(max(d, vec2(0.0))) - r;


    float sx = max(0.0, halfSize.x - r);
    float sy = max(0.0, halfSize.y - r);
    float qarc = 0.5 * kPi * r;
    float perim = 4.0 * (sx + sy) + 4.0 * qarc;

    float s = 0.0;
    if (q.x > sx && q.y < -sy) {
        float ang = atan(q.x - sx, -(q.y + sy));
        s = 2.0 * sx + r * ang;
    } else if (q.x > sx && q.y > sy) {
        float ang = atan(q.y - sy, q.x - sx);
        s = 2.0 * sx + qarc + 2.0 * sy + r * ang;
    } else if (q.x < -sx && q.y > sy) {
        float ang = atan(-(q.x + sx), q.y - sy);
        s = 4.0 * sx + 2.0 * qarc + 2.0 * sy + r * ang;
    } else if (q.x < -sx && q.y < -sy) {
        float ang = atan(-(q.y + sy), -(q.x + sx));
        s = 4.0 * sx + 3.0 * qarc + 4.0 * sy + r * ang;
    } else if (q.y < -sy) {
        s = sx + q.x;
    } else if (q.x > sx) {
        s = 2.0 * sx + qarc + (sy + q.y);
    } else if (q.y > sy) {
        s = 2.0 * sx + 2.0 * qarc + 2.0 * sy + (sx - q.x);
    } else {
        s = 4.0 * sx + 3.0 * qarc + 2.0 * sy + (sy - q.y);
    }

    float rawCycle = max(2.0, uDashLen + uGapLen);
    float periodCount = max(4.0, floor(perim / rawCycle + 0.5));
    float effCycle = perim / periodCount;
    float effDash = effCycle * (uDashLen / rawCycle);

    float x = abs(mod(s-uPhase*effCycle+0.25*effCycle,effCycle)-0.5*effCycle);
    float dist = length(vec2(max(x-effDash*0.5,0.0),sdBox))-uLineWidth*0.5;
    float a = uInk.a*(1.0-smoothstep(-uAA,uAA,dist));
    float bloom = 0.11*exp(-sdBox*sdBox/200.0);
    float fill = 0.08*(1.0-smoothstep(-uAA,uAA,sdBox));
    float b = (1.0-a)*uAmount*(bloom+fill);
    fragColor = vec4(uInk.rgb*a+uAccent.rgb*b,a+b);
}

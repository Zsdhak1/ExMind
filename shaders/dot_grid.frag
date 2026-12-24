// Zoom-adaptive multi-LOD dot reference grid shader for ExMind canvas.
// Renders three strictly disjoint octave tiers (fine, mid, major) in a single
// O(1) GPU draw call with exact analytic anti-aliasing and zero overdraw.
#include <flutter/runtime_effect.glsl>

uniform vec2 uOrigin;
uniform float uFineStep;
uniform vec4 uColor;
uniform vec3 uRadii;
uniform vec3 uAlphas;
uniform float uAA;

out vec4 fragColor;

void main() {
    if (uFineStep <= 0.0 || uColor.a <= 0.0005) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 p = FlutterFragCoord().xy - uOrigin;

    // Nearest fine-grid lattice integer index.
    vec2 idx = floor(p / uFineStep + 0.5);
    vec2 localPos = p - idx * uFineStep;
    float dist = length(localPos);

    // Numerically bulletproof divisibility tests (immune to negative mod quirks).
    vec2 rem2 = abs(idx - 2.0 * floor(idx * 0.5 + 0.5));
    vec2 rem4 = abs(idx - 4.0 * floor(idx * 0.25 + 0.5));
    float isMidOrMajor = step(rem2.x + rem2.y, 0.25);
    float isMajor = step(rem4.x + rem4.y, 0.25);
    float isMidOnly = isMidOrMajor * (1.0 - isMajor);
    float isFineOnly = 1.0 - isMidOrMajor;

    float radius =
        uRadii.x * isFineOnly + uRadii.y * isMidOnly + uRadii.z * isMajor;
    float tierAlpha =
        uAlphas.x * isFineOnly + uAlphas.y * isMidOnly + uAlphas.z * isMajor;

    float aa = max(uAA, 0.25);
    float coverage = 1.0 - smoothstep(radius - aa, radius + aa, dist);
    float alpha = uColor.a * tierAlpha * coverage;
    fragColor = vec4(uColor.rgb * alpha, alpha);
}
